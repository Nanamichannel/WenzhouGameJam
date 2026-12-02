extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Candidates=preload("res://ui/effects/victory_reward_candidates.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
const OUT:="res://../build/victory_reward_candidates"
var passed:=0
var failed:=0
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func _go() -> void:
	create_timer(180).timeout.connect(func():push_error("Reward capture timed out");quit(1))
	root.size=Vector2i(1920,1080)
	var app:=root.get_node("App")
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db));app.current_run=run
	var old_config:=Motion.load_saved()
	run.state.action_points=100
	for id in [&"B03",&"B14",&"B24"]:
		var uid: int=run.add_card_to_hand(id)
		var cells: Array=run.available_deploy_cells(run.card(uid))
		if not cells.is_empty():assert(run.deploy(uid,cells[cells.size()/2]).ok)
	var loadout=run.build_battle_loadout()
	loadout.spawn_rows=[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}]
	app.pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK);await scene_changed
	var battle=current_scene;battle.set_process(false)
	await create_timer(.9).timeout
	battle.board._process(.01)
	await process_frame;await RenderingServer.frame_post_draw
	var snapshot:=ImageTexture.create_from_image(root.get_texture().get_image())
	var folder:=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(folder)
	snapshot.get_image().save_png(folder.path_join("battle_source.png"))
	battle.board.set_process(false)
	run.state.pending_reward=true;run.state.reward_source_battle=1;run.state.reward_rounds_remaining=1
	run.state.reward_candidates=["B03","B14","B24"]
	var count: int=run.state.cards.size()
	var finals: Array=[]
	for style in 3:
		var entry:=Candidates.new();entry.style=style;entry.battle_texture=snapshot
		battle.add_child(entry);entry.set_process(false)
		await process_frame
		check(entry.page._card_buttons.size()==3 and entry.page._card_landings.size()==3,"方案%d使用实际A版和三种真实卡面"%style)
		check(entry.page._art.textures.has("sheet") and entry.page._art.textures.has("left"),"方案%d纸纹和卷轴使用同一原稿图层"%style)
		entry.apply(2.0)
		check(not entry.page.visible,"方案%d胜利前摇与阅读前段保持战场"%style)
		entry.apply(2.45)
		check(entry.page._card_buttons.values().all(func(button):return button.modulate.a==0 and button.disabled),"方案%d卷轴尚未就位时不提前发牌"%style)
		entry.page._select_card("B03");entry.page._on_skip()
		check(entry.page._selected_id=="" and run.state.cards.size()==count and run.state.pending_reward,"方案%d过渡期间无误触或提前结算"%style)
		entry.apply(Candidates.DURATIONS[style])
		var final_poses: Array=[]
		for button in entry.page._card_buttons.values():final_poses.append([button.position,button.rotation,button.scale])
		finals.append(final_poses)
		check(entry.page._paper_root.position==Vector2.ZERO and entry.page._paper_root.rotation==0 and entry.page._art.open==1,"方案%d纸面落位不改变比例"%style)
		var variant_folder:=folder.path_join("ABC"[style]);DirAccess.make_dir_recursive_absolute(variant_folder)
		var frame_count:=ceili(float(Candidates.DURATIONS[style])*60.0)+1
		for frame in frame_count:
			entry.apply(minf(float(frame)/60.0,Candidates.DURATIONS[style]))
			await process_frame;await RenderingServer.frame_post_draw
			var image:=root.get_texture().get_image()
			if frame==frame_count-1:image.save_png(folder.path_join("%s-final.png"%"ABC"[style]))
			image.resize(854,480,Image.INTERPOLATE_LANCZOS)
			image.save_png(variant_folder.path_join("frame_%04d.png"%frame))
		var file:=FileAccess.open(variant_folder.path_join("capture.json"),FileAccess.WRITE)
		file.store_string(JSON.stringify({"fps":60,"frames":frame_count,"name":Candidates.NAMES[style],"duration":Candidates.DURATIONS[style]}))
		entry.queue_free();await process_frame
	check(finals[0]==finals[1] and finals[1]==finals[2],"三个方案最终卡牌位置、角度、宽高比例完全一致")
	check(Motion.load_saved()==old_config,"所有候选不改F4保存数据")
	print("RESULT reward candidates: %d passed, %d failed"%[passed,failed]);quit(1 if failed else 0)
