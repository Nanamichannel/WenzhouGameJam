extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Player = preload("res://ui/effects/deployment_card_player.gd")
const OUTPUT := "res://build/deployment_review/"
var _checks := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUTPUT+name+".png") == OK, "渲染 " + name)


func _run() -> void:
	create_timer(45).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920,1080)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	check(run.setup_demo(db), "初始化部署测试")
	run.state.action_points = 100
	run.state.deploy_slots = 100
	var uids: Array[int] = []
	for id in [&"B03", &"B14", &"B24"]:
		uids.append(run.add_card_to_hand(id))
	var app := root.get_node("App")
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	if prep.hand_bar.is_entering():
		await prep.hand_bar.entrance_finished
	prep.set_process(false)
	prep._target_effects.clear()
	var player: Player = prep._deployment_cards
	var motion: Dictionary = Player._motion
	check(is_equal_approx(motion.flight_end, 0.483) and is_equal_approx(motion.fade_start, 0.917)
		and is_equal_approx(motion.duration, 1.317), "从原始AE键帧提取可见时间窗，排除30秒空尾")
	check(is_equal_approx(Player._sample("rot3d",0)[1],360)
		and is_equal_approx(Player._sample("rot3d",0.483)[1],720), "完整保留竖轴360度翻转")
	prep._selected_hand_uid = uids[0]
	prep._refresh()
	check(not prep._try_deploy_selected(Vector2i(-1,-1)) and not player.is_playing(), "非法格子不出牌、不播放特效")
	var cells: Array = run.available_deploy_cells(run.card(uids[0]))
	var cell: Vector2i = cells[cells.size()/2]
	run.state.action_points = 0
	check(not prep._try_deploy_selected(cell) and not player.is_playing()
		and prep._target_effects._playing.is_empty() and run.card(uids[0]).zone==&"hand",
		"资源不足的部署回滚动画，保留手牌与原有红闪反馈")
	run.state.action_points = 100
	prep._refresh()
	var button: Button = prep.hand_bar.button_for(uids[0])
	var source: Vector2 = button.get_global_transform_with_canvas() * (button.size*0.5)
	var texture: Texture2D = button.get_child(0).texture
	var ap_before: int = run.state.action_points
	check(prep._try_deploy_selected(cell), "实际部署入口成功")
	player.set_process(false)
	check(player._playing.size() == 1 and run.card(uids[0]).zone == &"field"
		and prep.hand_bar.button_for(uids[0]) == null, "逻辑部署立即生效，手牌移除且仅播放一个实例")
	var effect: Dictionary = player._playing[0]
	var pose := player._pose(effect)
	check(pose.center.distance_to(source) < 0.01 and effect.texture == texture, "从实际手牌中心和实际卡面无缝接续")
	check(run.state.field.get(cell)==uids[0] and prep._target_effects._playing.size()==1
		and prep._target_effects._playing[0].age==0.0 and effect.age==0.0,
		"部署当帧人物显示、落点特效与手牌退场一起开始")
	prep._target_effects.set_process(false)
	var start_button: Control = prep._map_hud.button(&"start")
	var expected: Vector2 = start_button.get_global_transform_with_canvas()*(start_button.size*0.5)
	check(pose.target.distance_to(expected)<0.01 and absf(pose.target.y-540.0)<30.0,
		"统一退场终点对齐右侧居中的开始战斗按钮")
	prep._map_aim = 1.0
	prep._apply_map_motion()
	pose = player._pose(effect)
	expected = start_button.get_global_transform_with_canvas()*(start_button.size*0.5)
	check(pose.target.distance_to(expected) < 0.01,
		"地图透视变化后退场仍对齐按钮，不飞向部署格子")
	var landing_target: Vector2 = prep._target_effects._playing[0].target.call()
	var expected_landing: Vector2 = prep.board.get_global_transform_with_canvas()*prep.board.cell_center(cell)
	check(landing_target.distance_to(expected_landing)<0.01,
		"落点特效独立跟随实际部署格子与地图透视")
	prep._map_aim = 0.0
	prep._apply_map_motion()
	for time in [0.0,0.083,0.167,0.333,0.483,0.750,0.917,1.05,1.15,1.25]:
		player._process(time-float(effect.age))
		player.set_process(false)
		prep._target_effects._playing[0].age = time
		prep._target_effects.queue_redraw()
		pose = player._pose(effect)
		check(pose.corners.size()==4 and pose.corners[0].is_finite(), "翻转投影有效 %.3fs" % time)
		check(prep._target_effects._playing.size()==1, "飞行期间不重复触发落点特效 %.3fs" % time)
		if time>=motion.flight_end and time<motion.fade_start-Player.THROW_WINDUP:
			check(pose.center.distance_to(pose.target)<0.01,"旋转飞行后停靠右侧按钮 %.3fs" % time)
		if time>=motion.fade_start:
			check(pose.alpha>0.99 and Vector2(pose.extent).distance_to(effect.extent)<0.01,
				"向右扔出时保持卡牌尺寸和不透明度 %.3fs" % time)
		await _shot("deploy_%04d" % roundi(time*1000))
	var release := player._pose(effect.merged({"age":motion.fade_start},true))
	check(release.center.x<release.target.x and release.roll<0.0,
		"甩出前轻微向左蓄力并反向倾斜")
	var earlier := player._pose(effect.merged({"age":motion.fade_start+0.1},true))
	var middle := player._pose(effect.merged({"age":motion.fade_start+0.2},true))
	var later := player._pose(effect.merged({"age":motion.fade_start+0.3},true))
	check(middle.center.x-earlier.center.x>earlier.center.x-release.center.x
		and later.center.x-middle.center.x>middle.center.x-earlier.center.x,
		"向右甩出的横向速度持续加快")
	check(middle.center.y<release.center.y and later.roll>middle.roll and middle.roll>earlier.roll,
		"甩出带向上弧线和连续顺时针旋转")
	pose = player._pose(effect.merged({"age":motion.duration},true))
	check(Array(pose.corners).all(func(point): return point.x>root.get_visible_rect().end.x) and pose.alpha>0.99,
		"退场通过整张卡飞出右侧屏幕完成，结束前不原地淡出")
	player._process(0.1)
	player.set_process(false)
	check(not player.is_playing(), "结束清理退场实例")
	check(run.state.action_points < ap_before, "只按正常部署规则扣行动点")
	# Compare projected corners with the actual Camera3D conversion in ae_builder.gd.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920,1080)
	viewport.own_world_3d = true
	root.add_child(viewport)
	var camera := Camera3D.new()
	var zoom: float = motion.camera.zoom
	camera.position = Vector3(0,0,zoom)
	camera.fov = rad_to_deg(2.0*atan(540.0/zoom))
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	viewport.add_child(camera)
	camera.look_at(Vector3.ZERO)
	var comparison := effect.duplicate()
	comparison.rotation = 0.0
	comparison.alpha = 1.0
	for time in [0.0,0.083,0.167,0.333,0.483]:
		comparison.age = time
		pose = player._pose(comparison)
		var rxry := Player._sample("rot3d",time)
		var basis := Basis.from_euler(Vector3(-deg_to_rad(rxry[0]),-deg_to_rad(rxry[1]),0))
		var z := -float(Player._sample("posZ",time)[0])
		var worst := 0.0
		var corners := [Vector2(-0.5,-0.5),Vector2(0.5,-0.5),Vector2(0.5,0.5),Vector2(-0.5,0.5)]
		for index in 4:
			var local: Vector2 = corners[index]*Vector2(pose.extent)
			var world := basis*Vector3(local.x,-local.y,0)+Vector3(0,0,z)
			var projected := camera.unproject_position(world)-Vector2(960,540)+Vector2(pose.center)
			worst = maxf(worst,projected.distance_to(pose.corners[index]))
		check(worst<0.02,"与导入器真实Camera3D的坐标及负角度换算一致 %.3fs" % time)
	viewport.queue_free()
	prep._target_effects.clear()
	# The click and drag-release routes must both use the same player.
	prep._selected_hand_uid = uids[1]
	prep._refresh()
	cells = run.available_deploy_cells(run.card(uids[1]))
	prep._on_cell_clicked(cells[0])
	player.set_process(false)
	check(player._playing.size()==1, "点击落点触发出牌动画")
	prep._selected_hand_uid = uids[2]
	prep._refresh()
	cells = run.available_deploy_cells(run.card(uids[2]))
	var mouse_release := InputEventMouseButton.new()
	mouse_release.button_index = MOUSE_BUTTON_LEFT
	mouse_release.pressed = false
	mouse_release.position = prep.board.get_global_transform_with_canvas()*prep.board.cell_center(cells[0])
	prep._pressed_hand_uid = uids[2]
	prep._dragging_hand = true
	prep._input(mouse_release)
	player.set_process(false)
	check(player._playing.size()==2 and run.card(uids[2]).zone==&"field", "拖拽释放触发动画，可连续部署两张不同卡面")
	check(prep._target_effects._playing.size()==2,
		"连续两次部署各自在落点立即播放特效")
	var first_exit := player._pose(player._playing[0].merged({"age":motion.flight_end},true))
	var second_exit := player._pose(player._playing[1].merged({"age":motion.flight_end},true))
	check(first_exit.center.distance_to(second_exit.center)<0.01,
		"不同卡牌、不同部署格子共用右侧同一退场终点")
	player._process(0.3)
	player.set_process(false)
	await _shot("two_cards")
	prep._on_start_battle()
	check(prep._start_after_deployment and not prep._battle_presentation_started,
		"动画中提前开战记录请求，避免卡牌被转场截断")
	player._process(2.0)
	player.set_process(false)
	await process_frame
	check(prep._battle_presentation_started and not prep._start_after_deployment,
		"最后一张自动收尾后继续开战，玩家无需再点")
	prep.queue_free()
	app.current_run = null
	await process_frame
	print("Deployment: %d checks, failed=%s" % [_checks,_failed])
	quit(1 if _failed else 0)
