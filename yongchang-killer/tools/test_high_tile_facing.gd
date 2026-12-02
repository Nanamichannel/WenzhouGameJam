extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const PrepBoard = preload("res://ui/screens/preparation/prep_board.gd")
const BattleBoard = preload("res://ui/screens/battle/battle_board.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Table = preload("res://ui/battle_table.gd")
const Snapshot = preload("res://ui/effects/deployment_snapshot.gd")
const LEFT := [Vector2i(5,2),Vector2i(5,3),Vector2i(5,4),Vector2i(5,5),
	Vector2i(5,6),Vector2i(9,4),Vector2i(9,5),Vector2i(9,6)]
const RIGHT := [Vector2i(6,6),Vector2i(7,6),Vector2i(9,7),Vector2i(10,7),Vector2i(11,7)]
const OUT := "N:/apps/GamejamWenzhou/build/high_tile_facing_review"
var checks := 0
var failures := 0

func _initialize() -> void: _go.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; printerr("FAIL ",label)

func verify(actors: Dictionary, cells: Dictionary, phase: String) -> void:
	for cell in cells:
		var actor = actors[cells[cell]]
		var side := -1.0 if cell in LEFT else 1.0
		check(actor._facing == side and actor.texture_facing() == side,
			"%s %s 待机朝向" % [phase,cell])

func _go() -> void:
	create_timer(30).timeout.connect(func():quit(1))
	root.size = Vector2i(1920,1080)
	DirAccess.make_dir_recursive_absolute(OUT)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	assert(run.setup_demo(db))
	run.state.action_points = 999
	run.state.deploy_slots = 100
	var cells := {}
	var all_cells := LEFT + RIGHT
	for index in all_cells.size():
		var uid: int = run.add_card_to_hand([&"B28",&"B20",&"B05"][index % 3])
		assert(run.deploy(uid,all_cells[index]).ok)
		cells[all_cells[index]] = uid
	var stage := Control.new()
	stage.set_meta("responsive_ui_scaled",true)
	stage.size = Vector2(1920,1080)
	root.add_child(stage)
	current_scene = stage
	Table.add_map(stage)
	var prep := PrepBoard.new()
	stage.add_child(prep)
	prep.set_process(false)
	prep.service = run
	prep.configure_map(run.state.map,48.0)
	prep._process(0.0)
	verify(prep.characters.actors,cells,"准备首帧")
	prep._process(1.0)
	for side in [-1.0,1.0]:
		for actor in prep.characters.actors.values():
			actor.play("attack",actor.anchor+Vector2(140*side,0),0.18)
			actor.advance(0.08)
			check(actor._facing == side,"目标左右覆盖高台默认方向")
		prep._process(1.0)
		prep._process(0.08)
		verify(prep.characters.actors,cells,"攻击后恢复")
	var moved: int = cells[LEFT[0]]
	var retained = prep.characters.actors[moved]
	assert(run.withdraw(moved).ok and run.deploy(moved,Vector2i(1,1)).ok)
	prep._process(0.1)
	prep._process(0.1)
	check(prep.characters.actors[moved] == retained and retained._facing == 1.0,
		"同一角色重新部署到其他高台恢复右向")
	assert(run.withdraw(moved).ok and run.deploy(moved,LEFT[0]).ok)
	prep._process(0.1)
	prep._process(0.1)
	verify(prep.characters.actors,cells,"重新部署到八格")
	var snapshot := Snapshot.new()
	stage.add_child(snapshot)
	var texture: Texture2D = await snapshot.capture(run)
	check(snapshot.deployed_count == all_cells.size(),"部署快照包含全部实际角色")
	if DisplayServer.get_name() != "headless":
		texture.get_image().save_png(OUT.path_join("deployment_snapshot.png"))
	var loadout = run.build_battle_loadout(false)
	var sim := Sim.new()
	assert(sim.setup(loadout))
	var battle := BattleBoard.new()
	stage.add_child(battle)
	battle.set_process(false)
	battle.set_simulation(sim)
	var battle_cells := {}
	for uid in sim.state.ally_uids():
		battle_cells[sim.state.get_unit(uid).cell] = uid
	verify(battle.characters.actors,battle_cells,"直接进入战斗首帧")
	var before := prep.characters.actors.duplicate()
	battle.retain_preparation_characters(prep.characters)
	verify(battle.characters.actors,battle_cells,"开战交接首帧")
	for uid in sim.state.ally_uids():
		check(battle.characters.actors[uid] == before[sim.state.get_unit(uid).run_uid],
			"交接保留原角色实例")
	prep.hide()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OUT.path_join("battle_default.png"))
	stage.free()
	print("RESULT high tile facing: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
