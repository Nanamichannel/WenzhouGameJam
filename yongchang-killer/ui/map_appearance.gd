extends RefCounted
## One saved map palette shared by settings, effects and active map views.

signal changed

const FILE := "user://map_appearance.cfg"
static var _shared: RefCounted
var light_mode := true
var storage_path := FILE


static func shared() -> RefCounted:
	if _shared == null:
		_shared = load("res://ui/map_appearance.gd").new()
		_shared.light_mode = load_saved()
	return _shared


static func load_saved(path: String = FILE) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	var value: Variant = config.get_value("map", "light_mode", true)
	return value if value is bool else true


static func save(enabled: bool, path: String = FILE) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("map", "light_mode", enabled)
	return config.save(path)


func set_light_mode(enabled: bool, persist: bool = true) -> Error:
	var result := save(enabled, storage_path) if persist else OK
	if light_mode != enabled:
		light_mode = enabled
		changed.emit()
	return result
