extends SceneTree

const DB = preload("res://content/content_db.gd")
const Xlsx = preload("res://infrastructure/xlsx_workbook.gd")
const Skills = preload("res://infrastructure/workbook_skills.gd")
const Design = preload("res://infrastructure/workbook_design.gd")
const Tuning = preload("res://domain/run/tuning_parameters.gd")

var passed := 0
var failed := 0
var test_path := ""
var source := ""
var backup_dir := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	assert(args.size() == 2, "Expected augmented workbook and legacy workbook paths")
	source = args[0]
	test_path = ProjectSettings.globalize_path("user://skill-workbook-%d.xlsx" % OS.get_process_id())
	backup_dir = ProjectSettings.globalize_path("user://skill-workbook-backups")
	var original := Xlsx.read(source)
	_check(original.ok and original.sheets.size() == 11, "11 张工作表可读取")
	if not original.ok or not original.sheets.has(Skills.SHEET):
		_finish()
		return
	var parsed := Skills.read(original.sheets[Skills.SHEET])
	_check(parsed.ok and parsed.rows.size() == 267 and parsed.values.size() == 32,
		"独立技能表包含 32 人、267 项参数")
	if not parsed.ok:
		_finish()
		return
	var baseline := _load(source)
	var legacy := _load(args[1])
	var equal := baseline.errors.is_empty() and legacy.errors.is_empty()
	for id in baseline.cards:
		var actual := Tuning.numeric_fields(Tuning.skill_source(baseline.cards[id]))
		var expected := Tuning.numeric_fields(Tuning.skill_source(legacy.cards[id]))
		equal = equal and actual.size() == expected.size()
		for key in expected:
			equal = equal and actual.has(key) and is_equal_approx(float(actual.get(key, INF)), float(expected[key]))
	_check(equal, "技能表初值与最新原表的实际技能一致")
	_check(baseline.cards[&"B26"].name == str(original.sheets["人物数值"].cells.B29), "最新人物名称生效")
	_check(baseline.spawns.size() == 361, "最新 361 条出怪数据生效")
	_check(Xlsx._read_sheet('<worksheet><sheetData><row r="1"><c r="A1" t="n"><v>0</v></c></row></sheetData></worksheet>', []).A1 == 0,
		"标准 n 类型单元格按数字读取，零值不丢失")

	_copy(source)
	var hash_before := FileAccess.get_sha256(test_path)
	var rejected := Design.save_battle_stats(test_path, [], backup_dir, {}, "outdated", {"skills": {"B01": {"skill/required": 9}}})
	_check(not rejected.ok and FileAccess.get_sha256(test_path) == hash_before, "冲突保存不会覆盖工作簿")
	var edits := {"B01": {"skill/required": 9, "mergeRequired": 4}, "B06": {"skill/rangeOverride": 0},
		"B11": {"abilities/0/actions/0/amount": 7}}
	var saved := Design.save_battle_stats(test_path, [], backup_dir, {}, hash_before, {"skills": edits})
	_check(saved.ok and saved.patched_cells == 4 and FileAccess.file_exists(saved.backup), "F3 写回独立技能表并生成备份")
	var loaded := _load(test_path)
	_check(loaded.errors.is_empty() and loaded.cards[&"B01"].skill.required == 9
		and loaded.cards[&"B01"].merge_required == 4 and loaded.cards[&"B06"].skill.rangeOverride == 0
		and loaded.cards[&"B11"].abilities[0].actions[0].amount == 7, "技力、升星、零范围与卡牌专属技能实际生效")
	var reread := Skills.read(Xlsx.read(test_path).sheets[Skills.SHEET])
	_check(reread.ok and reread.values.B06["skill/rangeOverride"] == 0, "F3 保存后零值回读一致")
	var before_zip := ZIPReader.new()
	var after_zip := ZIPReader.new()
	before_zip.open(source)
	after_zip.open(test_path)
	var preserved := true
	for entry in before_zip.get_files():
		if not entry.ends_with("/") and entry != "xl/worksheets/skill_parameters.xml":
			preserved = preserved and before_zip.read_file(entry) == after_zip.read_file(entry)
	before_zip.close()
	after_zip.close()
	_check(preserved, "F3 改技能时，原有十张表、公式、样式及其他条目逐字节保留")

	var row := int(parsed.rows["B01|skill/required"])
	_copy(source)
	_patch({"E%d" % row: null})
	var blank := _load(test_path)
	_check(blank.errors.is_empty() and blank.cards[&"B01"].skill.required == legacy.cards[&"B01"].skill.required,
		"空数值沿用原技能默认值")
	_invalid({"E%d" % row: "不是数字"}, "数值无效", "拒绝非数字技能值")
	_invalid({"A%d" % row: "MISSING_CARD"}, "人物ID不存在", "拒绝不存在的人物")
	_invalid({"G%d" % row: "skill/missingParameter"}, "路径不存在", "拒绝不存在的技能路径")
	_invalid({"A6": "B01", "G6": "mergeRequired"}, "重复", "拒绝重复技能参数")
	_invalid({"E5": 1.5}, "数值无效", "升星张数必须是正整数")
	_invalid({"E5": 0}, "数值无效", "升星张数拒绝零值")
	_copy(source)
	var before := FileAccess.get_sha256(test_path)
	var missing := Design.save_battle_stats(test_path, [], backup_dir, {}, before,
		{"skills": {"B01": {"skill/missingParameter": 2}}})
	_check(not missing.ok and FileAccess.get_sha256(test_path) == before, "F3 拒绝写入表中不存在的参数")

	_copy(args[1])
	var old_saved := Design.save_battle_stats(test_path, [], backup_dir, {}, "", {"skills": {"B01": {"skill/required": 13}}})
	var old_loaded := _load(test_path)
	_check(old_saved.ok and old_loaded.errors.is_empty() and old_loaded.cards[&"B01"].skill.required == 13,
		"旧版无独立技能表的工作簿仍兼容 T 列读写")
	DirAccess.remove_absolute(test_path)
	_finish()


func _load(path: String) -> DB:
	var previous := OS.get_environment(DB.ENV_WORKBOOK_PATH)
	OS.set_environment(DB.ENV_WORKBOOK_PATH, path)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	OS.set_environment(DB.ENV_WORKBOOK_PATH, previous)
	return db


func _copy(path: String) -> void:
	assert(DirAccess.copy_absolute(path, test_path) == OK)


func _patch(cells: Dictionary) -> void:
	var result := Xlsx.patch_cells(test_path, {Skills.SHEET: cells})
	assert(result.ok, str(result))


func _invalid(cells: Dictionary, message: String, label: String) -> void:
	_copy(source)
	_patch(cells)
	var db := _load(test_path)
	_check(not db.errors.is_empty() and message in str(db.errors), label)


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		printerr("FAIL ", label)


func _finish() -> void:
	print("RESULT: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
