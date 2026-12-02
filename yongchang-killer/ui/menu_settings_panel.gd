extends Control

const Preferences = preload("res://ui/menu_preferences.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MotionPanel = preload("res://ui/screens/preparation/motion_panel.gd")
const Table = preload("res://ui/battle_table.gd")
const MapStyleSwitch = preload("res://ui/map_style_switch.gd")
const KNOB_ART = preload("res://Cailiao/UI/开始页面/旋钮.png")
const KNOB_REGION := Rect2(0, 56, 56, 56)
const RESOLUTION_AREAS := [
	[Vector2i(1920, 1080), Rect2(382, 345, 211, 64)],
	[Vector2i(1600, 900), Rect2(599, 345, 201, 64)],
	# The third hand-lettered label is decorative. Keep the existing compact 16:9 preset here.
	[Vector2i(1280, 720), Rect2(809, 350, 189, 58)],
]
const VOLUME_TRACK := [
	Vector2(450, 457), Vector2(512, 452), Vector2(600, 446), Vector2(640, 447),
	Vector2(735, 454), Vector2(830, 460), Vector2(885, 460), Vector2(988, 457),
]

var _options: Control
var _effects: ScrollContainer
var _motion: MotionPanel
var _resolution_buttons: Array[Button] = []
var _volume: HSlider
var _knob: TextureRect
var _map_style: CheckButton
var _save_timer: Timer
var _values := {}
var _dirty := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Table.theme_for_table()
	theme.default_font_size = 22
	_build_options()
	_build_effects()
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.25
	_save_timer.timeout.connect(flush)
	add_child(_save_timer)
	hide_pages()


func open() -> void:
	_values = Preferences.load_saved()
	_volume.set_value_no_signal(_values.master_volume)
	_position_knob(_volume.value)
	_motion.set_values(Motion.load_saved())
	_effects.scroll_vertical = 0


func show_page(page: StringName, art_transform: Transform2D, content: Rect2) -> void:
	hide_pages()
	if page == &"settings":
		_options.position = art_transform.origin
		_options.scale = art_transform.get_scale()
		_options.show()
	elif page == &"effects":
		var origin := art_transform * content.position
		var end := art_transform * content.end
		_effects.position = origin
		_effects.size = Vector2(end.x - origin.x, minf(605.0, end.y - origin.y))
		_effects.show()


func volume_knob_rect() -> Rect2:
	return _knob.get_rect()


func hide_pages() -> void:
	_options.hide()
	_effects.hide()


func flush() -> void:
	if not _dirty:
		return
	_save_timer.stop()
	var result := Preferences.save(_values)
	_dirty = result != OK
	if _dirty:
		push_warning("保存分辨率和总音量失败（%d）" % result)


func _exit_tree() -> void:
	if _dirty:
		Preferences.save(_values)


func _build_options() -> void:
	_options = Control.new()
	_options.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_options)

	for option in RESOLUTION_AREAS:
		var resolution: Vector2i = option[0]
		var bounds: Rect2 = option[1]
		var button := Button.new()
		button.accessibility_name = "%d × %d" % [resolution.x, resolution.y]
		button.self_modulate.a = 0.0
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pressed.connect(_resolution_changed.bind(resolution))
		_options.add_child(button)
		button.position = bounds.position
		button.size = bounds.size
		_resolution_buttons.append(button)

	var heart := AtlasTexture.new()
	heart.atlas = KNOB_ART
	heart.region = KNOB_REGION
	_volume = HSlider.new()
	for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
		_volume.add_theme_icon_override(state, heart)
	_volume.accessibility_name = "总音量"
	_volume.self_modulate.a = 0.0
	_volume.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_volume.step = 1.0
	_volume.value_changed.connect(_volume_changed)
	_volume.drag_ended.connect(func(_changed: bool): flush())
	_options.add_child(_volume)
	var first: Vector2 = VOLUME_TRACK.front()
	var last: Vector2 = VOLUME_TRACK.back()
	var margin := _volume.get_theme_icon("grabber").get_width() / 2.0
	_volume.position = Vector2(first.x - margin, 416.0)
	_volume.size = Vector2(last.x - first.x + 2.0 * margin, 76.0)

	_knob = TextureRect.new()
	_knob.texture = heart
	_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_knob.size = heart.get_size()
	_options.add_child(_knob)

	_map_style = MapStyleSwitch.new()
	_map_style.position = Vector2(710, 555)
	_map_style.custom_minimum_size = Vector2(270, 60)
	_map_style.add_theme_font_size_override("font_size", 28)
	_options.add_child(_map_style)


func _build_effects() -> void:
	_effects = ScrollContainer.new()
	_effects.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_effects)
	_motion = MotionPanel.new()
	_motion.embedded = true
	_motion.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effects.add_child(_motion)


func _resolution_changed(resolution: Vector2i) -> void:
	_values.resolution = resolution
	Preferences.apply_resolution(get_window(), resolution)
	_dirty = true
	flush()


func _volume_changed(value: float) -> void:
	_values.master_volume = roundi(value)
	_position_knob(value)
	Preferences.apply_volume(_values.master_volume)
	_dirty = true
	_save_timer.start()


func _position_knob(value: float) -> void:
	var start: Vector2 = VOLUME_TRACK.front()
	var end: Vector2 = VOLUME_TRACK.back()
	var x := lerpf(start.x, end.x, clampf(value / 100.0, 0.0, 1.0))
	for index in range(1, VOLUME_TRACK.size()):
		var before: Vector2 = VOLUME_TRACK[index - 1]
		var after: Vector2 = VOLUME_TRACK[index]
		if x <= after.x:
			var y := lerpf(before.y, after.y, inverse_lerp(before.x, after.x, x))
			_knob.position = Vector2(x, y) - _knob.size * 0.5
			return
