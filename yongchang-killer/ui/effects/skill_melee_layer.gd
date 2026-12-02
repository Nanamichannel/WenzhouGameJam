extends Control

const MANIFEST := "res://ui/art/melee_skills/manifest.json"
var effect_scale := 1.6
var playback_speed := 1.0
var board: Control
var clock
var sim
var _clips: Dictionary = {}
var _textures := {}
var _slashes: Array[Dictionary] = []

func _ready() -> void:
	set_meta("responsive_ui_scaled",true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clips = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	set_process(false)

func push(event: Dictionary) -> void:
	var asset := str(event.asset)
	if not _clips.has(asset):
		return
	if not _textures.has(asset):
		_textures[asset] = load(_clips[asset].atlas)
	_slashes.append({"asset":asset,"from":event.origin,"at":event.destination,
		"center_offset":Vector2.ZERO,
		"ordinary":bool(event.get("ordinary",false)),
		"target":int(event.get("to",0)),"age":maxf(0.0,sim.state.time-float(event.time))*playback_speed})
	set_process(true)
	queue_redraw()

func clear() -> void:
	_slashes.clear()
	set_process(false)
	queue_redraw()

func set_effect_options(size_multiplier: float, speed_multiplier: float) -> void:
	effect_scale = clampf(size_multiplier, 0.5, 4.0)
	playback_speed = clampf(speed_multiplier, 0.25, 4.0)
	queue_redraw()

func _process(delta: float) -> void:
	var speed: float = 0.0 if clock.paused else clock.speed
	if str(sim.state.result) != "":
		speed = 1.0
	for index in range(_slashes.size()-1,-1,-1):
		var slash: Dictionary = _slashes[index]
		slash.age += delta*speed*playback_speed
		var target = sim.state.get_unit(int(slash.target))
		if target != null and target.alive and slash.age < 0.15:
			slash.at = board.display_position(target)
			if board.has_method("effect_center"):
				var point: Vector2=board.effect_center(int(slash.target),board.world_to_art(slash.at))
				var screen: Vector2=board.get_global_transform_with_canvas()*point
				slash.center_offset=get_global_transform_with_canvas().affine_inverse()*screen-_point(slash.at)
		if slash.age >= (0.20 if slash.ordinary else float(_clips[slash.asset].duration)):
			_slashes.remove_at(index)
	set_process(not _slashes.is_empty())
	queue_redraw()

func _point(world: Vector2) -> Vector2:
	var screen: Vector2 = board.get_global_transform_with_canvas()*board.project_world(world)
	return get_global_transform_with_canvas().affine_inverse()*screen

func _draw() -> void:
	if board == null or sim == null:
		return
	for slash in _slashes:
		var clip: Dictionary = _clips[slash.asset]
		var age: float = slash.age
		var ordinary: bool=slash.ordinary
		var duration: float = 0.20 if ordinary else float(clip.duration)
		var target := _point(slash.at)+Vector2(slash.center_offset)
		var origin := _point(slash.from)
		var direction := target-origin
		var sample_time: float = maxf(0.0,float(clip.impact)-0.035)+age*1.3 if ordinary else age
		var frame := mini(int(sample_time*60.0),int(clip.frames)-1)
		var opacity := smoothstep(0.0,0.045,age)*(1.0-smoothstep(duration-0.12,duration,age))
		var scale := lerpf(0.86,1.0,smoothstep(0.0,0.10,age))
		var extent := (48.0 if ordinary else clampf(direction.length()*0.5,110.0,165.0))*scale*effect_scale
		var center := target
		draw_set_transform(center,direction.angle() if direction.length_squared()>0.1 else 0.0,Vector2.ONE*(extent/128.0))
		draw_texture_rect_region(_textures[slash.asset],Rect2(-64,-64,128,128),
			Rect2((frame%8)*128,(frame/8)*128,128,128),Color(0.88,0.88,0.88,opacity*0.82) if ordinary else Color(1,1,1,opacity))
		draw_set_transform(Vector2.ZERO)
