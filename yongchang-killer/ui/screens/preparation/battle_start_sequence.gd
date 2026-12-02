extends TextureRect

signal finished

const PATH := "res://Cailiao/UI/开始页面/进入地图/进入地图_%05d.png"
const FRAMES := 75
const FPS := 30.0
const LOOKAHEAD := 8
const EARLY_FRAME_OPACITY := {4: 0.82, 5: 0.72, 6: 0.72, 7: 0.82}
const KEY_SHADER = preload("res://ui/screens/preparation/battle_start_sequence.gdshader")

var _age := 0.0
var _frame := 0
var _pending := {}
var playing := false


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var key := ShaderMaterial.new()
	key.shader = KEY_SHADER
	material = key
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)
	_prefetch(0)


func play() -> void:
	if playing:
		return
	_age = 0.0
	_frame = 0
	(material as ShaderMaterial).set_shader_parameter("frame_opacity", 1.0)
	texture = ResourceLoader.load_threaded_get(PATH % 0) as Texture2D if _pending.has(0) else load(PATH % 0) as Texture2D
	_pending.erase(0)
	playing = true
	show()
	set_process(true)
	_prefetch(1)


func _prefetch(first: int) -> void:
	for frame in range(first, mini(first + LOOKAHEAD, FRAMES)):
		if not _pending.has(frame):
			ResourceLoader.load_threaded_request(PATH % frame)
			_pending[frame] = true


func _process(delta: float) -> void:
	if not playing:
		return
	_age += delta
	var next := int(floor(_age * FPS + 0.00001))
	if next >= FRAMES:
		playing = false
		set_process(false)
		hide()
		texture = null
		finished.emit()
		return
	if next <= _frame:
		return
	# Consume every requested frame so the streaming cache stays bounded.
	_prefetch(_frame + 1)
	for frame in range(_frame + 1, next + 1):
		if not _pending.has(frame):
			ResourceLoader.load_threaded_request(PATH % frame)
			_pending[frame] = true
		if ResourceLoader.load_threaded_get_status(PATH % frame) != ResourceLoader.THREAD_LOAD_LOADED:
			_age = float(_frame) / FPS
			return
		texture = ResourceLoader.load_threaded_get(PATH % frame) as Texture2D
		_pending.erase(frame)
		_frame = frame
		(material as ShaderMaterial).set_shader_parameter("frame_opacity", EARLY_FRAME_OPACITY.get(frame, 1.0))
	_prefetch(_frame + 1)
