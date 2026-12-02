extends RefCounted

const Tuning = preload("res://domain/run/tuning_parameters.gd")
const SHEET := "技能参数"
const HEADERS := ["人物ID", "人物名称", "技能分类", "参数名称", "数值", "单位", "参数路径", "说明"]
const FIRST_ROW := 5


static func read(sheet: Dictionary) -> Dictionary:
	var cells: Dictionary = sheet.get("cells", {})
	for index in HEADERS.size():
		if str(cells.get(char(65 + index) + "4", "")) != HEADERS[index]:
			return {"ok": false, "error": "技能参数第4行表头与模板不符：%s" % HEADERS[index]}
	var last_row := 4
	for address in cells:
		last_row = maxi(last_row, _row(str(address)))
	var values := {}
	var rows := {}
	for row in range(FIRST_ROW, last_row + 1):
		var id := str(cells.get("A%d" % row, "")).strip_edges()
		var path := str(cells.get("G%d" % row, "")).strip_edges()
		var value = cells.get("E%d" % row)
		if id.is_empty() and path.is_empty() and value == null:
			continue
		if id.is_empty() or path.is_empty() or not (path == "mergeRequired"
				or path.begins_with("skill/") or path.begins_with("battlePassive/") or path.begins_with("abilities/")):
			return _error(row, "人物ID或参数路径无效")
		var key := id + "|" + path
		if rows.has(key):
			return _error(row, "重复的技能参数：%s %s" % [id, path])
		rows[key] = row
		if value == null or str(value).strip_edges().is_empty():
			continue
		if not Tuning.valid_number(path, value):
			return _error(row, "数值无效：%s %s" % [id, path])
		if not values.has(id):
			values[id] = {}
		values[id][path] = value
	return {"ok": true, "error": "", "values": values, "rows": rows}


static func patches(sheet: Dictionary, edits: Dictionary) -> Dictionary:
	var parsed := read(sheet)
	if not parsed.ok:
		return parsed
	var changes := {}
	for id in edits:
		for path in edits[id]:
			var key := str(id) + "|" + str(path)
			if not parsed.rows.has(key):
				return {"ok": false, "error": "技能参数表找不到 %s %s，请使用完整技能参数表" % [id, path]}
			if not Tuning.valid_number(str(path), edits[id][path]):
				return {"ok": false, "error": "技能参数数值无效：%s %s" % [id, path]}
			changes["E%d" % int(parsed.rows[key])] = edits[id][path]
	return {"ok": true, "error": "", "patches": changes}


static func _row(address: String) -> int:
	var number := ""
	for character in address:
		if character >= "0" and character <= "9":
			number += character
	return number.to_int()


static func _error(row: int, message: String) -> Dictionary:
	return {"ok": false, "error": "技能参数第%d行：%s" % [row, message]}
