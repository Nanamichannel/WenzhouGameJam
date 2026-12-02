extends SceneTree


func _initialize() -> void:
	_verify.call_deferred()


func _verify() -> void:
	if change_scene_to_file("res://app/main.tscn") != OK:
		_fail("主菜单")
		return
	await scene_changed
	var app := root.get_node("App")
	var menu: Node = await current_scene.wait_for_animated_menu()
	if menu == null:
		_fail("加载主界面.tscn")
		return
	await create_timer(2.1).timeout
	var sprite := menu.get("_btn_sprite").get("开始游戏") as Sprite2D
	if sprite == null or sprite.texture == null:
		_fail("开始按钮热区")
		return
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = sprite.get_global_transform_with_canvas() * (sprite.offset + sprite.texture.get_size() / 2.0)
	root.push_input(click, true)
	if not bool(menu.get("_starting")):
		_fail("点击开始游戏")
		return
	var released := click.duplicate() as InputEventMouseButton
	released.pressed = false
	root.push_input(released, true)
	await create_timer(3.15).timeout
	var pick := menu.get_node_or_null("InitialPick")
	if pick == null or not pick._entrance_finished or pick._buttons.size() != 6:
		_fail("主菜单内的初选动画与六个候选")
		return
	var picks: Array = pick._buttons.values()
	for index in range(3):
		picks[index].button_pressed = true
	if not _press("进入关卡选择"):
		return
	await scene_changed
	var main_run = app.current_run
	while main_run != null and main_run.has_pending_choice():
		var request: Dictionary = main_run.pending_choice()
		if request.options.is_empty() or not main_run.resolve_choice(request.id, request.options[0].value).ok:
			_fail("开局的入手选择")
			return
	var db = main_run.content_db
	if current_scene._nodes_box.get_child_count() != 12 or db.cards.size() != 32 or db.enemies.size() != 5 or db.bosses.size() != 3 or main_run.state.stat_scale != 1.0:
		_fail("普通开局的 12 节点、32 人物与正式敌人")
		return
	if db.bosses[&"BOSS_A"].hp != 5000 or db.bosses[&"BOSS_B"].hp != 7500 or db.bosses[&"BOSS_C"].hp != 6000 or db.enemies[&"WARRIOR"].hp != 50:
		_fail("策划表的普通敌人与 Boss 数值")
		return
	print("PACK CHECK: normal new game, 12 nodes, 32 cards, 5 enemy types, 3 design-stat bosses")
	if not await _verify_fort(db.map):
		return
	app.current_run = null
	set_meta("trial_menu", true)
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	if not _press("本轮验收 · 关卡出怪"):
		return
	await scene_changed
	var run = app.current_run
	if run == null or current_scene.name != &"RunMap" or run.content_db.cards.size() != 32 or run.state.run_nodes.size() != 12 or run.spawn_rows_for_battle(1).is_empty():
		_fail("一键关卡出怪验收、正式 12 节点、32 卡")
		return
	if not _press("返回菜单"):
		return
	await scene_changed
	if not _press("本轮验收 · B09/B10/B15/B16"):
		return
	await scene_changed
	var final_trial = app.current_run
	if final_trial == null or current_scene.name != &"PreparationSandbox" or final_trial.field_cards().size() < 3:
		_fail("B09/B10/B15/B16 试验")
		return
	if not _press("返回菜单"):
		return
	await scene_changed
	if not _press("本轮验收 · B01换塔"):
		return
	await scene_changed
	var soul_trial = app.current_run
	if soul_trial == null or current_scene.name != &"PreparationSandbox" or soul_trial.field_cards().size() != 3:
		_fail("B01 换塔试验")
		return
	var overlay = app._choice_overlay
	if not overlay.visible or overlay._options.get_child_count() == 0:
		_fail("B01 进入准备阶段立即剔除弹窗")
		return
	overlay._options.get_child(0).pressed.emit()
	overlay._confirm.pressed.emit()
	if current_scene.name != &"PreparationSandbox" or soul_trial.has_pending_choice():
		_fail("B01 选卡后留在准备阶段")
		return
	if not _press("开战（下一场）"):
		return
	await scene_changed
	if current_scene.name != &"BattleSandbox":
		_fail("B01 剔除后进入战斗")
		return
	for _step in range(180):
		current_scene.sim.step(1.0 / 30.0)
	await process_frame
	var demons := 0
	for uid in current_scene.sim.state.ally_uids():
		if current_scene.sim.state.get_unit(uid).b01_demon:
			demons += 1
	if demons != 2:
		_fail("B01 换出两座塔魔")
		return
	print("PACK CHECK: gold acceptance entries, 32 cards, 12 nodes, workbook spawns, immediate B01 choice and two soul towers")
	quit(0)


func _verify_fort(map: Dictionary) -> bool:
	if map.get("width") != 14 or map.redDoors != ["D2", "H2", "Q5", "Q10", "Q11", "Q12"] or map.bases != ["H12"] or map.cells[9][4] != "D":
		_fail("正式开局未使用新版城门")
		return false
	if not _press("进入当前节点"):
		return false
	await scene_changed
	var prep = current_scene.board
	var centers := {}
	for y in range(map.height):
		for x in range(map.width):
			var cell := Vector2i(x, y)
			var point: Vector2 = prep.cell_center(cell)
			if map.cells[y][x] == "X":
				if prep.cell_at_pointer(point) != Vector2i(-1, -1):
					_fail("建筑内出现可选格")
					return false
				continue
			centers[cell] = point
			if prep.cell_at_pointer(point) != cell:
				_fail("准备阶段落点偏移 %s" % cell)
				return false
	if centers.size() != 91 or centers[Vector2i(4, 0)].distance_to(Vector2(473, 98)) > 2:
		_fail("手绘坐标与北门定位不符")
		return false
	var hand: Control = current_scene.hand_bar.get_parent()
	if hand.get_global_rect().position.y <= (prep.get_global_transform() * centers[Vector2i(8, 10)]).y:
		_fail("手牌挡住南侧道路 %s，棋盘 %s，缩放 %s，场景 %s" % [hand.get_global_rect(), prep.get_global_rect(), prep.scale, current_scene.size])
		return false
	if not _press("开战（下一场）"):
		return false
	await scene_changed
	var board = current_scene.board
	for cell in centers:
		if not board.cell_center(cell).is_equal_approx(centers[cell]) or board.cell_at_pointer(centers[cell]) != cell:
			_fail("准备与实战落点不一致 %s" % cell)
			return false
	for route in map.routes:
		var actual = current_scene.sim.state.routes[StringName(route.id)]
		var path := PackedVector2Array()
		for point in route.pathXY:
			path.append(Vector2(point.x, point.y))
		var preview: PackedVector2Array = board.route_on_art(path)
		for i in range(preview.size()):
			if not board.project_world(actual.position_at(i * board.CELL)).is_equal_approx(preview[i]):
				_fail("行军与路线预告不一致 %s" % route.id)
				return false
	print("PACK CHECK: 91 art-aligned cells, six simulated routes match preparation, hand clears south road")
	return true


func _press(prefix: String) -> bool:
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text.begins_with(prefix) and not button.disabled and button.is_visible_in_tree():
			button.pressed.emit()
			return true
	_fail("缺少按钮 " + prefix)
	return false


func _fail(reason: String) -> void:
	printerr("PACK FAILURE: ", reason)
	quit(1)
