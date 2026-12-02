class_name SpawnEvent
extends RefCounted

## 一条出怪指令（只读）。运行时不修改。

var battle: int
var time: float
var enemy_id: StringName
var route_id: StringName
var count: int
var interval: float
var row: int
var note: String
var uses_mutation_stats: bool
var mutation_slots: Array[int] = []
var valid_mutation_slots := true


func _init(data: Dictionary = {}, row_index: int = 0) -> void:
	battle = int(data.get("battle", 0))
	time = float(data.get("time", 0.0))
	enemy_id = StringName(str(data.get("enemyId", "")))
	route_id = StringName(str(data.get("routeId", "")))
	count = int(data.get("count", 0))
	interval = maxf(0.0, float(data.get("interval", 0.0)))
	row = row_index
	note = str(data.get("note", ""))
	uses_mutation_stats = data.has("mutationSlots")
	if uses_mutation_stats:
		var slots = data.mutationSlots
		if not slots is Array:
			valid_mutation_slots = false
			return
		for slot in slots:
			if not (slot is int or slot is float) or slot < 0 or slot >= count or int(slot) != slot or mutation_slots.has(int(slot)):
				valid_mutation_slots = false
				return
			mutation_slots.append(int(slot))
