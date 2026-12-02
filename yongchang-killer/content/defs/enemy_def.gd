class_name EnemyDef
extends RefCounted

## 敌人的只读定义。
## 基础字段给小怪，附加字段只给精英。

var id: StringName
var name: String
var kind: String
var hp_base: float
var hp_add: float
var atk_base: float
var atk_add: float
var speed: float
var interval_base: float
var interval_add: float
var range_type: String
var range_param: String
var block: int
var tags: Array[String] = []
var skill1: String
var skill1_param: String
var skill2: String
var skill2_param: String
var plus_minus_note: String
var note: String

## 解析后的值（Demo 基线）。
var hp: float
var atk: float
var interval: float
var attack_kind: StringName

## 预留的通用能力列表与当前敌人战斗参数。
var abilities: Array = []
var blink_cooldown := 0.0
var blink_distance := 0.0
var target_priority := 0
var attack_heal_on_damage := 0.0
var attack_splash_damage := 0.0
var attack_damage_over_time: Dictionary = {}
var blocker_stun_cooldown := 0.0
var blocker_stun_duration := 0.0
var support_skills: Dictionary = {}


func _init(data: Dictionary = {}) -> void:
	id = StringName(str(data.get("id", "")))
	name = str(data.get("name", ""))
	kind = str(data.get("kind", ""))
	hp_base = _as_float(data.get("hpBase", 0.0))
	hp_add = _as_float(data.get("hpAdd", 0.0))
	atk_base = _as_float(data.get("atkBase", 0.0))
	atk_add = _as_float(data.get("atkAdd", 0.0))
	speed = _as_float(data.get("speed", 0.0))
	interval_base = _as_float(data.get("intervalBase", 0.0))
	interval_add = _as_float(data.get("intervalAdd", 0.0))
	range_type = str(data.get("rangeType", ""))
	range_param = str(data.get("rangeParam", ""))
	block = int(data.get("block", 0))
	skill1 = str(data.get("skill1", ""))
	skill1_param = str(data.get("skill1Param", ""))
	skill2 = str(data.get("skill2", ""))
	skill2_param = str(data.get("skill2Param", ""))
	plus_minus_note = str(data.get("plusMinusNote", ""))
	note = str(data.get("note", ""))

	var raw_tags = data.get("tags", [])
	if raw_tags is Array:
		for tag in raw_tags:
			tags.append(str(tag))

	hp = maxf(0.0, hp_base + hp_add)
	atk = maxf(0.0, atk_base + atk_add)
	interval = maxf(0.01, interval_base + interval_add)
	# 策划案 8.1：远近程由普通攻击能力判定；射程写“阻挡”即近战。
	attack_kind = &"melee" if range_type == "阻挡" else &"ranged"
	blink_cooldown = maxf(0.0, float(data.get("blinkCooldown", 0.0)))
	blink_distance = maxf(0.0, float(data.get("blinkDistance", 0.0)))
	target_priority = clampi(int(data.get("targetPriority", 0)), -1, 1)
	attack_heal_on_damage = _as_float(data.get("attackHealOnDamage", 0.0))
	attack_splash_damage = _as_float(data.get("attackSplashDamage", 0.0))
	var periodic = data.get("attackDamageOverTime", {})
	if periodic is Dictionary:
		attack_damage_over_time = periodic.duplicate()
	blocker_stun_cooldown = _as_float(data.get("blockerStunCooldown", 0.0))
	blocker_stun_duration = _as_float(data.get("blockerStunDuration", 0.0))
	var support = data.get("supportSkills", {})
	if support is Dictionary:
		support_skills = support.duplicate(true)


func to_dict() -> Dictionary:
	return {
		"id": str(id),
		"name": name,
		"kind": kind,
		"hpBase": hp_base,
		"hpAdd": hp_add,
		"atkBase": atk_base,
		"atkAdd": atk_add,
		"speed": speed,
		"intervalBase": interval_base,
		"intervalAdd": interval_add,
		"rangeType": range_type,
		"rangeParam": range_param,
		"block": block,
		"tags": tags.duplicate(),
		"skill1": skill1,
		"skill1Param": skill1_param,
		"skill2": skill2,
		"skill2Param": skill2_param,
		"plusMinusNote": plus_minus_note,
		"note": note,
		"blinkCooldown": blink_cooldown,
		"blinkDistance": blink_distance,
		"targetPriority": target_priority,
		"attackHealOnDamage": attack_heal_on_damage,
		"attackSplashDamage": attack_splash_damage,
		"attackDamageOverTime": attack_damage_over_time.duplicate(),
		"blockerStunCooldown": blocker_stun_cooldown,
		"blockerStunDuration": blocker_stun_duration,
		"supportSkills": support_skills.duplicate(true),
	}


static func _as_float(value) -> float:
	if value == null:
		return 0.0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return float(str(value))
