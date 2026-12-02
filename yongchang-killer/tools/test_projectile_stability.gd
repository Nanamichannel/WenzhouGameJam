extends SceneTree

const Layer = preload("res://ui/effects/skill_projectile_layer.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const OUTPUT := "res://build/projectile_homing/"
var _failed := false

class Target extends RefCounted:
	var pos := Vector2(588, 308)

class State extends RefCounted:
	var time := 0.0
	var result := ""
	var target := Target.new()
	func get_unit(_uid: int):
		return target

class Simulation extends RefCounted:
	var state := State.new()

class Clock extends RefCounted:
	var paused := false
	var speed := 1.0

class Board extends "res://ui/map_board.gd":
	var pose := Motion.MapPerspective.new()
	var trace := PackedVector2Array()
	var target := Vector2.ZERO
	func display_position(unit) -> Vector2:
		return unit.pos
	func _present_point(point: Vector2) -> Vector2:
		return pose.project(point, Vector2(640,360), Vector2(640,360))
	func _draw() -> void:
		if trace.size() > 1:
			draw_polyline(trace, Color("#c9ac74"), 2.0, true)
		draw_circle(project_world(target), 8.0, Color("#c66969"))


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920,1080)
	var canvas := Control.new()
	canvas.set_meta("responsive_ui_scaled", true)
	canvas.size = Vector2(1920,1080)
	root.add_child(canvas)
	var background := ColorRect.new()
	background.set_meta("responsive_ui_scaled", true)
	background.size = canvas.size
	background.color = Color("#382a26")
	canvas.add_child(background)
	var board := Board.new()
	board.set_meta("responsive_ui_scaled", true)
	canvas.add_child(board)
	var rows := []
	for y in 11:
		rows.append("..............")
	board.configure_map({"layout":"fort", "width":14, "height":11, "cells":rows}, 56.0)
	var layer := Layer.new()
	layer.board = board
	layer.sim = Simulation.new()
	layer.clock = Clock.new()
	layer.flight_speed = 1.0
	canvas.add_child(layer)
	var start := Vector2(140,308)
	var end := Vector2(588,308)
	for fps in [30,60,144]:
		for tilted in [false,true]:
			board.pose = Motion.projection(5.0, -7.0, 1.1, 40.0, 540.0) if tilted else Motion.MapPerspective.new()
			layer.clear()
			board.trace.clear()
			layer.sim.state.target.pos = end
			board.target = end
			layer.push({"asset":"cyan_arrow", "origin":start, "destination":end,
				"to":1, "time":0.0, "duration":0.6, "speed":1.0})
			var shot: Dictionary = layer._shots[0]
			var screen_start := board.get_global_transform_with_canvas() * board.project_world(start)
			var screen_end := board.get_global_transform_with_canvas() * board.project_world(end)
			var axis := (screen_end-screen_start).normalized()
			var max_departure := 0.0
			var max_turn := 0.0
			var previous_heading := axis
			for index in ceili(0.6*fps):
				layer._process(1.0/fps)
				layer.set_process(false)
				var point: Vector2 = layer._point(shot.position)
				var heading: Vector2 = (layer._point(shot.position+Vector2(shot.velocity).normalized())-point).normalized()
				max_departure = maxf(max_departure, absf((point-screen_start).cross(axis)))
				max_turn = maxf(max_turn, absf(previous_heading.angle_to(heading)))
				previous_heading = heading
				board.trace.append(board.get_global_transform_with_canvas().affine_inverse()*point)
				if index == floori(0.6*fps*0.75) and fps == 60:
					board.queue_redraw()
					await process_frame
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(OUTPUT+"stability_%s.png" % tilted)
			print("METRIC fps=%d tilted=%s departure=%.4fpx max_turn=%.3fdeg" % [fps,tilted,max_departure,rad_to_deg(max_turn)])
			check(max_departure < 0.15 and max_turn < deg_to_rad(0.5), "静止目标跨地图格子不产生蛇形与摆头")
			check(layer._point(shot.position).distance_to(screen_end) < 0.1, "命中点与实际地图目标对齐")
	layer.clear()
	canvas.queue_free()
	await process_frame
	quit(1 if _failed else 0)
