extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")

var zone: Dictionary = {} # 任一小塔的最新命中会替换这一个全场圆区。
var map: Dictionary={}
var _towers_by_owner: Dictionary = {}


func spawn(sim, owner) -> int:
	var definition: Dictionary = owner.skill_config.watchtowers
	var tower_definition: Dictionary = definition.tower
	var terrain := Geometry.deployment_terrain(StringName(tower_definition.get("terrain", "any")), int(tower_definition.get("block", 0)), {})
	var cells := _summon_cells(sim, owner, int(definition.count), terrain)
	var towers: Array[int] = []
	for cell in cells:
		var tower = sim.spawn_allied_summon(owner, cell, tower_definition)
		if tower != null:
			towers.append(tower.uid)
	if not towers.is_empty():
		_towers_by_owner[owner.uid] = towers
	return towers.size()


func _summon_cells(sim, owner, count: int, terrain: StringName) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if count <= 0:
		return cells
	var occupied: Dictionary = {}
	for uid in sim.state.ally_uids():
		var ally = sim.state.get_unit(uid)
		if ally.alive:
			occupied[ally.cell] = true
	var forward := -Geometry.behind_offset(owner.cell, sim.state.map.get("cells", []))
	if forward == Vector2i.ZERO:
		forward = Vector2i.RIGHT
	var right := Vector2i(-forward.y, forward.x)
	var adjacent := [forward, right, -right, -forward, forward + right, forward - right, -forward + right, -forward - right]
	# Summon placement is independent of the owner's newly standardized melee range.
	var radius: float = float(owner.skill_config.watchtowers.get("summonRadius",3.0))
	for offset in adjacent:
		var cell: Vector2i = owner.cell + offset
		if _available_cell(sim.state.map, cell, occupied, offset, radius, terrain):
			cells.append(cell)
			if cells.size() == count:
				return cells
	# 内圈已经按朝向尝试完毕。余下位置逐圈筛选，每圈内用本场随机流取样。
	for distance in range(2, floori(radius) + 1):
		var ring: Array[Vector2i] = []
		for y in range(-distance, distance + 1):
			for x in range(-distance, distance + 1):
				var offset := Vector2i(x, y)
				var cell: Vector2i = owner.cell + offset
				if maxi(absi(x), absi(y)) == distance and _available_cell(sim.state.map, cell, occupied, offset, radius, terrain):
					ring.append(cell)
		while cells.size() < count and not ring.is_empty():
			var index: int = sim.state.rng.randi_range(0, ring.size() - 1)
			cells.append(ring.pop_at(index))
	return cells


func _available_cell(map: Dictionary, cell: Vector2i, occupied: Dictionary, offset: Vector2i, radius: float, terrain: StringName) -> bool:
	return Vector2(offset).length_squared() <= radius * radius and not occupied.has(cell) and Geometry.can_deploy(map, cell, terrain)


func reaches(state, owner_uid: int, position: Vector2) -> bool:
	for uid in _towers_by_owner.get(owner_uid, []):
		var tower = state.get_unit(uid)
		if tower != null and tower.alive and Geometry.in_cells(tower.pos, position, tower.range_cells,state.map):
			return true
	return false


func ranges(state, owner_uid: int) -> Array[Dictionary]:
	var areas: Array[Dictionary] = []
	for uid in _towers_by_owner.get(owner_uid, []):
		var tower = state.get_unit(uid)
		if tower != null and tower.alive:
			areas.append({"center": tower.pos, "radius": tower.range_cells})
	return areas


func advance(now: float) -> void:
	if not zone.is_empty() and now + 0.000001 >= float(zone.until):
		zone.clear()


func move_slow(position: Vector2, now: float) -> float:
	return float(zone.moveSlow) if _in_zone(position, now) else 0.0


func landed(sim, attacker, enemy) -> void:
	if not attacker.alive or not enemy.is_enemy():
		return
	if attacker.summoner_uid > 0:
		var owner = sim.state.get_unit(attacker.summoner_uid)
		if owner != null and attacker.uid in _towers_by_owner.get(owner.uid, []):
			var rule: Dictionary = owner.skill_config.watchtowers.zone
			zone = {
				"ownerUid": owner.uid, "center": enemy.pos,
				"radius": float(rule.radius), "moveSlow": float(rule.moveSlow),
				"until": sim.state.time + float(rule.duration),
				"blastMultiplier": float(rule.blastMultiplier), "blastStun": float(rule.blastStun),
			}
	elif not zone.is_empty() and zone.ownerUid == attacker.uid and _in_zone(enemy.pos, sim.state.time):
		_detonate(sim, attacker)


func tower_destroyed(sim, tower) -> void:
	var towers: Array = _towers_by_owner.get(tower.summoner_uid, [])
	if not towers.has(tower.uid):
		return
	towers.erase(tower.uid)
	var owner = sim.state.get_unit(tower.summoner_uid)
	if owner != null:
		_detonate(sim, owner)


func end_cast(sim, owner) -> void:
	if not _towers_by_owner.has(owner.uid):
		return
	var towers: Array = _towers_by_owner[owner.uid]
	_towers_by_owner.erase(owner.uid)
	for uid in towers:
		var tower = sim.state.get_unit(uid)
		if tower != null:
			sim.retire_allied_summon(tower)
	_detonate(sim, owner, true)


func _in_zone(position: Vector2, now: float) -> bool:
	return not zone.is_empty() and now + 0.000001 < float(zone.until) and Geometry.in_cells(zone.center, position, zone.radius,map)


func _detonate(sim, owner, ending_skill: bool = false) -> void:
	advance(sim.state.time)
	if zone.is_empty() or zone.ownerUid != owner.uid:
		return
	var blast := zone
	zone = {}
	var damage: float = sim.effective_atk(owner) * float(blast.blastMultiplier) * maxf(0.0, 1.0 + sim.damage_bonus(owner, ending_skill))
	var targets: Array = []
	for uid in sim.state.enemy_uids():
		var enemy = sim.state.get_unit(uid)
		if enemy.alive and Geometry.in_cells(blast.center, enemy.pos, blast.radius,sim.state.map):
			targets.append(enemy)
	var center: Vector2 = blast.center
	sim.state.add_fx("watchtower_blast", {"pos": [center.x, center.y]})
	for hit in range(2):
		for enemy in targets:
			if not enemy.alive:
				continue
			var before: float = enemy.hp
			sim._apply_damage(owner, enemy, damage)
			if hit == 1 and enemy.alive and enemy.hp < before:
				sim._apply_status(enemy, "stun", float(blast.blastStun), 0.0, owner.uid)
