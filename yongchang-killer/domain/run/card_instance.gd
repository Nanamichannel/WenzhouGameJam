class_name CardInstance
extends RefCounted

const WANG_PEI_SUMMON_HP_RATIO := 0.1

## 本局中的一张具体卡。同一 uid 在任意时刻只属于一个区域。

var uid: int = 0
var def_id: StringName
var kind: StringName = &"character"  # character / item
var star: int = 1
var upgrades: int = 0
var zone: StringName = &"deck"      # deck / hand / field
var hp: float = 1.0
var max_hp: float = 1.0
var flags: Dictionary = {}
var price_override: int = -1
var base_scale: float = 1.0
var deployment_override: Dictionary = {}
var shop_spend_remainder: int = 0
var is_retinue: bool = false
var deploy_order: int = 0
var cell: Vector2i = Vector2i(-1, -1)
var facing: StringName = &"left"


func is_frozen() -> bool:
	return bool(flags.get("frozen", false))


func has_flag(flag: String) -> bool:
	return bool(flags.get(flag, false))


func is_wang_pei_battle_copy() -> bool:
	# 旧复制牌通过原有的合成禁用与高台阻挡标记识别。
	return def_id == &"B05" and (has_flag("wang_pei_battle_copy") or
		(has_flag("cannot_merge") and bool(deployment_override.get("blockAdjacentFromHigh", false))))
