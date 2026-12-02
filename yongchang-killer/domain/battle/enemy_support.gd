extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")

var _casters: Dictionary = {}


func register(unit, rules: Dictionary, now: float) -> void:
	_casters[unit.uid] = {
		"rules": rules,
		"pulse_at": now + float(rules.pulse.initialDelay),
		"summon_at": now + float(rules.summon.initialDelay),
	}


func advance(sim) -> void:
	var now: float = sim.state.time + 0.000001
	for uid in _casters.keys():
		var caster = sim.state.get_unit(uid)
		if caster == null or not caster.alive:
			_casters.erase(uid)
			continue
		if sim._cannot_act(caster):
			continue
		var cast: Dictionary = _casters[uid]
		var rules: Dictionary = cast.rules
		if now >= cast.pulse_at:
			_pulse(sim, caster, rules.pulse)
			cast.pulse_at = sim.state.time + float(rules.pulse.cooldown)
		if now >= cast.summon_at:
			_summon(sim, caster, rules.summon)
			cast.summon_at = sim.state.time + float(rules.summon.cooldown)


func _pulse(sim, caster, rule: Dictionary) -> void:
	sim._actor_action(caster,"pulse")
	for unit in sim.state.units.values():
		if unit == caster or not unit.alive or unit.attack_kind == &"none" or sim.has_status(unit, "time_stop"):
			continue
		if not Geometry.in_cells(caster.pos, unit.pos, float(rule.radius),sim.state.map):
			continue
		var attack_status := "flat_attack_up" if unit.is_enemy() else "flat_attack_down"
		var move_status := "flat_move_up" if unit.is_enemy() else "flat_move_down"
		sim._apply_status(unit, attack_status, float(rule.duration), float(rule.attack), caster.uid)
		sim._apply_status(unit, move_status, float(rule.duration), float(rule.moveSpeed), caster.uid)


func _summon(sim, caster, rule: Dictionary) -> void:
	var occupied := {}
	for unit in sim.state.units.values():
		if unit.alive:
			occupied[Geometry.world_to_cell(unit.pos)] = true
	var count := 0
	var step := Geometry.CELL_SIZE * 0.5
	var remaining: float = caster.route.length - caster.route_distance
	for offset in range(1, ceili(remaining / step)):
		var distance: float = caster.route_distance + offset * step
		if caster.route.is_finished(distance):
			break
		var pos: Vector2 = caster.route.position_at(distance)
		var cell := Geometry.world_to_cell(pos)
		if occupied.has(cell) or Geometry.cell_mark(sim.state.map, cell) not in ["D", "R"]:
			continue
		var unit := BattleUnit.new()
		unit.side = &"enemy"
		unit.def_id = &"SUPPORT_DECOY"
		unit.name = "嘲讽诱饵"
		unit.hp = maxf(1.0, float(rule.hp) * sim.loadout.enemy_hp_multiplier)
		unit.max_hp = unit.hp
		unit.base_max_hp = unit.max_hp
		unit.attack_kind = &"none"
		unit.target_priority = 1
		unit.summoner_uid = caster.uid
		unit.cell = cell
		unit.pos = pos
		unit.route_id = caster.route_id
		unit.route = caster.route
		unit.route_distance = distance
		unit.stopped = true
		sim.state.add_unit(unit)
		occupied[cell] = true
		sim.state.add_fx("enemy_support_summon", {"pos": pos})
		count += 1
		if count==1:sim._actor_action(caster,"summon")
		if count >= int(rule.count):
			return
