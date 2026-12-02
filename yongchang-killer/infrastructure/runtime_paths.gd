class_name RuntimePaths
extends RefCounted


static func data_root() -> String:
	if not OS.has_feature("editor") or OS.has_feature("standalone_test"):
		return OS.get_executable_path().get_base_dir()
	return ProjectSettings.globalize_path("res://").path_join("../build/dev_data").simplify_path()


static func records_dir() -> String:
	return _ensure(data_root().path_join("记录"))


static func backups_dir() -> String:
	return _ensure(records_dir().path_join("数值备份"))


static func reports_dir() -> String:
	return _ensure(records_dir().path_join("运行报告"))


static func logs_dir() -> String:
	return _ensure(data_root().path_join("日志"))


static func _ensure(path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path)
	return path
