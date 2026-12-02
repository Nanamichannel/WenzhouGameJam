extends SceneTree

const ContentDB = preload("res://content/content_db.gd")
const ContentLoader = preload("res://infrastructure/content_loader.gd")
const WorkbookDesign = preload("res://infrastructure/workbook_design.gd")
const XlsxWorkbook = preload("res://infrastructure/xlsx_workbook.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	if not OS.has_feature("editor"):
		print("RESULT: 0 passed, 0 failed (editor-only live workbook)")
		quit()
		return
	var path := ContentDB.resolve_live_workbook_path()
	var base := ContentLoader.read_json("res://content/generated/design.json")
	_check(base.ok and FileAccess.file_exists(path), "F5 可找到工作簿和内嵌回退数据", path)
	if not base.ok:
		_finish()
		return
	var base_design: Dictionary = base.data.duplicate(true)
	base_design.cards[0].hp1 = 1
	var live := WorkbookDesign.load_overlay(path, base_design)
	_check(live.ok, "工作簿通过 ZIP/XML 读取", live.get("error", ""))
	if not live.ok:
		_finish()
		return
	var design: Dictionary = live.design
	_check(design.cards.size() == 32, "人物数值读取 32 张", str(design.cards.size()))
	_check(design.enemies.size() == 8, "敌人数值读取 5 普通 + 3 Boss", str(design.enemies.size()))
	_check(design.bosses.size() == 3, "Boss 数值读取 3 个", str(design.bosses.size()))
	_check(design.pacts.size() == 8 and design.events.size() == 8 and design.items.size() == 6,
		"盟约、事件、道具数量完整", "%s/%s/%s" % [design.pacts.size(), design.events.size(), design.items.size()])
	_check(design.progression.size() == 9, "关卡总表读取 9 场战斗", str(design.progression.size()))
	_check(int(design.cards[0].hp1) == 100, "工作簿人物数值覆盖内嵌回退值", str(design.cards[0].hp1))

	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	_check(db.live_workbook and db.cards.size() == 32 and db.errors.is_empty(),
		"正式战役在 F5 使用实时工作簿", str(db.errors))
	_check(db.cards.has(&"B01") and is_equal_approx(db.cards[&"B01"].hp1, 100.0)
		and is_equal_approx(db.cards[&"B01"].atk1, 30.0),
		"实时人物属性进入游戏定义", "%s/%s" % [db.cards.get(&"B01").hp1, db.cards.get(&"B01").atk1])
	var ranged_professions_ok := true
	var ranged_count := 0
	for card in db.cards.values():
		if card.job not in ["战士", "刺客"]:
			continue
		ranged_count += 1
		ranged_professions_ok = ranged_professions_ok and is_equal_approx(card.range_cells, 1.5)
	_check(ranged_count == 12 and ranged_professions_ok,
		"全部 12 名战士和刺客读取直径三格的圆形攻击范围", str(ranged_count))
	_check(db.items.has(&"ITEM_HEAL") and is_equal_approx(db.items[&"ITEM_HEAL"].radius, 1.5)
		and int(db.items[&"ITEM_HEAL"].field("castCost", 0)) == 1,
		"实时道具属性和行动点消耗进入游戏定义", "")
	_check(db.items[&"ITEM_HEAL"].field("zone", {}).get("heal", 0.0) == 10.0
		and db.items[&"ITEM_CHERRY"].field("impact", {}).get("damage", 0.0) == 300.0,
		"道具效果文本中的数值同步为实际战斗参数", "")
	_check(db.enemies.has(&"WARRIOR") and is_equal_approx(db.enemies[&"WARRIOR"].hp, 50.0),
		"实时敌人基础值进入战斗定义", str(db.enemies.get(&"WARRIOR").hp if db.enemies.has(&"WARRIOR") else -1.0))
	var progression_cells: Dictionary = XlsxWorkbook.read(path).sheets["关卡总表"].cells
	_check(db.progression.size() == 9 and int(db.progression[0].drawTarget) == 4
		and int(db.progression[0].deploySlots) == int(progression_cells.get("E4", -1))
		and int(db.progression[8].deploySlots) == int(progression_cells.get("E12", -1))
		and is_equal_approx(float(db.progression[8].mutationRate), float(progression_cells.get("P12", -1))),
		"实时关卡总表进入正式战役", str(db.progression.slice(0, 2)))
	_check(is_equal_approx(float(db.pacts[&"A02"].get("teamAttackPct", 0.0)), 1.0)
		and is_equal_approx(float(db.bosses[&"BOSS_A"].skills[0].get("damage", 0.0)), 50.0),
		"实时盟约和 Boss 技能参数进入定义", "")
	_check(is_equal_approx(float(db.bosses[&"BOSS_A"].get("hp", 0.0)), 5000.0),
		"Boss 基础生命来自敌人数值表", str(db.bosses[&"BOSS_A"].get("hp", 0.0)))
	_test_writer(path, base_design)
	_finish()


func _test_writer(path: String, base_design: Dictionary) -> void:
	var test_path := "user://live-workbook-write-test.xlsx"
	var backup_dir := "user://live-workbook-backups"
	var input := FileAccess.open(path, FileAccess.READ)
	var output := FileAccess.open(test_path, FileAccess.WRITE)
	_check(input != null and output != null, "可创建数值表写入测试副本", test_path)
	if input == null or output == null:
		return
	output.store_buffer(input.get_buffer(input.get_length()))
	input.close()
	output.close()
	var before := XlsxWorkbook.read(test_path)
	var result := WorkbookDesign.save_battle_stats(test_path, [
		{"kind": "card", "id": "B01", "hp1": 111, "hp2": 151, "atk1": 31, "atk2": 43, "interval": 1.45, "block": 1},
		{"kind": "enemy", "id": "WARRIOR", "hp": 55, "atk": 11, "speed": 0.55, "interval": 1.4},
	], backup_dir)
	_check(result.ok and int(result.get("patched_cells", 0)) == 10,
		"人物和敌人 10 个基础单元格写回 XLSX", str(result))
	_check(str(result.get("backup", "")) != "" and FileAccess.file_exists(str(result.get("backup", ""))),
		"写表前生成时间戳备份", str(result.get("backup", "")))
	var after := XlsxWorkbook.read(test_path)
	_check(after.ok and after.sheets.size() == before.sheets.size(), "写表后所有工作表仍可读取", str(after.error))
	_check(after.sheets.get("Sheet1", {}).get("cells", {}) == before.sheets.get("Sheet1", {}).get("cells", {}),
		"Sheet1 内容保持不变", "")
	var before_zip := ZIPReader.new()
	var after_zip := ZIPReader.new()
	var before_open := before_zip.open(path) == OK
	var after_open := after_zip.open(test_path) == OK
	var archive_ok := before_open and after_open
	var before_files: PackedStringArray = _zip_file_paths(before_zip) if before_open else PackedStringArray()
	var after_files: PackedStringArray = _zip_file_paths(after_zip) if after_open else PackedStringArray()
	var files_preserved: bool = archive_ok and before_files == after_files
	var sheet1_xml_preserved: bool = archive_ok and before_zip.read_file("xl/worksheets/sheet1.xml") \
		== after_zip.read_file("xl/worksheets/sheet1.xml")
	if before_open:
		before_zip.close()
	if after_open:
		after_zip.close()
	var archive_detail := "%d -> %d | before=%s | after=%s" % [
		before_files.size(), after_files.size(), before_files, after_files,
	] if archive_ok else "无法打开用来比较的 ZIP"
	_check(files_preserved, "写表后 ZIP 条目结构保持不变", archive_detail)
	_check(sheet1_xml_preserved, "Sheet1 原始 XML 字节保持不变", "")
	_check(is_equal_approx(float(after.sheets.get("人物数值", {}).get("cells", {}).get("E4", 0.0)), 111.0)
		and is_equal_approx(float(after.sheets.get("人物数值", {}).get("cells", {}).get("F4", 0.0)), 151.0)
		and is_equal_approx(float(after.sheets.get("人物数值", {}).get("cells", {}).get("I4", 0.0)), 1.45),
		"人物一星、二星、间隔数值回读一致", "")
	_check(is_equal_approx(float(after.sheets.get("敌人数值", {}).get("cells", {}).get("D4", 0.0)), 55.0)
		and is_equal_approx(float(after.sheets.get("敌人数值", {}).get("cells", {}).get("H4", 0.0)), 0.55),
		"敌人生命和移速数值回读一致", "")
	var reloaded := WorkbookDesign.load_overlay(test_path, base_design)
	_check(reloaded.ok and is_equal_approx(float(reloaded.design.cards[0].hp1), 111.0)
		and is_equal_approx(float(reloaded.design.enemies[0].hpBase), 55.0),
		"写入后的数值可被游戏重新读取", str(reloaded.get("error", "")))
	_test_boss_spawns(test_path, backup_dir)
	_test_range_writer(test_path, backup_dir)
	DirAccess.remove_absolute(test_path)
	for file_name in DirAccess.get_files_at(backup_dir):
		DirAccess.remove_absolute(backup_dir.path_join(file_name))
	DirAccess.remove_absolute(backup_dir)
	_check(not FileAccess.file_exists(test_path), "清理写入测试副本", test_path)


func _test_boss_spawns(path: String, backup_dir: String) -> void:
	var original_hash := FileAccess.get_sha256(path)
	var change := {"battle": 9, "group": 0, "rows": [
		{"enemyId": "BOSS", "time": 1.5, "count": 1, "routeId": "R2", "interval": 0.0},
		{"enemyId": "ARCHER", "time": 5.25, "count": 3, "routeId": "R3", "interval": 1.25},
	]}
	var rejected := WorkbookDesign.save_battle_stats(path, [], backup_dir, change, "old hash")
	_check(not rejected.ok and FileAccess.get_sha256(path) == original_hash, "保存保护后来修改过的工作簿", str(rejected))
	var result := WorkbookDesign.save_battle_stats(path, [], backup_dir, change, original_hash)
	var sheet: Dictionary = XlsxWorkbook.read(path).sheets.Sheet1.cells
	_check(result.ok and sheet.get("C61") == "1.5/二 1 0" and sheet.get("B64") == "5.25/三 3 1.25",
		"第九关 Boss 和随从指令分别写回 Sheet1", "%s / %s / %s" % [sheet.get("C61"), sheet.get("B64"), result])
	var old_override := OS.get_environment("YONGCHANG_WORKBOOK_PATH")
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", ProjectSettings.globalize_path(path))
	var db := ContentDB.new()
	db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", old_override)
	var waves := db.spawns.filter(func(row: Dictionary) -> bool: return int(row.battle) == 9)
	_check(waves.size() == 2 and waves[0].get("enemyPool", []).size() == 3 and waves[0].routeId == "R2"
		and is_equal_approx(float(waves[1].interval), 1.25), "重读新版 Boss 出怪且保留随机池", str(waves))


func _test_range_writer(path: String, backup_dir: String) -> void:
	var original_hash := FileAccess.get_sha256(path)
	var result := WorkbookDesign.save_battle_stats(
		path, [], backup_dir, {}, original_hash,
		{
			"cardRanges": {"B04": 4.5},
			"skills": {"B06": {"skill/rangeOverride": 2.5}},
		}
	)
	var cells: Dictionary = XlsxWorkbook.read(path).sheets["人物数值"].cells
	var skill_data = JSON.parse_string(str(cells.get("T9", "{}")))
	var sheets: Dictionary = XlsxWorkbook.read(path).sheets
	if sheets.has("技能参数"):
		skill_data = preload("res://infrastructure/workbook_skills.gd").read(sheets["技能参数"]).values.get("B06", {})
	_check(result.ok and is_equal_approx(float(cells.get("W7", 0.0)), 4.5)
		and skill_data is Dictionary and is_equal_approx(float(skill_data.get("skill/rangeOverride", 0.0)), 2.5),
		"人物范围和技能范围分别写回原表及技能参数表", "%s / %s" % [cells.get("W7"), skill_data])
	var old_override := OS.get_environment("YONGCHANG_WORKBOOK_PATH")
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", ProjectSettings.globalize_path(path))
	var db := ContentDB.new()
	db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", old_override)
	_check(is_equal_approx(db.cards[&"B04"].range_cells, 2.25)
		and is_equal_approx(db.cards[&"B06"].skill.rangeOverride, 2.5)
		and db.cards[&"B06"].range_cells > 0.0,
		"重读后人物与技能攻击范围立即生效", "")


func _zip_file_paths(archive: ZIPReader) -> PackedStringArray:
	var paths := PackedStringArray()
	for path in archive.get_files():
		if not path.ends_with("/"):
			paths.append(path)
	return paths


func _finish() -> void:
	print("\nRESULT: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label, "  ", detail)
