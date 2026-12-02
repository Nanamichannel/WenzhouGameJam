extends Control
## AE-authored card exit, rebased onto the real hand and the right-center start button.

signal finished(uid: int)

const MOTION_FILE := "res://ui/art/deployment/motion.json"
const THROW_WINDUP := 0.075
static var _motion: Dictionary = {}
var _playing: Array[Dictionary] = []


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_load_motion()
	set_process(false)


static func _load_motion() -> void:
	if _motion.is_empty():
		_motion = JSON.parse_string(FileAccess.get_file_as_string(MOTION_FILE))


static func _sample(track: String, time: float) -> Array:
	_load_motion()
	var keys: Array = _motion.tracks[track]
	var ms := clampf(time * 1000.0, 0.0, float(keys[-1][0]))
	var left := 0
	var right := keys.size() - 1
	while left < right:
		var middle := (left + right + 1) / 2
		if float(keys[middle][0]) <= ms:
			left = middle
		else:
			right = middle - 1
	var a: Array = keys[left]
	var b: Array = keys[mini(left + 1, keys.size() - 1)]
	var weight := inverse_lerp(float(a[0]), float(b[0]), ms) if a[0] != b[0] else 0.0
	var value := []
	for index in range(1, a.size()):
		value.append(lerpf(float(a[index]), float(b[index]), weight))
	return value


func play(uid: int, source: Button, exit_target: Control) -> void:
	if source == null:
		return
	var texture: Texture2D = source.get_child(0).texture
	var transform := get_global_transform_with_canvas().affine_inverse() * source.get_global_transform_with_canvas()
	_playing.append({"uid": uid, "age": 0.0,
		"source": transform * (source.size * 0.5),
		"extent": source.size * transform.get_scale().abs(), "rotation": transform.get_rotation(),
		"alpha": source.modulate.a, "texture": texture, "exit_target": weakref(exit_target)})
	set_process(true)
	queue_redraw()


func is_playing() -> bool:
	return not _playing.is_empty()


func cancel(uid: int) -> void:
	for index in range(_playing.size()-1, -1, -1):
		if int(_playing[index].uid) == uid:
			_playing.remove_at(index)
	set_process(is_playing())
	queue_redraw()


func _target(effect: Dictionary) -> Vector2:
	var target = effect.exit_target.get_ref()
	if target == null:
		return Vector2.INF
	return get_global_transform_with_canvas().affine_inverse() \
		* (target.get_global_transform_with_canvas() * (target.size * 0.5))


func _process(delta: float) -> void:
	for index in range(_playing.size() - 1, -1, -1):
		var effect: Dictionary = _playing[index]
		effect.age += maxf(0.0, delta)
		if effect.age >= float(_motion.duration) or not _target(effect).is_finite():
			_playing.remove_at(index)
			finished.emit(effect.uid)
	set_process(is_playing())
	queue_redraw()


func _pose(effect: Dictionary) -> Dictionary:
	var time: float = effect.age
	var first := _sample("position", 0.0)
	var arrival := _sample("position", float(_motion.flight_end))
	var point := _sample("position", time)
	var target := _target(effect)
	var factor := get_viewport_rect().size.y / float(_motion.comp.height)
	var progress := clampf(inverse_lerp(float(first[0]), float(arrival[0]), float(point[0])), 0.0, 1.0)
	# All deployed cards exit toward the same HUD anchor, independent of their map cell.
	# Keep the authored flight and full turn, then physically throw the card offscreen.
	var center := Vector2(effect.source).lerp(target, progress)
	var throw_start := float(_motion.fade_start)
	var windup := smoothstep(throw_start - THROW_WINDUP, throw_start, time)
	var throw_progress := clampf(inverse_lerp(throw_start, float(_motion.duration), time), 0.0, 1.0)
	var roll := float(effect.rotation) * (1.0-progress)
	if windup > 0.0:
		# Pull left and lean back briefly, then accelerate right along a shallow ballistic arc.
		var distance := maxf(560.0*factor,
			get_viewport_rect().size.x-target.x + Vector2(effect.extent).length()*0.6 + 100.0*factor)
		center += Vector2(-18.0,-5.0)*factor*windup
		center += Vector2(distance*throw_progress*throw_progress,
			(-145.0*throw_progress+205.0*throw_progress*throw_progress)*factor)
		roll += deg_to_rad(-10.0*windup + 92.0*pow(throw_progress,1.2))
	# Retain the card's readable size and opacity until it has passed the screen edge.
	var scale_keys := _sample("scale", minf(time, throw_start))
	var initial_scale := _sample("scale", 0.0)
	var extent: Vector2 = effect.extent * Vector2(scale_keys[0]/initial_scale[0], scale_keys[1]/initial_scale[1])
	var rotation3 := _sample("rot3d", time)
	var rotation2 := _sample("rotation", time)
	# ae_builder: Sprite3D rotation=(-rx,-ry,-rz), pixel_size=1, centered=false.
	var basis := Basis.from_euler(Vector3(-deg_to_rad(rotation3[0]), -deg_to_rad(rotation3[1]), -deg_to_rad(rotation2[0])))
	var zoom := float(_motion.camera.zoom) * factor
	var z := -float(_sample("posZ", time)[0]) * factor
	var corners := PackedVector2Array()
	var anchor := Vector2(_motion.asset.anchor[0]/_motion.asset.width, _motion.asset.anchor[1]/_motion.asset.height)
	for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
		var local: Vector2 = (uv - anchor) * extent
		var world := basis * Vector3(local.x, -local.y, 0.0)
		var perspective := zoom / maxf(1.0, zoom-z-world.z)
		var projected := Vector2(world.x, -world.y) * perspective
		projected = projected.rotated(roll)
		corners.append(center + projected)
	var alpha := float(_sample("alpha", minf(time, throw_start))[0])
	alpha *= lerpf(float(effect.alpha), 1.0, smoothstep(0.0, 0.08, time))
	return {"center": center, "corners": corners, "alpha": alpha, "extent": extent,
		"yaw": float(rotation3[1]), "target": target, "roll": roll}


func _draw() -> void:
	for effect in _playing:
		if not _target(effect).is_finite():
			continue
		var pose := _pose(effect)
		if float(effect.age) > float(_motion.fade_start)+0.05:
			# Short, faint trailing silhouettes sell the fast release without fading the card itself.
			for delay in [0.024,0.012]:
				var trail := _pose(effect.merged({"age":float(effect.age)-delay},true))
				_draw_pose(trail, effect.texture, 0.06 if delay>0.02 else 0.12)
		_draw_pose(pose, effect.texture)


func _draw_pose(pose: Dictionary, texture: Texture2D, opacity: float = 1.0) -> void:
	# Side-on poses have no area; don't submit degenerate polygons to the renderer.
	if absf(cos(deg_to_rad(pose.yaw))) < 0.003:
		return
	draw_polygon(pose.corners, PackedColorArray([Color(1,1,1,float(pose.alpha)*opacity)]),
		PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]), texture)
