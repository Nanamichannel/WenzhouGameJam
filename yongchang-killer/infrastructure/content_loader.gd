class_name ContentLoader
extends RefCounted

## 唯一允许直接读取内容文件的地方。domain 层不直接碰 FileAccess。
## 返回结构统一为 {ok, data, error}，调用方负责汇总错误，不在这里打印。

static func read_json(path: String) -> Dictionary:
	var result := {"ok": false, "data": {}, "error": ""}

	if not FileAccess.file_exists(path):
		result.error = "文件不存在: %s" % path
		return result

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		result.error = "无法打开 %s（错误码 %d）" % [path, FileAccess.get_open_error()]
		return result

	var text := file.get_as_text()
	file.close()

	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		result.error = "%s:%d: %s" % [path, json.get_error_line(), json.get_error_message()]
		return result

	if not (json.data is Dictionary):
		result.error = "%s: 顶层必须是 JSON 对象" % path
		return result

	result.ok = true
	result.data = json.data
	return result


static func list_json(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(".json"):
			out.append(file_name)
	out.sort()
	return out
