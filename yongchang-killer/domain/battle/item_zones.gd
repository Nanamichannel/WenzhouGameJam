extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")
const TIME_EPSILON := 0.000001

var zones: Array[Dictionary] = []
var map: Dictionary={}


func add(definition, center: Vector2, now: float) -> void:
	var effect: Dictionary = definition.field("zone")
	var interval := float(effect.get("healInterval", 0.0))
	zones.append({
		"id": definition.id,
		"center": center,
		"radius": definition.radius,
		"until": now + definition.duration,
		"nextHeal": now + interval,
		"effect": effect,
	})


func modifier(unit, key: String, now: float) -> float:
	var amount := 0.0
	var counted := {}
	for zone in zones:
		var effect: Dictionary = zone.effect
		if now + TIME_EPSILON >= float(zone.until) or not effect.has(key):
			continue
		if not counted.has(zone.id) and _includes(zone, unit):
			amount += float(effect[key])
			counted[zone.id] = true
	return amount


func advance(state) -> void:
	for index in range(zones.size()):
		var zone := zones[index]
		var effect: Dictionary = zone.effect
		var interval := float(effect.get("healInterval", 0.0))
		if interval <= 0.0:
			continue
		while float(zone.nextHeal) <= minf(state.time, zone.until) + TIME_EPSILON:
			for uid in state.ally_uids():
				var unit = state.get_unit(uid)
				if not unit.alive or unit.hp >= unit.max_hp or not _includes(zone, unit):
					continue
				if _earlier_healing_zone_covers(index, unit, zone.nextHeal):
					continue
				state.heal_unit(unit, float(effect.get("heal", 0.0)))
			zone.nextHeal += interval
	for index in range(zones.size() - 1, -1, -1):
		if state.time + TIME_EPSILON >= float(zones[index].until):
			zones.remove_at(index)


func _earlier_healing_zone_covers(index: int, unit, at: float) -> bool:
	for earlier_index in range(index):
		var earlier := zones[earlier_index]
		if earlier.id == zones[index].id and at <= float(earlier.until) + TIME_EPSILON and _includes(earlier, unit):
			return true
	return false


func _includes(zone: Dictionary, unit) -> bool:
	return unit.side == StringName(str(zone.effect.get("side", ""))) and Geometry.in_cells(zone.center, unit.pos, zone.radius,map)
