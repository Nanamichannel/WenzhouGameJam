extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const OUTPUT := "res://build/left_card_details/"
var _checks := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", message)


func _mouse(button: MouseButton, point: Vector2 = Vector2(1800,500)) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion,true)
	await process_frame
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = true
	root.push_input(event,true)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	root.push_input(event,true)
	await process_frame


func _step(screen, count: int = 90) -> void:
	for index in count:
		if screen.has_method("_update_detail_motion"):
			screen._update_detail_motion(1.0/60.0)
		else:
			screen._process(1.0/60.0)


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUTPUT+file+".png")


func _run() -> void:
	create_timer(60).timeout.connect(func(): quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size = Vector2i(1920,1080)
	var app := root.get_node("App")
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	check(run.setup_demo(db),"建立准备场景")
	run.state.action_points = 100
	run.state.deploy_slots = 100
	var uid: int = run.add_card_to_hand(&"B03")
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	if prep.hand_bar.is_entering():
		await prep.hand_bar.entrance_finished
	prep.set_process(false)
	var panel = prep._details
	check(not panel.active and not panel.visible and prep._map_aim==0,"初始无选中时三者关闭")
	prep._on_hand_clicked(uid)
	_step(prep)
	check(panel.active and panel.visible and prep._map_aim==1.0 and prep._speed_lines.is_playing(),
		"准备：选手牌同时打开左侧菜单、透视和速度线")
	check(panel.star_label.text=="★" and panel.art.texture.resource_path.ends_with("B03.png")
		and panel.pacts_row.get_child_count()==1 and not panel.battle_label.text.is_empty(),
		"左侧按星级、属性、卡面、盟约图标、专属技能、战斗技能展示")
	check(panel.skill_label.text.begins_with("战后") and panel.battle_label.text.begins_with("技能增加生命")
		and panel.battle_label.text.contains("所需技力 20"),"专属效果和战斗技能分区，保留原说明与技能参数")
	check(panel.position.x==24.0 and panel.scale==Vector2.ONE and panel.get_global_rect().end.x<560,
		"菜单固定左侧，保持屏幕坐标与直角，不进行透视形变")
	await _shot("preparation_hand")
	var cell: Vector2i = run.available_deploy_cells(run.card(uid))[0]
	check(prep._try_deploy_selected(cell),"部署成功")
	check(not panel.active and prep._selected_hand_uid==0 and prep._selected_field_uid==0,
		"部署立刻取消详情焦点，不自动选中新落地人物")
	_step(prep,1)
	check(panel.modulate.a<1.0 and is_equal_approx(panel.modulate.a,prep._map_aim*panel._pointer_opacity)
		and is_equal_approx(prep._speed_lines.modulate.a,prep._map_aim*float(prep._motion.line_opacity)/100.0),
		"部署后三者共用同一淡出进度")
	_step(prep)
	check(not panel.visible and prep._map_aim==0 and not prep._speed_lines.visible,
		"部署完成后三者收起")
	prep._deployment_cards._process(2.0)
	prep._deployment_cards.set_process(false)
	prep._on_cell_clicked(cell)
	_step(prep)
	check(panel.active and prep._map_aim==1 and prep._speed_lines.is_playing(),"准备：点击场上人物三者同时出现")
	await _shot("preparation_field")
	prep._on_cell_clicked(Vector2i(-1,-1))
	_step(prep)
	check(not panel.active and not panel.visible and prep._map_aim==0 and not prep._speed_lines.visible,
		"准备：点空白关闭三者")
	prep._on_cell_clicked(cell)
	_step(prep)
	await _mouse(MOUSE_BUTTON_RIGHT)
	_step(prep)
	check(not panel.active and prep._selected_field_uid==0 and prep._map_aim==0,"准备：真实右键取消场上人物")
	var second: int = run.add_card_to_hand(&"B06")
	prep._refresh()
	var second_cell: Vector2i = run.available_deploy_cells(run.card(second))[0]
	prep._selected_hand_uid = second
	prep._refresh()
	prep._try_deploy_selected(second_cell)
	prep._deployment_cards._process(2.0)
	prep._deployment_cards.set_process(false)
	prep._on_cell_clicked(cell)
	_step(prep)
	prep._on_cell_clicked(second_cell)
	check(panel.title_label.text==db.cards[&"B06"].name and panel.active and prep._map_aim==1,
		"准备：切换另一场上人物直接换菜单，透视连续")
	await _shot("preparation_two_pacts")
	var remaining: int = run.add_card_to_hand(&"B14")
	prep._refresh()
	prep._on_hand_clicked(remaining)
	prep._on_cell_clicked(cell)
	check(prep._selected_hand_uid==0 and prep._selected_field_uid==uid and panel.title_label.text==db.cards[&"B03"].name,
		"准备：正在选手牌时也能直接查看场上人物，不误触部署")
	app.current_run = null
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,
		"allies":[{"cardId":"B03","cell":[cell.x,cell.y]},{"cardId":"B06","cell":[second_cell.x,second_cell.y]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":999999}}}, db)
	app.pending_battle = loadout
	change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")
	await scene_changed
	var battle = current_scene
	check(battle.sim.errors.is_empty(),"战斗角色地形与部署落点有效：" + str(battle.sim.errors))
	battle.set_process(false)
	battle.sim.step(1.0/30.0)
	battle.board.update_positions(1.0,true)
	panel = battle._unit_detail_panel
	var units: Array = battle.sim.state.ally_uids()
	for index in units.size():
		var unit = battle.sim.state.get_unit(units[index])
		unit.pos = Vector2(588+56*index,308)
		unit.previous_pos = unit.pos
	var first_unit = battle.sim.state.get_unit(units[0])
	var point: Vector2 = battle.board.get_global_transform_with_canvas()*battle.board.project_world(first_unit.pos)
	await _mouse(MOUSE_BUTTON_LEFT,point)
	check(battle._inspected_unit_uid==units[0],"战斗：实际鼠标点击地图人物能打开菜单")
	_step(battle)
	check(panel.active and panel.visible and battle._map_aim==1 and battle._speed_lines.is_playing()
		and battle.clock.speed==0.2 and not battle.clock.paused,"战斗：点人物时三者出现，保留0.2倍速")
	var fixed_rect: Rect2 = panel.get_global_rect()
	battle._show_unit_details(units[1])
	_step(battle)
	check(panel.title_label.text==db.cards[&"B06"].name and panel.get_global_rect()==fixed_rect
		and battle._map_aim==1,"战斗：切换人物更新菜单，左侧UI位置稳定")
	var shown_unit = battle.sim.state.get_unit(units[1])
	shown_unit.hp -= 10
	shown_unit.star = 2
	battle._update_hud()
	check(panel.star_label.text=="★★" and panel.stats_label.text.contains(str(roundi(shown_unit.hp))+"/"),
		"战斗：星级及当前属性随单位状态更新")
	await _shot("battle_field")
	root.size = Vector2i(1280,720)
	await process_frame
	await process_frame
	check(root.get_visible_rect().encloses(panel.get_global_rect()),"较小窗口的左侧面板仍完整位于视口内")
	await _shot("battle_small_window")
	root.size = Vector2i(1920,1080)
	await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(1000,700)
	battle.board._gui_input(click)
	_step(battle)
	check(not panel.active and not panel.visible and battle._map_aim==0 and not battle._speed_lines.visible
		and battle.clock.speed==1.0,"战斗：地图空白关闭三者并恢复速度")
	battle._show_unit_details(units[0])
	_step(battle)
	await _mouse(MOUSE_BUTTON_RIGHT)
	_step(battle)
	check(not panel.active and battle._map_aim==0,"战斗：真实右键关闭三者")
	battle.clock.paused = true
	battle._show_unit_details(units[0])
	_step(battle)
	battle._hide_unit_details()
	_step(battle)
	check(battle.clock.paused,"查看与取消保留手动暂停状态")
	battle.clock.paused = false
	battle._show_unit_details(battle.sim.state.enemy_uids()[0])
	_step(battle)
	check(panel.active and not panel.art.visible and panel.star_label.text=="小怪","敌人详情共用左侧布局，不残留上个人物卡面")
	await _shot("battle_enemy")
	battle._hide_unit_details()
	var item_id = battle.sim.loadout.item_defs.keys()[0]
	battle.sim.hand.append({"uid":999999,"card_id":str(item_id)})
	battle._update_combat_hand()
	battle._begin_item_aim(999999)
	_step(battle)
	check(panel.active and panel.star_label.text=="道具" and battle._map_aim==1,"道具选中也共用菜单与透视反馈")
	await _mouse(MOUSE_BUTTON_RIGHT)
	_step(battle)
	check(battle._selected_item_uid==0 and not panel.active and battle._map_aim==0,"一次右键同时取消道具、菜单与透视")
	current_scene.queue_free()
	await process_frame
	print("Left details: %d checks, failed=%s" % [_checks,_failed])
	quit(1 if _failed else 0)
