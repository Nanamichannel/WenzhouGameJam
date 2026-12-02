class_name BattleSim
extends RefCounted

## M2 战斗模拟：在 M1 基础上接入能力引擎、技力/强化普攻、状态与盟约层数。
## 纯数据，不依赖 Node / SceneTree，可在 headless 下逐 tick 测试。

const Geometry = preload("res://domain/battle/geometry.gd")
const RouteScript = preload("res://domain/battle/route.gd")
const UnitScript = preload("res://domain/battle/battle_unit.gd")
const StateScript = preload("res://domain/battle/battle_state.gd")
const StatusScript = preload("res://domain/battle/status_instance.gd")
const SpawnCatalogScript = preload("res://domain/spawn/spawn_catalog.gd")
const SpawnDirectorScript = preload("res://domain/spawn/spawn_director.gd")
const SpawnRequestScript = preload("res://domain/spawn/spawn_request.gd")
const AbilityEngineScript = preload("res://domain/effects/ability_engine.gd")
const PactStats = preload("res://domain/effects/pact_stats.gd")
const ItemZonesScript = preload("res://domain/battle/item_zones.gd")
const WatchtowersScript = preload("res://domain/battle/watchtowers.gd")
const SoulTowersScript = preload("res://domain/battle/soul_towers.gd")
const RetinueScript = preload("res://domain/battle/retinue.gd")
const EnemySupportScript = preload("res://domain/battle/enemy_support.gd")
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")
const SkillProjectiles = preload("res://domain/battle/skill_projectiles.gd")
const SkillMelee = preload("res://domain/battle/skill_melee.gd")
var _pending_skill_projectiles: Array[Dictionary] = []
var skill_projectile_speed := SkillProjectiles.DEFAULT_SPEED
var skill_melee_speed := 1.0
const SUMMED_STATUSES := [&"slow", &"vulnerability"]

var state
var loadout
var errors: Array[String] = []

var pacts: Dictionary = {}
var hand: Array = []                     # Array[Dictionary] {card_id, order}
var deck: Array = []                     # 持有牌记录，沙盒可用卡牌 ID 字符串。
var ability_engine
var action_points := 0
var item_revision := 0
var item_zones = ItemZonesScript.new()
var watchtowers = WatchtowersScript.new()
var soul_towers = SoulTowersScript.new()
var retinue
var enemy_support = EnemySupportScript.new()
var _summon_mutation_rng := RandomNumberGenerator.new()
var _item_actions: Array[Dictionary] = []
var _spent_items: Dictionary = {}
var _item_recovery_used := false

var _routes: Dictionary = {}
var _enemy_defs: Dictionary = {}
var _boss_defs: Dictionary = {}
var _cards: Dictionary = {}
var _next_hand_order: int = 1
var _initial_allies: Array = []
var _initial_pacts: Dictionary = {}
var _temporary_pacts: Dictionary = {} # battle unit uid -> pact ID -> stacks
var _speed_aura_losses: Dictionary = {} # enemy uid -> source uid -> absolute move and attack rate loss
var _damage_guard_uids: Array[int] = []
var _periodic_damage_sources: Dictionary = {} # 单场内保留持续伤害的施加来源，阵亡后仍可归属击杀。
var _next_settlement_uid: int = 1


func setup(p_loadout) -> bool:
	_pending_skill_projectiles.clear()
	errors.clear()
	loadout = p_loadout
	if loadout == null:
		errors.append("loadout 为空")
		return false

	errors.append_array(loadout.errors)

	state = StateScript.new()
	_initial_allies = []
	action_points = loadout.action_points
	item_revision = 0
	item_zones = ItemZonesScript.new()
	watchtowers = WatchtowersScript.new()
	soul_towers = SoulTowersScript.new()
	retinue = RetinueScript.new(loadout)
	enemy_support = EnemySupportScript.new()
	_next_settlement_uid = maxi(1, int(loadout.next_card_uid))
	for row in loadout.allies:
		_next_settlement_uid = maxi(_next_settlement_uid, int(row.get("runUid", 0)) + 1)
	for raw in loadout.deck + loadout.hand:
		if raw is Dictionary:
			_next_settlement_uid = maxi(_next_settlement_uid, int(raw.get("uid", 0)) + 1)
	_item_actions.clear()
	_spent_items = loadout.spent_items.duplicate()
	_item_recovery_used = loadout.item_recovery_used
	state.base_hp = loadout.base_hp
	state.base_max_hp = maxi(loadout.base_hp, loadout.base_max_hp)
	state.map = loadout.map
	item_zones.map=state.map
	watchtowers.map=state.map
	state.rng.seed = loadout.seed
	_summon_mutation_rng.seed = loadout.seed ^ 16937

	_cards = loadout.card_defs
	pacts = loadout.pacts.duplicate(true) if loadout.pacts is Dictionary else {}
	_initial_pacts = pacts.duplicate(true)
	_temporary_pacts.clear()
	_speed_aura_losses.clear()
	_damage_guard_uids.clear()
	_periodic_damage_sources.clear()
	deck = loadout.deck.duplicate(true) if loadout.deck is Array else []
	hand = []
	_next_hand_order = 1
	for raw in loadout.hand:
		_append_hand_card(raw)

	ability_engine = AbilityEngineScript.new()
	_register_ability_actions()

	_enemy_defs = loadout.enemy_defs
	_boss_defs = loadout.boss_defs
	_build_routes()
	_create_allies()
	_recompute_ally_stats()

	var events: Array = SpawnCatalogScript.build(loadout.spawn_rows, loadout.battle_index)
	if events.is_empty():
		errors.append("场景没有出怪事件")
	errors.append_array(SpawnCatalogScript.validate(events, _routes, _enemy_defs))

	state.director = SpawnDirectorScript.new()
	state.director.setup(events)
	if errors.is_empty():
		ability_engine.fire(&"battle_start", ability_entries(), {"time": state.time, "sim": self})
	state.director.start()

	return errors.is_empty()


func allocate_settlement_uid() -> int:
	var uid := _next_settlement_uid
	_next_settlement_uid += 1
	return uid


func add_debug_character(row: Dictionary) -> void:
	if _append_hand_card(row):
		_next_settlement_uid = maxi(_next_settlement_uid, int(row.uid) + 1)
		loadout.next_card_uid = maxi(loadout.next_card_uid, _next_settlement_uid)


func step(dt: float) -> void:
	if state == null or not errors.is_empty() or str(state.result) != "":
		return

	state.time += dt
	state.tick += 1

	_spawn(dt)
	_resolve_skill_projectiles()
	for unit in state.units.values():
		unit.previous_pos = unit.pos
	watchtowers.advance(state.time)
	_update_statuses()
	enemy_support.advance(self)
	_update_energy(dt)
	_move_and_block(dt)
	_prune_speed_aura_targets()
	if state.base_hp <= 0:
		_cleanup()
		_check_result()
		return
	item_zones.advance(state)
	_target_allies()
	_update_bosses(dt)
	_attack(dt)
	_cleanup()
	_check_result()


func available_items() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var free := items_are_free()
	for row in hand:
		if int(row.get("uid", 0)) <= 0:
			continue
		var definition = loadout.item_defs.get(row.card_id)
		if definition != null and (definition.field("zone") is Dictionary or definition.field("impact") is Dictionary):
			var zone: Dictionary = definition.field("zone", {})
			items.append({
				"uid": row.uid,
				"name": definition.name,
				"cost": 0 if free else int(definition.field("castCost", 1)),
				"radius": definition.radius,
				"side": str(zone.get("side", "enemy")),
				"effect": definition.effect,
			})
	return items


func items_are_free() -> bool:
	for unit in state.units.values():
		if unit.alive and unit.is_ally() and bool(unit.skill_config.get("holdsItems", false)):
			return true
	return false


func can_target_item(cell: Vector2i) -> bool:
	return Geometry.can_deploy(state.map, cell, &"ground")


func use_item(uid: int, cell: Vector2i) -> Dictionary:
	if state == null or String(state.result) != "":
		return {"ok": false, "reason": "战斗已结束"}
	for item in available_items():
		if item.uid != uid:
			continue
		if not can_target_item(cell):
			return {"ok": false, "reason": "请选择地面格"}
		if item.cost < 0 or action_points < item.cost:
			return {"ok": false, "reason": "行动点不足"}
		for index in range(hand.size()):
			if int(hand[index].get("uid", 0)) == uid:
				var card_id: StringName = hand[index].card_id
				var definition = loadout.item_defs[card_id]
				var center := Geometry.cell_to_world(cell)
				if definition.field("zone") is Dictionary:
					item_zones.add(definition, center, state.time)
				else:
					_apply_item_impact(definition, center)
				hand.remove_at(index)
				action_points -= item.cost
				_item_actions.append({"kind": "use", "uid": uid, "cost": item.cost})
				item_revision += 1
				if not _item_recovery_used:
					_spent_items[uid] = card_id
				return {"ok": true}
	return {"ok": false, "reason": "道具不在手牌"}


func _apply_item_impact(definition, center: Vector2) -> void:
	var impact: Dictionary = definition.field("impact")
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if not enemy.alive or not Geometry.in_cells(center, enemy.pos, definition.radius,state.map):
			continue
		if impact.has("status"):
			_apply_status(enemy, str(impact.status), definition.duration, 0.0, 0)
		if impact.has("damage"):
			_apply_damage(null, enemy, float(impact.damage))
		var distance := maxf(0.0, float(impact.get("knockback", 0.0)))
		if distance > 0.0 and enemy.alive and enemy.route != null and not has_status(enemy, "time_stop"):
			_unblock(enemy)
			enemy.route_distance = maxf(0.0, enemy.route_distance - distance * Geometry.CELL_SIZE)
			enemy.pos = enemy.route.position_at(enemy.route_distance)
			enemy.previous_pos = enemy.pos
	_prune_speed_aura_targets()
	_cleanup()
	_check_result()


func drain_fx() -> Array:
	if state == null:
		return []
	var out: Array = state.fx.duplicate()
	state.fx.clear()
	return out


func snapshot() -> Dictionary:
	var units: Array = []
	var ids: Array = state.units.keys()
	ids.sort()
	for uid in ids:
		var unit = state.units[uid]
		units.append({
			"uid": unit.uid,
			"side": str(unit.side),
			"defId": str(unit.def_id),
			"mutated": unit.mutated,
			"cardId": str(unit.card_id),
			"name": unit.name,
			"pos": [unit.pos.x, unit.pos.y],
			"cell": [unit.cell.x, unit.cell.y],
			"hp": unit.hp,
			"maxHp": unit.max_hp,
			"attackKind": str(unit.attack_kind),
			"blockedBy": unit.blocked_by,
			"blocking": unit.blocking.duplicate(),
			"routeDistance": unit.route_distance,
			"alive": unit.alive,
			"energy": unit.energy,
			"energyRequired": unit.energy_required,
			"enhancedReady": unit.enhanced_ready,
			"statuses": _status_ids(unit),
		})

	return {
		"time": state.time,
		"tick": state.tick,
		"baseHp": state.base_hp,
		"baseMaxHp": state.base_max_hp,
		"result": str(state.result),
		"units": units,
		"spawned": state.director.spawned_count(),
		"total": state.director.total_count(),
		"active": state.director.active_count(),
		"cleared": state.director.is_cleared(),
		"pacts": pacts.duplicate(true),
		"temporaryPacts": _temporary_pacts.duplicate(true),
		"bossLog": state.boss_log.duplicate(),
		"hand": _hand_ids(),
		"deckSize": deck.size(),
		"fx": state.fx.duplicate(true),
	}


func build_report() -> Dictionary:
	soul_towers.finish_all(self)
	var allies: Array = []
	for record in _initial_allies:
		var unit = state.units.get(record["uid"], null)
		var alive: bool = unit != null and unit.alive
		var carried_max: float = _max_hp_from_pacts(unit, false) if alive else float(record["max_hp"])
		var carried_hp: float = unit.hp if alive else 0.0
		if alive and carried_max < unit.max_hp:
			carried_hp = roundf(carried_hp * carried_max / unit.max_hp)
		var entry := {
			"run_uid": int(record["run_uid"]),
			"hp": carried_hp,
			"max_hp": carried_max,
			"cell": [unit.cell.x, unit.cell.y] if alive else [-1, -1],
			"alive": alive,
		}
		if soul_towers.exiled_uids.has(record.uid):
			entry["soul_exiled"] = true
			entry["soul_exile_destination"] = soul_towers.moved_originals.get(record.uid, "")
		allies.append(entry)

	return {
		"result": str(state.result),
		"battle_index": loadout.battle_index,
		"base_hp": state.base_hp,
		"damage_to_base": state.damage_to_base,
		"damage_taken_by_ally": state.damage_taken_by_ally.duplicate(true),
		"allies": allies,
		"pacts": pacts.duplicate(true),
		"initial_pacts": _initial_pacts.duplicate(true),
		"item_actions": _item_actions.duplicate(true),
		"card_actions": retinue.actions.duplicate(true),
		"wang_pei_seals": retinue.seals,
		"time": state.time,
	}


func state_hash() -> String:
	var ids: Array = state.units.keys()
	ids.sort()
	var parts: Array[String] = []
	parts.append("%d|%.4f|%d|%s" % [state.tick, state.time, state.base_hp, str(state.result)])
	for uid in ids:
		var unit = state.units[uid]
		parts.append("%d:%.3f:%.3f:%.3f:%.3f:%d:%d:%d:%.3f:%d:%d" % [
			unit.uid, unit.hp, unit.pos.x, unit.pos.y, unit.route_distance,
			unit.target_uid, unit.blocked_by, 1 if unit.alive else 0,
			unit.energy, 1 if unit.enhanced_ready else 0, unit.statuses.size(),
		])
	var text := ""
	for part in parts:
		text += part + "|"
	return text


func effective_atk(unit, attack_bonus: float = 0.0) -> float:
	if unit.attack_kind == &"none":
		return 0.0
	var flat := _status_value(unit, "flat_attack_up") - _status_value(unit, "flat_attack_down")
	if unit.b01_demon:
		return maxf(0.0, unit.base_atk + flat)
	if unit.is_enemy():
		if unit.boss_atk_per_enemy == 0.0:
			return maxf(0.0, unit.atk + flat)
		return maxf(0.0, unit.atk + flat + unit.boss_atk_per_enemy * _other_enemy_count())
	var attack_pct := effective_pact_stacks("A05") * _pact_percent("A05", "teamAttackPct", 1.0)
	attack_pct += _sacrifice_bonus(unit, true, "teamAttackPct")
	attack_pct += _kill_pact_bonus(unit, "teamAttackPct")
	var bonus := 0.01 * attack_pct
	bonus += state.team_attack_bonus + attack_bonus
	bonus += _active_skill_bonus(unit, "attackBonus") + item_zones.modifier(unit, "attackBonus", state.time)
	bonus += _pact_bonus(unit, "attack")
	bonus -= _status_value(unit, "attack_down")
	var base_attack: float = unit.base_atk * (1.0 + _active_skill_bonus(unit, "baseAttackBonus"))
	return maxf(0.0, base_attack + flat) * maxf(0.0, 1.0 + bonus)


func effective_interval(unit) -> float:
	if unit.b01_demon:
		return unit.base_interval
	if unit.is_enemy():
		var interval := _enemy_attack_interval(unit)
		if not has_speed_aura_penalty(unit):
			return interval
		var rate := 1.0 / interval - _speed_aura_loss(unit).y
		return 1.0 / rate if rate > 0.0 and not is_zero_approx(rate) else INF
	var speed_pct := effective_pact_stacks("A06") * _pact_percent("A06", "teamSpeedPct", 1.0)
	speed_pct += _kill_pact_bonus(unit, "teamSpeedPct")
	var speed_bonus := 0.01 * speed_pct + item_zones.modifier(unit, "speedBonus", state.time)
	speed_bonus += _active_skill_bonus(unit, "speedBonus")
	speed_bonus += _pact_bonus(unit, "attackSpeed")
	var rate: float = 1.0 + speed_bonus
	return unit.base_interval / rate if rate > 0.0 else INF


func _enemy_attack_interval(unit) -> float:
	var modifier: float = item_zones.modifier(unit, "speedBonus", state.time)
	return maxf(0.05, unit.interval / maxf(0.05, 1.0 + modifier))


func _enemy_move_rate(unit) -> float:
	var move_bonus: float = item_zones.modifier(unit, "moveBonus", state.time)
	if not watchtowers.zone.is_empty():
		move_bonus -= watchtowers.move_slow(unit.pos, state.time)
	return maxf(0.0, _move_speed_with_status(unit) * (1.0 - _status_value(unit, "slow") + move_bonus))


func _move_speed_with_status(unit) -> float:
	if unit.attack_kind == &"none":
		return 0.0
	return maxf(0.0, unit.move_speed + _status_value(unit, "flat_move_up") - _status_value(unit, "flat_move_down"))


func effective_move_speed(unit) -> float:
	if unit.is_ally():
		return _move_speed_with_status(unit)
	return maxf(0.0, _enemy_move_rate(unit) - _speed_aura_loss(unit).x)


func has_speed_aura_penalty(enemy) -> bool:
	return _speed_aura_losses.has(enemy.uid)


func _kill_pact_bonus(unit, field: String) -> float:
	var card = _cards.get(unit.card_id)
	var per_stack := _pact_percent("A02", field, 1.0)
	if card != null and card.pacts.has("A02"):
		per_stack += _pact_percent("A02", "memberExtraPct", 2.0)
	return effective_pact_stacks("A02") * per_stack


func _pact_percent(id: String, field: String, fallback: float) -> float:
	var definitions: Dictionary = loadout.pact_defs if loadout != null and loadout.pact_defs is Dictionary else {}
	var definition = definitions.get(StringName(id), {})
	return float(definition.get(field, fallback)) if definition is Dictionary else fallback


func effective_range(unit) -> float:
	var override := _active_skill_bonus(unit, "rangeOverride")
	return override if override > 0.0 else unit.range_cells


func effective_range_pattern(unit) -> StringName:
	if _active_skill_bonus(unit, "rangeOverride") > 0.0:
		return &""
	return StringName(unit.skill_config.get("baseRangePattern", ""))


func _skill_is_active(unit) -> bool:
	return unit.heal_uses_left > 0 or unit.skill_until > state.time


func _active_skill_bonus(unit, key: String) -> float:
	if not _skill_is_active(unit):
		return 0.0
	return float(unit.active_skill_overrides.get(key, unit.skill_config.get(key, 0.0)))


func _pact_bonus(unit, key: String) -> float:
	var bonuses: Dictionary = unit.skill_config.get("pactBonuses", {})
	var rule: Dictionary = bonuses.get(key, {})
	if rule.is_empty():
		return 0.0
	if not rule.has("pacts"):
		return effective_pact_stacks(str(rule.pact)) * float(rule.perStack)
	var increments := 0
	var step := maxi(1, int(rule.get("every", 1)))
	for pact in rule.pacts:
		increments += floori(float(effective_pact_stacks(str(pact))) / step)
	return increments * float(rule.perStack)


func damage_bonus(unit, ending_skill: bool = false) -> float:
	var skill_bonus := _active_skill_bonus(unit, "damageBonus")
	if ending_skill:
		skill_bonus = float(unit.active_skill_overrides.get("damageBonus", unit.skill_config.get("damageBonus", 0.0)))
	return _pact_bonus(unit, "damage") + skill_bonus


func add_pact_stacks(pact: String, amount: int) -> void:
	if pact == "":
		return
	pacts[pact] = maxi(0, int(pacts.get(pact, 0)) + amount)
	_recompute_ally_stats()


func effective_pact_stacks(pact: String) -> int:
	var stacks := int(pacts.get(pact, 0))
	for uid in _temporary_pacts:
		stacks += int(_temporary_pacts[uid].get(pact, 0))
	return stacks


func _clear_temporary_pacts(source_uid: int) -> void:
	if _temporary_pacts.erase(source_uid):
		_recompute_ally_stats()


func simulate_round_start() -> void:
	if ability_engine == null:
		return
	ability_engine.fire(&"round_start", ability_entries(), {"time": state.time, "sim": self})
	_recompute_ally_stats()


func simulate_enter_hand(card_id: StringName) -> bool:
	if ability_engine == null or not _cards.has(card_id):
		return false
	hand.append({"card_id": card_id, "order": _next_hand_order})
	_next_hand_order += 1
	var card = _cards[card_id]
	var entry: Dictionary = {
		"card_id": card_id,
		"zone": "hand",
		"order": hand[hand.size() - 1]["order"],
		"abilities": card.abilities,
	}
	ability_engine.fire(&"enter_hand", [entry], {"time": state.time, "sim": self})
	return true


func ability_entries() -> Array:
	var entries: Array = []
	for uid in state.ally_uids():
		var unit = state.get_unit(uid)
		if unit == null or not unit.alive or unit.is_retinue or unit.card_id == &"":
			continue
		var card = _cards.get(unit.card_id, null)
		if card == null:
			continue
		entries.append({
			"card_id": unit.card_id,
			"zone": "field",
			"unit": unit,
			"order": unit.uid,
			"abilities": card.abilities,
		})

	for row in hand:
		var card = _cards.get(row["card_id"], null)
		if card == null:
			continue
		entries.append({
			"card_id": row["card_id"],
			"zone": "hand",
			"unit": null,
			"order": row["order"],
			"abilities": card.abilities,
		})
	return entries


func fire_unit_trigger(trigger: StringName, unit, payload: Dictionary = {}) -> void:
	if unit == null or unit.card_id == &"" or ability_engine == null:
		return
	if unit.is_retinue and (unit.card_id != &"B05" or trigger != &"destroyed"):
		return
	var card = _cards.get(unit.card_id, null)
	if card == null:
		return
	var entry: Dictionary = {
		"card_id": unit.card_id,
		"zone": "field",
		"unit": unit,
		"order": unit.uid,
		"abilities": card.abilities,
	}
	ability_engine.fire(trigger, [entry], {"time": state.time, "sim": self, "payload": payload})


func _register_ability_actions() -> void:
	ability_engine.register_action("add_pact_stacks", _action_add_pact_stacks)
	ability_engine.register_action("boost_open_pacts", _action_boost_open_pacts)
	ability_engine.register_action("restore_used_items", _action_restore_used_items)
	ability_engine.register_action("escalating_strike", _action_escalating_strike)
	ability_engine.register_action("summon_watchtowers", _action_summon_watchtowers)
	ability_engine.register_action("copy_field_card_to_deck", _action_copy_field_card_to_deck)
	ability_engine.register_action("add_seal_and_summon", _action_add_seal_and_summon)
	ability_engine.register_action("clear_seals", _action_clear_seals)
	ability_engine.register_action("draw_cards", _action_draw_cards)
	ability_engine.register_action("create_cards", _action_create_cards)
	ability_engine.register_action("return_source_to_hand", _action_return_source_to_hand)
	ability_engine.register_action("sell_source", _action_sell_source)
	ability_engine.register_action("soul_tower_swap", _action_soul_tower_swap)


func _action_add_pact_stacks(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var pact := str(action.get("pact", ""))
	var amount := int(action.get("amount", 0))
	add_pact_stacks(pact, amount)
	return {"pact": pact, "amount": amount, "stacks": int(pacts.get(pact, 0))}


func _action_boost_open_pacts(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var source = entry.get("unit")
	if source == null:
		return {}
	var boost := {}
	var amount := int(action.get("amount", 0))
	for pact in pacts:
		if effective_pact_stacks(str(pact)) > 0:
			boost[str(pact)] = amount
	_temporary_pacts[source.uid] = boost
	_recompute_ally_stats()
	return boost.duplicate()


func _action_restore_used_items(_action: Dictionary, _entry: Dictionary, _env: Dictionary) -> Dictionary:
	if _item_recovery_used:
		return {"restored": 0}
	_item_recovery_used = true
	var count := _spent_items.size()
	for uid in _spent_items:
		hand.append({"uid": uid, "card_id": _spent_items[uid], "order": _next_hand_order})
		_next_hand_order += 1
	_spent_items.clear()
	_item_actions.append({"kind": "recover"})
	item_revision += 1
	state.add_fx("items_recovered", {"count": count})
	return {"restored": count}


func _action_escalating_strike(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var unit = entry["unit"]
	var casts: int = unit.skill_cast_count
	var multiplier := float(action["baseMultiplier"]) + casts * float(action["multiplierPerCast"])
	var attack := effective_atk(unit)
	var bonus := damage_bonus(unit)
	for uid in state.enemy_uids():
		if not unit.alive:
			break
		_deal_damage(unit, state.get_unit(uid), multiplier, attack, bonus)
	state.team_attack_bonus += casts * float(action["teamAttackPerCast"])
	unit.skill_cast_count += 1
	unit.energy_required = float(unit.skill_config["required"]) + unit.skill_cast_count * float(action["energyPerCast"])
	return {"teamAttackBonus": state.team_attack_bonus, "nextEnergy": unit.energy_required}


func _action_summon_watchtowers(_action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	return {"count": watchtowers.spawn(self, entry["unit"])}


func _action_copy_field_card_to_deck(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	return {"count": retinue.copy_into_deck(self, entry["unit"], action)}


func _action_add_seal_and_summon(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var result: Dictionary = retinue.add_seal_and_summon(self, entry["unit"], action)
	if int(result.get("summoned",0)) > 0: _actor_action(entry["unit"],"summon")
	return result


func _action_clear_seals(_action: Dictionary, _entry: Dictionary, _env: Dictionary) -> Dictionary:
	retinue.seals = 0
	return {"seals": 0}


func _action_draw_cards(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var count := maxi(0, int(action.get("count", 1)))
	var drawn := 0
	for _i in range(count):
		if deck.is_empty():
			break
		if _append_hand_card(deck.pop_front()):
			drawn += 1
	return {"drawn": drawn}


func _action_create_cards(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var zone := str(action.get("zone", "deck"))
	var card_id := str(action.get("cardId", "self"))
	if card_id == "self":
		card_id = str(entry.get("card_id", ""))
	var count := maxi(0, int(action.get("count", 1)))

	for _i in range(count):
		if zone == "deck":
			deck.append(card_id)
		elif zone == "hand":
			hand.append({"card_id": StringName(card_id), "order": _next_hand_order})
			_next_hand_order += 1

	return {"zone": zone, "cardId": card_id, "count": count}


func _action_return_source_to_hand(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var source = entry.get("unit")
	if source == null or source.run_uid <= 0:
		return {"queued": false}
	if bool(env.get("payload", {}).get("b09_protected", false)):
		return {"queued": false, "copySuppressed": true}
	var b01_exiled := bool(env.get("payload", {}).get("b01_exiled", false))
	var uid := allocate_settlement_uid()
	var price_override := int(action.get("priceOverride", source.price_override))
	retinue.actions.append({
		"kind": "copy_on_destroyed", "uid": uid, "source_uid": source.run_uid,
		"destination": "hand", "discardDead": bool(action.get("discardDead", false)) and not b01_exiled,
		"soul_exiled": b01_exiled,
		"priceOverride": price_override, "baseScale": 1.0, "cannotMerge": false,
		"goldGain": 0,
	})
	return {"queued": true, "uid": uid}


func _action_sell_source(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var source = entry.get("unit")
	if source == null or source.run_uid <= 0:
		return {"queued": false}
	var payload: Dictionary = env.get("payload", {})
	var definition: CardDef = _cards[source.card_id]
	var price := definition.sale_price(
		source.star, source.price_override, 0.0, effective_pact_stacks("A04"),
		_pact_percent("A04", "memberSellPct", 5.0),
	)
	var pact_stacks := price / 20
	if pact_stacks > 0:
		add_pact_stacks("A04", pact_stacks)
	if bool(payload.get("b09_protected", false)):
		retinue.actions.append({
			"kind": "gold_on_destroyed", "source_uid": source.run_uid, "goldGain": price,
		})
		return {"queued": true, "uid": 0, "gold": price, "pactStacks": pact_stacks, "copySuppressed": true}
	var b01_exiled := bool(payload.get("b01_exiled", false))
	var uid := allocate_settlement_uid()
	retinue.actions.append({
		"kind": "copy_on_destroyed", "uid": uid, "source_uid": source.run_uid,
		"destination": "hand", "discardDead": bool(action.get("discardDead", true)) and not b01_exiled,
		"soul_exiled": b01_exiled,
		"priceOverride": source.price_override, "baseScale": 1.0, "cannotMerge": false,
		"goldGain": price,
	})
	return {"queued": true, "uid": uid, "gold": price, "pactStacks": pact_stacks}


func _action_soul_tower_swap(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var owner = entry.get("unit")
	if owner == null:
		return {}
	var rule: Dictionary = action.get("rule", {}) if action.get("rule", {}) is Dictionary else {}
	rule = rule.duplicate(true)
	rule["attackByStar"] = owner.skill_config.get("soulTowerAttackByStar", rule.get("attackByStar", {"1": 0.5, "2": 0.7}))
	rule["speedByStar"] = owner.skill_config.get("soulTowerSpeedByStar", rule.get("speedByStar", {"1": 0.175, "2": 0.225}))
	return soul_towers.begin(self, owner, rule)


func _card_id_of(raw) -> String:
	if raw is Dictionary:
		return str(raw.get("cardId", raw.get("card_id", "")))
	return str(raw)


func _append_hand_card(raw) -> bool:
	var card_id := _card_id_of(raw)
	if card_id.is_empty():
		return false
	var row: Dictionary = raw.duplicate(true) if raw is Dictionary else {}
	row["card_id"] = StringName(card_id)
	row["order"] = _next_hand_order
	_next_hand_order += 1
	hand.append(row)
	return true


func _hand_ids() -> Array:
	var out: Array = []
	for row in hand:
		out.append(str(row["card_id"]))
	return out


func _build_routes() -> void:
	_routes = {}
	errors.append_array(Geometry.route_terrain_errors(state.map))
	var rows: Array = state.map.get("routes", []) if state.map.get("routes", []) is Array else []
	for row in rows:
		if not (row is Dictionary):
			continue
		var id := StringName(str(row.get("id", "")))
		var points := PackedVector2Array()
		for cell in Geometry.route_cells(row):
			points.append(Geometry.cell_to_world(cell))
		_routes[id] = RouteScript.new(id, points)
	state.routes = _routes


func _create_allies() -> void:
	for row in loadout.allies:
		var unit := _create_ally(row)
		if unit == null:
			var cell: Vector2i = row.get("cell", Vector2i.ZERO)
			errors.append("%s 不能部署在 (%d,%d) 的地形" % [str(row.get("name", "")), cell.x, cell.y])
			continue
		_track_ally(unit, row)


func _create_ally(row: Dictionary, restored_uid: int = 0) -> BattleUnit:
	var cell: Vector2i = row.get("cell", Vector2i.ZERO)
	var block := int(row.get("block", 0))
	var overrides: Dictionary = row.get("deploymentOverride", {})
	var skill = row.get("skill", {})
	var skill_data: Dictionary = skill if skill is Dictionary else {}
	var terrain := Geometry.deployment_terrain(StringName(row.get("terrain", "any")), block, skill_data, overrides)
	if not Geometry.can_deploy(state.map, cell, terrain):
		return null

	var unit := UnitScript.new()
	unit.card_id = StringName(str(row.get("cardId", "")))
	unit.def_id = StringName(str(row.get("defId", "")))
	unit.run_uid = int(row.get("runUid", 0))
	unit.star = maxi(1, int(row.get("star", 1)))
	unit.is_retinue = bool(row.get("retinue", false))
	unit.protection_summon = bool(row.get("protectionSummon", false))
	unit.name = str(row.get("name", ""))
	unit.cell = cell
	unit.pos = Geometry.cell_to_world(cell)
	unit.base_max_hp = maxf(1.0, float(row.get("maxHp", row.get("hp", 100.0))))
	unit.max_hp = maxf(1.0, float(row.get("carriedMaxHp", unit.base_max_hp)))
	unit.hp = clampf(float(row.get("hp", unit.max_hp)), 0.0, unit.max_hp)
	unit.atk = maxf(0.0, float(row.get("atk", 0.0)))
	unit.interval = maxf(0.05, float(row.get("interval", 1.0)))
	unit.base_atk = unit.atk
	unit.base_interval = unit.interval
	unit.range_cells = maxf(0.0, float(row.get("range", 0.0)))
	unit.block_capacity = maxi(0, Geometry.deployment_block(block, overrides))
	unit.blocks_adjacent_road = bool(overrides.get("blockAdjacentFromHigh", false)) and Geometry.cell_mark(state.map, cell) == "G"
	unit.attack_kind = StringName(str(row.get("kind", "melee")))
	unit.target_priority = int(row.get("targetPriority", 0))
	unit.skill_config = skill_data
	var passive = row.get("battlePassive", {})
	unit.battle_passive = passive.duplicate(true) if passive is Dictionary else {}
	unit.block_on_link_increment = maxi(0, int(unit.battle_passive.get("blockOnLink", 0)))
	unit.price_override = int(row.get("priceOverride", -1))
	unit.block_range = float(skill_data.get("blockRange", Geometry.CONTACT_CELLS))
	# A diameter-one defender must stop the enemy inside its actual attack radius.
	if terrain==&"ground" and unit.range_cells>0.0:
		unit.block_range=minf(unit.block_range,unit.range_cells)
	unit.skill_kind = StringName(str(skill_data.get("kind", "none")))
	unit.energy_mode = StringName(str(skill_data.get("energyMode", "none")))
	unit.energy_required = maxf(0.0, float(skill_data.get("required", 0.0)))
	unit.skill_duration = maxf(0.0, float(skill_data.get("duration", 0.0)))
	unit.max_charges = maxi(1, int(skill_data.get("charges", 1)))
	unit.heal_range = maxf(0.0, float(skill_data.get("healRange", unit.range_cells)))
	unit.heal_ratio = maxf(0.0, float(skill_data.get("healRatio", 0.0)))
	unit.skill_multiplier = maxf(0.0, float(skill_data.get("multiplier", 1.0)))
	unit.self_damage_pct = maxf(0.0, float(skill_data.get("selfDamagePct", 0.0)))
	var on_hit = skill_data.get("onHit", [])
	unit.skill_on_hit = on_hit.duplicate(true) if on_hit is Array else []
	if restored_uid > 0:
		unit.uid = restored_uid
		unit.previous_pos = unit.pos
		state.units[restored_uid] = unit
	else:
		state.add_unit(unit)
	return unit


func spawn_allied_summon(owner, cell: Vector2i, definition: Dictionary) -> BattleUnit:
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally.alive and ally.cell == cell:
			return null
	var row := definition.duplicate()
	row["cell"] = cell
	var unit := _create_ally(row)
	if unit != null:
		unit.summoner_uid = owner.uid
		_recompute_ally_hp(unit)
		if unit.run_uid > 0:
			_track_ally(unit, row)
		state.add_fx("summon", {"uid": unit.uid, "owner": owner.uid})
	return unit


func _track_ally(unit: BattleUnit, definition: Dictionary) -> void:
	_initial_allies.append({"run_uid": unit.run_uid, "uid": unit.uid, "max_hp": unit.max_hp, "definition": definition})


func retire_allied_summon(unit) -> void:
	if unit.alive and unit.summoner_uid > 0:
		unit.alive = false
		unit.hp = 0.0
		_release_blocked_enemies(unit)
		state.add_fx("summon_retired", {"uid": unit.uid})


func _recompute_ally_stats() -> void:
	if state == null:
		return
	for uid in state.ally_uids():
		var unit = state.get_unit(uid)
		if unit == null or not unit.alive:
			continue
		_recompute_ally_hp(unit)


func _max_hp_from_pacts(unit, include_temporary: bool) -> float:
	var life_stacks := effective_pact_stacks("A08") if include_temporary else int(pacts.get("A08", 0))
	return PactStats.max_hp(
		unit.base_max_hp, life_stacks, _sacrifice_bonus(unit, include_temporary),
		_pact_percent("A08", "teamHpPct", 1.0),
	)


func _recompute_ally_hp(unit) -> void:
	if unit.b01_demon:
		return
	var new_max: float = _max_hp_from_pacts(unit, true) + unit.base_max_hp * _active_skill_bonus(unit, "healthBonus")
	unit.hp = PactStats.resize_hp(unit.hp, unit.max_hp, new_max)
	unit.max_hp = new_max


func _sacrifice_bonus(unit, include_temporary: bool, field: String = "teamHpPct") -> float:
	var stacks := effective_pact_stacks("A01") if include_temporary else int(pacts.get("A01", 0))
	var card = _cards.get(unit.card_id)
	return PactStats.sacrifice_stacks(
		stacks, card != null and card.pacts.has("A01"), loadout.purged_cards,
		_pact_percent("A01", field, 1.0),
		_pact_percent("A01", "purgeBonusPct", 1.0),
	)


func _update_energy(dt: float) -> void:
	var allies: Array = state.ally_uids()
	for uid in allies:
		var unit = state.get_unit(uid)
		if unit.alive and unit.skill_until > 0.0:
			_tick_timed_skill(unit)
	for uid in allies:
		var unit = state.get_unit(uid)
		if unit == null or not unit.alive or unit.energy_required <= 0.0:
			continue
		if _skill_is_active(unit):
			continue
		if unit.energy_mode == &"natural":
			if unit.card_id == &"B08" and not unit.actor_skill_anticipated and not _cannot_act(unit) \
					and (unit.energy_required-unit.energy)/maxf(_recharge_rate(unit),0.01) <= 0.08:
				_actor_action(unit,"skill_start")
				unit.actor_skill_anticipated = true
			_gain_energy(unit, _recharge_rate(unit) * dt)
		if unit.skill_kind == &"enhanced":
			unit.enhanced_ready = _energy_ready(unit)
		if not _energy_ready(unit) or _cannot_act(unit):
			continue
		match unit.skill_kind:
			&"area_attack", &"timed", &"heal", &"instant":
				if not bool(unit.skill_config.get("requiresTarget", false)) or _has_attack_target(unit):
					_start_active_skill(unit)
			&"charge_heal":
				_try_charge_heal(unit)


func _start_active_skill(unit) -> void:
	if not unit.actor_skill_anticipated: _actor_action(unit,"skill_start")
	unit.actor_skill_anticipated = false
	var energy_cost: float = unit.energy_required
	if unit.skill_config.has("chargedSkill") and unit.energy + 0.000001 >= unit.energy_required * unit.max_charges:
		unit.active_skill_overrides = unit.skill_config["chargedSkill"]
		energy_cost *= unit.max_charges
	unit.energy = maxf(0.0, unit.energy - energy_cost) if unit.skill_config.get("spendEnergy", false) else 0.0
	unit.skill_until = state.time + unit.skill_duration if unit.skill_duration > 0.0 else 0.0
	unit.heal_uses_left = int(unit.skill_config.get("healUses", 0))
	unit.next_skill_tick = state.time + _skill_tick_interval(unit.skill_config)
	unit.block_capacity += int(unit.skill_config.get("blockBonus", 0))
	if unit.skill_config.has("healthBonus"):
		_recompute_ally_hp(unit)
	if unit.skill_config.has("damageGuard"):
		unit.guard_damage_taken = 0.0
		unit.guard_damage_redirected = 0.0
		_damage_guard_uids.append(unit.uid)
		_damage_guard_uids.sort()
		state.heal_unit(unit, ceilf(unit.max_hp - unit.hp))
	if unit.card_id == &"B08" and unit.is_ally():
		for uid in state.enemy_uids():
			var target = state.get_unit(uid)
			if target.alive:
				state.add_fx("skill_melee",{"asset":"slash_10","from":unit.uid,"to":target.uid,"origin":unit.pos,"destination":target.pos})
	fire_unit_trigger(&"skill_activate", unit)
	state.add_fx("enhanced", {"uid": unit.uid})


func _tick_timed_skill(unit) -> void:
	var regen := float(unit.skill_config.get("regenRatio", 0.0))
	var self_damage := float(unit.skill_config.get("selfDamageRatio", 0.0))
	var aura: Dictionary = unit.skill_config.get("speedAura", {})
	if regen > 0.0 or self_damage > 0.0 or not aura.is_empty():
		var interval := _skill_tick_interval(unit.skill_config)
		while unit.alive and unit.next_skill_tick <= minf(state.time, unit.skill_until) + 0.000001:
			state.heal_unit(unit, unit.max_hp * regen)
			if self_damage > 0.0:
				_receive_damage(null, unit, roundf(unit.max_hp * self_damage), false, &"self_damage")
			if not aura.is_empty():
				_pulse_speed_aura(unit, aura)
			unit.next_skill_tick += interval
	if state.time >= unit.skill_until:
		_actor_action(unit,"skill_end")
		soul_towers.end_cast(self, unit)
		watchtowers.end_cast(self, unit)
		unit.skill_until = 0.0
		unit.active_skill_overrides = {}
		_finish_damage_guard(unit)
		var block_bonus := int(unit.skill_config.get("blockBonus", 0))
		unit.block_capacity -= block_bonus
		while block_bonus > 0 and unit.blocking.size() > unit.block_capacity:
			var uid: int = unit.blocking.pop_back()
			var enemy = state.get_unit(uid)
			if enemy != null:
				_unblock(enemy)
		_clear_temporary_pacts(unit.uid)
		if not aura.is_empty():
			_remove_speed_aura(unit.uid)
		if unit.skill_config.has("healthBonus"):
			_recompute_ally_hp(unit)


func _skill_tick_interval(config: Dictionary) -> float:
	var aura: Dictionary = config.get("speedAura", {})
	if not aura.is_empty():
		return maxf(0.05, float(aura.get("interval", 1.0)))
	return maxf(0.05, float(config.get("selfDamageInterval", 1.0)))


func _pulse_speed_aura(source, aura: Dictionary) -> void:
	_actor_action(source,"pulse")
	var radius := float(source.skill_config.get("rangeOverride", 0.0))
	var highest_hp := 0.0
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally.alive:
			highest_hp = maxf(highest_hp, ally.max_hp)
	var damage := highest_hp * float(aura.teamMaxHpDamageRatio) * maxf(0.0, 1.0 + damage_bonus(source))
	for uid in state.enemy_uids():
		if not source.alive:
			break
		var enemy = state.get_unit(uid)
		if not enemy.alive or not Geometry.in_cells(source.pos, enemy.pos, radius,state.map):
			continue
		var loss := _speed_aura_loss(enemy)
		var move_rate := _enemy_move_rate(enemy) - loss.x
		var attack_rate := 1.0 / _enemy_attack_interval(enemy) - loss.y
		var move_after := _reduce_speed(move_rate, float(aura.moveReduction))
		var attack_after := _reduce_speed(attack_rate, float(aura.attackReduction))
		if move_after < float(aura.moveThreshold):
			_apply_damage(source, enemy, damage)
			if not enemy.alive or not source.alive:
				continue
			move_after += float(aura.moveRecovery)
		var sources: Dictionary = _speed_aura_losses.get(uid, {})
		var previous: Vector2 = sources.get(source.uid, Vector2.ZERO)
		sources[source.uid] = previous + Vector2(move_rate - move_after, attack_rate - attack_after)
		_speed_aura_losses[uid] = sources


func _reduce_speed(rate: float, reduction: float) -> float:
	return floorf(maxf(0.0, rate) * (1.0 - reduction) * 10.0 + 0.000001) / 10.0


func _speed_aura_loss(enemy) -> Vector2:
	var sources = _speed_aura_losses.get(enemy.uid)
	var loss := Vector2.ZERO
	if sources != null:
		for contribution in sources.values():
			loss += contribution
	return loss


func _prune_speed_aura_targets() -> void:
	if _speed_aura_losses.is_empty():
		return
	for uid in _speed_aura_losses.keys():
		var enemy = state.get_unit(uid)
		if enemy == null or not enemy.alive:
			_speed_aura_losses.erase(uid)
			continue
		var sources: Dictionary = _speed_aura_losses[uid]
		for source_uid in sources.keys():
			var source = state.get_unit(source_uid)
			if source == null or not Geometry.in_cells(source.pos, enemy.pos, float(source.skill_config.rangeOverride),state.map):
				sources.erase(source_uid)
		if sources.is_empty():
			_speed_aura_losses.erase(uid)


func _remove_speed_aura(source_uid: int) -> void:
	for uid in _speed_aura_losses.keys():
		var sources: Dictionary = _speed_aura_losses[uid]
		sources.erase(source_uid)
		if sources.is_empty():
			_speed_aura_losses.erase(uid)


func _gain_energy(unit, amount: float) -> void:
	if unit.energy_required <= 0.0 or _skill_is_active(unit):
		return
	unit.energy = minf(unit.energy + amount, unit.energy_required * unit.max_charges)
	if unit.skill_kind == &"enhanced":
		unit.enhanced_ready = _energy_ready(unit)


func _recharge_rate(unit) -> float:
	return 1.0 + 0.01 * effective_pact_stacks("A07") * _pact_percent("A07", "teamRechargePct", 1.0) \
		+ _pact_bonus(unit, "recharge")


func _energy_ready(unit) -> bool:
	var remaining: float = unit.energy_required - unit.energy
	if unit.energy_mode == &"hit" or unit.energy_mode == &"attack":
		return roundi(maxf(0.0, remaining) / _recharge_rate(unit)) == 0
	return remaining <= 0.000001


func _try_charge_heal(unit) -> void:
	var target = _lowest_hp_ally(unit.pos, unit.heal_range)
	if target == null:
		return
	_actor_action(unit,"heal",target)
	unit.energy = maxf(0.0, unit.energy - unit.energy_required)
	fire_unit_trigger(&"skill_activate", unit)
	state.heal_unit(target, effective_atk(unit) * unit.heal_ratio)


func _lowest_hp_ally(position: Vector2, radius: float, injured_only: bool = true):
	var lowest := INF
	var targets: Array = []
	for uid in state.ally_uids():
		var target = state.get_unit(uid)
		if not target.alive or (injured_only and target.hp >= target.max_hp) or not Geometry.in_cells(position, target.pos, radius,state.map):
			continue
		if target.hp < lowest and not is_equal_approx(target.hp, lowest):
			lowest = target.hp
			targets.clear()
		if is_equal_approx(target.hp, lowest):
			targets.append(target)
	if targets.is_empty():
		return null
	return targets[state.rng.randi_range(0, targets.size() - 1)]


func _update_statuses() -> void:
	for uid in state.units.keys():
		var unit = state.units[uid]
		if not unit.alive or unit.statuses.is_empty():
			continue
		var kept: Array = []
		for status in unit.statuses:
			if status.tick_interval > 0.0:
				var last_due := minf(state.time, status.expires_at)
				while unit.alive and status.next_tick <= last_due + 0.000001:
					_apply_damage(_periodic_damage_sources.get(status.source_uid), unit, status.value)
					status.next_tick += status.tick_interval
			if status.expires_at > state.time:
				kept.append(status)
		unit.statuses = kept


func _apply_status(unit, status_id: String, duration: float, value: float, source_uid: int):
	if status_id == "" or duration <= 0.0:
		return null
	var id := StringName(status_id)
	var by_source := id in SUMMED_STATUSES
	for status in unit.statuses:
		if status.id == id and (not by_source or status.source_uid == source_uid):
			status.expires_at = maxf(status.expires_at, state.time + duration)
			status.value = maxf(status.value, value)
			status.stacks += 1
			return status

	var status = StatusScript.new()
	status.id = id
	status.source_uid = source_uid
	status.value = value
	status.expires_at = state.time + duration
	unit.statuses.append(status)
	return status


func _poison(target, source, definition: Dictionary) -> void:
	_apply_periodic_damage(target, source, "poison", definition, float(definition.get("damage", 0.0)))


func _apply_periodic_damage(target, source, status_id: String, definition: Dictionary, damage: float, immediate: bool = false) -> void:
	var duration := float(definition.get("duration", 0.0))
	var status = _apply_status(target, status_id, duration, damage, source.uid)
	if status == null:
		return
	_periodic_damage_sources[source.uid] = source
	status.source_uid = source.uid
	if status_id == "arrow_wound":
		status.stacks = 1
	if status.tick_interval <= 0.0 or immediate:
		status.tick_interval = maxf(0.01, float(definition.get("interval", 1.0)))
		status.next_tick = state.time + status.tick_interval
	if immediate:
		status.expires_at = state.time + duration
		status.value = damage
		status.stacks = 1
		_apply_damage(source, target, damage)


func has_status(unit, status_id: String) -> bool:
	for status in unit.statuses:
		if status.id == StringName(status_id) and status.expires_at + 0.000001 >= state.time:
			return true
	return false


func _status_value(unit, status_id: String) -> float:
	var value := 0.0
	var id := StringName(status_id)
	var sum_sources := id in SUMMED_STATUSES
	for status in unit.statuses:
		if status.id == id and status.expires_at + 0.000001 >= state.time:
			value = value + status.value if sum_sources else maxf(value, status.value)
	return value


func _status_ids(unit) -> Array:
	var out: Array = []
	for status in unit.statuses:
		out.append(str(status.id))
	return out


func _spawn(dt: float) -> void:
	state.director.advance(dt)
	for request in state.director.drain_requests():
		_create_enemy(request)


func _create_enemy(request, route_distance: float = 0.0) -> void:
	var boss_def = _boss_defs.get(request.enemy_id, null)
	var def = _enemy_defs.get(request.enemy_id, null)
	if boss_def == null and def == null:
		errors.append("未知敌人 %s" % str(request.enemy_id))
		state.director.notify_enemy_finished(request.token)
		return

	var route = _routes.get(request.route_id, null)
	if route == null:
		errors.append("未知路线 %s" % str(request.route_id))
		state.director.notify_enemy_finished(request.token)
		return

	var unit = UnitScript.new()
	unit.side = &"enemy"
	unit.def_id = request.enemy_id
	unit.token = request.token
	unit.route_id = request.route_id
	unit.route = route
	unit.route_distance = route_distance
	unit.pos = route.position_at(route_distance)

	if boss_def != null:
		unit.is_boss = true
		unit.name = str(boss_def.get("name", str(request.enemy_id)))
		unit.max_hp = maxf(1.0, float(boss_def.get("hp", 1000.0)))
		unit.hp = unit.max_hp
		unit.atk = maxf(0.0, float(boss_def.get("atk", 50.0)))
		unit.interval = maxf(0.05, float(boss_def.get("interval", 2.0)))
		unit.attack_kind = StringName(str(boss_def.get("attackKind", "ranged")))
		unit.move_speed = maxf(0.0, float(boss_def.get("speed", 0.5)))
		unit.range_cells = maxf(0.0, float(boss_def.get("rangeCells", 2.0)))
		unit.attacks_adjacent_cells = boss_def.get("rangeType", "") == "八格"
		unit.block_capacity = maxi(0, int(boss_def.get("block", 0)))
		var skills = boss_def.get("skills", [])
		unit.boss_skills = skills.duplicate(true) if skills is Array else []
		unit.boss_cooldowns = []
		for _skill in unit.boss_skills:
			unit.boss_cooldowns.append(0.0)
		unit.boss_half_threshold = clampf(float(boss_def.get("halfThreshold", 0.5)), 0.01, 1.0)
		unit.boss_invuln_duration = maxf(0.0, float(boss_def.get("invuln", 0.0)))
		var after_half = boss_def.get("afterHalf", {})
		unit.boss_after_half = after_half if after_half is Dictionary else {}
		unit.boss_base_interval = unit.interval
		unit.boss_base_speed = unit.move_speed
		unit.boss_spawned_at = state.time
		unit.boss_summon_groups = boss_def.get("summonGroups", [])
		unit.boss_atk_per_enemy = float(boss_def.get("atkPerEnemy", 0.0))
		unit.boss_heal_per_enemy = float(boss_def.get("healPerEnemy", 0.0))
		unit.next_regen = state.time + 1.0
		unit.poison_on_hit = boss_def.get("poison", {})
	else:
		unit.is_boss = request.is_boss
		unit.mutated = request.stats == SpawnRequestScript.Stats.MUTATED
		unit.name = "精英·" + def.name if unit.mutated else def.name
		unit.max_hp = maxf(1.0, def.hp_base + (def.hp_add if unit.mutated else 0.0))
		unit.hp = unit.max_hp
		unit.atk = maxf(0.0, def.atk_base + (def.atk_add if unit.mutated else 0.0))
		unit.interval = maxf(0.05, def.interval_base + (def.interval_add if unit.mutated else 0.0))
		unit.attack_kind = def.attack_kind
		unit.move_speed = maxf(0.0, def.speed)
		unit.range_cells = _enemy_range_cells(def)
		unit.attacks_adjacent_cells = def.range_type == "八格"
		if unit.mutated:
			unit.blink_cooldown = def.blink_cooldown
			unit.blink_distance = def.blink_distance
			unit.next_blink_at = state.time + unit.blink_cooldown
			unit.target_priority = def.target_priority
			unit.attack_heal_on_damage = def.attack_heal_on_damage
			unit.attack_splash_damage = def.attack_splash_damage
			unit.attack_damage_over_time = def.attack_damage_over_time
			unit.blocker_stun_cooldown = def.blocker_stun_cooldown
			unit.blocker_stun_duration = def.blocker_stun_duration
			unit.next_blocker_stun_at = state.time + unit.blocker_stun_cooldown

	unit.max_hp = maxf(1.0, unit.max_hp * loadout.enemy_hp_multiplier)
	unit.hp = unit.max_hp
	unit.atk = maxf(0.0, unit.atk * loadout.enemy_atk_multiplier)
	unit.base_max_hp = unit.max_hp
	unit.base_atk = unit.atk
	unit.base_interval = unit.interval
	state.add_unit(unit)
	if unit.mutated and not def.support_skills.is_empty():
		enemy_support.register(unit, def.support_skills, state.time)
	state.add_fx("spawn", {"uid": unit.uid, "defId": str(unit.def_id), "mutated": unit.mutated})


func _enemy_range_cells(def) -> float:
	if def.range_type == "阻挡":
		return 0.0
	if def.range_type == "药配":
		return 3.0
	if def.range_type == "八格":
		return 1.5
	if str(def.range_param).is_valid_float():
		return float(def.range_param)
	return 3.0


func _move_and_block(dt: float) -> void:
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if enemy == null or not enemy.alive:
			continue

		if _cannot_act(enemy):
			enemy.stopped = true
			enemy.motion_state = &"disabled"
			continue
		if state.time < enemy.attack_recovery_until:
			enemy.stopped = true
			enemy.motion_state = &"recover"
			continue

		if enemy.blocked_by != 0:
			var blocker = state.get_unit(enemy.blocked_by)
			if blocker == null or not blocker.alive:
				_unblock(enemy)
			elif not _try_blink(enemy, blocker):
				enemy.target_uid = blocker.uid
				enemy.stopped = true
				enemy.motion_state = &"attack" if enemy.actor_attack_anticipated else &"blocked"
				_try_stun_blocker(enemy, blocker)
				continue

		# Walk while the attack cools down; plant the feet only for the next windup.
		# Distance requirements can never complete when blocked or rooted.
		if enemy.attack_kind == &"ranged" and enemy.attack_progress + 0.000001 >= 1.0 - _attack_windup(enemy) / effective_interval(enemy):
			var in_range = _find_nearest_ally_in_range(enemy)
			if in_range != null:
				enemy.target_uid = in_range.uid
				enemy.stopped = true
				enemy.motion_state = &"attack" if enemy.actor_attack_anticipated else &"aim"
				continue
			enemy.target_uid = 0

		enemy.stopped = enemy.attack_kind == &"none" or has_status(enemy, "root")
		enemy.motion_state = &"blocked" if enemy.stopped else &"walk"
		if not enemy.stopped:
			var walked := effective_move_speed(enemy) * Geometry.CELL_SIZE * dt
			enemy.route_distance += walked
			enemy.pos = enemy.route.position_at(enemy.route_distance)
		_clear_crossed_blocker(enemy)

		var contact = _find_blocker(enemy)
		if contact != null:
			_link_block(contact, enemy)
			enemy.target_uid = contact.uid
			enemy.stopped = true
			enemy.motion_state = &"blocked"
			state.add_fx("block", {"enemy": enemy.uid, "ally": contact.uid})
			_try_stun_blocker(enemy, contact)
			continue

		if enemy.route.is_finished(enemy.route_distance):
			_leak(enemy)
			if state.base_hp <= 0:
				return


func _try_stun_blocker(enemy, blocker) -> void:
	if enemy.blocker_stun_cooldown <= 0.0 or state.time + 0.000001 < enemy.next_blocker_stun_at:
		return
	if has_status(blocker, "time_stop"):
		return
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally.alive and not has_status(ally, "time_stop") \
				and (ally.cell == blocker.cell or (ally.cell - blocker.cell) in Geometry.CROSS_OFFSETS):
			_apply_status(ally, "stun", enemy.blocker_stun_duration, 0.0, enemy.uid)
	enemy.next_blocker_stun_at = state.time + enemy.blocker_stun_cooldown


func _try_blink(enemy, blocker) -> bool:
	if enemy.blink_cooldown <= 0.0 or enemy.blink_distance <= 0.0 or state.time < enemy.next_blink_at:
		return false
	if has_status(enemy, "root"):
		return false
	var route = enemy.route
	var distance: float = minf(route.length, enemy.route_distance + enemy.blink_distance * Geometry.CELL_SIZE)
	var landing: Vector2 = route.position_at(distance)
	while distance < route.length and (Geometry.cell_mark(state.map, Geometry.world_to_cell(landing)) not in Geometry.ENEMY_TERRAIN \
			or _has_block_contact(blocker, landing)):
		distance = minf(route.length, distance + Geometry.CELL_SIZE * 0.25)
		landing = route.position_at(distance)
	_unblock(enemy)
	enemy.crossed_blocker = blocker.uid
	enemy.route_distance = distance
	enemy.pos = landing
	enemy.previous_pos = landing
	enemy.next_blink_at = state.time + enemy.blink_cooldown
	state.add_fx("blink", {"uid": enemy.uid})
	return true


func _clear_crossed_blocker(enemy) -> void:
	if enemy.crossed_blocker == 0:
		return
	var blocker = state.get_unit(enemy.crossed_blocker)
	if blocker == null or not blocker.alive or not _has_block_contact(blocker, enemy.pos):
		enemy.crossed_blocker = 0


func _has_block_contact(ally, enemy_pos: Vector2) -> bool:
	if not ally.blocks_adjacent_road:
		return Geometry.in_cells(enemy_pos, ally.pos, ally.block_range,state.map)
	var cell := Geometry.world_to_cell(enemy_pos)
	var offset: Vector2i = cell - ally.cell
	return absi(offset.x) + absi(offset.y) == 1 and Geometry.cell_mark(state.map, cell) in Geometry.ENEMY_TERRAIN


func _find_blocker(enemy):
	var best = null
	var best_distance := INF
	for uid in state.ally_uids():
		if uid == enemy.crossed_blocker:
			continue
		var ally = state.get_unit(uid)
		if ally == null or not ally.alive or not ally.can_block():
			continue
		var distance: float = Geometry.map_distance(enemy.pos,ally.pos,state.map)
		if distance < best_distance and _has_block_contact(ally, enemy.pos):
			best = ally
			best_distance = distance
	return best


func _find_nearest_ally_in_range(enemy):
	var targets: Array = []
	var best_priority := -INF
	var best_distance := INF
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally == null or not ally.alive:
			continue
		var distance: float = Geometry.map_distance(enemy.pos,ally.pos,state.map)
		if ally.target_priority < best_priority or not _in_attack_range(enemy, ally):
			continue
		if ally.target_priority > best_priority or distance < best_distance and not is_equal_approx(distance, best_distance):
			best_priority = ally.target_priority
			best_distance = distance
			targets.clear()
		if is_equal_approx(distance, best_distance):
			targets.append(ally)
	if targets.size() <= 1:
		return targets.front() if not targets.is_empty() else null
	return targets[state.rng.randi_range(0, targets.size() - 1)]


func _unblock(enemy) -> void:
	if enemy.blocked_by != 0:
		var blocker = state.get_unit(enemy.blocked_by)
		if blocker != null:
			_unlink_block(blocker, enemy)
		enemy.blocked_by = 0
	enemy.target_uid = 0
	enemy.stopped = false


func _link_block(blocker, enemy) -> void:
	if blocker.blocking.has(enemy.uid):
		return
	blocker.blocking.append(enemy.uid)
	blocker.block_capacity += blocker.block_on_link_increment
	enemy.blocked_by = blocker.uid


func _unlink_block(blocker, enemy) -> void:
	if not blocker.blocking.has(enemy.uid):
		return
	blocker.blocking.erase(enemy.uid)
	if blocker.block_on_link_increment > 0:
		blocker.block_capacity = maxi(0, blocker.block_capacity - blocker.block_on_link_increment)


func _target_allies() -> void:
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally == null or not ally.alive:
			continue

		if effective_range(ally) <= 0.0 and effective_range_pattern(ally) == &"":
			ally.target_uid = 0
			var best_priority := -INF
			for enemy_uid in ally.blocking:
				var enemy = state.get_unit(enemy_uid)
				if enemy != null and enemy.alive and enemy.target_priority > best_priority:
					ally.target_uid = enemy_uid
					best_priority = enemy.target_priority
		else:
			ally.target_uid = _pick_ranged_target(ally)
			if ally.target_uid == 0 and _active_skill_bonus(ally, "allyStrikeStun") > 0.0:
				var targets: Array = []
				_fill_friendly_targets(ally, targets, 1)
				if not targets.is_empty():
					ally.target_uid = targets[0].uid


func _pick_ranged_target(ally, excluded: Array = []) -> int:
	var best = null
	var ties: Array[int] = []
	var prefer_ranged: bool = _skill_is_active(ally) and bool(ally.skill_config.get("preferRanged", false))
	var prefer_hp: bool = _skill_is_active(ally) and bool(ally.skill_config.get("targetByMaxHp", false))
	var best_hp := -INF
	var best_priority := -1
	var best_progress := -INF
	var best_atk := -INF

	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if enemy == null or not enemy.alive or excluded.has(uid):
			continue
		if not _in_attack_range(ally, enemy):
			continue
		var hp_rank: float = enemy.max_hp if prefer_hp else 0.0
		var priority: int = 3 * int(prefer_ranged and enemy.attack_kind == &"ranged") + enemy.target_priority
		if hp_rank < best_hp or (hp_rank == best_hp and priority < best_priority):
			continue

		if hp_rank > best_hp or priority > best_priority or enemy.route_distance > best_progress + 0.001:
			best = enemy
			best_hp = hp_rank
			best_priority = priority
			best_progress = enemy.route_distance
			best_atk = enemy.atk
			ties.clear()
		elif absf(enemy.route_distance - best_progress) <= 0.001:
			if enemy.atk > best_atk + 0.001:
				best = enemy
				best_atk = enemy.atk
				ties.clear()
			elif is_equal_approx(enemy.atk, best_atk):
				if prefer_hp:
					ties.append(enemy.uid)
				elif state.rng.randf() < 0.5:
					best = enemy

	if not ties.is_empty():
		ties.append(best.uid)
		return ties[state.rng.randi_range(0, ties.size() - 1)]
	return best.uid if best != null else 0


func _has_attack_target(unit) -> bool:
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if enemy.alive and _in_attack_range(unit, enemy):
			return true
	return false


func _attack_windup(unit) -> float:
	if unit.is_enemy():
		return minf(0.26 if unit.attack_kind==&"ranged" else 0.10,effective_interval(unit)*0.40)
	if SkillProjectiles.is_watchtower(unit):return minf(0.20,effective_interval(unit)*0.35)
	return minf(0.46,effective_interval(unit)*0.60) if str(unit.card_id) in SkillProjectiles.HIGH_ACTORS else minf(0.12,effective_interval(unit)*0.25)


func _attack(dt: float) -> void:
	var uids: Array = state.ally_uids()
	uids.append_array(state.enemy_uids())

	for uid in uids:
		var unit = state.get_unit(uid)
		if unit == null or not unit.alive or unit.attack_kind == &"none":
			continue
		if _cannot_act(unit):
			continue
		if bool(unit.skill_config.get("stopAttacking", false)) and _skill_is_active(unit):
			continue
		if unit.is_enemy() and state.time < unit.attack_recovery_until:
			unit.actor_attack_anticipated=false
			unit.attack_progress=minf(1.0,unit.attack_progress+dt/effective_interval(unit))
			continue

		if unit.skill_kind == &"heal" and _skill_is_active(unit):
			_attack_as_healer(unit, dt)
			continue

		if unit.target_uid == 0:
			unit.actor_attack_anticipated = false
			unit.attack_progress = minf(1.0, unit.attack_progress + dt / effective_interval(unit))
			continue

		var target = state.get_unit(unit.target_uid)
		if target == null or not target.alive:
			unit.actor_attack_anticipated = false
			unit.target_uid = 0
			continue

		if not _in_attack_range(unit, target):
			unit.actor_attack_anticipated = false
			unit.target_uid = 0
			continue

		if unit.skill_kind == &"first_attack_buff" and not unit.first_attack_started:
			unit.first_attack_started = true
			_start_active_skill(unit)
		var windup := _attack_windup(unit)
		if (SkillProjectiles.GOLD_HIGH.has(unit.card_id) or SkillProjectiles.is_watchtower(unit) or unit.is_enemy()) and not unit.actor_attack_anticipated:
			# A newly acquired target still gets a readable windup after waiting with a full attack timer.
			unit.attack_progress = minf(unit.attack_progress,1.0-windup/effective_interval(unit))
		unit.attack_progress += dt / effective_interval(unit)
		if not unit.actor_attack_anticipated and unit.attack_progress >= 1.0-windup/effective_interval(unit):
			_actor_attack(unit,target,maxf(0.0,(1.0-unit.attack_progress)*effective_interval(unit)))
			unit.actor_attack_anticipated = true
		while unit.alive and unit.attack_progress >= 1.0:
			unit.attack_progress -= 1.0
			_perform_attack(unit, target)
			if unit.is_enemy() and unit.attack_kind == &"ranged":
				unit.attack_recovery_until=state.time+minf(0.18,effective_interval(unit)*0.18)
				unit.motion_state=&"recover"
				unit.target_uid = 0
				break
			if not target.alive:
				break


func _attack_as_healer(unit, dt: float) -> void:
	unit.attack_progress = minf(1.0, unit.attack_progress + dt / effective_interval(unit))
	if unit.attack_progress < 1.0:
		return
	var target = _lowest_hp_ally(unit.pos, unit.heal_range)
	if target == null:
		return
	unit.attack_progress = 0.0
	_actor_action(unit,"heal",target)
	unit.next_attack_stun = 0.0
	var healing: float = effective_atk(unit) * unit.heal_ratio
	var asset := SkillProjectiles.asset(unit, true)
	if asset != &"":
		_launch_skill_projectile(unit, target, asset, {"heal": healing})
	else:
		state.heal_unit(target, healing)
	if unit.heal_uses_left > 0:
		unit.heal_uses_left -= 1


func _perform_attack(unit, target) -> void:
	if not unit.actor_attack_anticipated: _actor_attack(unit,target,0.0)
	unit.actor_attack_anticipated = false
	var blocked_multiplier := _active_skill_bonus(unit, "attackBlockedMultiplier")
	if blocked_multiplier > 0.0:
		var blocked: Array = []
		for uid in unit.blocking.duplicate():
			var enemy = state.get_unit(uid)
			if enemy != null and enemy.alive:
				blocked.append(enemy)
		_hit_targets(unit, blocked, blocked_multiplier)
		return
	if unit.skill_kind == &"area_attack" and unit.skill_until > state.time:
		var targets: Array = []
		for uid in state.enemy_uids():
			var enemy = state.get_unit(uid)
			if enemy.alive and _in_attack_range(unit, enemy):
				targets.append(enemy)
		_hit_targets(unit, targets, 1.0, unit.active_skill_overrides.get("onHit", unit.skill_on_hit))
		return

	if unit.is_ally() and unit.skill_kind == &"enhanced" and unit.energy_required > 0.0 and _energy_ready(unit):
		unit.energy = maxf(0.0, unit.energy - unit.energy_required)
		unit.enhanced_ready = _energy_ready(unit)

		fire_unit_trigger(&"skill_activate", unit)

		if unit.self_damage_pct > 0.0:
			var self_damage := roundf(unit.max_hp * unit.self_damage_pct)
			_receive_damage(null, unit, self_damage, false, &"self_damage")
			if not unit.alive:
				return

		state.add_fx("enhanced", {"uid": unit.uid, "multiplier": unit.skill_multiplier})
		var splash: Dictionary = unit.skill_config.get("splash", {})
		var enhanced_targets := _splash_targets(target, float(splash.radius)) if not splash.is_empty() \
			else _attack_targets(unit, target, int(unit.skill_config.get("targets", 1)))
		_hit_targets(unit, enhanced_targets, unit.skill_multiplier, unit.skill_on_hit, 0.0, unit.skill_config)
		state.heal_unit(unit, unit.max_hp * float(unit.skill_config.get("selfHealRatio", 0.0)))
		return

	var targets_by_star: Dictionary = unit.skill_config.get("targetsByStar", {})
	var target_count := maxi(1, int(targets_by_star.get(str(unit.star), _active_skill_bonus(unit, "targets"))))
	var ally_stun := _active_skill_bonus(unit, "allyStrikeStun")
	var targets := _attack_targets(unit, target, target_count)
	if ally_stun > 0.0:
		_fill_friendly_targets(unit, targets, target_count)
	var on_hit: Array = unit.skill_on_hit if _skill_is_active(unit) else []
	_hit_targets(unit, targets, 1.0, on_hit, ally_stun)
	if unit.attack_splash_damage > 0.0:
		for uid in state.ally_uids():
			var ally = state.get_unit(uid)
			if ally.alive and Geometry.RING_OFFSETS.has(ally.cell - target.cell):
				_apply_damage(unit, ally, unit.attack_splash_damage)
	if unit.is_ally() and unit.skill_kind == &"enhanced" and unit.energy_mode == &"attack":
		_gain_energy(unit, _recharge_rate(unit))


func _actor_action(unit, event: String, target = null, impact_in := -1.0) -> void:
	if unit == null: return
	if unit.is_enemy() and event in ["pulse","summon","skill_start"]:
		unit.attack_recovery_until=maxf(unit.attack_recovery_until,state.time+0.30)
		unit.motion_state=&"recover"
	var data := {"uid":unit.uid,"event":event,"interval":effective_interval(unit),"impact_in":impact_in}
	if target != null: data["target"] = target.pos
	state.add_fx("actor_action",data)


func _actor_attack(unit, target, anticipation: float) -> void:
	if unit.is_enemy():
		unit.motion_state=&"attack"
		var release:=maxf(0.0,anticipation-0.10) if unit.attack_kind==&"ranged" else anticipation
		_actor_action(unit,"attack",target,release)
		if unit.attack_kind==&"ranged":
			var asset: StringName = &"cyan_arrow" if unit.def_id==&"ARCHER" else &"purple_orb"
			if unit.def_id==&"BOSS_A":asset=&"red_lance"
			elif unit.def_id==&"BOSS_C":asset=&"portal"
			_ordinary_projectile_fx(unit,target,asset,maxf(0.10,anticipation-release),release)
		return
	var empowered: bool = unit.skill_kind == &"enhanced" and _energy_ready(unit)
	var active := _skill_is_active(unit)
	var event := "empowered_attack" if empowered else ("skill_attack" if active else "attack")
	var slash := SkillMelee.asset(unit,active,empowered)
	var impact := anticipation + (SkillMelee.impact(slash)/skill_melee_speed if slash != &"" else 0.0)
	# New ordinary ranged visuals use the existing attack windup, preserving combat timing.
	if not active and not empowered and not SkillProjectiles.GOLD_HIGH.has(unit.card_id):
		var ordinary:=SkillProjectiles.ordinary_asset(unit)
		if ordinary!=&"" and anticipation>0.02:
			var flight:=minf(SkillProjectiles.duration(unit.pos,target.pos,skill_projectile_speed),anticipation)
			var release:=maxf(0.0,anticipation-flight)
			impact=release
			_ordinary_projectile_fx(unit,target,ordinary,flight,release)
			unit.ordinary_projectile_target=target.uid
	_actor_action(unit,event,target,impact)

func _ordinary_projectile_fx(unit,target,asset: StringName,duration: float,delay := 0.0) -> void:
	state.add_fx("skill_projectile",{"asset":str(asset),"from":unit.uid,"to":target.uid,
		"impact_effect":unit.is_ally(),
		"origin":unit.pos,"destination":target.pos,"duration":duration,"speed":skill_projectile_speed,
		"raised_origin":true,"ordinary":true,"size":0.34,"launch_delay":delay})


func _hit_targets(unit, targets: Array, multiplier: float, on_hit: Array = [], ally_stun: float = 0.0, enhanced: Dictionary = {}) -> void:
	var attack := effective_atk(unit, float(enhanced.get("attackBonus", 0.0)))
	var outgoing_bonus := damage_bonus(unit)
	var next_stun: float = unit.next_attack_stun
	unit.next_attack_stun = 0.0
	var secondary_multiplier := multiplier
	var periodic: Dictionary = {}
	var periodic_damage := 0.0
	if not enhanced.is_empty():
		secondary_multiplier = float(enhanced.get("splash", {}).get("multiplier", multiplier))
		periodic = enhanced.get("periodicOnHit", {})
		periodic_damage = attack * float(periodic.get("multiplier", 0.0)) * maxf(0.0, 1.0 + outgoing_bonus)
	for index in range(targets.size()):
		var victim = targets[index]
		if not unit.alive:
			break
		if ally_stun > 0.0 and victim.is_ally():
			victim.next_attack_stun = maxf(victim.next_attack_stun, ally_stun)
			continue
		var payload := {"multiplier": multiplier if index == 0 else secondary_multiplier,
			"attack": attack, "bonus": outgoing_bonus, "stun": next_stun,
			"on_hit": on_hit.duplicate(true), "periodic": periodic.duplicate(true),
			"periodic_damage": periodic_damage, "primary": index == 0}
		var asset := SkillProjectiles.asset(unit, _skill_is_active(unit), not enhanced.is_empty())
		var slash := SkillMelee.asset(unit, _skill_is_active(unit), not enhanced.is_empty())
		if asset != &"":
			_launch_skill_projectile(unit, victim, asset, payload, not _skill_is_active(unit) and enhanced.is_empty())
		elif slash != &"":
			_pending_skill_projectiles.append({"source":unit,"target":victim,"payload":payload,
				"effect_kind": &"melee", "at":state.time+SkillMelee.impact(slash)/skill_melee_speed})
			state.add_fx("skill_melee",{"asset":str(slash),"from":unit.uid,"to":victim.uid,"origin":unit.pos,"destination":victim.pos})
		else:
			var ordinary:=SkillProjectiles.ordinary_asset(unit)
			var basic_slash:=SkillMelee.ordinary_asset(unit)
			if ordinary!=&"" and unit.ordinary_projectile_target!=victim.uid:
				_ordinary_projectile_fx(unit,victim,ordinary,SkillProjectiles.duration(unit.pos,victim.pos,skill_projectile_speed))
			elif basic_slash!=&"" and unit.is_ally():
				state.add_fx("skill_melee",{"asset":str(basic_slash),"ordinary":true,"from":unit.uid,"to":victim.uid,"origin":unit.pos,"destination":victim.pos})
			_resolve_projectile_hit(unit, victim, payload)
	unit.ordinary_projectile_target=0


func _launch_skill_projectile(unit, target, asset: StringName, payload: Dictionary, ordinary := false) -> void:
	var duration := SkillProjectiles.duration(unit.pos, target.pos, skill_projectile_speed)
	_pending_skill_projectiles.append({"source": unit, "target": target, "payload": payload,
		"effect_kind": &"projectile", "at": state.time + duration})
	state.add_fx("skill_projectile", {"asset": str(asset), "from": unit.uid, "to": target.uid,
		"origin": unit.pos, "destination": target.pos, "duration": duration, "speed": skill_projectile_speed,
		"gold_high":SkillProjectiles.GOLD_HIGH.has(unit.card_id),
		"raised_origin":SkillProjectiles.is_watchtower(unit) or str(unit.card_id) in SkillProjectiles.HIGH_ACTORS,
		"ordinary":ordinary,
		"size":0.28 if SkillProjectiles.is_watchtower(unit) else (SkillProjectiles.ORDINARY_SIZE.get(unit.card_id,1.0) if ordinary else 1.0)})


func set_skill_effect_speeds(projectile: float, melee: float) -> void:
	projectile = clampf(projectile, 0.25, 4.0)
	melee = clampf(melee, 0.25, 4.0)
	# 改速时只缩放剩余飞行/起刀时间，已发生的伤害和普通攻击不受影响。
	if state != null:
		for shot in _pending_skill_projectiles:
			var is_melee: bool = shot.get("effect_kind", &"projectile") == &"melee"
			var previous := skill_melee_speed if is_melee else skill_projectile_speed
			var next := melee if is_melee else projectile
			shot.at = state.time + maxf(0.0, float(shot.at) - state.time) * previous / next
	skill_projectile_speed = projectile
	skill_melee_speed = melee


func _resolve_skill_projectiles() -> void:
	var ready: Array[Dictionary] = []
	for index in range(_pending_skill_projectiles.size() - 1, -1, -1):
		var shot: Dictionary = _pending_skill_projectiles[index]
		if state.time + 0.000001 >= float(shot.at):
			_pending_skill_projectiles.remove_at(index)
			ready.push_front(shot)
	for shot in ready:
		var target = shot.target
		if not target.alive:
			continue
		if shot.payload.has("heal"):
			state.heal_unit(target, float(shot.payload.heal))
		else:
			_resolve_projectile_hit(shot.source, target, shot.payload)


func _resolve_projectile_hit(unit, victim, payload: Dictionary) -> void:
	var hurt := _deal_damage(unit, victim, float(payload.multiplier), float(payload.attack), float(payload.bonus))
	if hurt and (unit.summoner_uid > 0 or not watchtowers.zone.is_empty()):
		watchtowers.landed(self, unit, victim)
	if victim.alive and not has_status(victim, "time_stop"):
		if float(payload.stun) > 0.0 and victim.is_enemy():
			_apply_status(victim, "stun", float(payload.stun), 0.0, unit.uid)
		for status in payload.on_hit:
			_apply_status(victim, str(status.get("status", "")), float(status.get("duration", 0.0)), float(status.get("value", 0.0)), unit.uid)
		var periodic: Dictionary = payload.periodic
		if hurt and not periodic.is_empty():
			_apply_periodic_damage(victim, unit, str(periodic.status), periodic, float(payload.periodic_damage), true)
		if hurt and bool(payload.primary) and not unit.attack_damage_over_time.is_empty():
			var wound: Dictionary = unit.attack_damage_over_time
			_apply_periodic_damage(victim, unit, "arrow_wound", wound, float(wound.damage))


func _attack_targets(unit, first, count: int) -> Array:
	var targets := [first]
	var selected := [first.uid]
	for _index in range(1, count):
		var uid := _pick_ranged_target(unit, selected)
		if uid == 0:
			break
		targets.append(state.get_unit(uid))
		selected.append(uid)
	return targets


func _splash_targets(primary, radius: float) -> Array:
	var targets := [primary]
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if uid != primary.uid and enemy.alive and Geometry.in_cells(primary.pos, enemy.pos, radius,state.map):
			targets.append(enemy)
	return targets


func _fill_friendly_targets(unit, targets: Array, limit: int) -> void:
	for uid in state.ally_uids():
		if targets.size() >= limit:
			break
		var ally = state.get_unit(uid)
		if uid != unit.uid and ally.alive and not targets.has(ally) and _in_attack_range(unit, ally):
			targets.append(ally)


func _in_attack_range(unit, target) -> bool:
	if unit.is_enemy():
		if unit.blocked_by != 0:
			return unit.blocked_by == target.uid
		if unit.attacks_adjacent_cells:
			return Geometry.RING_OFFSETS.has(Geometry.world_to_cell(target.pos) - Geometry.world_to_cell(unit.pos))
		return Geometry.map_distance(unit.pos,target.pos,state.map) <= unit.range_cells * Geometry.CELL_SIZE + 1.0

	var pattern := effective_range_pattern(unit)
	if pattern != &"":
		return Geometry.range_offsets(pattern).has(Geometry.world_to_cell(target.pos) - unit.cell)
	var range_cells := effective_range(unit)
	if range_cells <= 0.0:
		return target.blocked_by == unit.uid
	return Geometry.in_cells(unit.pos, target.pos, range_cells,state.map)


func _deal_damage(attacker, target, multiplier: float = 1.0, attack: float = -1.0, outgoing_bonus: float = 0.0) -> bool:
	if attack < 0.0:
		attack = effective_atk(attacker)
		outgoing_bonus = damage_bonus(attacker)
	if target.is_enemy() and target.attack_kind == &"ranged":
		outgoing_bonus += float(attacker.skill_config.get("rangedDamageBonus", 0.0))
	var hp_before: float = target.hp
	var damage := attack * multiplier * maxf(0, 1.0 + outgoing_bonus) * _crit_multiplier(attacker)
	var actual_loss := _apply_damage(attacker, target, damage)
	if actual_loss > 0.0 and attacker.attack_heal_on_damage > 0.0:
		state.heal_unit(attacker, attacker.attack_heal_on_damage)
	var hurt: bool = target.hp < hp_before
	if target.alive and hurt and not attacker.poison_on_hit.is_empty():
		_poison(target, attacker, attacker.poison_on_hit)
	return hurt


func _crit_multiplier(unit) -> float:
	var chance := _pact_bonus(unit, "critChance")
	if chance >= 1.0 or (chance > 0.0 and state.rng.randf() < chance):
		return 2.0
	return 1.0


func _apply_damage(attacker, target, amount: float, reflected: bool = false) -> float:
	if not target.alive:
		return 0.0

	if has_status(target, "time_stop") or (target.is_boss and target.boss_invuln_until > state.time):
		state.add_fx("immune", {"to": target.uid})
		return 0.0
	var vulnerability := 1.0 + _status_value(target, "vulnerability")
	var damage_reduction := clampf(_active_skill_bonus(target, "damageReduction"), 0.0, 1.0)
	var applied := roundf(maxf(0.0, amount * vulnerability * (1.0 - damage_reduction)))
	return _receive_damage(attacker, target, applied, reflected)


func _receive_damage(attacker, target, applied: float, reflected: bool = false, effect: StringName = &"hit") -> float:
	if applied > 0.0 and target.is_ally() and not _damage_guard_uids.is_empty():
		var guard = _damage_guard_for(target)
		if guard != null:
			guard.guard_damage_redirected += applied
			state.add_fx("damage_redirected", {"from": target.uid, "to": guard.uid, "amount": applied})
			target = guard
			effect = &"hit"
	if target.is_boss and not target.boss_phase_triggered:
		var threshold_hp: float = target.max_hp * target.boss_half_threshold
		if target.hp > threshold_hp and target.hp - applied <= threshold_hp:
			applied = maxf(0.0, target.hp - threshold_hp)
	var protection := {}
	if applied > 0.0 and target.is_ally() and target.hp - applied <= 0.0 and attacker != null and attacker.is_enemy():
		protection = _b09_protection_for(target)

	var actual_loss := minf(target.hp, applied)
	var reflect_ratio := _active_skill_bonus(target, "reflectRatio") if not reflected else 0.0
	target.hp -= applied
	if target.is_boss and not target.boss_phase_triggered and target.hp <= target.max_hp * target.boss_half_threshold:
		_start_boss_half_phase(target)

	if attacker != null and attacker.is_ally():
		state.damage_by_ally[attacker.uid] = float(state.damage_by_ally.get(attacker.uid, 0.0)) + applied
	if target.is_ally():
		_record_ally_damage(target, applied)
		if _damage_guard_uids.has(target.uid):
			target.guard_damage_taken += applied

	if target.is_ally() and applied > 0.0 and target.energy_mode == &"hit":
		_gain_energy(target, _recharge_rate(target))

	state.add_fx(effect, {
		"uid": target.uid,
		"from": attacker.uid if attacker != null else 0,
		"to": target.uid,
		"amount": applied,
		"pos": [target.pos.x, target.pos.y],
	})

	if target.b01_demon and actual_loss > 0.0:
		soul_towers.on_demon_damaged(self, target)
	if target.hp <= 0.0:
		_kill(target, attacker, protection)
	if reflect_ratio > 0.0 and actual_loss > 0.0 and attacker != null and attacker.alive:
		_actor_action(target,"reflect",attacker)
		_apply_damage(target, attacker, actual_loss * reflect_ratio * _crit_multiplier(target), true)
	return actual_loss


func _damage_guard_for(target):
	for uid in _damage_guard_uids:
		if uid == target.uid:
			continue
		var guard = state.get_unit(uid)
		if target.hp < target.max_hp * float(guard.skill_config.damageGuard.allyHpBelow):
			return guard
	return null


func _b09_protection_for(target) -> Dictionary:
	if target.is_summon():
		return {}
	if target.battle_passive.has("lethalProtection"):
		return {"source": target, "guardian": target}
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally != null and ally.alive and ally.battle_passive.has("lethalProtection"):
			return {"source": target, "guardian": ally}
	return {}


func _apply_b09_protection(protection: Dictionary) -> void:
	if protection.is_empty():
		return
	var source = protection.source
	var guardian = protection.guardian
	var rule: Dictionary = guardian.battle_passive.get("lethalProtection", {})
	var scale := float(rule.get("selfCopyScale", 1.1)) if source == guardian else float(rule.get("otherCopyScale", 0.5))
	var uid := allocate_settlement_uid()
	retinue.actions.append({
		"kind": "copy_on_destroyed", "uid": uid, "source_uid": source.run_uid,
		"destination": "hand", "discardDead": false,
		"priceOverride": int(rule.get("priceOverride", source.price_override)),
		"baseScale": scale, "cannotMerge": source != guardian and bool(rule.get("cannotMerge", true)),
		"protectionSummon": source != guardian,
		"goldGain": 0,
	})
	state.add_fx("b09_protected", {"source": source.uid, "guardian": guardian.uid, "uid": uid})


func _finish_damage_guard(unit) -> void:
	if not _damage_guard_uids.has(unit.uid):
		return
	_damage_guard_uids.erase(unit.uid)
	var rule: Dictionary = unit.skill_config.damageGuard
	var damage: float = unit.guard_damage_taken * maxf(0.0, 1.0 + damage_bonus(unit))
	if damage > 0.0:
		var high_hp = _highest_enemy_by(func(enemy): return enemy.max_hp)
		var high_attack = _highest_enemy_by(effective_atk)
		if high_hp != null:
			_apply_damage(unit, high_hp, damage * float(rule.maxHpTargetMultiplier))
		if high_attack != null:
			_apply_damage(unit, high_attack, damage * float(rule.maxAttackTargetMultiplier))
	if unit.guard_damage_redirected > 0.0:
		var ally = _lowest_hp_ally(unit.pos, INF, false)
		if ally != null:
			state.heal_unit(ally, unit.guard_damage_redirected * float(rule.healPerRedirectedDamage))
	state.add_fx("damage_guard_end", {
		"uid": unit.uid, "taken": unit.guard_damage_taken, "redirected": unit.guard_damage_redirected,
		"pos": [unit.pos.x, unit.pos.y],
	})


func _highest_enemy_by(score: Callable):
	var highest := -INF
	var candidates: Array = []
	for uid in state.enemy_uids():
		var enemy = state.get_unit(uid)
		if not enemy.alive:
			continue
		var value := float(score.call(enemy))
		if value > highest and not is_equal_approx(value, highest):
			highest = value
			candidates.clear()
		if is_equal_approx(value, highest):
			candidates.append(enemy)
	if candidates.size() <= 1:
		return candidates.front() if not candidates.is_empty() else null
	return candidates[state.rng.randi_range(0, candidates.size() - 1)]


func _record_ally_damage(unit, amount: float) -> void:
	state.damage_taken_by_ally[unit.run_uid] = float(state.damage_taken_by_ally.get(unit.run_uid, 0.0)) + amount


func _cannot_act(unit) -> bool:
	return has_status(unit, "stun") or has_status(unit, "time_stop")


func _start_boss_half_phase(boss) -> void:
	boss.boss_phase_triggered = true
	boss.hp = boss.max_hp * boss.boss_half_threshold
	boss.boss_invuln_until = state.time + boss.boss_invuln_duration
	_boss_log("%s 半血：锁血并无敌 %.0f 秒" % [boss.name, boss.boss_invuln_duration])


func _update_bosses(dt: float) -> void:
	for uid in state.enemy_uids():
		var boss = state.get_unit(uid)
		if boss == null or not boss.alive or not boss.is_boss:
			continue

		for index in range(boss.boss_cooldowns.size()):
			boss.boss_cooldowns[index] = maxf(0.0, float(boss.boss_cooldowns[index]) - dt)

		if not boss.boss_phase_triggered and boss.hp <= boss.max_hp * boss.boss_half_threshold:
			_start_boss_half_phase(boss)

		if boss.boss_phase_triggered and not boss.boss_after_applied and state.time >= boss.boss_invuln_until:
			boss.boss_after_applied = true
			var interval_mult := float(boss.boss_after_half.get("intervalMultiplier", 1.0))
			var speed_mult := float(boss.boss_after_half.get("speedMultiplier", 1.0))
			boss.interval = maxf(0.05, boss.boss_base_interval * interval_mult)
			boss.move_speed = maxf(0.0, boss.boss_base_speed * speed_mult)
			boss.next_regen = boss.boss_invuln_until + 1.0
			_boss_log("%s 阶段结束：%s" % [boss.name, str(boss.boss_after_half.get("log", "进入第二阶段"))])
			if bool(boss.boss_after_half.get("summon", false)):
				_summon_boss_group(boss)

		_update_boss_regen(boss)

		if _cannot_act(boss):
			continue
		for index in range(boss.boss_skills.size()):
			if float(boss.boss_cooldowns[index]) > 0.0:
				continue
			var skill: Dictionary = boss.boss_skills[index]
			if state.time + 0.000001 < boss.boss_spawned_at + float(skill.get("initialDelay", 0.0)):
				continue
			if _cast_boss_skill(boss, skill):
				boss.boss_cooldowns[index] = maxf(0.1, float(skill.get("cooldown", 20.0)))


func _cast_boss_skill(boss, skill: Dictionary) -> bool:
	if bool(skill.get("summon", false)):
		return _summon_boss_group(boss)
	if str(skill.get("target", "")) == "blocker":
		var target_uid: int = boss.blocked_by
		if target_uid == 0:
			return false
		var target = state.get_unit(target_uid)
		if target == null or not target.alive:
			return false
		var damage := float(skill.get("damage", 0.0))
		_actor_action(boss,"skill_start",target)
		_apply_damage(boss, target, damage)
		_boss_log("%s 使用阻挡重击：%.0f 伤害" % [boss.name, damage])
		return true

	var radius := float(skill.get("radius", 2.0))
	var min_targets := int(skill.get("minTargets", 1))
	var targets: Array = []
	for uid in state.ally_uids():
		var ally = state.get_unit(uid)
		if ally == null or not ally.alive:
			continue
		var in_area: bool = Geometry.in_cells(boss.pos,ally.pos,radius,state.map)
		if boss.attacks_adjacent_cells and skill.get("id") == "aoe":
			in_area = Geometry.RING_OFFSETS.has(Geometry.world_to_cell(ally.pos) - Geometry.world_to_cell(boss.pos))
		if in_area:
			targets.append(ally)
	if targets.size() < min_targets:
		return false
	_actor_action(boss,"skill_start",targets[0])

	if skill.has("attackDown"):
		for ally in targets:
			_apply_status(ally, "attack_down", float(skill.get("duration", 0.0)), float(skill.attackDown), boss.uid)
		_boss_log("%s 使用范围减攻，影响 %d 个目标" % [boss.name, targets.size()])
		return true

	var damage := float(skill.get("damage", 0.0))
	for ally in targets:
		_apply_damage(boss, ally, damage)
	_boss_log("%s 使用八格范围伤害：%.0f × %d" % [boss.name, damage, targets.size()])
	return true


func _other_enemy_count() -> int:
	return maxi(0, state.alive_enemy_count() - 1)


func _update_boss_regen(boss) -> void:
	var flat_heal := float(boss.boss_after_half.get("healPerSecond", 0.0)) if boss.boss_after_applied else 0.0
	if state.time < boss.boss_invuln_until or (flat_heal <= 0.0 and boss.boss_heal_per_enemy <= 0.0):
		return
	while boss.next_regen <= state.time + 0.000001:
		var heal: float = flat_heal + boss.boss_heal_per_enemy * _other_enemy_count()
		state.heal_unit(boss, heal)
		boss.next_regen += 1.0


func _summon_boss_group(boss) -> bool:
	if boss.boss_summon_groups.is_empty():
		return false
	var group_index: int = mini(boss.boss_summon_count, boss.boss_summon_groups.size() - 1)
	var group: Array = boss.boss_summon_groups[group_index]
	var count := 0
	for row in group:
		var request := SpawnRequestScript.new(0, StringName(row.enemyId), boss.route_id)
		for _index in range(int(row.count)):
			request.stats = SpawnRequestScript.Stats.MUTATED if MutationPlan.rolls_elite(_summon_mutation_rng, loadout.mutation_rate) else SpawnRequestScript.Stats.BASE
			_create_enemy(request, boss.route_distance)
			count += 1
	boss.boss_summon_count += 1
	_actor_action(boss,"summon")
	_boss_log("%s 召唤难度 %d：%d 个敌人" % [boss.name, group_index + 1, count])
	return true


func _boss_log(text: String) -> void:
	state.add_boss_log(text)
	state.add_fx("boss", {"text": text})


func _kill(unit, killer = null, protection: Dictionary = {}, context: Dictionary = {}) -> void:
	if not unit.alive:
		return
	unit.alive = false
	unit.hp = 0.0

	if unit.is_enemy():
		state.enemies_killed += 1
		_speed_aura_losses.erase(unit.uid)
		_free_blocker_link(unit)
		if unit.token != 0:
			state.director.notify_enemy_finished(unit.token)
		var credited = _credited_killer(killer)
		var payload := {"enemy_uid": int(unit.uid), "killer_uid": int(credited.uid) if credited != null else 0}
		ability_engine.fire(&"enemy_death", ability_entries(), {"time": state.time, "sim": self, "payload": payload})
		if credited != null and credited.is_ally():
			fire_unit_trigger(&"kill", credited, payload)
		state.add_fx("enemy_died", {"uid": unit.uid, "killer": payload.killer_uid})
	else:
		var destroyed_payload := {
			"b09_protected": not protection.is_empty(),
		}
		destroyed_payload.merge(context, true)
		if unit.summoner_uid > 0:
			watchtowers.tower_destroyed(self, unit)
		watchtowers.end_cast(self, unit)
		_finish_damage_guard(unit)
		_clear_temporary_pacts(unit.uid)
		if unit.skill_config.has("speedAura"):
			_remove_speed_aura(unit.uid)
		fire_unit_trigger(&"destroyed", unit, destroyed_payload)
		soul_towers.end_cast(self, unit)
		_apply_b09_protection(protection)
		if bool(unit.skill_config.get("holdsItems", false)):
			item_revision += 1
		_release_blocked_enemies(unit)
		state.add_fx("ally_died", {"uid": unit.uid})


func _release_blocked_enemies(ally) -> void:
	for enemy_uid in ally.blocking.duplicate():
		var enemy = state.get_unit(enemy_uid)
		if enemy != null:
			_unblock(enemy)
	ally.blocking.clear()


func _credited_killer(original):
	var candidates: Array = []
	for unit in state.units.values():
		# 周期伤害先于同一时刻的技能到期，计时器在结束处理中清空。
		if unit.alive and unit.is_ally() and unit.skill_until > 0.0 and bool(unit.skill_config.get("takesKillCredit", false)):
			candidates.append(unit)
	if candidates.is_empty():
		return original
	if candidates.size() == 1:
		return candidates[0]
	return candidates[state.rng.randi_range(0, candidates.size() - 1)]


func _free_blocker_link(enemy) -> void:
	if enemy.blocked_by != 0:
		var blocker = state.get_unit(enemy.blocked_by)
		if blocker != null:
			_unlink_block(blocker, enemy)
		enemy.blocked_by = 0
	enemy.target_uid = 0


func _leak(enemy) -> void:
	if not enemy.alive:
		return
	state.base_hp -= 1
	state.damage_to_base += 1
	state.add_fx("leak", {"uid": enemy.uid})
	enemy.alive = false
	_free_blocker_link(enemy)
	if enemy.token != 0:
		state.director.notify_enemy_finished(enemy.token)


func _cleanup() -> void:
	var dead: Array = []
	for uid in state.units.keys():
		if not state.units[uid].alive:
			dead.append(uid)
	for uid in dead:
		state.units.erase(uid)


func _check_result() -> void:
	if state.base_hp <= 0:
		state.result = &"lose"
		return
	if state.director.is_all_spawned() and state.alive_enemy_count() == 0 and _pending_skill_projectiles.is_empty():
		state.result = &"win"
