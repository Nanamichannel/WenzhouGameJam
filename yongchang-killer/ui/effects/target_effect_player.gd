extends Control

## Shared screen-space sequence player. Targets may follow a board's perspective.
const MANIFEST := "res://ui/art/target_effects/manifest.json"
static var _definitions: Dictionary = {}
static var _textures: Dictionary = {}
var _playing: Array[Dictionary] = []
var time_source: Callable


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_load_assets()
	set_process(false)


static func _load_assets() -> void:
	if not _definitions.is_empty():
		return
	_definitions = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	for kind in _definitions:
		_textures[kind] = load(_definitions[kind].atlas)


func play_at(kind: StringName, point: Vector2) -> void:
	play_follow(kind, func(): return point)


func play_on_cell(kind: StringName, board: Control, cell: Vector2i) -> void:
	var reference: WeakRef = weakref(board)
	play_follow(kind, func():
		var live = reference.get_ref()
		if live == null:
			return Vector2.INF
		var screen: Vector2 = live.get_global_transform_with_canvas() * live.cell_center(cell)
		return get_global_transform_with_canvas().affine_inverse() * screen)


func play_follow(kind: StringName, target: Callable) -> void:
	_load_assets()
	if not _definitions.has(str(kind)):
		return
	_playing.append({"kind": str(kind), "target": target, "age": 0.0})
	set_process(true)
	queue_redraw()


func clear() -> void:
	_playing.clear()
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	var speed := float(time_source.call()) if time_source.is_valid() else 1.0
	for index in range(_playing.size() - 1, -1, -1):
		var effect: Dictionary = _playing[index]
		effect.age += delta * speed
		var definition: Dictionary = _definitions[effect.kind]
		if effect.age * float(definition.fps) >= definition.frames.size():
			_playing.remove_at(index)
	set_process(not _playing.is_empty())
	queue_redraw()


func _draw() -> void:
	var factor := get_viewport_rect().size.y / 720.0
	for effect in _playing:
		var target: Vector2 = effect.target.call()
		if not target.is_finite():
			continue
		var definition: Dictionary = _definitions[effect.kind]
		var index := mini(int(effect.age * float(definition.fps)), definition.frames.size() - 1)
		var frame: Array = definition.frames[index]
		var atlas: Texture2D = _textures[effect.kind]
		var anchor := Vector2(definition.anchor[0], definition.anchor[1])
		var offset := Vector2(frame[4], frame[5]) - anchor
		var extent := Vector2(frame[2], frame[3])
		var rect := Rect2(target + offset * factor, extent * factor)
		if effect.kind == "tower":
			var extra_drop := maxf(0.0, target.y - anchor.y * factor + 80.0)
			rect.position.y -= extra_drop * (1.0 - smoothstep(0.0, 10.0, float(index)))
		var region := Rect2(frame[0], frame[1], frame[2], frame[3])
		# Extend the original top scanline, so the streak reaches offscreen at every landing.
		if effect.kind == "deploy" and int(frame[5]) == 0 and rect.position.y > -8.0:
			var top := Rect2(rect.position.x, -8.0, rect.size.x, rect.position.y + 8.0)
			draw_texture_rect_region(atlas, top, Rect2(region.position, Vector2(region.size.x, 1.0)))
		draw_texture_rect_region(atlas, rect, region)
