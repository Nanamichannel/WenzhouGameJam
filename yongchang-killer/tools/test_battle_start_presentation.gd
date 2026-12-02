extends SceneTree

const RunService = preload("res://domain/run/run_service.gd")

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	create_timer(45).timeout.connect(func(): quit(1))
	var app := root.get_node("App")
	var service := RunService.new()
	assert(service.setup_demo(app.content))
	app.current_run = service
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	await process_frame
	var prep = current_scene
	if prep.hand_bar.is_entering(): await prep.hand_bar.entrance_finished
	prep._map_hud.button(&"start").pressed.emit()
	assert(prep._battle_presentation_started)
	assert(prep._battle_start_sequence.playing)
	await scene_changed
	var battle = current_scene
	assert(battle.scene_file_path == "res://ui/screens/battle/battle_sandbox.tscn")
	assert(battle._run_mode and battle.sim.errors.is_empty())
	battle.set_process(false)
	for i in 900:
		battle._process(1.0 / 30.0)
	assert(battle.sim.state.time > 0.0)
	assert(battle.sim.state.director.spawned_count() > 0)
	var enemy_uid := 0
	for unit in battle.sim.state.units.values():
		if unit.is_enemy() and unit.alive:
			enemy_uid = unit.uid
			break
	assert(enemy_uid != 0)
	battle._show_unit_details(enemy_uid)
	assert(battle._unit_detail_panel.active and not battle.clock.paused and is_equal_approx(battle.clock.speed, 0.2))
	var detail_time: float = battle.sim.state.time
	for i in 30:
		battle._process(1.0 / 30.0)
	assert(battle.sim.state.time > detail_time and battle.sim.state.time <= detail_time + 0.25)
	assert(battle._map_aim > 0.99)
	assert(battle._speed_lines.visible and battle._speed_lines.is_playing())
	assert(battle.board._perspective.depth.length() > 0.0)
	var enemy = battle.sim.state.get_unit(enemy_uid)
	var projected: Vector2 = battle.board.project_world(battle.board.display_position(enemy))
	assert(battle.board._unit_at_position(projected, [enemy_uid]) == enemy_uid)
	battle._hide_unit_details()
	assert(not battle.clock.paused)
	for i in 30:
		battle._process(1.0 / 30.0)
	assert(battle._map_aim < 0.001 and not battle._speed_lines.visible)
	assert(battle.sim.state.time > detail_time and is_equal_approx(battle.clock.speed, 1.0))
	print("PASS: normal start -> run battle; enemies spawn; detail selection animates perspective and speed lines in slow motion; projected units remain clickable; closing restores view and combat")
	quit()
