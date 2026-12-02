class_name ContentDB
extends RefCounted

## 内容聚合体：把 design.json（数值）+ manifest（Demo 范围）+ abilities/*.json（行为）
## 合并成只读定义。任何 UI / domain 代码都通过它取定义，不直接读文件。

const ContentLoaderScript = preload("res://infrastructure/content_loader.gd")
const WorkbookDesignScript = preload("res://infrastructure/workbook_design.gd")
const WorkbookSpawns = preload("res://infrastructure/workbook_spawns.gd")
const TuningParameters = preload("res://domain/run/tuning_parameters.gd")
const CardDefScript = preload("res://content/defs/card_def.gd")
const ItemDefScript = preload("res://content/defs/item_def.gd")
const EnemyDefScript = preload("res://content/defs/enemy_def.gd")

const DEFAULT_DESIGN := "res://content/generated/design.json"
const DEFAULT_ABILITIES_DIR := "res://content/abilities"
const DEFAULT_MANIFEST := "res://content/demo/manifest.json"
const DEFAULT_BASELINE := "res://content/tuning/demo_baseline.json"
const DEFAULT_OVERRIDE := "res://content/tuning/override.json"
const DEFAULT_DEMO_SPAWNS := "res://content/demo/spawns.json"
const CAMPAIGN_DIR := "res://content/campaigns"
const MAIN_CAMPAIGN := "res://content/campaigns/formal_preview.json"
const LIVE_WORKBOOK := "../策划案/数值表和关卡数据.xlsx"
const PACKAGED_WORKBOOK := "数值表和关卡数据.xlsx"
const ENV_WORKBOOK_PATH := "YONGCHANG_WORKBOOK_PATH"

const EXPECTED_SCHEMA := 2

var schema_version: int = 0
var generated_at: String = ""
var source: String = ""
var live_workbook := false
var live_workbook_hash := ""

var map: Dictionary = {}
var progression: Array = []
var spawns: Array = []
var run_nodes: Array = []
var campaign_path := ""
var campaign_title := ""
var _event_count := 0
var _event_gaps: Array[int] = []
var _event_pool: Array = []

var cards: Dictionary = {}       # StringName -> CardDef
var enemies: Dictionary = {}     # StringName -> EnemyDef
var bosses: Dictionary = {}      # StringName -> Dictionary
var pacts: Dictionary = {}       # StringName -> Dictionary
var items: Dictionary = {}       # StringName -> Dictionary
var events: Dictionary = {}      # StringName -> Dictionary
var statuses: Dictionary = {}    # StringName -> Dictionary

var abilities: Dictionary = {}   # section -> Dictionary
var manifest: Dictionary = {}
var baseline: Dictionary = {}
var override: Dictionary = {}
var raw_design: Dictionary = {}

var pact_name_to_id: Dictionary = {}

var errors: Array[String] = []
var warnings: Array[String] = []


func load_all(
	design_path: String = DEFAULT_DESIGN,
	abilities_dir: String = DEFAULT_ABILITIES_DIR,
	manifest_path: String = DEFAULT_MANIFEST,
	baseline_path: String = DEFAULT_BASELINE,
	override_path: String = DEFAULT_OVERRIDE
) -> void:
	_reset()
	_load_design(design_path)
	_load_manifest(manifest_path)
	_load_abilities(abilities_dir)
	_load_baseline(baseline_path, override_path)
	_build()


func _reset() -> void:
	schema_version = 0
	generated_at = ""
	source = ""
	live_workbook = false
	live_workbook_hash = ""
	map = {}
	progression = []
	spawns = []
	run_nodes = []
	campaign_path = ""
	campaign_title = ""
	_event_count = 0
	_event_gaps.clear()
	_event_pool.clear()
	cards = {}
	enemies = {}
	bosses = {}
	pacts = {}
	items = {}
	events = {}
	statuses = {}
	abilities = {}
	manifest = {}
	baseline = {}
	override = {}
	raw_design = {}
	pact_name_to_id = {}
	errors = []
	warnings = []


func _load_design(path: String) -> void:
	var read := ContentLoaderScript.read_json(path)
	if not read.ok:
		errors.append(read.error)
		return
	raw_design = read.data
	var live_source := ""
	var workbook_path := resolve_live_workbook_path()
	if workbook_path != "":
		var workbook_hash := FileAccess.get_sha256(workbook_path)
		var live := WorkbookDesignScript.load_overlay(workbook_path, raw_design)
		if bool(live.get("ok", false)):
			raw_design = live.design
			live_workbook = true
			live_workbook_hash = workbook_hash
			live_source = workbook_path
		else:
			errors.append("数值表读取失败：%s" % str(live.get("error", "未知错误")))
	else:
		warnings.append("未找到外部数值表，使用内嵌 design.json")
	schema_version = int(raw_design.get("schemaVersion", 0))
	generated_at = str(raw_design.get("generatedAt", ""))
	source = str(raw_design.get("source", ""))
	if live_source != "":
		source = "实时数值：%s" % live_source
	map = raw_design.get("map", {}) if raw_design.get("map", {}) is Dictionary else {}
	progression = raw_design.get("progression", []) if raw_design.get("progression", []) is Array else []
	spawns = raw_design.get("spawns", []) if raw_design.get("spawns", []) is Array else []


func _load_manifest(path: String) -> void:
	var read := ContentLoaderScript.read_json(path)
	if not read.ok:
		warnings.append("未加载 Demo manifest，回退到完整内容：%s" % read.error)
		manifest = {}
		return
	manifest = read.data


func _load_abilities(dir_path: String) -> void:
	for file_name in ContentLoaderScript.list_json(dir_path):
		var path := dir_path.path_join(file_name)
		var read := ContentLoaderScript.read_json(path)
		if not read.ok:
			errors.append(read.error)
			continue
		var section := file_name.get_basename()
		if not read.data.has(section):
			errors.append("%s: 缺少顶层字段 %s" % [path, section])
			continue
		abilities[section] = read.data[section]


func _load_baseline(baseline_path: String, override_path: String) -> void:
	var read := ContentLoaderScript.read_json(baseline_path)
	if read.ok:
		baseline = read.data
	else:
		errors.append(read.error)

	var over := ContentLoaderScript.read_json(override_path)
	if over.ok:
		override = over.data.get("overrides", {})
		if override is Dictionary:
			baseline = _deep_merge(baseline, override)
	elif FileAccess.file_exists(override_path):
		warnings.append("调参覆盖文件解析失败：%s" % over.error)
	if live_workbook:
		_apply_live_baseline()


func _apply_live_baseline() -> void:
	var run_values: Dictionary = baseline.get("run", {}) if baseline.get("run", {}) is Dictionary else {}
	run_values["startGold"] = economy_param("开局金币", int(run_values.get("startGold", 40)))
	run_values["baseHp"] = economy_param("大本营初始生命", int(run_values.get("baseHp", 10)))
	run_values["baseMaxHp"] = economy_param("大本营最大生命", int(run_values.get("baseHp", 10)))
	run_values["handCapacity"] = economy_param("手牌容量", int(run_values.get("handCapacity", 10)))
	run_values["additionalMergeEnabled"] = economy_param("追加合成启用", 0) != 0
	run_values["freeRerolls"] = economy_param("初始免费刷新次数", 1)
	run_values["paidRerollBase"] = economy_param("付费刷新基础费用", 5)
	run_values["shopCardCount"] = economy_param("商店人物格数", 6)
	run_values["shopItemCount"] = economy_param("商店道具格数", 3)
	run_values["goldSlotCost"] = economy_param("金卡部署占位", 2)
	run_values["normalSlotCost"] = economy_param("白蓝部署占位", 1)
	baseline["run"] = run_values


func _build() -> void:
	_build_definitions()
	_apply_progression()
	_apply_spawns()


func _build_definitions() -> void:
	_build_pacts()
	_build_cards()
	_build_enemies()
	_build_bosses()
	_build_items()
	_build_events()
	_build_statuses()


func _manifest_ids(section: String) -> Array:
	var value = manifest.get(section, [])
	return value if value is Array else []


func economy_param(label: String, default_value = null):
	var economy: Dictionary = raw_design.get("economy", {}) if raw_design.get("economy", {}) is Dictionary else {}
	var params: Dictionary = economy.get("params", {}) if economy.get("params", {}) is Dictionary else {}
	return params.get(label, default_value)


func economy_action_cost(label: String, default_value: int = 0) -> int:
	var economy: Dictionary = raw_design.get("economy", {}) if raw_design.get("economy", {}) is Dictionary else {}
	var costs: Dictionary = economy.get("actionCosts", {}) if economy.get("actionCosts", {}) is Dictionary else {}
	return int(costs.get(label, default_value))


func _select_by_id(raw: Array, ids: Array) -> Array:
	if ids.is_empty():
		return raw.duplicate()
	var wanted := {}
	for id in ids:
		wanted[str(id)] = true
	var out := []
	for row in raw:
		if row is Dictionary and wanted.has(str(row.get("id", ""))):
			out.append(row)
	return out


func _build_pacts() -> void:
	var table: Dictionary = abilities.get("pacts", {}) if abilities.get("pacts", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("pacts", []), _manifest_ids("pacts")):
		if not (row is Dictionary):
			continue
		var id := StringName(str(row.get("id", "")))
		var data: Dictionary = row.duplicate(true)
		var entry = table.get(str(id), {})
		if entry is Dictionary:
			data["abilities"] = entry.get("abilities", [])
		if live_workbook:
			_apply_live_pact_data(data)
			var changed_rates: Dictionary = raw_design.get("_pactTuning", {}).get(str(id), {})
			for key in TuningParameters.pact_values(str(id), data):
				if changed_rates.has(key) and TuningParameters.valid_number(key, changed_rates[key]):
					data[key] = changed_rates[key]
		pacts[id] = data
		var pact_name := str(data.get("name", ""))
		if pact_name != "":
			pact_name_to_id[pact_name] = id


func _build_cards() -> void:
	var table: Dictionary = abilities.get("cards", {}) if abilities.get("cards", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("cards", []), _manifest_ids("cards")):
		if not (row is Dictionary):
			continue
		var card = CardDefScript.new(row)
		card.pacts = _normalize_pacts(card.pacts)
		var entry = table.get(str(card.id), {})
		if entry is Dictionary:
			var list = entry.get("abilities", [])
			if list is Array:
				card.abilities = list
			if entry.has("mergeRequired"):
				card.merge_required = int(entry["mergeRequired"])
			card.block += int(entry.get("blockBonus", 0))
			card.terrain = StringName(str(entry.get("terrain", "any")))
			card.deployment_override = entry.get("deploymentOverride", {}).duplicate()
			card.range_cells = float(entry.get("range", 0.0))
			card.description = str(entry.get("description", ""))
			var skill = entry.get("skill", {})
			if skill is Dictionary:
				card.skill = skill.duplicate(true)
			var passive = entry.get("battlePassive", {})
			if passive is Dictionary:
				card.battle_passive = passive.duplicate(true)
		if row.has("rangeDiameter"):
			var range_diameter := float(row.rangeDiameter)
			card.range_cells = range_diameter / 2.0
			if range_diameter > 0.0:
				card.skill.erase("baseRangePattern")
		if not card.skill.is_empty() and not card.skill.has("rangeOverride"):
			card.skill["rangeOverride"] = 0.0
		var skill_edits: Dictionary = raw_design.get("_skillTuning", {}).get(str(card.id), {})
		if not skill_edits.is_empty():
			var available := TuningParameters.numeric_fields(TuningParameters.skill_source(card))
			for key in skill_edits:
				if not available.has(key):
					errors.append("技能参数 %s 的路径不存在：%s" % [card.id, key])
			var tuned: Dictionary = TuningParameters.update_numeric_fields(TuningParameters.skill_source(card), skill_edits)
			card.skill = tuned.skill
			card.battle_passive = tuned.battlePassive
			card.abilities = tuned.abilities
			card.merge_required = int(tuned.mergeRequired)
		cards[card.id] = card
	var known_ids := {}
	for row in raw_design.get("cards", []):
		known_ids[str(row.get("id", ""))] = true
	for id in raw_design.get("_skillTuning", {}):
		if not known_ids.has(str(id)):
			errors.append("技能参数的人物ID不存在：%s" % id)


func _build_enemies() -> void:
	var table: Dictionary = abilities.get("enemies", {}) if abilities.get("enemies", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("enemies", []), _manifest_ids("enemies")):
		if not (row is Dictionary):
			continue
		var data: Dictionary = row.duplicate(true)
		var entry = table.get(str(row.get("id", "")), {})
		if entry is Dictionary:
			data.merge(entry, true)
		var enemy = EnemyDefScript.new(data)
		if entry is Dictionary:
			var list = entry.get("abilities", [])
			if list is Array:
				enemy.abilities = list
		enemies[enemy.id] = enemy


func _build_bosses() -> void:
	var table: Dictionary = abilities.get("bosses", {}) if abilities.get("bosses", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("bosses", []), _manifest_ids("bosses")):
		if not (row is Dictionary):
			continue
		var id := StringName(str(row.get("id", "")))
		var data: Dictionary = row.duplicate(true)
		var entry = table.get(str(id), {})
		if entry is Dictionary:
			for key in entry.keys():
				data[key] = entry[key]
		if live_workbook:
			_apply_live_boss_base_stats(data)
			_apply_live_boss_data(data, row)
		bosses[id] = data


func _apply_live_boss_base_stats(data: Dictionary) -> void:
	var boss_id := str(data.get("id", ""))
	for raw_enemy in raw_design.get("enemies", []):
		if not raw_enemy is Dictionary or str(raw_enemy.get("id", "")) != boss_id:
			continue
		data["hpBase"] = float(raw_enemy.get("hpBase", data.get("hpBase", 0.0)))
		data["hpAdd"] = float(raw_enemy.get("hpAdd", data.get("hpAdd", 0.0)))
		data["atkBase"] = float(raw_enemy.get("atkBase", data.get("atkBase", 0.0)))
		data["atkAdd"] = float(raw_enemy.get("atkAdd", data.get("atkAdd", 0.0)))
		data["hp"] = data.hpBase + data.hpAdd
		data["atk"] = data.atkBase + data.atkAdd
		data["speed"] = float(raw_enemy.get("speed", data.get("speed", 0.0)))
		data["intervalBase"] = float(raw_enemy.get("intervalBase", data.get("intervalBase", 0.0)))
		data["intervalAdd"] = float(raw_enemy.get("intervalAdd", data.get("intervalAdd", 0.0)))
		data["interval"] = maxf(0.05, data.intervalBase + data.intervalAdd)
		data["block"] = int(raw_enemy.get("block", data.get("block", 0)))
		return


func _build_items() -> void:
	var table: Dictionary = abilities.get("items", {}) if abilities.get("items", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("items", []), _manifest_ids("items")):
		if not (row is Dictionary):
			continue
		var id := StringName(str(row.get("id", "")))
		var data: Dictionary = row.duplicate(true)
		var entry = table.get(str(id), {})
		if entry is Dictionary:
			data.merge(entry, true)
		if live_workbook:
			_apply_live_item_data(data)
		items[id] = ItemDefScript.new(data)


func _build_events() -> void:
	var table: Dictionary = abilities.get("events", {}) if abilities.get("events", {}) is Dictionary else {}
	for row in _select_by_id(raw_design.get("events", []), _manifest_ids("events")):
		if not (row is Dictionary):
			continue
		var id := StringName(str(row.get("id", "")))
		var data: Dictionary = row.duplicate(true)
		var entry = table.get(str(id), {})
		if entry is Dictionary:
			for key in entry.keys():
				data[key] = entry[key]
		if live_workbook:
			_apply_live_event_data(data)
		events[id] = data


func _build_statuses() -> void:
	var table: Dictionary = abilities.get("statuses", {}) if abilities.get("statuses", {}) is Dictionary else {}
	for id in table:
		statuses[StringName(str(id))] = table[id]


func _apply_live_boss_data(data: Dictionary, source_row: Dictionary) -> void:
	data["halfThreshold"] = float(data.get("halfThreshold", 0.5))
	data["invuln"] = float(data.get("invuln", 0.0))
	data["weight"] = int(data.get("weight", 1))
	var skills = data.get("skills", [])
	if not skills is Array:
		return
	for skill in skills:
		if not skill is Dictionary:
			continue
		match str(skill.get("id", "")):
			"aoe":
				skill["cooldown"] = float(data.get("cd1", skill.get("cooldown", 0.0)))
				skill["damage"] = _regex_float(str(data.get("param1", "")), "([0-9.]+)\\s*伤害", float(skill.get("damage", 0.0)))
				skill["minTargets"] = int(_regex_float(str(data.get("param1", "")), "至少\\s*([0-9]+)", float(skill.get("minTargets", 2))))
			"smash":
				skill["cooldown"] = float(data.get("cd2", skill.get("cooldown", 0.0)))
				skill["damage"] = _regex_float(str(data.get("param2", "")), "([0-9.]+)\\s*伤害", float(skill.get("damage", 0.0)))
			"weaken":
				skill["cooldown"] = float(data.get("cd2", skill.get("cooldown", 0.0)))
				skill["duration"] = _regex_float(str(data.get("param2", "")), "([0-9.]+)\\s*秒", float(skill.get("duration", 0.0)))
				if str(data.get("param2", "")).contains("减半"):
					skill["attackDown"] = 0.5
			"summon":
				var delay := float(data.get("cd1", skill.get("initialDelay", 0.0)))
				skill["initialDelay"] = delay
				skill["cooldown"] = maxf(delay, 0.1)
	var after_half := str(source_row.get("afterHalf", ""))
	var after: Dictionary = data.get("afterHalf", {}) if data.get("afterHalf", {}) is Dictionary else {}
	if after_half.contains("间隔减半"):
		after["intervalMultiplier"] = 0.5
	if after_half.contains("移速翻倍"):
		after["speedMultiplier"] = 2.0
	if after_half.contains("回血"):
		var heal := _regex_float(after_half, "([0-9.]+)", float(after.get("healPerSecond", 0.0)))
		after["healPerSecond"] = heal
	if not after.is_empty():
		data["afterHalf"] = after
	var poison = data.get("poison", {})
	if str(data.get("id", "")) == "BOSS_B" and poison is Dictionary and not poison.is_empty():
		poison["damage"] = _regex_float(str(data.get("param1", "")), "([0-9.]+)\\s*/\\s*秒", float(poison.get("damage", 0.0)))
	if str(data.get("id", "")) == "BOSS_C":
		var param2 := str(data.get("param2", ""))
		data["atkPerEnemy"] = _regex_float(param2, "\\+([0-9.]+)\\s*攻", float(data.get("atkPerEnemy", 0.0)))
		data["healPerEnemy"] = _regex_float(param2, "\\+([0-9.]+)\\s*每", float(data.get("healPerEnemy", 0.0)))


func _apply_live_pact_data(data: Dictionary) -> void:
	if int(data.get("cap", 0)) <= 0:
		data["cap"] = 0
	match str(data.get("id", "")):
		"A01":
			data["teamAttackPct"] = _regex_float(str(data.get("teamPerStack", "")), "攻击\\s*\\+([0-9.]+)%", 1.0)
			data["teamHpPct"] = _regex_float(str(data.get("teamPerStack", "")), "生命\\s*\\+([0-9.]+)%", 1.0)
			data["purgeBonusPct"] = _regex_float(str(data.get("memberExtra", "")), "N[×xX]([0-9.]+)%", 1.0)
		"A02":
			data["teamAttackPct"] = _regex_float(str(data.get("teamPerStack", "")), "攻击\\s*\\+([0-9.]+)%", 1.0)
			data["teamSpeedPct"] = _regex_float(str(data.get("teamPerStack", "")), "攻速\\s*\\+([0-9.]+)%", 1.0)
			data["memberExtraPct"] = _regex_float(str(data.get("memberExtra", "")), "\\+([0-9.]+)%", 2.0)
		"A03":
			data["pulseEvery"] = 5
			data["pulseAmount"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)", 1.0)
			data["memberExtraEvery"] = 20
			data["memberExtraAmount"] = _regex_float(str(data.get("memberExtra", "")), "\\+([0-9.]+)", 1.0)
		"A04":
			data["teamGoldPct"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)%", 1.0)
			data["memberSellPct"] = _regex_float(str(data.get("memberExtra", "")), "\\+([0-9.]+)%", 5.0)
		"A05":
			data["teamAttackPct"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)%", 1.0)
		"A06":
			data["teamSpeedPct"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)%", 1.0)
		"A07":
			data["teamRechargePct"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)%", 1.0)
		"A08":
			data["teamHpPct"] = _regex_float(str(data.get("teamPerStack", "")), "\\+([0-9.]+)%", 1.0)


func _apply_live_event_data(data: Dictionary) -> void:
	match str(data.get("id", "")):
		"EV_A":
			data["baseHpCost"] = int(_regex_float(str(data.get("cost", "")), "生命\\s*-\\s*([0-9]+)", float(data.get("baseHpCost", 2))))
			data["goldGain"] = int(_regex_float(str(data.get("gain", "")), "金币\\s*\\+\\s*([0-9]+)", float(data.get("goldGain", 80))))
		"EV_B", "EV_E":
			data["goldCost"] = int(_regex_float(str(data.get("cost", "")), "金币\\s*-\\s*([0-9]+)", float(data.get("goldCost", 0))))
			data["offerCount"] = int(_regex_float(str(data.get("gain", "")), "([0-9]+)\\s*选", float(data.get("offerCount", 3))))
		"EV_C":
			data["rerollHpCost"] = int(_regex_float(str(data.get("cost", "")), "生命\\s*-\\s*([0-9]+)", float(data.get("rerollHpCost", 1))))
		"EV_D":
			data["baseHpCost"] = int(_regex_float(str(data.get("cost", "")), "生命\\s*-\\s*([0-9]+)", float(data.get("baseHpCost", 2))))
			data["copyCount"] = int(_regex_float(str(data.get("gain", "")), "复制\\s*([0-9]+)", float(data.get("copyCount", 3))))
		"EV_F":
			data["heal"] = int(_regex_float(str(data.get("gain", "")), "\\+\\s*([0-9]+)", float(data.get("heal", 3))))
		"EV_G":
			var stacks := PackedStringArray()
			for token in str(data.get("amount", "")).split("/", false):
				if token.is_valid_float():
					stacks.append(token)
			if stacks.size() >= 3:
				data["stacksByQuality"] = {
					"white": int(stacks[0]), "blue": int(stacks[1]), "gold": int(stacks[2]),
				}


func _apply_live_item_data(data: Dictionary) -> void:
	var effect := str(data.get("effect", ""))
	var zone: Dictionary = data.get("zone", {}).duplicate(true) if data.get("zone", {}) is Dictionary else {}
	var impact: Dictionary = data.get("impact", {}).duplicate(true) if data.get("impact", {}) is Dictionary else {}
	match str(data.get("id", "")):
		"ITEM_HEAL":
			zone["heal"] = _regex_float(effect, "每秒\\s*([0-9.]+)", float(zone.get("heal", 0.0)))
		"ITEM_STRENGTH":
			zone["attackBonus"] = _regex_float(effect, "攻击\\s*[+＋]\\s*([0-9.]+)%", 0.0) / 100.0
		"ITEM_RAGE":
			zone["speedBonus"] = _regex_float(effect, "攻速\\s*[+＋]\\s*([0-9.]+)%", 0.0) / 100.0
		"ITEM_SLOW":
			zone["moveBonus"] = -_regex_float(effect, "移速\\s*[-－]\\s*([0-9.]+)%", 0.0) / 100.0
			zone["speedBonus"] = -_regex_float(effect, "攻速\\s*[-－]\\s*([0-9.]+)%", 0.0) / 100.0
		"ITEM_CHERRY":
			impact["damage"] = _regex_float(effect, "([0-9.]+)\\s*固定伤害", float(impact.get("damage", 0.0)))
			impact["knockback"] = _regex_float(effect, "([0-9.]+)\\s*格击退", float(impact.get("knockback", 0.0)))
		"ITEM_TIMESTOP":
			data["duration"] = _regex_float(effect, "时停\\s*([0-9.]+)\\s*秒", float(data.get("duration", 0.0)))
			impact["status"] = "time_stop"
	if not zone.is_empty():
		data["zone"] = zone
	if not impact.is_empty():
		data["impact"] = impact
	data["castCost"] = economy_action_cost("战斗中使用道具", int(data.get("castCost", 1)))


func _regex_float(text: String, pattern: String, fallback: float) -> float:
	var regex := RegEx.new()
	if regex.compile(pattern) != OK:
		return fallback
	var match := regex.search(text)
	return float(match.get_string(1)) if match != null else fallback


func _apply_progression() -> void:
	var prog = manifest.get("progression", [])
	if prog is Array and not prog.is_empty():
		progression = prog.duplicate(true)
	var nodes = manifest.get("runNodes", [])
	run_nodes = nodes.duplicate(true) if nodes is Array else []


func _apply_spawns() -> void:
	var read := ContentLoaderScript.read_json(DEFAULT_DEMO_SPAWNS)
	if read.ok and read.data.get("spawns") is Array:
		spawns = read.data["spawns"]
		warnings.append("使用 Demo 出怪表；design.json.spawns 仅作参考")
	else:
		warnings.append("未找到 Demo 出怪表，回退 design.json.spawns：%s" % read.error)


static func resolve_live_workbook_path() -> String:
	var candidates: Array[String] = []
	var configured := OS.get_environment(ENV_WORKBOOK_PATH).strip_edges()
	if configured != "":
		candidates.append(configured)
	var project_root := ProjectSettings.globalize_path("res://").simplify_path()
	if OS.has_feature("editor") and not OS.has_feature("standalone_test"):
		candidates.append(project_root.path_join(LIVE_WORKBOOK).simplify_path())
	var executable_dir := OS.get_executable_path().get_base_dir()
	candidates.append(executable_dir.path_join(PACKAGED_WORKBOOK).simplify_path())
	candidates.append(executable_dir.path_join(LIVE_WORKBOOK).simplify_path())
	candidates.append(project_root.path_join(LIVE_WORKBOOK).simplify_path())
	var seen := {}
	for candidate in candidates:
		if seen.has(candidate):
			continue
		seen[candidate] = true
		if FileAccess.file_exists(candidate):
			return candidate
	return ""


static func list_campaigns() -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	for file_name in ContentLoaderScript.list_json(CAMPAIGN_DIR):
		var path := CAMPAIGN_DIR.path_join(file_name)
		var read := ContentLoaderScript.read_json(path)
		if read.ok and bool(read.data.get("visibleInMenu", true)):
			choices.append({"path": path, "title": str(read.data.get("title", file_name.get_basename()))})
	return choices


func load_campaign(path: String) -> void:
	_reset()
	var read := ContentLoaderScript.read_json(path)
	if not read.ok:
		errors.append(read.error)
		return
	var data: Dictionary = read.data
	if data.has("roster"):
		_load_design(DEFAULT_DESIGN)
		_load_abilities(DEFAULT_ABILITIES_DIR)
		manifest = data.roster
		baseline = {"run": data.run}
		_build_definitions()
		for enemy in enemies.values():
			enemy.hp = enemy.hp_base
			enemy.atk = enemy.atk_base
			enemy.interval = enemy.interval_base
		for row in _select_by_id(raw_design.enemies, _manifest_ids("bosses")):
			var boss: Dictionary = bosses[StringName(row.id)]
			boss.hp = row.hpBase
			boss.atk = row.atkBase
			boss.speed = row.speed
			boss.interval = row.intervalBase
			boss.rangeType = row.rangeType
			boss.rangeCells = 1.5 if row.rangeType == "八格" else float(row.rangeParam) / 2.0
	else:
		load_all()
	campaign_path = path
	if data.has("mapTable"):
		var map_read := ContentLoaderScript.read_json(str(data.mapTable))
		if not map_read.ok:
			errors.append(map_read.error)
			return
		map = map_read.data
	campaign_title = str(data.get("title", path.get_file().get_basename()))
	if data.get("schemaVersion") != 1:
		errors.append("%s: 关卡配置 schemaVersion 必须为 1" % campaign_title)
	if _include_campaign_definitions(data, "additionalCards", "cards"):
		_build_cards()
	if _include_campaign_definitions(data, "additionalEnemies", "enemies"):
		_build_enemies()
	if _include_campaign_definitions(data, "additionalBosses", "bosses"):
		_build_bosses()
	var battles = data.get("battles")
	if not battles is Array or battles.is_empty():
		errors.append("%s: battles 必须是非空数组" % campaign_title)
		return
	var rewards = data.get("rewards", {})
	if not rewards is Dictionary:
		errors.append("%s: rewards 必须是对象" % campaign_title)
		return

	progression = []
	run_nodes.clear()
	spawns.clear()
	if data.has("spawnTable"):
		_load_campaign_spawn_table(str(data.spawnTable))
	for index in range(battles.size()):
		var battle := index + 1
		if not battles[index] is Dictionary:
			errors.append("第 %d 场配置必须是对象" % battle)
			continue
		var row: Dictionary = battles[index].duplicate(true)
		var waves = row.get("waves")
		row.erase("waves")
		row["battle"] = battle
		var battle_rewards = row.get("rewards", {})
		if battle_rewards is Dictionary:
			row["rewards"] = _deep_merge(rewards, battle_rewards)
		else:
			errors.append("第 %d 场 rewards 必须是对象" % battle)
		if live_workbook and path == MAIN_CAMPAIGN:
			_apply_live_progression_row(row, battle)
		progression.append(row)
		if waves == null:
			continue
		if not waves is Array:
			errors.append("第 %d 场 waves 必须是数组" % battle)
			continue
		for wave in waves:
			if not wave is Dictionary:
				errors.append("第 %d 场出怪行必须是对象" % battle)
				continue
			wave["battle"] = battle
			spawns.append(wave)
	if live_workbook and path == MAIN_CAMPAIGN:
		_apply_live_spawn_groups()
	_load_campaign_events(data.get("events", {}), battles.size())


func _apply_live_spawn_groups() -> void:
	var cells: Dictionary = raw_design.get("_spawnSheet", {})
	var applied := {}
	var merged: Array = []
	for template in spawns:
		var battle := int(template.battle)
		var group := int(template.get("group", 0))
		var key := Vector2i(battle, group)
		if not applied.has(key):
			var live := WorkbookSpawns.read_group(cells, battle, group)
			var error := str(live.error)
			applied[key] = false
			if live.present:
				var replacement := validate_spawn_edit(battle, group, live.rows)
				error = str(replacement.error)
				if error.is_empty():
					applied[key] = true
					merged.append_array(replacement.rows)
			if not error.is_empty():
				warnings.append("第 %d 关出怪使用内置数据：%s" % [battle, error])
		if not applied[key]:
			merged.append(template)
	spawns = merged


func validate_spawn_edit(battle: int, group: int, waves: Array) -> Dictionary:
	if battle < 1 or battle > progression.size():
		return {"error": "找不到要修改的关卡"}
	var routes := route_ids()
	var rows: Array = []
	var slots := {}
	var boss_template := {}
	if group == 0:
		for template in spawns:
			if int(template.battle) == battle and template.has("enemyPool"):
				boss_template = template
				break
		if boss_template.is_empty():
			return {"error": "找不到本关的 Boss 出怪配置"}
	for index in range(waves.size()):
		var wave: Dictionary = waves[index]
		var id := str(wave.enemyId)
		var time := float(wave.time)
		var interval := float(wave.interval)
		var count := int(wave.count)
		var route := str(wave.routeId)
		if not routes.has(route) or not is_finite(time) or not is_finite(interval) \
				or time < 0.0 or interval < 0.0 or count < 1 or count > 999 or count != float(wave.count):
			return {"error": "第 %d 条出怪的时间、路线、数量或间隔无效" % (index + 1)}
		slots[id] = int(slots.get(id, 0)) + 1
		var row := {"battle": battle, "time": time, "interval": interval, "count": count, "routeId": route}
		if id == WorkbookSpawns.BOSS_ID:
			if group != 0 or count != 1 or slots[id] != 1:
				return {"error": "Boss 关需要一条数量为 1 的 Boss 出怪指令"}
			row["enemyPool"] = boss_template.enemyPool
		else:
			var enemy = enemies.get(StringName(id))
			if enemy == null or id not in WorkbookSpawns.ENEMIES.values():
				return {"error": "第 %d 条出怪的敌人类型无效" % (index + 1)}
			if slots[id] > WorkbookSpawns.slot_limit(group):
				return {"error": "%s最多可填写 %d 条出怪指令" % [enemy.name, WorkbookSpawns.slot_limit(group)]}
			row["enemyId"] = id
		if group > 0:
			row["group"] = group
		rows.append(row)
	if group == 0 and not slots.has(WorkbookSpawns.BOSS_ID):
		return {"error": "Boss 关需要保留 Boss 出怪"}
	if rows.is_empty():
		return {"error": "本组至少需要一条出怪指令"}
	# Keep the sheet's row order for simultaneous entries, as in the JSON importer.
	var indices := range(rows.size())
	indices.sort_custom(func(a: int, b: int) -> bool:
		return a < b if rows[a].time == rows[b].time else rows[a].time < rows[b].time
	)
	return {"error": "", "rows": indices.map(func(index: int): return rows[index])}


func _apply_live_progression_row(row: Dictionary, battle: int) -> void:
	var live_row := {}
	for candidate in raw_design.get("progression", []):
		if candidate is Dictionary and int(candidate.get("battle", 0)) == battle:
			live_row = candidate
			break
	if live_row.is_empty():
		return
	for key in ["drawTarget", "actionPoints", "deploySlots", "postBattlePicks", "enemyCap"]:
		row[key] = int(live_row.get(key, row.get(key, 0)))
	row["shop"] = bool(live_row.get("shop", row.get("shop", false)))
	row["boss"] = str(live_row.get("nodeTypeId", "battle")) == "boss"
	for key in ["mutationRate", "enemyHpMultiplier", "enemyAtkMultiplier"]:
		if live_row.has(key):
			row[key] = live_row[key]
	var live_rewards: Dictionary = live_row.get("rewards", {})
	var row_rewards: Dictionary = row.get("rewards", {})
	row_rewards["baseGold"] = int(live_rewards.get("baseGold", row_rewards.get("baseGold", 30)))
	row_rewards["noDamageBase"] = int(live_rewards.get("baseNoDamage", row_rewards.get("noDamageBase", 10)))
	row_rewards["noDamageTower"] = int(live_rewards.get("towerNoDamage", row_rewards.get("noDamageTower", 10)))
	row_rewards["cap"] = int(live_rewards.get("cap", row_rewards.get("cap", 50)))
	row["rewards"] = row_rewards


func _load_campaign_spawn_table(path: String) -> void:
	var read := ContentLoaderScript.read_json(path)
	if not read.ok:
		errors.append(read.error)
		return
	if read.data.get("schemaVersion") != 1 or not read.data.get("spawns") is Array:
		errors.append("%s: 出怪表须使用 schemaVersion 1 和 spawns 数组" % path)
		return
	spawns.append_array(read.data.spawns)


func _include_campaign_definitions(campaign: Dictionary, field: String, section: String) -> bool:
	var additions = campaign.get(field, [])
	if not additions is Array:
		errors.append("%s: %s 必须是 ID 数组" % [campaign_title, field])
		return false
	if additions.is_empty():
		return false
	var ids := _manifest_ids(section).duplicate()
	for id in additions:
		if not ids.has(id):
			ids.append(id)
	manifest[section] = ids
	return true


func _load_campaign_events(config, battle_count: int) -> void:
	if not config is Dictionary:
		errors.append("关卡配置 events 必须是对象")
		return
	var count = config.get("count", 0)
	if not (count is float or count is int) or count < 0 or int(count) != count:
		errors.append("events.count 必须是非负整数")
		return
	_event_count = int(count)
	var gaps = config.get("afterBattles", range(1, battle_count))
	if not gaps is Array:
		errors.append("events.afterBattles 必须是战斗序号数组")
		return
	for gap in gaps:
		if not (gap is float or gap is int) or int(gap) != gap or gap < 1 or gap >= battle_count or _event_gaps.has(int(gap)):
			errors.append("events.afterBattles 包含重复或越界的场次 %s" % str(gap))
			continue
		_event_gaps.append(int(gap))
	var pool = config.get("pool", events.keys())
	if not pool is Array:
		errors.append("events.pool 必须是事件 ID 数组")
		return
	for event_id in pool:
		var id := str(event_id)
		if not events.has(StringName(id)) or _event_pool.has(id):
			errors.append("events.pool 包含重复或未加载的 ID %s" % id)
			continue
		_event_pool.append(id)
	if _event_count > mini(_event_gaps.size(), _event_pool.size()):
		errors.append("请求 %d 个事件，有 %d 个可插入位置和 %d 个不同事件" % [_event_count, _event_gaps.size(), _event_pool.size()])


func build_run_nodes(rng: RandomNumberGenerator, randomize_fixed_events: bool) -> Array:
	if not run_nodes.is_empty():
		var fixed := run_nodes.duplicate(true)
		if randomize_fixed_events:
			var ids: Array = events.keys()
			ids.sort()
			for node in fixed:
				if node.get("kind") == "event" and not ids.is_empty():
					node["eventId"] = str(ids.pop_at(rng.randi_range(0, ids.size() - 1)))
		return fixed

	var available_gaps := _event_gaps.duplicate()
	var selected_gaps := {}
	for _index in range(_event_count):
		selected_gaps[available_gaps.pop_at(rng.randi_range(0, available_gaps.size() - 1))] = true
	var event_ids := _event_pool.duplicate()
	event_ids.sort()
	var nodes := []
	for row in progression:
		var battle := int(row["battle"])
		var boss := bool(row.get("boss", false)) or str(row.get("nodeTypeId", "")) == "boss"
		nodes.append({"kind": "boss" if boss else "battle", "battle": battle})
		if selected_gaps.has(battle):
			nodes.append({"kind": "event", "eventId": event_ids.pop_at(rng.randi_range(0, event_ids.size() - 1))})
	return nodes


func _normalize_pacts(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for name in raw:
		var pact_name := str(name)
		if pact_name == "" or pact_name == "无":
			continue
		if pact_name_to_id.has(pact_name):
			out.append(str(pact_name_to_id[pact_name]))
		else:
			out.append(pact_name)
	return out


func counts() -> Dictionary:
	return {
		"cards": cards.size(),
		"enemies": enemies.size(),
		"bosses": bosses.size(),
		"pacts": pacts.size(),
		"items": items.size(),
		"events": events.size(),
		"spawns": spawns.size(),
		"battles": progression.size(),
		"nodes": run_nodes.size() if not run_nodes.is_empty() else progression.size() + _event_count,
	}


func route_ids() -> Dictionary:
	var out := {}
	for route in map.get("routes", []):
		if route is Dictionary:
			out[str(route.get("id", ""))] = true
	return out


func baseline_run() -> Dictionary:
	var run = baseline.get("run", {})
	return run if run is Dictionary else {}


static func _deep_merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for key in over.keys():
		if out.has(key) and out[key] is Dictionary and over[key] is Dictionary:
			out[key] = _deep_merge(out[key], over[key])
		else:
			out[key] = over[key]
	return out
