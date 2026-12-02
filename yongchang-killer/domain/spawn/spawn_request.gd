class_name SpawnRequest
extends RefCounted

## 一次生成请求。token 是唯一身份，不用节点或数组下标做回调身份。

enum Stats { BASE, MUTATED }

var token: int
var enemy_id: StringName
var route_id: StringName
var is_boss: bool
var stats := Stats.BASE


func _init(p_token: int = 0, p_enemy_id: StringName = &"", p_route_id: StringName = &"", p_is_boss: bool = false) -> void:
	token = p_token
	enemy_id = p_enemy_id
	route_id = p_route_id
	is_boss = p_is_boss
