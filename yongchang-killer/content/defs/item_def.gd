class_name ItemDef
extends RefCounted

## 道具定义。提供与 CardDef 相同的“卡牌”字段，便于和人物共用 CardInstance、
## 手牌、牌组、冻结、洗牌、出售流程。
## 道具不部署、不合成；price 是单份基准，商店一次给 3 张，price_three = price × 3。

var data: Dictionary = {}

var id: StringName
var name: String
var price: int
var sell: int
var duration: float
var radius: float
var target: String
var effect: String
var note: String

var kind: StringName = &"item"
var quality_id: StringName = &"item"
var price_three: int
var price_single: int
var merge_required: int = 999
var merge_cost: int = 999
var deploy_cost: int = 999
var block: int = 0
var pacts: Array[String] = []
var terrain: StringName = &"none"
var range_cells: float = 0.0
var skill: Dictionary = {}
var hp1: float = 0.0
var hp2: float = 0.0
var atk1: float = 0.0
var atk2: float = 0.0
var interval: float = 0.0
var abilities: Array = []


func _init(source: Dictionary = {}) -> void:
	data = source
	id = StringName(str(source.get("id", "")))
	name = str(source.get("name", ""))
	price = int(source.get("price", 0))
	sell = int(source.get("sell", 0))
	duration = float(source.get("duration", 0.0))
	radius = float(source.get("radius", 0.0))
	target = str(source.get("target", ""))
	effect = str(source.get("effect", ""))
	note = str(source.get("note", ""))
	price_three = price * 3
	price_single = price


func field(key: String, default_value = null):
	return data.get(key, default_value)
