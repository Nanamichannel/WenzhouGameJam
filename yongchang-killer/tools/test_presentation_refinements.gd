extends SceneTree

const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
const Selection=preload("res://scripts/ui/card_selection_fx.gd")
const OUTPUT="res://../build/presentation_refinements"
var passed:=0
var failed:=0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)

func _shot(file: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(folder)
	root.get_texture().get_image().save_png(folder.path_join(file))

func _go() -> void:
	create_timer(50).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db:=DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new()
	assert(run.setup_demo(db))
	root.get_node("App").current_run=run
	assert(change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")==OK)
	await scene_changed
	var prep=current_scene
	var hand=prep.hand_bar
	if hand.is_entering():await hand.entrance_finished
	var panel=prep._motion_panel
	hand.set_motion(prep._motion,panel.Preview.IDLE)
	for index in 50:hand._process(1.0/60.0)
	check(is_equal_approx(hand._values.idle_exposure,236.0),"手牌待机高度提高至236px")
	var names_visible:=true
	for button in hand._cards.values():
		var ribbon:Vector2=button.get_global_transform_with_canvas()*Vector2(button.size.x*0.5,button.size.y*0.77)
		names_visible=names_visible and ribbon.y<1076.0
	check(names_visible,"全部待机手牌的手写名字横幅露出屏幕")
	await _shot("idle_hand_names.png")
	var before:float=hand._cards.values()[0].position.y
	check(panel._controls[&"idle_exposure"].max_value==282.0,"F4默认高度上限放开到282px")
	panel._controls[&"idle_exposure"].value=270
	hand.set_motion(panel._values,panel.Preview.IDLE)
	for index in 50:hand._process(1.0/60.0)
	check(hand._cards.values()[0].position.y<before-25.0,"F4超过150px后仍能继续抬高手牌")
	var test_file:=preload("res://infrastructure/runtime_paths.gd").reports_dir().path_join("idle_hand_height_test.cfg")
	check(Motion.save(panel._values,test_file)==OK and Motion.load_saved(test_file).idle_exposure==270.0,"高于150px的数值可保存并完整重载")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_file))
	panel._controls[&"idle_exposure"].value=236
	hand.set_motion(panel._values,panel.Preview.IDLE)
	hand.play_battle_settle(false)
	check(hand._battle_exposure==236.0,"战斗待机也保留名字露出高度")
	panel._controls[&"idle_exposure"].value=255
	hand.set_motion(panel._values,panel.Preview.IDLE)
	check(hand._battle_exposure==255.0,"调整默认高度实时应用到战斗待机手牌")
	panel._controls[&"idle_exposure"].value=236
	run.state.pending_reward=true
	run.state.reward_rounds_remaining=1
	run.state.reward_source_battle=1
	run.state.reward_candidates=["B25","B19","B04"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK)
	await scene_changed
	await create_timer(1.0).timeout
	var reward=current_scene
	reward._select_card("B25")
	var white=reward._selection_targets.B25.get_node("SelectionEffect")
	check(white.style==Selection.SELECTED_STYLE and white.rank==0,"白卡使用正式C版银白敕印")
	await create_timer(0.5).timeout
	await _shot("white_selection_gray.png")
	reward._select_card("B19")
	check(reward._selection_targets.B19.get_node("SelectionEffect").rank==1,"蓝卡使用青蓝敕印与外层弧光")
	reward._select_card("B04")
	check(reward._selection_targets.B04.get_node("SelectionEffect").rank==2,"金卡使用金色日轮、冠纹和落金粒子")
	print("RESULT: %d passed, %d failed"%[passed,failed])
	quit(1 if failed else 0)
