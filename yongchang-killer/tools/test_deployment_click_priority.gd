extends SceneTree

const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
var passed:=0
var failed:=0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)

func _click(board: Control,point: Vector2) -> void:
	var event:=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=true
	event.position=point
	board._gui_input(event)

func _go() -> void:
	create_timer(25).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db:=DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new()
	assert(run.setup_demo(db))
	run.state.action_points=100
	run.state.deploy_slots=100
	var existing:int=run.state.hand[0]
	var incoming:int=run.state.hand[1]
	var ground:Array=run.available_deploy_cells(run.card(existing))
	var cell:=Vector2i(-1,-1)
	for candidate in ground:
		if ground.has(candidate+Vector2i.UP):cell=candidate;break
	assert(cell!=Vector2i(-1,-1))
	assert(run.deploy(existing,cell).ok)
	root.get_node("App").current_run=run
	assert(change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")==OK)
	await scene_changed
	var prep=current_scene
	if prep.hand_bar.is_entering():await prep.hand_bar.entrance_finished
	prep._selected_hand_uid=incoming
	prep._refresh()
	prep._map_aim=1.0
	prep._apply_map_motion()
	prep.set_process(false)
	var board=prep.board
	board._process(0.3)
	board.set_process(false)
	var actor=board.characters.actors[existing]
	var bounds:Rect2=actor.hit_rect()
	var point:=Vector2.ZERO
	var target:=Vector2i(-1,-1)
	for y in range(4,roundi(bounds.size.y)-4,2):
		for x in range(4,roundi(bounds.size.x)-4,2):
			var candidate:Vector2=bounds.position+Vector2(x,y)
			var candidate_cell:Vector2i=board.cell_at_pointer(candidate)
			if board.highlight.has(candidate_cell) and candidate_cell.y<cell.y and board.characters.unit_at(candidate)==existing:
				point=candidate;target=candidate_cell;break
		if target!=Vector2i(-1,-1):break
	check(target!=Vector2i(-1,-1),"复现透视下已有角色立绘覆盖上方可部署格")
	if target==Vector2i(-1,-1):quit(1);return
	_click(board,point)
	check(run.card(incoming).zone==&"field" and run.card(incoming).cell==target,"箭头部署点击穿过立绘，部署到鼠标实际所在格")
	check(prep._selected_field_uid==0 and run.card(existing).cell==cell,"部署不会选中下方角色，原角色位置不变")
	check(prep._deployment_cards._playing.size()==1 and prep._target_effects._playing.size()==1,"正常出牌和落地动效各播放一次")
	# Occupied cells must also follow deployment handling rather than selecting a person.
	var another:int=run.state.hand[0]
	prep._selected_hand_uid=another
	prep._refresh()
	var count:int=run.state.field.size()
	_click(board,board.cell_center(cell))
	check(run.state.field.size()==count and run.card(another).zone==&"hand" and prep._selected_field_uid==0,
		"部署时点击已占用格不部署，也不切换成该角色详情")
	# Zero available cells still counts as deployment aiming.
	run.state.action_points=0
	prep._selected_hand_uid=another
	prep._refresh()
	check(prep._table.aim_card!=null and board.highlight.is_empty(),"无可用部署格时箭头仍存在")
	_click(board,point)
	check(prep._selected_field_uid==0 and run.card(another).zone==&"hand","没有可用落点也不会选中立绘下面的角色")
	# Explicit right cancellation restores portrait selection even over an adjacent cell.
	prep._selected_hand_uid=another
	prep._refresh()
	var cancel:=InputEventMouseButton.new()
	cancel.button_index=MOUSE_BUTTON_RIGHT
	cancel.pressed=true
	prep._input(cancel)
	check(prep._table.aim_card==null and prep._selected_hand_uid==0,"右键正常取消箭头部署")
	_click(board,point)
	check(prep._selected_field_uid==existing,"取消部署后恢复按立绘选择场上角色")
	print("RESULT: %d passed, %d failed"%[passed,failed])
	quit(1 if failed else 0)
