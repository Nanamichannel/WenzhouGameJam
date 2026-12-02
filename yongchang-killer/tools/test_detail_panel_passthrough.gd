extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const OUTPUT := "res://build/detail_panel_passthrough/"
var _checks := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _move(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	await process_frame


func _click(point: Vector2) -> void:
	await _move(point)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


func _step(screen) -> void:
	for frame in 90:
		if screen.has_method("_update_detail_motion"):
			screen._update_detail_motion(1.0 / 60.0)
		else:
			screen._process(1.0 / 60.0)


func _transparent_inputs(node: Node) -> bool:
	if node is Control and node.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return false
	for child in node.get_children():
		if not _transparent_inputs(child):
			return false
	return true


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUTPUT + name + ".png")


func _run() -> void:
	create_timer(40).timeout.connect(func(): push_error("Detail panel passthrough timed out"); quit(1))
	root.size = Vector2i(1920, 1080)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	FileAccess.open(OUTPUT + ".gdignore", FileAccess.WRITE).close()
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	check(run.setup_demo(db), "建立面板穿透部署场景")
	run.state.action_points = 100
	run.state.deploy_slots = 100
	var uid: int = run.add_card_to_hand(&"B03")
	var app := root.get_node("App")
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	if prep.hand_bar.is_entering():
		await prep.hand_bar.entrance_finished
	await _move(Vector2(1750, 360))
	prep._on_hand_clicked(uid)
	_step(prep)
	var panel = prep._details
	await create_timer(0.15).timeout
	check(panel.active and is_equal_approx(panel.modulate.a, 1.0),
		"鼠标在面板外时正常显示 alpha=%s pointer=%s" % [panel.modulate.a, panel._viewport_pointer])
	check(_transparent_inputs(panel), "面板、滚动区、卡面、技能和新建盟约控件全部穿透")
	var covered := Vector2i(-1, -1)
	var covered_point := Vector2.ZERO
	for cell in run.available_deploy_cells(run.card(uid)):
		var screen: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(cell)
		if panel.get_global_rect().grow(-24).has_point(screen):
			covered = cell
			covered_point = screen
			break
	check(covered != Vector2i(-1, -1), "找到左侧面板后面的合法部署格")
	if covered == Vector2i(-1, -1):
		quit(1)
		return
	await _move(covered_point)
	await create_timer(0.16).timeout
	check(panel.modulate.a <= 0.13 and panel.active and prep._map_aim > 0.99,
		"鼠标移入后降至约12%，保留选中、透视与速度线")
	check(root.gui_get_hovered_control() == prep.board, "面板区域的实际鼠标命中后方地图")
	await _shot("preparation_faded")
	await _move(Vector2(1750, 360))
	await create_timer(0.16).timeout
	check(is_equal_approx(panel.modulate.a, 1.0), "鼠标移出后恢复正常不透明度")
	covered_point = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(covered)
	await _click(covered_point)
	check(run.state.field.get(covered, 0) == uid and run.card(uid).zone == &"field",
		"真实点击穿过面板立即部署，未等淡化结束也可点击")
	_step(prep)
	check(not panel.active and not panel.visible, "部署后面板与选中反馈正常收起")
	prep._deployment_cards._process(2.0)
	prep._deployment_cards.set_process(false)
	covered_point = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(covered)
	await _click(covered_point)
	_step(prep)
	check(prep._selected_field_uid == uid and panel.active, "点击面板后方已部署人物可重新查看")
	await _move(Vector2(1750, 360))
	await create_timer(0.16).timeout
	var body_point: Vector2 = panel.battle_label.get_global_rect().get_center()
	if not panel.get_global_rect().has_point(body_point):
		body_point = panel.get_global_rect().position + Vector2(220, 700)
	await _move(body_point)
	await create_timer(0.16).timeout
	check(panel.modulate.a <= 0.13, "长文本技能区域也能触发变淡")
	panel.battle_label.text = "长技能说明\n".repeat(60)
	await process_frame
	await process_frame
	var wheel := InputEventMouseButton.new()
	wheel.position = body_point
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	root.push_input(wheel, true)
	await process_frame
	check(panel._scroll.scroll_vertical > 0 and _transparent_inputs(panel), "长文本仍可用滚轮阅读，所有控件保持点击穿透")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = body_point
	root.push_input(click, true)
	await process_frame
	_step(prep)
	check(not panel.active and prep._selected_field_uid == 0, "面板区域右键仍正常取消")

	var loadout = Loadout.from_dict({"battle": 1, "baseHp": 100,
		"allies": [{"cardId": "B03", "cell": [covered.x, covered.y]}],
		"spawns": [{"battle": 1, "time": 0, "enemyId": "WARRIOR", "routeId": "R4", "count": 1, "interval": 0}]}, db)
	app.current_run = null
	app.pending_battle = loadout
	change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	var unit_uid: int = battle.sim.state.ally_uids()[0]
	battle._show_unit_details(unit_uid)
	_step(battle)
	panel = battle._unit_detail_panel
	var unit = battle.sim.state.get_unit(unit_uid)
	unit.pos = Vector2(100, 260)
	unit.previous_pos = unit.pos
	battle.board.update_positions(1.0, true)
	var point: Vector2 = battle.board.get_global_transform_with_canvas() * battle.board.project_world(unit.pos)
	check(panel.get_global_rect().has_point(point), "战斗人物位置位于左侧面板后方")
	await _move(point)
	await create_timer(0.16).timeout
	check(panel.modulate.a <= 0.13 and _transparent_inputs(panel),
		"战斗共用面板同样变淡并穿透 alpha=%s pointer=%s expected=%s" % [panel.modulate.a, panel._viewport_pointer, point])
	await _click(point)
	check(battle._inspected_unit_uid == unit_uid and panel.active, "战斗中点击面板后方人物正常命中")
	await _shot("battle_faded")
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	await _move(panel.get_global_rect().get_center())
	await create_timer(0.16).timeout
	check(panel.modulate.a <= 0.13,
		"缩放窗口后仍按面板实际位置变淡 alpha=%s pointer=%s rect=%s" % [panel.modulate.a, panel._viewport_pointer, panel.get_global_rect()])
	current_scene.queue_free()
	await process_frame
	print("Detail passthrough: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)
