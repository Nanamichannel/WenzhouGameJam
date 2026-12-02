extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Geometry = preload("res://domain/battle/geometry.gd")
const Coordinates = preload("res://domain/battle/map_coordinates.gd")
const PrepBoard = preload("res://ui/screens/preparation/prep_board.gd")
const BattleBoard = preload("res://ui/screens/battle/battle_board.gd")
const Table = preload("res://ui/battle_table.gd")
const Snapshot = preload("res://ui/effects/deployment_snapshot.gd")
const UPPER := Vector2i(4,9)
const LOWER := Vector2i(4,10)
const OUT := "N:/apps/GamejamWenzhou/build/lower_base_routes_review"
const EXPECTED := {
	"R1": ["H2","H11","H12"],
	"R2": ["D2","D6","F6","F8","H8","H11","H12"],
	"R3": ["Q5","L5","L12","H12"],
	"R4": ["Q10","I10","I11","H11","H12"],
	"R5": ["Q11","L11","L10","H10","H11","H12"],
	"R6": ["Q12","H12"],
}
var checks := 0
var failures := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	checks += 1
	if ok: print("PASS ",label)
	else: failures += 1; printerr("FAIL ",label)

func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT)
	root.get_texture().get_image().save_png(OUT.path_join(label+".png"))

func _loadout(run, route_id: String, enemy_id: String):
	var loadout = run.build_battle_loadout(false)
	loadout.allies.clear()
	loadout.hand.clear()
	loadout.deck.clear()
	loadout.pacts.clear()
	loadout.mutation_rate = 0.0
	loadout.spawn_rows = [{"battle":1,"time":0.0,"enemyId":enemy_id,"routeId":route_id,"count":1,"interval":0.0}]
	return loadout

func _test_leaks(run) -> void:
	for route_id in ["R1","R2","R4","R5"]:
		for enemy_id in ["WARRIOR","ARCHER","ASSASSIN","TANK","SUPPORT","BOSS_A","BOSS_B","BOSS_C"]:
			var sim = Sim.new()
			check(sim.setup(_loadout(run,route_id,enemy_id)), "%s/%s 初始化"%[route_id,enemy_id])
			sim.step(1.0/30.0)
			var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
			enemy.move_speed = 1.0
			enemy.route_distance = enemy.route.length-Geometry.CELL_SIZE-0.5
			enemy.pos = enemy.route.position_at(enemy.route_distance)
			enemy.previous_pos = enemy.pos
			var hp: int = sim.state.base_hp
			sim.step(0.1)
			check(enemy.alive and sim.state.base_hp == hp
				and enemy.pos.y > Geometry.cell_to_world(UPPER).y,
				"%s/%s 经过原上方点后继续移动、不扣血"%[route_id,enemy_id])
			sim.step(1.0)
			check(not enemy.alive and enemy.pos.is_equal_approx(Geometry.cell_to_world(LOWER))
				and sim.state.base_hp == hp-1 and sim.state.damage_to_base == 1,
				"%s/%s 到下方点才侵入一次"%[route_id,enemy_id])
			sim.step(1.0)
			check(sim.state.base_hp == hp-1, "%s/%s 无重复侵入"%[route_id,enemy_id])

func _test_visuals(run) -> void:
	var stage := Control.new()
	stage.set_meta("responsive_ui_scaled",true)
	stage.size = Vector2(1920,1080)
	root.add_child(stage)
	var backdrop := Table.add_map(stage)
	await process_frame
	await RenderingServer.frame_post_draw
	var reference := root.get_texture().get_image().get_data()
	var board := PrepBoard.new()
	stage.add_child(board)
	board.service = run
	board.configure_map(run.state.map,PrepBoard.CELL)
	board.set_process(false)
	var route_ids: Array[StringName] = [&"R1",&"R2",&"R3",&"R4",&"R5",&"R6"]
	board.set_wave_routes(route_ids,&"R1")
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().get_data() == reference,
		"准备页含路线聚焦时，地图像素仍与干净底图完全一致")
	await shot("01_preparation_clean")
	board.queue_free()
	await process_frame
	var sim = Sim.new()
	assert(sim.setup(_loadout(run,"R1","WARRIOR")))
	var battle_board := BattleBoard.new()
	stage.add_child(battle_board)
	battle_board.set_simulation(sim)
	battle_board.set_process(false)
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().get_data() == reference,
		"战斗页无蓝点、紫点、地面路线，地图像素与干净底图完全一致")
	await shot("02_battle_clean")
	stage.queue_free()
	await process_frame
	var snapshot := Snapshot.new()
	root.add_child(snapshot)
	var texture: Texture2D = await snapshot.capture(run)
	var source: Image = Snapshot.LIGHT.get_image()
	var capture: Image = texture.get_image()
	var clean := true
	# Every former spawn/base marker center must now match the authored map.
	for point in [Vector2i(0,0),Vector2i(4,0),Vector2i(13,3),Vector2i(13,8),Vector2i(13,9),Vector2i(13,10),UPPER,LOWER]:
		var art: Vector2 = Coordinates.grid_to_art(Vector2(point),true,48.0)
		var pixel := Vector2i(art)
		# LIGHT is fitted with aspect preserved; compare to its 1280×720 fitted image.
		var fitted := Image.create(1280,720,false,Image.FORMAT_RGBA8)
		var scale_factor := minf(1280.0/source.get_width(),720.0/source.get_height())
		var resized := source.duplicate()
		resized.resize(roundi(source.get_width()*scale_factor),roundi(source.get_height()*scale_factor))
		fitted.blit_rect(resized,Rect2i(Vector2i.ZERO,resized.get_size()),(Vector2i(1280,720)-resized.get_size())/2)
		var expected: Color = fitted.get_pixelv(pixel)
		var actual: Color = capture.get_pixelv(pixel)
		if Vector3(expected.r,expected.g,expected.b).distance_to(Vector3(actual.r,actual.g,actual.b)) > 0.08: clean=false
	check(clean,"选关部署快照的所有出入口中心不再画蓝紫标记")
	snapshot.queue_free()

func _go() -> void:
	create_timer(40).timeout.connect(func():quit(1))
	root.size = Vector2i(1920,1080)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	check(run.setup_demo(db),"加载正式地图")
	check(db.map.bases == ["H12"] and Geometry.cell_mark(db.map,UPPER) == "D",
		"只保留下方大本营，上方为地面部署格")
	check(Geometry.route_terrain_errors(db.map).is_empty(),"六条路线均未穿过建筑或高台")
	for route in db.map.routes:
		check(route.path == EXPECTED[route.id] and route.end == "H12", "%s 保留原路径并连接下方终点"%route.id)
	_test_leaks(run)
	# Render empty maps first, so any residual markers/routes are observable.
	for cell in run.state.field.keys(): run.state.field.erase(cell)
	if DisplayServer.get_name() != "headless": await _test_visuals(run)
	run.state.action_points = 100
	run.state.deploy_slots = 100
	var uid: int = run.add_card_to_hand(&"B25")
	check(run.available_deploy_cells(run.card(uid)).has(UPPER),"上方原侵入格列入干员可部署范围")
	check(not run.valid_deploy_cells(run.card(uid)).has(LOWER),"下方大本营继续禁止部署")
	check(run.deploy(uid,UPPER).ok,"干员实际部署到上方原侵入格")
	var sim := Sim.new()
	check(sim.setup(run.build_battle_loadout(false)) and sim.state.ally_uids().any(
		func(ally_uid): return sim.state.get_unit(ally_uid).cell == UPPER),"开战承接上方格的已部署干员")
	var guarded_loadout = run.build_battle_loadout(false)
	guarded_loadout.spawn_rows = [{"battle":1,"time":0.0,"enemyId":"WARRIOR","routeId":"R1","count":1,"interval":0.0}]
	var guarded := Sim.new()
	assert(guarded.setup(guarded_loadout))
	guarded.step(1.0/30.0)
	var intruder = guarded.state.get_unit(guarded.state.enemy_uids()[0])
	intruder.move_speed = 1.0
	intruder.route_distance = intruder.route.length-Geometry.CELL_SIZE-1.0
	intruder.pos = intruder.route.position_at(intruder.route_distance)
	guarded._move_and_block(0.05)
	check(intruder.alive and intruder.blocked_by != 0
		and guarded.state.get_unit(intruder.blocked_by).cell == UPPER
		and guarded.state.damage_to_base == 0,"上方格干员可正常阻挡敌人，阻挡期间不触发侵入")
	root.get_node("App").current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	await create_timer(1.7).timeout
	await shot("03_deployed_upper_tile")
	print("RESULT lower base routes: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
