extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Sim=preload("res://domain/battle/battle_sim.gd")
const Loadout=preload("res://domain/battle/battle_loadout.gd")
const Geometry=preload("res://domain/battle/geometry.gd")
const Coordinates=preload("res://domain/battle/map_coordinates.gd")
const Board=preload("res://ui/screens/battle/battle_board.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
var checks:=0
var failures:=0
var folder: String
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;printerr("FAIL ",label)
func shot(name: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))

# Test-only inversion: place the target at an independently specified art pixel.
# Runtime movement stays on its existing paths and never uses this solver.
func world_at_pixel(pixel: Vector2,start: Vector2,map: Dictionary) -> Vector2:
	var world:=start
	for i in 20:
		var at:=Coordinates.world_to_art(world,map)
		var error:=pixel-at
		if error.length()<.0005:break
		var dx:=Coordinates.world_to_art(world+Vector2(.1,0),map)-at
		var dy:=Coordinates.world_to_art(world+Vector2(0,.1),map)-at
		var derivative:=Transform2D(dx/.1,dy/.1,Vector2.ZERO)
		world+=derivative.affine_inverse().basis_xform(error)
	return world

func _go() -> void:
	create_timer(60).timeout.connect(func():push_error("Pixel range test timed out");quit(1))
	root.size=Vector2i(1920,1080)
	folder=ProjectSettings.globalize_path("res://../build/map_pixel_ranges");DirAccess.make_dir_recursive_absolute(folder)
	var app=root.get_node("App")
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db));app.current_run=run
	var saved:=Motion.load_saved()
	assert(change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")==OK);await scene_changed
	var prep=current_scene
	if prep.hand_bar.is_entering():await prep.hand_bar.entrance_finished
	prep.set_process(false)
	var board=prep.board
	# Draw the complaint area using the actual valid deployment mesh.
	var terrain: Array=[]
	for y in db.map.height:
		for x in db.map.width:
			if db.map.cells[y][x]!="X":terrain.append(Vector2i(x,y))
	for pose in [Motion.MapPerspective.new(),Motion.projection(7,5,1,0,540)]:
		board.set_perspective(pose)
		var good:=true
		for cell in terrain:
			good=good and board.cell_at_pointer(board.cell_center(cell))==cell
		check(good,"91格在正常/透视下格心命中保持一致")
	for y in range(4,8):
		board.set_perspective(Motion.MapPerspective.new())
		var poly: PackedVector2Array=board.cell_polygon(Vector2i(8,y))
		var high: PackedVector2Array=board.cell_polygon(Vector2i(9,y))
		check(is_equal_approx(poly[0].y,poly[1].y) and is_equal_approx(poly[2].y,poly[3].y),"截图竖路第%d行上下格线水平"%y)
		var expected_height:=239.0/4.0*720.0/669.0
		check(is_equal_approx(high[3].y-high[0].y,expected_height),"高台按自身轮廓独立均分，不沿用路面行高")
	# A circle must have the exact same radius at bent roads, terraces and edges.
	for cell in [Vector2i(8,4),Vector2i(8,5),Vector2i(8,6),Vector2i(8,7),Vector2i(9,4),Vector2i(9,5),Vector2i(9,6),Vector2i(9,7),Vector2i(4,2),Vector2i(13,10)]:
		for radius in [.5,1.5,3.0]:
			var center: Vector2=board._art_point(Vector2(cell))
			var outline: PackedVector2Array=board._range_outline(Vector2(cell),radius)
			var circle:=Array(outline).all(func(p):return absf(p.distance_to(center)-radius*56)<.001)
			check(circle,"%s 半径%.1f的64点均为等距圆"%[cell,radius])
	var uid: int=run.add_card_to_hand(&"B14")
	check(run.deploy(uid,Vector2i(9,5)).get("ok",false),"截图位置高台仍可正常部署")
	prep._refresh()
	board.set_perspective(Motion.MapPerspective.new())
	board.set_selection(terrain,run.card(uid))
	board._process(.1)
	prep._map_aim=0;prep._apply_map_motion()
	for control in prep.get_children():
		if control is CanvasItem and control not in [prep._map_backdrop,board]:control.hide()
	await shot("01_grid_and_circle")
	prep._map_aim=1;prep._apply_map_motion()
	var center: Vector2=board._art_point(Vector2(9,5))
	var projected: PackedVector2Array=board._range_outline(Vector2(9,5),3)
	check(Array(projected).all(func(p):return absf(board._perspective.unproject(p,board._projection_origin,board._projection_half_extent).distance_to(center)-168)<.002),"透视只投影同一个168px圆，不再次按局部格子拉伸")
	await shot("02_grid_and_circle_perspective")
	# Same physical boundary in every direction, for all 32 real cards and skills.
	for id in db.cards:
		var definition=db.cards[id]
		var high: bool=definition.deployment_terrain()==&"high"
		var cell:=Vector2i(9,5) if high else Vector2i(8,5)
		var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":str(id),"cell":[cell.x,cell.y]}],
			"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
			"enemyOverrides":{"WARRIOR":{"hp":99999,"atk":0}}},db)
		var sim:=Sim.new();assert(sim.setup(loadout),str(sim.errors));sim.step(1.0/30)
		var unit=sim.state.get_unit(sim.state.ally_uids()[0])
		var enemy=sim.state.get_unit(sim.state.enemy_uids()[0])
		var source:=Coordinates.world_to_art(unit.pos,sim.state.map)
		for active in [false,true]:
			unit.skill_until=sim.state.time+10 if active and unit.skill_kind!=&"enhanced" else 0.0
			unit.energy=unit.energy_required if active else 0.0
			var radius: float=sim.effective_range(unit)*56
			var valid:=true
			for direction in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN,Vector2.ONE.normalized()]:
				for delta in [-.25,.25]:
					enemy.pos=world_at_pixel(source+direction*(radius+delta),unit.pos,sim.state.map)
					valid=valid and sim._in_attack_range(unit,enemy)==(delta<0)
			check(valid,"%s 技能%s 五个方向圆边内可攻击、圆边外不可攻击"%[id,active])
		# Block contact uses the same pixel metric, so tanks can reach what they stop.
		if unit.block_capacity>0 and not unit.blocks_adjacent_road:
			unit.skill_until=0
			enemy.pos=world_at_pixel(source+Vector2(unit.block_range*56-.25,0),unit.pos,sim.state.map)
			check(sim._has_block_contact(unit,enemy.pos) and sim._in_attack_range(unit,enemy),"%s 阻挡落点位于真实攻击圆内"%id)
		if id==&"B14":
			var battle:=Board.new();prep.add_child(battle);battle.set_simulation(sim)
			battle.set_process(false);battle._hovered_ally=unit.uid
			board.hide();prep._map_aim=0;prep._apply_map_motion()
			check(battle.range_outline(Vector2(cell),3)==board.range_outline(Vector2(cell),3),"准备与战斗共用完全相同的圆形边界")
			await shot("03_battle_circle")
			battle.queue_free();board.show()
	_check_areas(db)
	check(Motion.load_saved()==saved,"地图修正不改F4保存参数")
	print("RESULT map pixel ranges: %d checks, %d failures"%[checks,failures]);quit(1 if failures else 0)

func _check_areas(db) -> void:
	var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B07","cell":[9,5]},{"cardId":"B25","cell":[8,5]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":99999,"atk":0}}},db)
	var sim:=Sim.new();assert(sim.setup(loadout));sim.step(1.0/30)
	var source=sim.state.get_unit(sim.state.ally_uids()[0])
	var ally=sim.state.get_unit(sim.state.ally_uids()[1])
	var enemy=sim.state.get_unit(sim.state.enemy_uids()[0])
	var pixel:=Coordinates.world_to_art(source.pos,sim.state.map)
	ally.hp=1;source.hp=source.max_hp
	sim.item_zones.zones.append({"id":"test","center":source.pos,"radius":.75,"until":100.0,"effect":{"side":"ally","attackBonus":.5}})
	sim.watchtowers.zone={"center":source.pos,"radius":.75,"until":100.0,"moveSlow":.15}
	for delta in [-.25,.25]:
		var inside: bool=delta<0
		ally.pos=world_at_pixel(pixel+Vector2(42+delta,0),source.pos,sim.state.map)
		enemy.pos=ally.pos
		check((sim.item_zones.modifier(ally,"attackBonus",sim.state.time)>.0)==inside,"道具区域按同一42px圆边界判断增益")
		check((sim.watchtowers.move_slow(enemy.pos,sim.state.time)>.0)==inside,"小塔持续区域按同一42px圆边界判断减速")
		check((sim._lowest_hp_ally(source.pos,.75)==ally)==inside,"治疗按像素圆边界判断友军")
		check(sim._splash_targets(source,.75).has(enemy)==inside,"溅射按像素圆边界判断敌军")
	sim.item_zones.zones.clear();sim.watchtowers.zone.clear()
	sim._start_active_skill(source)
	for delta in [-.25,.25]:
		enemy.pos=world_at_pixel(pixel+Vector2(168+delta,0),source.pos,sim.state.map)
		sim._remove_speed_aura(source.uid)
		sim._pulse_speed_aura(source,source.skill_config.speedAura)
		check(sim.has_speed_aura_penalty(enemy)==(delta<0),"持续技能范围与168px攻击圆边界一致")
