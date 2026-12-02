extends SceneTree

const Player = preload("res://ui/effects/target_effect_player.gd")
const Preview = preload("res://ui/effects/target_effect_preview.gd")
const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")

func _initialize() -> void:
	_go.call_deferred()

func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/" + file)

func _go() -> void:
	create_timer(30.0).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920, 1080)
	var db = DB.new()
	db.load_all()
	db.load_campaign("res://content/campaigns/b01_trial.json")
	var run = Run.new()
	assert(run.setup_demo(db))
	run.state.action_points = 100
	var owner_uid: int = run.add_card_to_hand(&"B01")
	assert(run.deploy(owner_uid, Vector2i(5, 5)).ok)
	assert(run.deploy(run.add_card_to_hand(&"B25"), Vector2i(9, 8)).ok)
	assert(run.deploy(run.add_card_to_hand(&"B32"), Vector2i(8, 8)).ok)
	var app := root.get_node("App")
	app.current_run = run
	var loadout = run.build_battle_loadout()
	while run.has_pending_choice():
		var request: Dictionary = run.pending_choice()
		run.resolve_choice(request.id, request.options[0].value)
		loadout = run.build_battle_loadout()
	app.pending_battle = loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn") == OK)
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	var effects = battle._target_effects
	assert(effects._definitions.deploy.frames.size() == 39 and effects._definitions.tower.frames.size() == 33)
	effects.play_on_cell(&"deploy", battle.board, Vector2i(9, 8))
	effects._playing[0].age = 20.0 / 30.0
	effects.set_process(false)
	effects.queue_redraw()
	await _shot("target_effect_deploy.png")
	effects.clear()
	var owner
	for unit in battle.sim.state.units.values():
		if unit.run_uid == owner_uid:
			owner = unit
	assert(owner != null)
	battle.sim.soul_towers.begin(battle.sim, owner, {"attackByStar": {"1": 0.5}, "speedByStar": {"1": 0.175}, "demon": {}})
	battle.board.push_fx(battle.sim.drain_fx())
	assert(effects._playing.size() == 2, "Each transformed ally must emit one tower effect")
	for effect in effects._playing:
		effect.age = 12.0 / 30.0
	effects.set_process(false)
	effects.queue_redraw()
	await _shot("target_effect_tower.png")
	var panel
	for child in battle.get_children():
		if child.get_script() == Preview:
			panel = child
	assert(panel != null)
	panel.show()
	panel._kind.selected = 1
	panel._x.value = 1200
	panel._y.value = 700
	panel._play()
	assert(effects._playing.size() == 3)
	await _shot("target_effect_panel.png")
	effects._process(2.0)
	assert(effects._playing.is_empty())
	print("PASS: cropped atlases; deployment target; real two-ally tower conversion; shared preview panel; cleanup")
	quit()
