extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const BattleBoard = preload("res://ui/screens/battle/battle_board.gd")
const Geometry = preload("res://domain/battle/geometry.gd")
const Coordinates = preload("res://domain/battle/map_coordinates.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const OUT := "N:/apps/GamejamWenzhou/build/local_platform_review"
const RIGHT_CELLS := [Vector2i(9,4),Vector2i(9,5),Vector2i(9,6),Vector2i(9,7),Vector2i(10,7),Vector2i(11,7)]
# Points measured on the supplied source artwork, on both sides of each new
# division. They are deliberately independent of the production region table.
const SAMPLES := [
	[Vector2(800,210),Vector2i(9,4)],[Vector2(800,268),Vector2i(9,4)],
	[Vector2(800,269),Vector2i(9,5)],[Vector2(800,328),Vector2i(9,5)],
	[Vector2(800,329),Vector2i(9,6)],[Vector2(800,388),Vector2i(9,6)],
	[Vector2(800,389),Vector2i(9,7)],[Vector2(800,447),Vector2i(9,7)],
	[Vector2(875,390),Vector2i(10,7)],[Vector2(875,447),Vector2i(10,7)],
	[Vector2(950,390),Vector2i(11,7)],[Vector2(950,447),Vector2i(11,7)],
	[Vector2(520,121),Vector2i(5,2)],[Vector2(520,173),Vector2i(5,2)],
	[Vector2(520,174),Vector2i(5,3)],[Vector2(520,226),Vector2i(5,3)],
	[Vector2(520,227),Vector2i(5,4)],[Vector2(520,279),Vector2i(5,4)],
	[Vector2(520,280),Vector2i(5,5)],[Vector2(520,332),Vector2i(5,5)],
	[Vector2(520,333),Vector2i(5,6)],[Vector2(520,385),Vector2i(5,6)],
	[Vector2(580,334),Vector2i(6,6)],[Vector2(580,385),Vector2i(6,6)],
	[Vector2(650,334),Vector2i(7,6)],[Vector2(650,385),Vector2i(7,6)],
]
var checks := 0
var failures := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	checks += 1
	if ok: print("PASS ",label)
	else: failures += 1; printerr("FAIL ",label)

func art(source: Vector2) -> Vector2:
	var factor := 720.0/669.0
	return source*factor-Vector2((1192.0*factor-1280.0)/2.0,0)

func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT)
	root.get_texture().get_image().save_png(OUT.path_join(label+".png"))

func check_board(board, label: String) -> void:
	for pose in [Motion.MapPerspective.new(),Motion.projection(7,5,1,116,540)]:
		board.set_perspective(pose)
		for sample in SAMPLES:
			var found: Vector2i = board.cell_at_pointer(board.project_art(art(sample[0])))
			check(found == sample[1], "%s 参考点 %s 命中 %s"%[label,sample[0],sample[1]])
	board.set_perspective(Motion.MapPerspective.new())
	for y in range(4,8):
		var shape: PackedVector2Array = board.cell_polygon(Vector2i(9,y))
		check(is_equal_approx(shape[0].y,shape[1].y) and is_equal_approx(shape[2].y,shape[3].y)
			and absf(shape[3].y-shape[0].y-59.75*720.0/669.0)<0.001,
			"%s 右侧第%d格水平且四等份"%[label,y-3])
	for y in range(2,7):
		var shape: PackedVector2Array = board.cell_polygon(Vector2i(5,y))
		check(is_equal_approx(shape[0].y,shape[1].y) and is_equal_approx(shape[2].y,shape[3].y)
			and absf(shape[3].y-shape[0].y-53.2*720.0/669.0)<0.001,
			"%s 中间高台第%d格按自身高度均分"%[label,y-1])
	check(board._art_point(Vector2(8,5)).distance_to(Vector2(777.584,297.214))<0.001,
		"%s 邻接道路的移动坐标不被高台均分拖动"%label)

func _go() -> void:
	create_timer(35).timeout.connect(func():quit(1))
	root.size = Vector2i(1920,1080)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	assert(run.setup_demo(db))
	run.state.action_points = 100
	run.state.deploy_slots = 100
	root.get_node("App").current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	if prep.hand_bar.is_entering(): await prep.hand_bar.entrance_finished
	prep.set_process(false)
	prep._map_aim = 0.0
	prep._apply_map_motion()
	check_board(prep.board,"准备页")
	var view := Control.new()
	view.set_meta("responsive_ui_scaled",true)
	view.size = Vector2(1920,1080)
	prep.add_child(view)
	var battle_board := BattleBoard.new()
	view.add_child(battle_board)
	battle_board.configure_map(run.state.map,56.0)
	check_board(battle_board,"战斗页")
	view.queue_free()
	await process_frame
	prep.board.set_selection(RIGHT_CELLS,null)
	for child in prep.get_children():
		if child is CanvasItem and child not in [prep._map_backdrop,prep.board]: child.hide()
	await shot("01_right_four_equal_cells")
	prep._map_aim = 1.0
	prep._apply_map_motion()
	await shot("02_right_four_equal_cells_perspective")
	prep._map_aim = 0.0
	prep._apply_map_motion()
	var deployed: Array[int] = []
	for cell in RIGHT_CELLS:
		var uid: int = run.add_card_to_hand(&"B26")
		prep._selected_hand_uid = uid
		prep._refresh()
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		event.position = prep.board.cell_center(cell)
		prep.board._gui_input(event)
		check(run.card(uid).zone == &"field" and run.card(uid).cell == cell,
			"实际部署点击落在指定高台格 %s"%cell)
		deployed.append(uid)
	prep._selected_hand_uid = 0
	prep._selected_field_uid = 0
	prep._refresh()
	prep.board.set_selection(RIGHT_CELLS,null)
	prep.board._process(1.0)
	for uid in deployed:
		var actor = prep.board.characters.actors[uid]
		var cell: Vector2i = run.card(uid).cell
		var center: Vector2 = prep.board._art_point(Vector2(cell))
		check(actor.anchor.is_equal_approx(center)
			and center.is_equal_approx(Coordinates.world_to_art(Geometry.cell_to_world(cell),run.state.map)),
			"角色站位与像素射程使用同一格心 %s"%cell)
	await shot("03_all_right_platform_slots_deployed")
	var sim := Sim.new()
	check(sim.setup(run.build_battle_loadout(false)) and sim.state.ally_uids().size() == 6,
		"六个原有高台部署位均可带入真实战斗")
	print("RESULT local platform cells: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
