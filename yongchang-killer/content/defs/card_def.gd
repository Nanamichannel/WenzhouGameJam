class_name CardDef
extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")

## 人物卡的只读定义。数值来自 design.json，行为来自 abilities/cards.json。

var id: StringName
var name: String
var quality: String
var quality_id: StringName
var job: String
var hp1: float
var hp2: float
var atk1: float
var atk2: float
var interval: float
var block: int
var pacts: Array[String] = []
var deploy_cost: int
var merge_cost: int
var merge_required: int = 3
var price_three: int
var price_single: int
var sell_full: int
var sell_zero: int
var skill_id: StringName
var note: String

## 行为/放置参数：地形、射程与战斗技能配置。
var terrain: StringName = &"any"      # ground / high / any
var deployment_override: Dictionary = {}
var range_cells: float = 0.0
var skill: Dictionary = {}
var description := ""
var battle_passive: Dictionary = {}

## 能力定义由 AbilityEngine 消费。
var abilities: Array = []


func _init(data: Dictionary = {}) -> void:
	id = StringName(str(data.get("id", "")))
	name = str(data.get("name", ""))
	quality = str(data.get("quality", ""))
	quality_id = StringName(str(data.get("qualityId", "")))
	job = str(data.get("class", ""))
	hp1 = _as_float(data.get("hp1", 0.0))
	hp2 = _as_float(data.get("hp2", 0.0))
	atk1 = _as_float(data.get("atk1", 0.0))
	atk2 = _as_float(data.get("atk2", 0.0))
	interval = _as_float(data.get("interval", 0.0))
	block = int(data.get("block", 0))
	deploy_cost = int(data.get("deployCost", 0))
	merge_cost = int(data.get("mergeCost", 0))
	price_three = int(data.get("priceThree", 0))
	price_single = int(data.get("priceSingle", 0))
	sell_full = int(data.get("sellFull", 0))
	sell_zero = int(data.get("sellZero", 0))
	skill_id = StringName(str(data.get("skillId", "")))
	note = str(data.get("note", ""))
	var passive = data.get("battlePassive", {})
	battle_passive = passive.duplicate(true) if passive is Dictionary else {}

	var raw_pacts = data.get("pacts", [])
	if raw_pacts is Array:
		for pact in raw_pacts:
			var pact_name := str(pact)
			if pact_name != "" and pact_name != "无":
				pacts.append(pact_name)


func deployment_terrain() -> StringName:
	return Geometry.deployment_terrain(terrain, block, skill, deployment_override)


func sale_price(
	star: int, price_override: int, health_ratio: float, shop_stacks: int,
	member_pct_per_stack: float = 5.0
) -> int:
	var discount := maxf(0.1, 0.5 * clampf(health_ratio, 0.0, 1.0))
	var base := float(price_single) * discount
	if star >= 2:
		base *= 2.0 if merge_required == 2 else 3.0
	if price_override >= 0:
		base = float(price_override)
	var member := 1.0 + 0.01 * member_pct_per_stack * shop_stacks if pacts.has("A04") else 1.0
	return roundi(base * member)


static func _as_float(value) -> float:
	if value == null:
		return 0.0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return float(str(value))
