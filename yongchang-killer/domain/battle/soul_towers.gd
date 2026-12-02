extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")

## 自爆与技能结束消费同一份原塔复位记录。

var exiled_uids: Dictionary = {}
var moved_originals: Dictionary = {}
var _casts: Dictionary = {}


func begin(sim, owner, rule: Dictionary) -> Dictionary:
	var towers: Array[Dictionary] = []
	var attack_bonus := 0.0
	var speed_bonus := 0.0
	for original in sim._initial_allies:
		var victim = sim.state.get_unit(original.uid)
		if victim == null or not victim.alive or victim.uid == owner.uid or victim.is_summon():
			continue
		var definition: Dictionary = original.definition.duplicate()
		definition.hp = victim.base_max_hp
		definition.carriedMaxHp = victim.base_max_hp
		towers.append({
			"victim": victim, "definition": definition,
			"demon_definition": _snapshot_demon(sim, victim),
		})
		attack_bonus += float(rule.attackByStar.get(str(victim.star), 0.5))
		speed_bonus += float(rule.speedByStar.get(str(victim.star), 0.175))

	for record in towers:
		var victim = record.victim
		sim._kill(victim, null, {}, {"b01_exiled": true})
		sim.state.units.erase(victim.uid)
		exiled_uids[victim.uid] = true
		if victim.run_uid > 0:
			var row := {"uid": victim.run_uid, "card_id": victim.card_id, "unit": record.definition}
			sim.deck.append(row)
			record["deck_card"] = row

	owner.active_skill_overrides["attackBonus"] = attack_bonus
	owner.active_skill_overrides["speedBonus"] = speed_bonus
	owner.active_skill_overrides["targets"] = 1 + towers.size()
	var demons := {}
	var demon_rule: Dictionary = rule.get("demon", {})
	_casts[owner.uid] = {"owner": owner, "demons": demons, "rule": demon_rule}
	for record in towers:
		var demon = sim.spawn_allied_summon(owner, record.victim.cell, record.demon_definition)
		if demon == null:
			_restore_original(sim, record)
			continue
		demon.b01_demon = true
		sim.state.add_fx("soul_tower_created", {"cell": demon.cell})
		demon.hp = demon.base_max_hp
		demon.max_hp = demon.base_max_hp
		demon.b01_hit_limit = maxi(1, int(demon_rule.get("hitLimit", 10)))
		demons[demon.uid] = record
		_blast(sim, owner, demon, float(demon_rule.get("spawnMultiplier", 1.5)),
			float(demon_rule.get("spawnStun", 2.0)), float(demon_rule.get("blastRadius", 1.5)))
	return {"towers": towers.size(), "demons": demons.size(), "attackBonus": attack_bonus, "speedBonus": speed_bonus}


func _snapshot_demon(sim, victim) -> Dictionary:
	return {
		"defId": "B01_SOUL_TOWER", "name": "杜槐·塔魔",
		"hp": victim.max_hp, "maxHp": victim.max_hp,
		"atk": sim.effective_atk(victim), "interval": sim.effective_interval(victim),
		"range": sim.effective_range(victim), "block": victim.block_capacity, "kind": str(victim.attack_kind),
		"deploymentOverride": {"terrain": "any", "blockAdjacentFromHigh": victim.blocks_adjacent_road},
		"skill": {"baseRangePattern": str(sim.effective_range_pattern(victim))},
		"retinue": true, "targetPriority": 1,
	}


func on_demon_damaged(sim, demon) -> void:
	demon.b01_damage_hits += 1
	if demon.b01_damage_hits < demon.b01_hit_limit:
		return
	var cast: Dictionary = _casts[demon.summoner_uid]
	var record: Dictionary = cast.demons[demon.uid]
	cast.demons.erase(demon.uid)
	_blast(sim, cast.owner, demon, float(cast.rule.get("selfBlastMultiplier", 3.0)),
		float(cast.rule.get("selfBlastStun", 3.0)))
	sim._kill(demon)
	sim.state.add_fx("soul_tower_exploded", {"pos": demon.pos})
	_restore_original(sim, record)


func _blast(sim, source, demon, multiplier: float, stun: float, radius: float = -1.0) -> void:
	for uid in sim.state.enemy_uids():
		var enemy = sim.state.get_unit(uid)
		if not enemy.alive or sim.has_status(enemy, "time_stop"):
			continue
		var in_range: bool = Geometry.in_cells(demon.pos, enemy.pos, radius,sim.state.map) if radius >= 0.0 else sim._in_attack_range(demon, enemy)
		if in_range:
			sim._apply_damage(source, enemy, demon.base_atk * multiplier)
			if enemy.alive:
				sim._apply_status(enemy, "stun", stun, 0.0, source.uid)
	sim.state.add_fx("soul_tower_blast", {"pos": [demon.pos.x, demon.pos.y], "radius": radius if radius >= 0.0 else sim.effective_range(demon)})


func _restore_original(sim, record: Dictionary) -> void:
	var victim = record.victim
	if record.has("deck_card"):
		var index: int = sim.deck.find(record.deck_card)
		if index < 0:
			var in_hand: bool = sim.hand.any(func(row): return int(row.get("uid", 0)) == victim.run_uid)
			moved_originals[victim.uid] = "hand" if in_hand else "removed"
			return
		sim.deck.remove_at(index)

	var original = sim._create_ally(record.definition, victim.uid)
	sim._recompute_ally_hp(original)
	sim.state.add_fx("soul_tower_restored", {"pos": original.pos})
	if bool(original.skill_config.get("holdsItems", false)):
		sim.item_revision += 1


func end_cast(sim, owner) -> bool:
	if owner == null or not _casts.has(owner.uid):
		return false
	var cast: Dictionary = _casts[owner.uid]
	_casts.erase(owner.uid)
	for demon_uid in cast.demons:
		var demon = sim.state.get_unit(demon_uid)
		if demon != null and demon.alive:
			sim._kill(demon)
		_restore_original(sim, cast.demons[demon_uid])
	return true


func finish_all(sim) -> void:
	for owner_uid in _casts.keys().duplicate():
		end_cast(sim, _casts[owner_uid].owner)
