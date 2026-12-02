extends SceneTree

const Layer = preload("res://ui/effects/skill_projectile_layer.gd")
const OUTPUT := "res://build/projectile_homing/"
var _failed := false
var _checks := 0

class Target extends RefCounted:
	var pos := Vector2(1100, 580)

class State extends RefCounted:
	var time := 0.0
	var result := ""
	var target := Target.new()
	func get_unit(uid: int):
		return target if uid == 1 else null

class Simulation extends RefCounted:
	var state := State.new()

class Clock extends RefCounted:
	var paused := false
	var speed := 1.0

class Board extends Control:
	var trace := PackedVector2Array()
	var target := Vector2.ZERO
	func display_position(unit) -> Vector2:
		return unit.pos
	func project_world(world: Vector2) -> Vector2:
		return project_art(world_to_art(world))
	func world_to_art(world: Vector2) -> Vector2:
		return world
	func project_art(point: Vector2) -> Vector2:
		# Include nonuniform scale so arrow orientation must follow the projected tangent.
		return point * Vector2(1.15, 0.85)
	func _draw() -> void:
		if trace.size() > 1:
			draw_polyline(trace, Color("#b6a271"), 3.0, true)
		draw_circle(project_world(target), 16, Color("#b25252"))
		draw_arc(project_world(target), 24, 0, TAU, 36, Color("#f5dbb2"), 2, true)


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _launch(layer, destination: Vector2 = Vector2(1100, 580)) -> Dictionary:
	layer.clear()
	layer.sim.state.target.pos = destination
	layer.sim.state.time = 0.0
	layer.push({"asset":"cyan_arrow", "origin":Vector2(240,580),
		"destination":destination, "to":1, "time":0.0, "duration":1.0, "speed":1.0})
	layer.set_process(false)
	return layer._shots[0]


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.size = Vector2i(1600, 900)
	var backdrop := ColorRect.new()
	backdrop.set_meta("responsive_ui_scaled", true)
	backdrop.color = Color("#382a26")
	backdrop.size = Vector2(1600, 900)
	root.add_child(backdrop)
	var board := Board.new()
	board.set_meta("responsive_ui_scaled", true)
	root.add_child(board)
	var layer := Layer.new()
	layer.board = board
	layer.sim = Simulation.new()
	layer.clock = Clock.new()
	root.add_child(layer)
	layer.flight_speed = 1.0
	layer.effect_scale = 1.2
	var shot := _launch(layer)
	layer._process(0.25)
	check(Vector2(shot.position).is_equal_approx(Vector2(455,580)), "静止目标沿箭头方向前进")
	var before: Vector2 = shot.position
	var old_velocity: Vector2 = shot.velocity
	layer.sim.state.target.pos += Vector2(0,-180)
	layer._process(0.001)
	var movement: Vector2 = shot.position - before
	check(absf(movement.y) < 0.01 and movement.x > 0.8 and movement.x < 0.9,
		"目标突然换向不横移跳位，先沿原方向前进")
	check(absf(old_velocity.angle_to(shot.velocity)) < deg_to_rad(1), "目标换向时朝向连续转弯")
	for index in 35:
		before = shot.position
		old_velocity = shot.velocity
		layer._process(0.01)
		movement = shot.position - before
		check(movement.length() > 0.0 and movement.dot(shot.velocity) > 0
			and absf(movement.angle_to(shot.velocity)) < deg_to_rad(3), "转弯中实际移动与箭头方向一致 %d" % index)
	check(Vector2(shot.position).y < 530 and Vector2(shot.velocity).y < 0, "轨迹形成向目标弯曲的弧线")
	before = shot.position
	old_velocity = shot.velocity
	layer.clock.paused = true
	layer.sim.state.target.pos += Vector2(0,20)
	var old_age: float = shot.age
	layer._process(0.3)
	check(shot.position == before and shot.velocity == old_velocity and shot.age == old_age,
		"暂停冻结位置、方向及飞行进度")
	layer.set_effect_options(2.2, 2.0)
	check(shot.position == before and shot.velocity == old_velocity, "F4改大小与速度不跳位置或方向")
	layer.clock.paused = false
	layer._process((1.0 - old_age) / 2.0)
	check(Vector2(shot.position).distance_to(layer.sim.state.target.pos) < 0.01
		and is_equal_approx(shot.age, 1.0), "调速后仍在原定伤害时刻抵达目标")
	before = shot.position
	layer.sim.state.target.pos += Vector2(0,100)
	layer._process(0.02)
	check(shot.position == before, "命中特效停在命中点，不继续跟随目标平移")
	layer._process(1.0)
	check(layer._shots.is_empty(), "命中后淡出并清理")

	# Controlled moving-target flight rendered at several moments for visual review.
	layer.flight_speed = 1.0
	layer.effect_scale = 1.2
	shot = _launch(layer)
	board.trace.clear()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for index in 120:
		layer.sim.state.target.pos = Vector2(1100, 580 - 260*smoothstep(0.2,0.8,index/120.0))
		layer._process(1.0/120.0)
		board.trace.append(board.project_world(shot.position))
		board.target = layer.sim.state.target.pos
		if index in [29,59,89,119]:
			layer.set_process(false)
			board.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUTPUT + "turn_%03d.png" % index)
	check(Vector2(shot.position).distance_to(board.target) < 0.01, "持续移动目标最终弧线命中，无终点跳位")
	layer.clear()
	backdrop.queue_free()
	board.queue_free()
	layer.queue_free()
	await process_frame
	print("Homing: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)
