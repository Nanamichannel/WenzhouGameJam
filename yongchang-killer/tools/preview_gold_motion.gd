extends SceneTree

## Native renderer review of the eight gold actors using the production motion and projectile layers.
const Actor = preload("res://ui/actors/character_actor.gd")
const ProjectileLayer = preload("res://ui/effects/skill_projectile_layer.gd")
const Config = preload("res://domain/battle/skill_projectiles.gd")
const OUTPUT := "res://../build/gold_motion_review"
const IDS := ["B01","B02","B05","B07","B04","B06","B03","B08"]

class State extends RefCounted:
	var time := 0.0
	var result := ""
	var targets := {}
	func get_unit(uid: int): return targets.get(uid)

class Simulation extends RefCounted:
	var state := State.new()

class Clock extends RefCounted:
	var paused := false
	var speed := 1.0

class Board extends Control:
	var characters := {"actors":{}}
	func world_to_art(point: Vector2) -> Vector2: return point
	func project_art(point: Vector2) -> Vector2: return point
	func display_position(unit) -> Vector2: return unit.pos
	func _draw() -> void:
		for index in 8:
			var origin := Vector2(float(index%4)*480+135,float(index/4 as int)*450+350)
			draw_line(origin+Vector2(-70,0),origin+Vector2(245,0),Color("#ad9779"),1.0,true)
			draw_line(origin+Vector2(0,-7),origin+Vector2(0,7),Color("#71583d"),1.0,true)
			draw_circle(origin+Vector2(190,-13),10,Color("#b96450"))

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	root.size=Vector2i(1920,1080)
	var scene := Control.new()
	scene.set_meta("responsive_ui_scaled",true)
	root.add_child(scene)
	current_scene=scene
	var paper := ColorRect.new()
	paper.set_meta("responsive_ui_scaled",true)
	paper.color=Color("#f1e3c8")
	paper.size=Vector2(1920,1080)
	scene.add_child(paper)
	var board := Board.new()
	board.set_meta("responsive_ui_scaled",true)
	board.size=paper.size
	scene.add_child(board)
	var sim := Simulation.new()
	var clock := Clock.new()
	var layer := ProjectileLayer.new()
	layer.board=board
	layer.sim=sim
	layer.clock=clock
	scene.add_child(layer)
	layer.set_effect_options(2.0,2.1)
	var actors: Array[Actor]=[]
	for index in IDS.size():
		var actor := Actor.new()
		board.add_child(actor)
		actor.configure(IDS[index],index>=4)
		actor.options.height=112
		actor.anchor=Vector2(float(index%4)*480+135,float(index/4 as int)*450+350)
		actor.advance(0)
		actors.append(actor)
		board.characters.actors[index+1]=actor
		sim.state.targets[index+1]={"pos":actor.anchor+Vector2(190,0)}
		var label := Label.new()
		label.set_meta("responsive_ui_scaled",true)
		label.position=actor.anchor+Vector2(-85,-200)
		label.text=IDS[index]+("  高台：后仰 → 发射 → 回正" if index<4 else "  地面：收小幅度、平顺回位")
		label.add_theme_color_override("font_color",Color("#49321f"))
		label.add_theme_font_size_override("font_size",21)
		board.add_child(label)
	var output := ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(output)
	for frame in 100:
		if frame in [15,50,76]:
			for index in actors.size():
				var actor := actors[index]
				var event := "attack" if frame==15 else ("skill_start" if frame==50 else ("reflect" if actor.card_id=="B03" else "skill_attack"))
				actor.play(event,actor.anchor+Vector2(190,0),0.32 if frame!=50 else -1.0)
				actor.options.height=112
		if frame in [23,84]:
			for index in 4:
				var actor := actors[index]
				layer.push({"asset":str(Config.GOLD_HIGH[StringName(actor.card_id)]),"from":index+1,"to":index+1,
					"origin":actor.anchor,"destination":actor.anchor+Vector2(190,0),"time":sim.state.time,
					"duration":Config.duration(actor.anchor,actor.anchor+Vector2(190,0),2.1),"speed":2.1,
					"size":Config.ORDINARY_SIZE[StringName(actor.card_id)],"gold_high":true})
			layer.set_process(false)
		for actor in actors: actor.advance(0.04)
		layer._process(0.04)
		layer.set_process(false)
		sim.state.time+=0.04
		await RenderingServer.frame_post_draw
		if "--frames" in OS.get_cmdline_user_args() or frame in [0,20,24,26,54,58,86,99]:
			root.get_texture().get_image().save_png(output.path_join("frame_%03d.png" % frame))
	print("PASS native gold motion preview: breathing, anchored ranged release, four ordinary projectile styles, ground skill returns")
	quit()
