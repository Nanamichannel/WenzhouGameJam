class_name RunReport
extends RefCounted

const RuntimePathsScript = preload("res://infrastructure/runtime_paths.gd")

## 把一局指标写到测试包的“记录/运行报告”目录，便于直接回收。


static func save(metrics: Dictionary) -> String:
	var dir := RuntimePathsScript.reports_dir()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "%s/run_%s_%d.json" % [dir, stamp, int(Time.get_unix_time_from_system())]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(metrics, "  "))
	file.close()
	return path
