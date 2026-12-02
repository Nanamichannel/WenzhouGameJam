extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")

var seals: int = 0
var summoned_this_battle := false
var actions: Array[Dictionary] = []


func _init(loadout) -> void:
	seals = loadout.wang_pei_seals


func copy_into_deck(sim, owner, rule: Dictionary) -> int:
	var count := maxi(0, int(rule.get("count", 0)))
	var deployment: Dictionary = rule.get("deploymentOverride", {})
	var base_hp := maxf(1.0, owner.base_max_hp * CardInstance.WANG_PEI_SUMMON_HP_RATIO)
	var hp := maxf(1.0, owner.max_hp * CardInstance.WANG_PEI_SUMMON_HP_RATIO)
	var stats := {"maxHp": base_hp, "carriedMaxHp": hp, "hp": hp, "retinue": true,
		"atk": owner.base_atk, "interval": owner.base_interval,
		"range": owner.range_cells, "block": owner.block_capacity, "kind": owner.attack_kind, "star": owner.star,
		"deploymentOverride": deployment}
	for _i in range(count):
		var uid: int = sim.allocate_settlement_uid()
		sim.deck.append({"uid": uid, "card_id": owner.card_id, "unit": stats})
		actions.append({"kind": "copy_to_deck", "source_uid": owner.run_uid, "uid": uid,
			"cannot_merge": bool(rule.get("cannotMerge", false)), "price_override": int(rule.get("priceOverride", -1)),
			"deployment_override": deployment})
	return count


func add_seal_and_summon(sim, owner, rule: Dictionary) -> Dictionary:
	seals += 1
	var threshold := maxi(1, int(rule.get("threshold", 20)))
	var summoned := 0
	if seals >= threshold and not summoned_this_battle:
		var cells := _closest_free_cells(sim.state)
		for cards in [sim.deck, sim.hand]:
			for raw in cards.duplicate():
				if cells.is_empty():
					break
				if StringName(sim._card_id_of(raw)) != owner.card_id:
					continue
				var unit := _summon_card(sim, owner, raw, cells, rule)
				if unit != null:
					cards.erase(raw)
					actions.append({"kind": "summon_card", "uid": unit.run_uid})
					summoned += 1
		if summoned > 0:
			seals -= threshold
			summoned_this_battle = true
	return {"seals": seals, "summoned": summoned}


func _summon_card(sim, owner, raw, cells: Array[Vector2i], rule: Dictionary) -> BattleUnit:
	var uid := int(raw.get("uid", 0)) if raw is Dictionary else 0
	var definition: Dictionary = raw.get("unit", {}).duplicate() if raw is Dictionary else {}
	if definition.is_empty():
		var card = sim.loadout.card_defs[owner.card_id]
		definition = {"maxHp": card.hp1 * sim.loadout.stat_scale, "atk": card.atk1 * sim.loadout.stat_scale,
			"interval": card.interval, "range": card.range_cells, "block": card.block, "kind": owner.attack_kind}
	var terrain := Geometry.deployment_terrain(&"any", int(definition.get("block", 0)), {}, definition.get("deploymentOverride", {}))
	var cell_index := cells.find_custom(func(cell): return Geometry.can_deploy(sim.state.map, cell, terrain))
	if cell_index < 0:
		return null
	if uid <= 0:
		uid = sim.allocate_settlement_uid()
	var hp := maxf(1.0, owner.base_max_hp * float(rule.get("hpRatio", CardInstance.WANG_PEI_SUMMON_HP_RATIO)))
	definition.merge({
		"runUid": uid, "defId": owner.card_id, "cardId": owner.card_id, "name": owner.name + "·召唤物",
		"terrain": &"any", "maxHp": hp, "carriedMaxHp": hp, "hp": hp, "skill": {}, "battlePassive": {},
		"retinue": true, "targetPriority": int(rule.get("targetPriority", 1)),
	}, true)
	var unit: BattleUnit = sim.spawn_allied_summon(owner, cells[cell_index], definition)
	if unit != null:
		cells.remove_at(cell_index)
	return unit


func _closest_free_cells(state) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var enemies: Array[Vector2] = []
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if enemy.alive:
			enemies.append(enemy.pos)
	if enemies.is_empty():
		return cells

	var occupied := {}
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally.alive:
			occupied[ally.cell] = true
	var distances := {}
	var rows: Array = state.map.get("cells", [])
	for y in range(rows.size()):
		for x in range(str(rows[y]).length()):
			var cell := Vector2i(x, y)
			if occupied.has(cell) or not Geometry.can_deploy(state.map, cell, &"any"):
				continue
			var position := Geometry.cell_to_world(cell)
			var distance := INF
			for enemy in enemies:
				distance = minf(distance, position.distance_squared_to(enemy))
			distances[cell] = distance
			cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if distances[a] != distances[b]:
			return distances[a] < distances[b]
		return a.y < b.y if a.y != b.y else a.x < b.x
	)
	return cells
