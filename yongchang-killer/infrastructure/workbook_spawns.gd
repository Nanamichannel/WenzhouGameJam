extends RefCounted

const ENEMIES := {"肉盾": "TANK", "刺客": "ASSASSIN", "射手": "ARCHER", "战士": "WARRIOR", "辅助": "SUPPORT"}
const ORDINALS := ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
const GROUP_COLUMNS := [1, 5, 9, 13]
const COLUMNS := "ABCDEFGHIJKLMNOPQ"
const BOSS_HEADER := "Boss 出怪"
const BOSS_ID := "BOSS"
const ENTRY_PATTERN := "(?i)^(\\d+(?:\\.\\d+)?)(?:\\s*[/／]\\s*|\\s+)([一二三四五六]|R[1-6])\\s*(\\d+)(?:\\s+(\\d+(?:\\.\\d+)?))?$"


static func slot_limit(group: int) -> int:
	return 16 if group == 0 else 4


static func read_group(cells: Dictionary, battle: int, group: int) -> Dictionary:
	var header := 13 + (battle - 1) * 6
	if not _has_layout(cells, battle, group):
		return {"rows": [], "present": false, "error": ""}
	if group == 0 and cells.get("B%d" % header) != BOSS_HEADER:
		return {"rows": [], "present": false, "error": ""}
	var pattern := RegEx.create_from_string(ENTRY_PATTERN)
	var rows: Array[Dictionary] = []
	if group == 0:
		var boss := _read_entry(pattern, cells, "C%d" % header, battle, group, BOSS_ID)
		if not boss.has("enemyId") or int(boss.count) != 1:
			return {"rows": [], "present": false, "error": "Sheet1!C%d 需要一条数量为 1 的 Boss 出怪指令" % header}
		rows.append(boss)
	var start: int = GROUP_COLUMNS[group - 1] if group > 0 else 1
	for offset in range(1, 6):
		var row_number := header + offset
		var enemy_id: String = ENEMIES[cells["A%d" % row_number]]
		for column in range(start, start + slot_limit(group)):
			var coordinate := "%s%d" % [COLUMNS[column], row_number]
			var row := _read_entry(pattern, cells, coordinate, battle, group, enemy_id)
			if row.has("error"):
				return {"rows": [], "present": false, "error": row.error}
			if not row.is_empty():
				rows.append(row)
	if rows.is_empty():
		return {"rows": [], "present": false, "error": "Sheet1 第 %d 关第 %d 组至少需要一条出怪指令" % [battle, group]}
	return {"rows": rows, "present": true, "error": ""}


static func patches_for_group(cells: Dictionary, battle: int, group: int, rows: Array) -> Dictionary:
	if not _has_layout(cells, battle, group):
		return {"error": "Sheet1 缺少第 %d 关的候选组或敌人行，请使用数值测试包中的工作簿" % battle}
	var header := 13 + (battle - 1) * 6
	var by_enemy := {}
	for row in rows:
		var enemy_id := str(row.enemyId)
		if enemy_id not in ENEMIES.values() and (group != 0 or enemy_id != BOSS_ID):
			return {"error": "Sheet1 没有 %s 的出怪位置" % enemy_id}
		if not by_enemy.has(enemy_id):
			by_enemy[enemy_id] = []
		by_enemy[enemy_id].append(row)
	var patches := {}
	if group == 0:
		if by_enemy.get(BOSS_ID, []).size() != 1:
			return {"error": "第九关需要一条 Boss 出怪指令"}
		if not cells.get("B%d" % header, "") in ["", BOSS_HEADER] \
				or (cells.has("C%d" % header) and cells.get("B%d" % header) != BOSS_HEADER):
			return {"error": "Sheet1 第九关的 Boss 出怪单元格已有其他内容"}
		var boss_entry := _format_entry(by_enemy[BOSS_ID][0])
		if cells.get("B%d" % header) != BOSS_HEADER:
			patches["B%d" % header] = BOSS_HEADER
		if cells.get("C%d" % header) != boss_entry:
			patches["C%d" % header] = boss_entry
	var start: int = GROUP_COLUMNS[group - 1] if group > 0 else 1
	var limit := slot_limit(group)
	for offset in range(1, 6):
		var row_number := header + offset
		var enemy_label: String = cells["A%d" % row_number]
		var waves: Array = by_enemy.get(ENEMIES[enemy_label], [])
		if waves.size() > limit:
			return {"error": "%s在这一组最多填写 %d 条出怪指令" % [enemy_label, limit]}
		for index in range(limit):
			var coordinate := "%s%d" % [COLUMNS[start + index], row_number]
			var value = _format_entry(waves[index]) if index < waves.size() else null
			if cells.get(coordinate) != value:
				patches[coordinate] = value
	return {"patches": patches, "error": ""}


static func _has_layout(cells: Dictionary, battle: int, group: int) -> bool:
	var header := 13 + (battle - 1) * 6
	if battle < 1 or battle > 9 or group < 0 or group > GROUP_COLUMNS.size() \
			or (battle == 9) != (group == 0):
		return false
	if cells.get("A%d" % header) != "第%s关" % ORDINALS[battle]:
		return false
	if group > 0 and cells.get("%s%d" % [COLUMNS[GROUP_COLUMNS[group - 1]], header]) != "第%s组" % ORDINALS[group]:
		return false
	var found := {}
	for row_number in range(header + 1, header + 6):
		var label = cells.get("A%d" % row_number)
		if not ENEMIES.has(label) or found.has(label):
			return false
		found[label] = true
	return true


static func _read_entry(
	pattern: RegEx, cells: Dictionary, coordinate: String, battle: int, group: int, enemy_id: String
) -> Dictionary:
	var value := str(cells.get(coordinate, "")).strip_edges()
	if value.is_empty():
		return {}
	var entry := pattern.search(value)
	if entry == null:
		return {"error": "Sheet1!%s 应填写「时间/路线 数量 [间隔]」" % coordinate}
	var route := entry.get_string(2).to_upper()
	if route.length() == 1:
		route = "R%d" % ORDINALS.find(route)
	var time := entry.get_string(1).to_float()
	var count := entry.get_string(3).to_int()
	var interval := entry.get_string(4).to_float()
	if not is_finite(time) or not is_finite(interval) or count < 1 or count > 999:
		return {"error": "Sheet1!%s 的时间、数量或间隔超出范围" % coordinate}
	var row := {"battle": battle, "enemyId": enemy_id, "time": time, "count": count,
		"routeId": route, "interval": interval}
	if group > 0:
		row["group"] = group
	return row


static func _format_entry(row: Dictionary) -> String:
	var route: String = ORDINALS[str(row.routeId).substr(1).to_int()]
	var time := String.num(float(row.time), 6).trim_suffix(".0")
	var interval := String.num(float(row.interval), 6).trim_suffix(".0")
	return "%s/%s %d %s" % [time, route, int(row.count), interval]
