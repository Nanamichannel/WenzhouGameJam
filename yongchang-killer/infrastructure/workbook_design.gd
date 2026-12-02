class_name WorkbookDesign
extends RefCounted

const XlsxWorkbookScript = preload("res://infrastructure/xlsx_workbook.gd")
const WorkbookSpawns = preload("res://infrastructure/workbook_spawns.gd")
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")
const TuningParameters = preload("res://domain/run/tuning_parameters.gd")
const WorkbookSkills = preload("res://infrastructure/workbook_skills.gd")
const MUTATION_RATE_HEADER := "变异率（%）"
const STAGE_FIELDS := {
	"deploySlots": ["E", "部署位"], "mutationRate": ["P", MUTATION_RATE_HEADER],
	"enemyHpMultiplier": ["Q", "敌人生命倍率"], "enemyAtkMultiplier": ["R", "敌人攻击倍率"],
}
const SKILL_HEADER := "F3 技能参数"
const PACT_HEADER := "F3 盟约加成"
const CARD_RANGE_HEADER := "攻击范围（直径，格）"
const QUALITY_IDS := {"白": "white", "蓝": "blue", "金": "gold"}
const REQUIRED_SHEETS := [
	"关卡总表", "敌人数值", "Boss数值", "人物数值",
	"经济与概率", "盟约数值", "事件", "道具",
]


static func load_overlay(path: String, base: Dictionary) -> Dictionary:
	var read := XlsxWorkbookScript.read(path)
	if not read.ok:
		return {"ok": false, "error": read.error}
	var sheets: Dictionary = read.sheets
	for sheet_name in REQUIRED_SHEETS:
		if not sheets.has(sheet_name):
			return {"ok": false, "error": "XLSX 缺少工作表：%s" % sheet_name}

	var design := base.duplicate(true)
	design["generatedAt"] = Time.get_datetime_string_from_system(true)
	design["source"] = path.get_file()
	design["_liveWorkbook"] = true
	design["_spawnSheet"] = sheets.get("Sheet1", {}).get("cells", {})
	design["progression"] = _read_progression(sheets["关卡总表"])
	design["enemies"] = _read_enemies(sheets["敌人数值"])
	design["bosses"] = _read_bosses(sheets["Boss数值"])
	design["cards"] = _read_cards(sheets["人物数值"])
	design["economy"] = _read_economy(sheets["经济与概率"])
	design["pacts"] = _read_pacts(sheets["盟约数值"])
	design["events"] = _read_events(sheets["事件"])
	design["items"] = _read_items(sheets["道具"])
	design["_skillTuning"] = _read_parameter_column(sheets["人物数值"], 35, "T", SKILL_HEADER)
	if sheets.has(WorkbookSkills.SHEET):
		var skill_table := WorkbookSkills.read(sheets[WorkbookSkills.SHEET])
		if not skill_table.ok:
			return {"ok": false, "error": skill_table.error}
		for id in skill_table.values:
			if not design["_skillTuning"].has(id):
				design["_skillTuning"][id] = {}
			design["_skillTuning"][id].merge(skill_table.values[id], true)
	design["_pactTuning"] = _read_parameter_column(sheets["盟约数值"], 11, "I", PACT_HEADER)
	_apply_economy_card_defaults(design.cards, base, design.economy)
	var validation := _validate(design)
	if not validation.is_empty():
		return {"ok": false, "error": "；".join(validation)}
	return {"ok": true, "design": design, "error": ""}


static func save_battle_stats(
	path: String, edits: Array, backup_dir: String = "", spawn_change: Dictionary = {},
	expected_hash: String = "", parameters: Dictionary = {}
) -> Dictionary:
	var original_hash := FileAccess.get_sha256(path)
	if not expected_hash.is_empty() and expected_hash != original_hash:
		return _write_error("数值表已被其他程序修改，请重新打开游戏后再保存")
	var read := XlsxWorkbookScript.read(path)
	if not read.ok:
		return {"ok": false, "error": read.error, "patched_cells": 0, "backup": ""}
	if not read.sheets.has("人物数值") or not read.sheets.has("敌人数值"):
		return {
			"ok": false,
			"error": "数值表缺少人物数值或敌人数值工作表",
			"patched_cells": 0,
			"backup": "",
		}
	var card_rows := _id_rows(read.sheets["人物数值"], 4, 35)
	var enemy_rows := _id_rows(read.sheets["敌人数值"], 4, 11)
	var patches := {"人物数值": {}, "敌人数值": {}}
	if spawn_change.has("rows"):
		var spawn_patches := WorkbookSpawns.patches_for_group(
			read.sheets.get("Sheet1", {}).get("cells", {}), spawn_change.battle, spawn_change.group, spawn_change.rows
		)
		if not str(spawn_patches.error).is_empty():
			return _write_error(spawn_patches.error)
		patches["Sheet1"] = spawn_patches.patches
	var stage_patches := {}
	var stage_error := _stage_patches(read.sheets.get("关卡总表", {}), spawn_change, stage_patches)
	if not stage_error.is_empty():
		return _write_error(stage_error)
	if not stage_patches.is_empty():
		patches["关卡总表"] = stage_patches
	var rate_patches := {}
	var rate_error := _parameter_patches(
		read.sheets.get("盟约数值", {}), 11, ["I", PACT_HEADER], parameters.get("pacts", {}), rate_patches
	)
	if not rate_error.is_empty():
		return _write_error(rate_error)
	if not rate_patches.is_empty():
		patches["盟约数值"] = rate_patches
	if read.sheets.has(WorkbookSkills.SHEET):
		var skill_changes := WorkbookSkills.patches(read.sheets[WorkbookSkills.SHEET], parameters.get("skills", {}))
		if not skill_changes.ok:
			return _write_error(skill_changes.error)
		if not skill_changes.patches.is_empty():
			patches[WorkbookSkills.SHEET] = skill_changes.patches
	else:
		var skill_error := _parameter_patches(
			read.sheets["人物数值"], 35, ["T", SKILL_HEADER], parameters.get("skills", {}), patches["人物数值"]
		)
		if not skill_error.is_empty():
			return _write_error(skill_error)
	var range_error := _card_range_patches(
		read.sheets["人物数值"], card_rows, parameters.get("cardRanges", {}), patches["人物数值"]
	)
	if not range_error.is_empty():
		return _write_error(range_error)
	for raw_edit in edits:
		if not raw_edit is Dictionary:
			continue
		var edit: Dictionary = raw_edit
		var kind := str(edit.get("kind", ""))
		var id := str(edit.get("id", "")).strip_edges()
		if id == "":
			return _write_error("数值修改缺少人物或敌人 ID")
		match kind:
			"card":
				if not card_rows.has(id):
					return _write_error("人物数值表中找不到 %s" % id)
				var row := int(card_rows[id])
				for pair in [
					["E", "hp1"], ["F", "hp2"], ["G", "atk1"],
					["H", "atk2"], ["I", "interval"], ["J", "block"],
				]:
					var coordinate := "%s%d" % [str(pair[0]), row]
					patches["人物数值"][coordinate] = float(edit.get(pair[1], 0.0))
			"enemy":
				if not enemy_rows.has(id):
					return _write_error("敌人数值表中找不到 %s" % id)
				var row := int(enemy_rows[id])
				for pair in [["D", "hp"], ["F", "atk"], ["H", "speed"], ["I", "interval"]]:
					var coordinate := "%s%d" % [str(pair[0]), row]
					patches["敌人数值"][coordinate] = float(edit.get(pair[1], 0.0))
			_:
				return _write_error("未知数值类型：%s" % kind)
	if patches.values().all(func(sheet): return sheet.is_empty()):
		return _write_error("当前面板没有可写入的修改")
	return XlsxWorkbookScript.patch_cells(path, patches, backup_dir, original_hash)


static func _stage_patches(sheet: Dictionary, change: Dictionary, patches: Dictionary) -> String:
	for key in STAGE_FIELDS:
		if not change.has(key):
			continue
		var battle := int(change.get("battle", 0))
		var row := battle + 3
		var value = change[key]
		var column: String = STAGE_FIELDS[key][0]
		var header: String = STAGE_FIELDS[key][1]
		var heading := _text(_cell(sheet, column + "3"))
		var cell := "%s%d" % [column, row]
		if battle not in range(1, 10) or _int(_cell(sheet, "A%d" % row)) != battle \
				or heading not in ["", header] or (heading.is_empty() and _cell(sheet, cell) != null):
			return "关卡总表的「%s」位置与模板不一致" % header
		if not TuningParameters.valid_number(key, value) or (key == "mutationRate" and not MutationPlan.valid_rate(value)):
			return "关卡总表的「%s」数值无效" % header
		patches[cell] = value
		if heading.is_empty():
			patches[column + "3"] = header
	return ""


static func _read_parameter_column(sheet: Dictionary, last_row: int, column: String, header: String) -> Dictionary:
	var found := {}
	if _text(_cell(sheet, column + "3")) != header:
		return found
	var rows := _id_rows(sheet, 4, last_row)
	for id in rows:
		var value := _text(_cell(sheet, "%s%d" % [column, rows[id]]))
		if not value.is_empty():
			var decoded = JSON.parse_string(value)
			if decoded is Dictionary:
				found[id] = decoded
	return found


static func _parameter_patches(sheet: Dictionary, last_row: int, spec: Array, edits: Dictionary, patches: Dictionary) -> String:
	if edits.is_empty():
		return ""
	var column: String = spec[0]
	var header: String = spec[1]
	var heading := _text(_cell(sheet, column + "3"))
	if heading not in ["", header]:
		return "工作簿中「%s」的列已被占用" % header
	var rows := _id_rows(sheet, 4, last_row)
	for id in edits:
		if not rows.has(id):
			return "工作簿「%s」找不到 %s" % [header, id]
		var cell := "%s%d" % [column, rows[id]]
		var raw := _text(_cell(sheet, cell))
		var existing = {} if raw.is_empty() else JSON.parse_string(raw)
		if not existing is Dictionary or (not raw.is_empty() and heading.is_empty()):
			return "工作簿的 %s 已有其他内容" % cell
		for key in edits[id]:
			if not TuningParameters.valid_number(key, edits[id][key]):
				return "%s 的「%s」数值无效" % [id, TuningParameters.label_for(key)]
		existing.merge(edits[id], true)
		patches[cell] = JSON.stringify(existing, "", true, true)
	if heading.is_empty():
		patches[column + "3"] = header
	return ""


static func _card_range_patches(
	sheet: Dictionary, rows: Dictionary, edits: Dictionary, patches: Dictionary
) -> String:
	if edits.is_empty():
		return ""
	var heading := _text(_cell(sheet, "W3"))
	if heading not in ["", CARD_RANGE_HEADER]:
		return "人物数值中「%s」的列已被占用" % CARD_RANGE_HEADER
	if heading.is_empty() and _cell(sheet, "W3") != null:
		return "人物数值的 W3 已有其他内容"
	for id in edits:
		if not rows.has(id):
			return "人物数值表中找不到 %s" % id
		var value = edits[id]
		if not TuningParameters.valid_number("rangeDiameter", value):
			return "%s 的攻击范围必须是非负数值" % id
		patches["W%d" % int(rows[id])] = value
	if heading.is_empty():
		patches["W3"] = CARD_RANGE_HEADER
	return ""


static func _id_rows(sheet: Dictionary, first_row: int, last_row: int) -> Dictionary:
	var rows := {}
	for row_number in range(first_row, last_row + 1):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id != "":
			rows[id] = row_number
	return rows


static func _write_error(message: String) -> Dictionary:
	return {"ok": false, "error": message, "patched_cells": 0, "backup": ""}


static func _validate(design: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var expected := {
		"progression": 9, "cards": 32, "enemies": 8, "bosses": 3,
		"pacts": 8, "events": 8, "items": 6,
	}
	for key in expected:
		var rows = design.get(key, [])
		if not rows is Array or rows.size() != expected[key]:
			errors.append("%s 应为 %d 行，实际 %d 行" % [key, expected[key], rows.size() if rows is Array else -1])
	for row in design.get("progression", []):
		if row.has("mutationRate") and not MutationPlan.valid_rate(row.mutationRate):
			errors.append("关卡总表第 %d 关的变异率须为 0–100" % int(row.battle))
		for key in ["deploySlots", "enemyHpMultiplier", "enemyAtkMultiplier"]:
			if row.has(key) and not TuningParameters.valid_number(key, row[key]):
				errors.append("关卡总表第 %d 关的「%s」数值无效" % [int(row.battle), STAGE_FIELDS[key][1]])
	for card in design.get("cards", []):
		if card is Dictionary and str(card.get("qualityId", "")) not in ["white", "blue", "gold"]:
			errors.append("人物 %s 的品质无法识别" % str(card.get("id", "")))
		if card is Dictionary and card.has("rangeDiameter") \
				and not TuningParameters.valid_number("rangeDiameter", card.rangeDiameter):
			errors.append("人物 %s 的攻击范围必须是非负数值" % str(card.get("id", "")))
	var economy: Dictionary = design.get("economy", {}) if design.get("economy", {}) is Dictionary else {}
	for row in economy.get("qualityWeights", []):
		if row is Dictionary and int(row.get("total", 0)) != 100:
			errors.append("品质权重“%s”合计 %d，应为 100" % [str(row.get("afterWins", "")), int(row.get("total", 0))])
	return errors


static func _apply_economy_card_defaults(cards: Array, base: Dictionary, economy: Dictionary) -> void:
	var live_prices := _quality_price_map(economy.get("prices", []))
	var base_economy: Dictionary = base.get("economy", {}) if base.get("economy", {}) is Dictionary else {}
	var base_prices := _quality_price_map(base_economy.get("prices", []))
	var live_actions: Dictionary = economy.get("actionCosts", {}) if economy.get("actionCosts", {}) is Dictionary else {}
	var base_actions: Dictionary = base_economy.get("actionCosts", {}) if base_economy.get("actionCosts", {}) is Dictionary else {}
	var base_cards := {}
	for row in base.get("cards", []):
		if row is Dictionary:
			base_cards[str(row.get("id", ""))] = row

	for card in cards:
		if not card is Dictionary:
			continue
		var old: Dictionary = base_cards.get(str(card.get("id", "")), {})
		var quality_id := str(card.get("qualityId", ""))
		var live_price: Dictionary = live_prices.get(quality_id, {})
		var old_price: Dictionary = base_prices.get(quality_id, {})
		for pair in [
			["priceThree", "buyThree"], ["priceSingle", "singleBase"],
			["sellFull", "sellFull"], ["sellZero", "sellZero"],
		]:
			if live_price.is_empty() or old_price.is_empty():
				continue
			_choose_specific_or_generic(card, old, pair[0], live_price, old_price, pair[1])
		var deploy_label: String = {"white": "部署白卡", "blue": "部署蓝卡", "gold": "部署金卡"}.get(quality_id, "")
		var merge_label: String = {"white": "合成白卡", "blue": "合成蓝卡", "gold": "合成金卡"}.get(quality_id, "")
		_choose_action_cost(card, old, "deployCost", live_actions, base_actions, deploy_label)
		_choose_action_cost(card, old, "mergeCost", live_actions, base_actions, merge_label)


static func _quality_price_map(rows: Variant) -> Dictionary:
	var out := {}
	if rows is Array:
		for row in rows:
			if row is Dictionary:
				out[str(row.get("qualityId", ""))] = row
	return out


static func _choose_specific_or_generic(
	card: Dictionary, old_card: Dictionary, card_key: String,
	live_values: Dictionary, old_values: Dictionary, shared_key: String
) -> void:
	var live_specific := _int(card.get(card_key))
	var old_specific := _int(old_card.get(card_key))
	var live_generic := _int(live_values.get(shared_key))
	var old_generic := _int(old_values.get(shared_key))
	if live_specific == old_specific and live_generic != old_generic:
		card[card_key] = live_generic


static func _choose_action_cost(
	card: Dictionary, old_card: Dictionary, card_key: String,
	live_actions: Dictionary, old_actions: Dictionary, label: String
) -> void:
	if label == "":
		return
	var live_specific := _int(card.get(card_key))
	var old_specific := _int(old_card.get(card_key))
	var live_generic := _int(live_actions.get(label, 0))
	var old_generic := _int(old_actions.get(label, 0))
	if live_specific == old_specific and live_generic != old_generic:
		card[card_key] = live_generic


static func _read_progression(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 13):
		var row := {
			"battle": _int(_cell(sheet, "A%d" % row_number)),
			"nodeType": _text(_cell(sheet, "B%d" % row_number)),
		}
		if int(row.battle) < 1:
			continue
		var node_type := str(row.nodeType)
		row["nodeTypeId"] = "boss" if node_type == "Boss" else "battle"
		row["drawTarget"] = _int(_cell(sheet, "C%d" % row_number))
		row["actionPoints"] = _int(_cell(sheet, "D%d" % row_number))
		row["deploySlots"] = _int(_cell(sheet, "E%d" % row_number))
		row["shop"] = _bool(_cell(sheet, "F%d" % row_number))
		row["postBattlePicks"] = _int(_cell(sheet, "G%d" % row_number))
		row["rewards"] = {
			"baseGold": _int(_cell(sheet, "H%d" % row_number)),
			"baseNoDamage": _int(_cell(sheet, "I%d" % row_number)),
			"towerNoDamage": _int(_cell(sheet, "J%d" % row_number)),
			"cap": _int(_cell(sheet, "K%d" % row_number)),
		}
		row["mapId"] = _text(_cell(sheet, "L%d" % row_number))
		row["encounterId"] = _text(_cell(sheet, "M%d" % row_number))
		row["enemyCap"] = _int(_cell(sheet, "N%d" % row_number))
		row["note"] = _text(_cell(sheet, "O%d" % row_number))
		for key in ["mutationRate", "enemyHpMultiplier", "enemyAtkMultiplier"]:
			var column: String = STAGE_FIELDS[key][0]
			var value = _cell(sheet, "%s%d" % [column, row_number])
			if _cell(sheet, column + "3") == STAGE_FIELDS[key][1] and not _text(value).is_empty():
				row[key] = value.to_float() if value is String and value.is_valid_float() else value
		rows.append(row)
	return rows


static func _read_enemies(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 12):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		rows.append({
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"kind": _text(_cell(sheet, "C%d" % row_number)),
			"hpBase": _number(_cell(sheet, "D%d" % row_number)),
			"hpAdd": _number(_cell(sheet, "E%d" % row_number)),
			"atkBase": _number(_cell(sheet, "F%d" % row_number)),
			"atkAdd": _number(_cell(sheet, "G%d" % row_number)),
			"speed": _number(_cell(sheet, "H%d" % row_number)),
			"intervalBase": _number(_cell(sheet, "I%d" % row_number)),
			"intervalAdd": _number(_cell(sheet, "J%d" % row_number)),
			"rangeType": _text(_cell(sheet, "K%d" % row_number)),
			"rangeParam": _number(_cell(sheet, "L%d" % row_number)),
			"block": _int(_cell(sheet, "M%d" % row_number)),
			"tags": _split(_cell(sheet, "N%d" % row_number)),
			"skill1": _text(_cell(sheet, "O%d" % row_number)),
			"skill1Param": _text(_cell(sheet, "P%d" % row_number)),
			"skill2": _text(_cell(sheet, "Q%d" % row_number)),
			"skill2Param": _text(_cell(sheet, "R%d" % row_number)),
			"plusMinusNote": _text(_cell(sheet, "S%d" % row_number)),
			"note": _text(_cell(sheet, "T%d" % row_number)),
		})
	return rows


static func _read_bosses(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 7):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		rows.append({
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"skill1": _text(_cell(sheet, "C%d" % row_number)),
			"cd1": _number(_cell(sheet, "D%d" % row_number)),
			"param1": _text(_cell(sheet, "E%d" % row_number)),
			"skill2": _text(_cell(sheet, "F%d" % row_number)),
			"cd2": _number(_cell(sheet, "G%d" % row_number)),
			"param2": _text(_cell(sheet, "H%d" % row_number)),
			"halfThreshold": _number(_cell(sheet, "I%d" % row_number)),
			"invuln": _number(_cell(sheet, "J%d" % row_number)),
			"afterHalf": _text(_cell(sheet, "K%d" % row_number)),
			"detail": _text(_cell(sheet, "L%d" % row_number)),
			"weight": _int(_cell(sheet, "M%d" % row_number)),
			"note": _text(_cell(sheet, "N%d" % row_number)),
		})
	return rows


static func _read_cards(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 36):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		var quality := _text(_cell(sheet, "C%d" % row_number))
		var card_row := {
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"quality": quality,
			"qualityId": QUALITY_IDS.get(quality, "unknown"),
			"class": _text(_cell(sheet, "D%d" % row_number)),
			"hp1": _number(_cell(sheet, "E%d" % row_number)),
			"hp2": _number(_cell(sheet, "F%d" % row_number)),
			"atk1": _number(_cell(sheet, "G%d" % row_number)),
			"atk2": _number(_cell(sheet, "H%d" % row_number)),
			"interval": _number(_cell(sheet, "I%d" % row_number)),
			"block": _int(_cell(sheet, "J%d" % row_number)),
			"pacts": _split(_cell(sheet, "K%d" % row_number)),
			"deployCost": _int(_cell(sheet, "L%d" % row_number)),
			"mergeCost": _int(_cell(sheet, "M%d" % row_number)),
			"priceThree": _int(_cell(sheet, "N%d" % row_number)),
			"priceSingle": _int(_cell(sheet, "O%d" % row_number)),
			"sellFull": _int(_cell(sheet, "P%d" % row_number)),
			"sellZero": _int(_cell(sheet, "Q%d" % row_number)),
			"skillId": _text(_cell(sheet, "R%d" % row_number)),
			"note": _text(_cell(sheet, "S%d" % row_number)),
		}
		var range_diameter = _cell(sheet, "W%d" % row_number)
		if _text(_cell(sheet, "W3")) == CARD_RANGE_HEADER and not _text(range_diameter).is_empty():
			card_row["rangeDiameter"] = _number(range_diameter)
		rows.append(card_row)
	return rows


static func _read_pacts(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 12):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		rows.append({
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"type": _text(_cell(sheet, "C%d" % row_number)),
			"teamPerStack": _text(_cell(sheet, "D%d" % row_number)),
			"memberExtra": _text(_cell(sheet, "E%d" % row_number)),
			"source": _text(_cell(sheet, "F%d" % row_number)),
			"cap": _int(_cell(sheet, "G%d" % row_number)),
			"note": _text(_cell(sheet, "H%d" % row_number)),
		})
	return rows


static func _read_events(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 12):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		rows.append({
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"condition": _text(_cell(sheet, "C%d" % row_number)),
			"cost": _text(_cell(sheet, "D%d" % row_number)),
			"gain": _text(_cell(sheet, "E%d" % row_number)),
			"amount": _text(_cell(sheet, "F%d" % row_number)),
			"repeatable": _text(_cell(sheet, "G%d" % row_number)),
			"note": _text(_cell(sheet, "H%d" % row_number)),
		})
	return rows


static func _read_items(sheet: Dictionary) -> Array:
	var rows := []
	for row_number in range(4, 10):
		var id := _text(_cell(sheet, "A%d" % row_number))
		if id == "":
			continue
		rows.append({
			"id": id,
			"name": _text(_cell(sheet, "B%d" % row_number)),
			"price": _int(_cell(sheet, "C%d" % row_number)),
			"sell": _int(_cell(sheet, "D%d" % row_number)),
			"duration": _number(_cell(sheet, "E%d" % row_number)),
			"radius": _number(_cell(sheet, "F%d" % row_number)),
			"target": _text(_cell(sheet, "G%d" % row_number)),
			"effect": _text(_cell(sheet, "H%d" % row_number)),
			"note": _text(_cell(sheet, "I%d" % row_number)),
		})
	return rows


static func _read_economy(sheet: Dictionary) -> Dictionary:
	var sections := {}
	for row_number in range(1, 100):
		var label := _text(_cell(sheet, "A%d" % row_number))
		if label in ["全局参数", "行动点消耗", "人物价格", "品质权重（%）", "胜利奖励"]:
			sections[label] = row_number
	var ordered := sections.values()
	ordered.sort()

	var params := {}
	var actions := {}
	var prices := []
	var weights := []
	var rewards := {}
	_read_name_values(sheet, sections, ordered, "全局参数", params)
	var action_values := {}
	_read_name_values(sheet, sections, ordered, "行动点消耗", action_values)
	for key in action_values:
		actions[key] = _int(action_values[key])
	_read_table(sheet, sections, ordered, "人物价格", func(row_number: int) -> void:
		var quality := _text(_cell(sheet, "A%d" % row_number))
		if quality == "":
			return
		prices.append({
			"quality": quality,
			"qualityId": QUALITY_IDS.get(quality, "unknown"),
			"buyThree": _int(_cell(sheet, "B%d" % row_number)),
			"singleBase": _int(_cell(sheet, "C%d" % row_number)),
			"sellFull": _int(_cell(sheet, "D%d" % row_number)),
			"sellZero": _int(_cell(sheet, "E%d" % row_number)),
		})
	)
	_read_table(sheet, sections, ordered, "品质权重（%）", func(row_number: int) -> void:
		var label := _text(_cell(sheet, "A%d" % row_number))
		if label == "":
			return
		var white := _int(_cell(sheet, "B%d" % row_number))
		var blue := _int(_cell(sheet, "C%d" % row_number))
		var gold := _int(_cell(sheet, "D%d" % row_number))
		weights.append({
			"afterWins": label, "white": white, "blue": blue, "gold": gold,
			"total": white + blue + gold,
		})
	)
	_read_name_values(sheet, sections, ordered, "胜利奖励", rewards)
	return {
		"params": params,
		"actionCosts": actions,
		"prices": prices,
		"qualityWeights": weights,
		"rewards": rewards,
	}


static func _read_name_values(
	sheet: Dictionary, sections: Dictionary, ordered: Array,
	section_name: String, output: Dictionary
) -> void:
	_read_table(sheet, sections, ordered, section_name, func(row_number: int) -> void:
		var label := _text(_cell(sheet, "A%d" % row_number))
		if label != "":
			output[label] = _cell(sheet, "B%d" % row_number)
	)


static func _read_table(
	sheet: Dictionary, sections: Dictionary, ordered: Array,
	section_name: String, callback: Callable
) -> void:
	if not sections.has(section_name):
		return
	var start := int(sections[section_name])
	var finish := 100
	for row_number in ordered:
		if int(row_number) > start:
			finish = int(row_number)
			break
	for row_number in range(start + 2, finish):
		callback.call(row_number)


static func _cell(sheet: Dictionary, coordinate: String) -> Variant:
	var cells: Dictionary = sheet.get("cells", {})
	return cells.get(coordinate, null)


static func _text(value: Variant) -> String:
	return "" if value == null else str(value).strip_edges()


static func _number(value: Variant) -> float:
	if value == null or _text(value) == "":
		return 0.0
	return float(value)


static func _int(value: Variant) -> int:
	if value == null or _text(value) == "":
		return 0
	return int(round(_number(value)))


static func _bool(value: Variant) -> bool:
	return _text(value) in ["是", "TRUE", "true", "1"]


static func _split(value: Variant) -> Array[String]:
	var out: Array[String] = []
	var normalized := _text(value)
	for separator in ["，", ",", "、", ";", "；", "\t", "\n", "\r"]:
		normalized = normalized.replace(separator, " ")
	for part in normalized.split(" ", false):
		if part != "":
			out.append(part)
	return out
