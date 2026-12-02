extends RefCounted

const PACT_FIELDS := {
	"A01": {"teamAttackPct": 1.0, "teamHpPct": 1.0, "purgeBonusPct": 1.0},
	"A02": {"teamAttackPct": 1.0, "teamSpeedPct": 1.0, "memberExtraPct": 2.0},
	"A03": {"pulseEvery": 5, "pulseAmount": 1, "memberExtraEvery": 20, "memberExtraAmount": 1},
	"A04": {"teamGoldPct": 1.0, "memberSellPct": 5.0},
	"A05": {"teamAttackPct": 1.0},
	"A06": {"teamSpeedPct": 1.0},
	"A07": {"teamRechargePct": 1.0},
	"A08": {"teamHpPct": 1.0},
}
const LABELS := {
	"levels": "开战前层数",
	"teamAttackPct": "全队攻击（%／层）", "teamHpPct": "全队最大生命（%／层）",
	"teamSpeedPct": "全队攻速（%／层）", "teamGoldPct": "战后金币（%／层）",
	"teamRechargePct": "全队技力回转（%／层）", "memberSellPct": "成员售价（%／层）",
	"purgeBonusPct": "每剔除一张卡的成员额外加成（%）", "memberExtraPct": "成员额外加成（%／层）",
	"pulseEvery": "每多少层触发一次全队推进", "pulseAmount": "每次全队推进的层数",
	"memberExtraEvery": "每多少层触发一次成员加层", "memberExtraAmount": "每次成员额外层数",
	"required": "所需技力", "duration": "持续时间（秒）", "cooldown": "冷却（秒）",
	"interval": "间隔（秒）", "threshold": "触发阈值", "count": "数量", "amount": "数量／层数",
	"targets": "目标数", "healUses": "治疗次数", "charges": "充能次数", "healRatio": "治疗比例",
	"multiplier": "倍率", "attackBonus": "攻击加成", "damageBonus": "伤害加成", "speedBonus": "攻速加成",
	"healthBonus": "生命加成", "blockBonus": "阻挡加成",
	"rangeDiameter": "人物攻击范围（直径，格）", "rangeOverride": "攻击范围（半径，格）",
	"radius": "半径（格）", "energyPerCast": "每次施放增加的技力", "damage": "伤害",
	"mergeRequired": "首次升星所需同名卡数",
}


static func pact_values(id: String, definition: Dictionary) -> Dictionary:
	var fields: Dictionary = PACT_FIELDS.get(id, {})
	var values := {}
	for key in fields:
		values[key] = definition.get(key, fields[key])
	return values


static func skill_source(card) -> Dictionary:
	return {"skill": card.skill, "battlePassive": card.battle_passive, "abilities": card.abilities,
		"mergeRequired": card.merge_required}


static func numeric_fields(source: Variant, prefix: String = "") -> Dictionary:
	var fields := {}
	if source is Dictionary:
		for key in source:
			fields.merge(numeric_fields(source[key], str(key) if prefix.is_empty() else prefix + "/" + str(key)))
	elif source is Array:
		for index in range(source.size()):
			fields.merge(numeric_fields(source[index], prefix + "/" + str(index)))
	elif source is int or source is float:
		fields[prefix] = source
	return fields


static func update_numeric_fields(source: Variant, edits: Dictionary, prefix: String = "") -> Variant:
	if source is Dictionary:
		var copy := {}
		for key in source:
			copy[key] = update_numeric_fields(source[key], edits, str(key) if prefix.is_empty() else prefix + "/" + str(key))
		return copy
	if source is Array:
		var copy := []
		for index in range(source.size()):
			copy.append(update_numeric_fields(source[index], edits, prefix + "/" + str(index)))
		return copy
	if (source is int or source is float) and edits.has(prefix) and valid_number(prefix, edits[prefix]):
		return edits[prefix]
	return source


static func valid_number(key: String, value: Variant) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	if key in ["pulseEvery", "memberExtraEvery"]:
		return value >= 1 and value == floorf(value)
	if key == "mergeRequired":
		return value >= 1 and value <= 100 and value == floorf(value)
	if key in ["levels", "pulseAmount", "memberExtraAmount", "deploySlots"]:
		return value >= 0 and value <= 1000000 and value == floorf(value)
	if key in ["enemyHpMultiplier", "enemyAtkMultiplier"]:
		return value >= 0
	if key in ["rangeDiameter", "rangeOverride"] or key.get_file() == "rangeOverride":
		return value >= 0
	if key.ends_with("Pct") and "/" not in key:
		return value >= 0
	var leaf := key.get_file()
	if leaf in ["count", "targets", "charges", "healUses", "copies", "hitLimit", "blockBonus"] or "/targetsByStar/" in key:
		return value >= 0 and value <= 100000 and value == floorf(value)
	if leaf in ["interval", "tickInterval", "selfDamageInterval"]:
		return value > 0
	return true


static func label_for(key: String) -> String:
	if "/" not in key:
		return LABELS.get(key, key)
	var parts := key.split("/")
	var section: String = {"skill": "技能", "battlePassive": "被动", "abilities": "触发效果"}.get(parts[0], parts[0])
	var leaf := parts[-1]
	var suffix: String = LABELS.get(leaf, leaf)
	if parts.size() > 2:
		return "%s · %s · %s" % [section, "/".join(parts.slice(1, -1)), suffix]
	return "%s · %s" % [section, suffix]
