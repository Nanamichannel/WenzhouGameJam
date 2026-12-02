extends CheckButton

const Appearance = preload("res://ui/map_appearance.gd")


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	accessibility_name = "浅色地图"
	accessibility_description = "开启使用浅色地图，关闭使用深色地图；切换后自动保存。"
	Appearance.shared().changed.connect(_sync)
	toggled.connect(_on_toggled)
	_sync()


func _sync() -> void:
	var light: bool = Appearance.shared().light_mode
	set_pressed_no_signal(light)
	text = "地图：浅色" if light else "地图：深色"


func _on_toggled(enabled: bool) -> void:
	var result: Error = Appearance.shared().set_light_mode(enabled)
	if result != OK:
		push_warning("保存地图配色失败（%d）" % result)
