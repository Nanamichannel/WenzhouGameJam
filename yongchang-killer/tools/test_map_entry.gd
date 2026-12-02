extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Entry = preload("res://ui/effects/map_entry_transition.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const OUTPUT := "res://../build/map_entry_integration"
var passed := 0
var failed := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)

func shot(file: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(folder)
	root.get_texture().get_image().save_png(folder.path_join(file))

func _go() -> void:
	create_timer(40.0).timeout.connect(func():push_error("Map entry test timed out");quit(1))
	root.size=Vector2i(1920,1080)
	var app=root.get_node("App")
	var db:=DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new()
	assert(run.setup_demo(db))
	app.current_run=run
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	await process_frame
	await shot("01_level_page.png")
	var old_values:=Motion.load_saved()
	var levels=current_scene
	levels._enter_button.pressed.emit()
	var transition=app.map_entry
	check(is_instance_valid(transition) and levels._entering and levels._enter_button.disabled,"点击立即锁定进入，创建跨场景地图窗口层")
	levels._on_enter()
	check(app.map_entry==transition,"重复点击只保留一个转场与一次进入")
	await scene_changed
	var prep=current_scene
	check(prep.scene_file_path.ends_with("preparation_sandbox.tscn") and prep._map_entry_active,"实际进入准备地图，由统一时间轴接管")
	check(not prep._map_hud.visible and not prep.hand_bar.get_parent().visible and not prep.hand_bar.is_entering(),"新场景首帧隐藏UI和手牌，避免提前露出或重播")
	check(transition.blocks_choices and not app._choice_overlay.visible,"揭开地图前不弹出强制选择窗口")
	while transition.age<0.52:await process_frame
	await shot("02_scroll_opening.png")
	while transition.age<0.84:await process_frame
	check(transition._hud_started and prep._map_hud.visible and prep._map_hud._entrance_pending>0,"0.68秒接入原HUD进场动作")
	check(not transition._hand_started and not prep.hand_bar.get_parent().visible,"HUD启动时手牌仍隐藏，形成错峰")
	await shot("03_hud_joins.png")
	while transition.age<1.20:await process_frame
	check(not transition._cover.visible and transition._released_choices,"窗口0.88秒铺满后移除覆盖，不残留截图遮挡")
	check(transition._hand_started and prep.hand_bar.is_entering() and prep.hand_bar._entrance_style==0,
		"1.04秒接入原顺风发牌，整段可见")
	await shot("04_hand_joins.png")
	await transition.finished
	await process_frame
	check(app.map_entry==null and not prep._map_entry_active and not prep.hand_bar.is_entering(),"完整播放后清理转场并解锁地图操作")
	check(prep._map_hud._entrance_pending==0 and prep._map_hud._breathing,"原UI完整落位并接续呼吸")
	check(Motion.load_saved()==old_values,"转场不修改用户透视、特效、手牌的保存参数")
	await shot("05_finished.png")
	# Real pending choice, queued while the destination is preparing.
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	await process_frame
	current_scene._on_enter()
	transition=app.map_entry
	run.add_card_to_hand(&"B01")
	var next=run.add_card_to_deck(&"B09")
	run.state.preferred_draw_uid=next
	run.draw_to(run.hand_occupancy()+2)
	check(run.has_pending_choice() and not app._choice_overlay.visible,"加载中产生真实强制选牌时先延后窗口")
	await scene_changed
	prep=current_scene
	while transition.blocks_choices:await process_frame
	check(app._choice_overlay.visible and not prep.hand_bar.get_parent().visible,"地图揭开后才显示选牌，手牌保持隐藏")
	await create_timer(0.3).timeout
	check(not transition._hand_started and not prep.hand_bar.is_entering(),"等待选择不会在窗口背后播放手牌动画")
	while run.has_pending_choice():
		var window=app._choice_overlay
		window._options.get_child(0).pressed.emit()
		window._confirm.pressed.emit()
		await process_frame
	while not transition._hand_started:await process_frame
	check(prep.hand_bar.is_entering() and prep.hand_bar.get_parent().visible,"选牌完成后手牌从左侧完整飞入")
	await transition.finished
	await process_frame
	check(app.map_entry==null and not prep._map_entry_active,"带选牌分支完成后同样解除输入锁定")
	# Leaving externally during loading must release the persistent overlay.
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	await process_frame
	current_scene._on_enter()
	transition=app.map_entry
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	await process_frame
	check(app.map_entry==null,"加载中被外部切场景时清理遮罩，不再跳回准备地图")
	await process_frame
	# Simulate an actual loader rejection before any source scene is removed.
	var rejected:=Entry.new()
	app.map_entry=rejected
	app.add_child(rejected)
	rejected.finished.connect(func(_ok):app.map_entry=null)
	rejected.start(app,current_scene,"res://content/generated/design.json")
	while is_instance_valid(app.map_entry):await process_frame
	check(current_scene.scene_file_path.ends_with("run_map.tscn") and not current_scene._entering and not current_scene._enter_button.disabled,
		"加载失败保留关卡页并恢复重试按钮")
	print("RESULT: %d passed, %d failed"%[passed,failed])
	quit(1 if failed else 0)
