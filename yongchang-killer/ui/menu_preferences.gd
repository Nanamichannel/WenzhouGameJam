extends RefCounted

const FILE := "user://menu_preferences.cfg"
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const DEFAULT_RESOLUTION := Vector2i(1920, 1080)


static func load_saved() -> Dictionary:
	var config := ConfigFile.new()
	config.load(FILE)
	var resolution: Variant = config.get_value("display", "resolution", DEFAULT_RESOLUTION)
	if resolution not in RESOLUTIONS:
		resolution = DEFAULT_RESOLUTION
	var volume: Variant = config.get_value("audio", "master_volume", 100)
	if not (volume is int or volume is float) or not is_finite(float(volume)):
		volume = 100
	return {"resolution": resolution, "master_volume": clampi(roundi(volume), 0, 100)}


static func save(values: Dictionary) -> Error:
	var config := ConfigFile.new()
	config.set_value("display", "resolution", values.resolution)
	config.set_value("audio", "master_volume", values.master_volume)
	return config.save(FILE)


static func apply_saved(window: Window) -> void:
	if not FileAccess.file_exists(FILE):
		return
	var values := load_saved()
	apply_resolution(window, values.resolution)
	apply_volume(values.master_volume)


static func apply_resolution(window: Window, resolution: Vector2i) -> void:
	if window.mode != Window.MODE_WINDOWED:
		window.mode = Window.MODE_WINDOWED
	window.size = resolution
	if DisplayServer.get_name() != "headless":
		var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
		window.position = usable.position + (usable.size - resolution).max(Vector2i.ZERO) / 2


static func apply_volume(percent: int) -> void:
	var master := AudioServer.get_bus_index("Master")
	if master < 0:
		return
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(0.0001, percent / 100.0)))
	AudioServer.set_bus_mute(master, percent == 0)
