extends SceneTree

const Actor = preload("res://ui/actors/character_actor.gd")
const Enemy = preload("res://ui/actors/enemy_actor.gd")
const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Board = preload("res://ui/screens/battle/battle_board.gd")
const Table = preload("res://ui/battle_table.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const OUT := "N:/apps/GamejamWenzhou/build/native_facing_review"
# Independent fixtures verified against the authored bow, shield and weapon
# tips. Never obtain the expected sign from production native_facing().
const SOURCE_LEFT := ["WARRIOR","ARCHER","TANK","ASSASSIN","BOSS_C"]
const ENEMIES := ["WARRIOR","ARCHER","TANK","SUPPORT","ASSASSIN","BOSS_A","BOSS_B","BOSS_C"]
const ALLIED_SOURCES := {
	"B05":"res://ui/art/characters/body_B05.png",
	"B20":"res://ui/art/characters/blue_body_B20.png",
	"B28":"res://ui/art/characters/neutral_body_B05.png",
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

func _label(parent: Node,text: String,at: Vector2) -> Label:
	var label := Label.new()
	label.set_meta("responsive_ui_scaled",true)
	label.text = text
	label.position = at
	label.add_theme_font_size_override("font_size",30)
	label.add_theme_color_override("font_color",Color("#50331c"))
	parent.add_child(label)
	return label

func _compare_body(frame: Image,source: Image,texture_scale: float) -> Dictionary:
	var compared := 0
	var mismatches := 0
	# Runtime is at x=380, the independently rendered source at x=1080.
	# Compare only opaque interior pixels, excluding underlaid gold/shadows and
	# antialiased source boundaries. This catches a wrong actual draw transform.
	for y in range(2,source.get_height()-8):
		for x in range(2,source.get_width()-2):
			var raw_x := x if texture_scale>0 else source.get_width()-1-x
			var opaque := true
			for offset in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				opaque = opaque and source.get_pixel(raw_x+offset.x,y+offset.y).a>0.995
			if not opaque: continue
			var actual: Color = frame.get_pixel(380+x,300+y)
			var expected: Color = frame.get_pixel(1080+x,300+y)
			compared += 1
			if Vector3(actual.r-expected.r,actual.g-expected.g,actual.b-expected.b).length()>0.04:
				mismatches += 1
	return {"compared":compared,"mismatches":mismatches}

func _render_sources() -> void:
	var canvas := Control.new()
	canvas.set_meta("responsive_ui_scaled",true)
	canvas.size = Vector2(1920,1080)
	root.add_child(canvas)
	current_scene = canvas
	var bg := ColorRect.new()
	bg.set_meta("responsive_ui_scaled",true)
	bg.size = canvas.size
	bg.color = Color("#e3cfa9")
	canvas.add_child(bg)
	var title := _label(canvas,"",Vector2(330,100))
	_label(canvas,"实际角色节点",Vector2(360,200))
	_label(canvas,"原图按已核对方向直接绘制",Vector2(1030,200))
	var ids: Array = ENEMIES.duplicate()
	ids.append_array(ALLIED_SOURCES.keys())
	for id in ids:
		var is_enemy: bool = id in ENEMIES
		var native := -1.0 if id in SOURCE_LEFT else 1.0
		var source_path: String = "res://ui/art/enemies/%s.png"%id if is_enemy else ALLIED_SOURCES[id]
		var texture := load(source_path) as Texture2D
		var source := texture.get_image()
		var actor: Actor = Enemy.new() if is_enemy else Actor.new()
		canvas.add_child(actor)
		var reference := Sprite2D.new()
		reference.texture = texture
		reference.offset = Vector2(0,-texture.get_height()/2.0)
		reference.position = Vector2(1080+texture.get_width()/2.0,300+texture.get_height())
		canvas.add_child(reference)
		for phase in ["default","left","right","idle_return","death_left","death_right"]:
			actor.configure(id,id not in ["ARCHER","SUPPORT","BOSS_A","BOSS_B","BOSS_C","B05","B20","B28"])
			actor.options.height = texture.get_height()
			actor.options.breath = 0.0
			actor.anchor = Vector2(380+texture.get_width()/2.0,300+texture.get_height())
			if actor is Enemy: actor.moving = false
			var desired := -1.0 if is_enemy else 1.0
			if phase in ["left","right","death_left","death_right"]:
				desired = -1.0 if phase.ends_with("left") else 1.0
				actor.play("attack",actor.anchor+Vector2(150*desired,0),0.18)
				actor.advance(1.0)
			elif phase == "idle_return":
				actor.play("attack",actor.anchor+Vector2(-150*desired,0),0.18)
				actor.advance(0.07)
				actor.clear_attack_target()
				actor.advance(1.0)
				actor.advance(0.08)
			else: actor.advance(0.0)
			# play() reloads authored motion options. Normalize only this diagnostic
			# actor after the pose settles so source pixels remain at native size.
			actor.options.height = texture.get_height()
			actor.options.breath = 0.0
			actor.advance(0.0)
			if phase.begins_with("death"):
				actor.die()
				actor.advance(0.0)
			var expected_scale := desired*native
			reference.scale = Vector2(expected_scale,1)
			title.text = "%s  %s  %s"%[id,phase,"←" if desired<0 else "→"]
			check(is_equal_approx(actor._facing,desired)
				and is_equal_approx(actor._death_facing if actor._dying else actor.texture_facing(),expected_scale),
				"%s/%s 世界方向与原画换算"%[id,phase])
			if DisplayServer.get_name() != "headless":
				await process_frame
				await RenderingServer.frame_post_draw
				var frame := root.get_texture().get_image()
				var stats := _compare_body(frame,source,expected_scale)
				check(stats.compared>300 and stats.mismatches<=maxi(4,int(stats.compared*0.01)),
					"%s/%s 实际身体像素与独立原图一致（%d/%d差异）"%[id,phase,stats.mismatches,stats.compared])
				if id in ["ARCHER","BOSS_C","B05","B20","B28"]:
					DirAccess.make_dir_recursive_absolute(OUT)
					frame.save_png(OUT.path_join("source_%s_%s.png"%[id,phase]))
		actor.free()
		reference.free()
	canvas.free()

func _battle_targets() -> void:
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var stage := Control.new()
	stage.set_meta("responsive_ui_scaled",true)
	stage.size = Vector2(1920,1080)
	root.add_child(stage)
	current_scene = stage
	Table.add_map(stage)
	var board := Board.new()
	stage.add_child(board)
	board.set_process(false)
	for ally_id in ["B05","B20","B28"]:
		for enemy_id in ["ARCHER","SUPPORT","BOSS_A","BOSS_B","BOSS_C"]:
			var loadout = Loadout.from_dict({"battle":1,"baseHp":100,
				"allies":[{"cardId":ally_id,"cell":[9,5]}],
				"spawns":[{"battle":1,"time":0,"enemyId":enemy_id,"routeId":"R4","count":1,"interval":0}]},db)
			var sim := Sim.new()
			assert(sim.setup(loadout))
			sim.step(1.0/30.0)
			board.set_simulation(sim)
			var ally = sim.state.get_unit(sim.state.ally_uids()[0])
			var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
			ally.target_uid = enemy.uid
			enemy.target_uid = ally.uid
			for pose in [Motion.MapPerspective.new(),Motion.projection(7,5,1,116,540)]:
				board.set_perspective(pose)
				for side in [-1.0,1.0]:
					enemy.pos = ally.pos+Vector2(140*side,0)
					enemy.previous_pos = enemy.pos
					board._sync_characters(0.1)
					var friendly: Actor = board.characters.actors[ally.uid]
					var hostile: Actor = board.characters.actors[enemy.uid]
					var native := -1.0 if enemy_id in SOURCE_LEFT else 1.0
					check(is_equal_approx(friendly._facing,side) and is_equal_approx(friendly.texture_facing(),side)
						and is_equal_approx(hostile._facing,-side) and is_equal_approx(hostile.texture_facing(),-side*native),
						"真实棋盘 %s/%s 敌人在%s侧时双方同时朝向目标"%[ally_id,enemy_id,"左" if side<0 else "右"])
					if ally_id=="B20" and enemy_id=="ARCHER":
						await shot("battle_%s_%s"%["left" if side<0 else "right","flat" if pose.depth==Vector2.ZERO else "perspective"])
			ally.target_uid = 0
			enemy.target_uid = 0
			board._sync_characters(1.0)
			board._sync_characters(0.08)
			check(board.characters.actors[ally.uid]._facing==-1.0 and board.characters.actors[enemy.uid]._facing==-1.0,
				"真实棋盘 %s/%s 无目标后回到指定高台左向与敌方默认左向"%[ally_id,enemy_id])
	stage.free()

func _go() -> void:
	create_timer(55).timeout.connect(func():quit(1))
	root.size = Vector2i(1920,1080)
	await _render_sources()
	await _battle_targets()
	print("RESULT native facing render: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
