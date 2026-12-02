extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Board=preload("res://ui/screens/preparation/prep_board.gd")
const BattleBoard=preload("res://ui/screens/battle/battle_board.gd")
const OUTPUT="res://../build/straight_map_review"
var failures:=0
func _initialize() -> void:_go.call_deferred()
func _go() -> void:
	create_timer(35).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db))
	root.get_node("App").current_run=run
	assert(change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")==OK)
	await scene_changed
	var prep=current_scene
	if prep.hand_bar.is_entering():await prep.hand_bar.entrance_finished
	prep.set_process(false)
	prep._map_aim=0.0;prep._apply_map_motion()
	var board=prep.board
	var cells:Array=[]
	for y in run.state.map.height:
		for x in run.state.map.width:
			var cell:=Vector2i(x,y)
			if run.state.map.cells[y][x]=="X":continue
			cells.append(cell)
			if board.cell_at_pointer(board.cell_center(cell))!=cell:
				failures+=1;printerr("FAIL center ",cell)
	board.set_selection(cells,null)
	_check_terrace(board)
	var layer:=Node2D.new();layer.z_index=8;board.add_child(layer)
	layer.draw.connect(func():
		for cell in cells:
			var point:Vector2=board.cell_center(cell)
			layer.draw_circle(point,2.0,Color("#264cbb"))
			layer.draw_string(ThemeDB.fallback_font,point+Vector2(4,-4),"%s%d"%[String.chr(68+cell.x),cell.y+2],HORIZONTAL_ALIGNMENT_LEFT,-1,10,Color("#72251b")))
	for control in prep.get_children():
		if control is CanvasItem and control!=prep._map_backdrop and control!=board:control.hide()
	await RenderingServer.frame_post_draw
	var out:=ProjectSettings.globalize_path(OUTPUT);DirAccess.make_dir_recursive_absolute(out)
	root.get_texture().get_image().save_png(out.path_join("actual_grid.png"))
	prep._map_aim=1.0;prep._apply_map_motion()
	for cell in cells:
		if board.cell_at_pointer(board.cell_center(cell))!=cell:failures+=1;printerr("FAIL perspective ",cell)
	_check_terrace(board)
	var battle_board:=BattleBoard.new();prep.add_child(battle_board)
	battle_board.configure_map(run.state.map,56.0)
	for pose in [preload("res://ui/screens/preparation/motion_values.gd").MapPerspective.new(),board._perspective]:
		battle_board.set_perspective(pose)
		_check_terrace(battle_board)
	battle_board.queue_free()
	layer.queue_redraw()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("actual_grid_perspective.png"))
	print("RESULT map: ",cells.size()," centers checked in both views, failures=",failures)
	quit(1 if failures else 0)

func _check_terrace(board) -> void:
	# Independent points measured on the source image, on both sides of the wall
	# and either side of the horizontal terrace divisions (not just grid centers).
	var samples:=[[Vector2(761,230),Vector2i(9,4)],[Vector2(828,230),Vector2i(9,4)],
		[Vector2(762,260),Vector2i(9,4)],[Vector2(829,260),Vector2i(9,4)],
		[Vector2(766,350),Vector2i(9,6)],[Vector2(831,350),Vector2i(9,6)],
		[Vector2(772,420),Vector2i(9,7)],[Vector2(832,420),Vector2i(9,7)],
		[Vector2(850,420),Vector2i(10,7)],[Vector2(940,420),Vector2i(11,7)]]
	var factor:=720.0/669.0
	var crop:=(1192.0*factor-1280.0)/2.0
	for sample in samples:
		var point:Vector2=sample[0]*factor-Vector2(crop,0)
		var found:Vector2i=board.cell_at_pointer(board.project_art(point))
		if found!=sample[1]:failures+=1;printerr("FAIL terrace edge ",sample[0]," expected ",sample[1]," found ",found)
	for source in [Vector2(752,230),Vector2(754,280),Vector2(759,350),Vector2(761,420)]:
		var point:Vector2=source*factor-Vector2(crop,0)
		var found:Vector2i=board.cell_at_pointer(board.project_art(point))
		if found.x==9:failures+=1;printerr("FAIL outside terrace wall ",source)
