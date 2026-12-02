class_name RunService
extends RefCounted

signal choice_changed

## M3 准备阶段：牌组/手牌/场上、抽牌、部署、撤离、合成、冻结、关末洗牌。
## 所有操作先校验再改状态；不依赖 Node，可在 headless 下测试。

const CardScript = preload("res://domain/run/card_instance.gd")
const StateScript = preload("res://domain/run/run_state.gd")
const RewardServiceScript = preload("res://domain/run/reward_service.gd")
const AbilityEngineScript = preload("res://domain/effects/ability_engine.gd")
const PactStats = preload("res://domain/effects/pact_stats.gd")
const Geometry = preload("res://domain/battle/geometry.gd")
const EventServiceScript = preload("res://domain/run/event_service.gd")
const DeckChoices = preload("res://domain/run/deck_choices.gd")
const BattleCardSettlement = preload("res://domain/run/battle_card_settlement.gd")
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")
const STARTER_OFFER_COUNT := 6
const STARTER_PICK_COUNT := 3

var content_db
var state
var errors: Array[String] = []
var ability_engine
var _events
var _starter_candidates: Array = []
var _deck_choices := DeckChoices.new()
var _battle_opened_node := -1
var _fill_target := -1
var _remaining_draws := 0
var _preparing := false
var _suppress_initial_draw_copy := false
var _pending_post_battle_report: Dictionary = {}


func setup_demo(db, seed_value: int = 20261125, stat_scale_value: float = 1.0) -> bool:
	if not _initialize_run(db, seed_value, stat_scale_value):
		return false
	_acquire_bundle(&"B25", 3, &"deck")
	_acquire_bundle(&"B32", 3, &"deck")
	_acquire_bundle(&"B24", 3, &"deck")

	# 固定开局用于准备阶段沙盒和现有测试。
	_move_to_hand_by_def(&"B25", 3)
	_move_to_hand_by_def(&"B24", 1)
	_log("开局：牌组 9 → 手牌 4（B25×3 地面 + B24×1 高台），行动点 8")
	prepare_start_effects()
	return true


func setup_initial_pick(db, seed_value: int, stat_scale_value: float = 0.0) -> Array:
	if not _initialize_run(db, seed_value, stat_scale_value, true):
		return []
	var weights := RewardServiceScript.weights_for(content_db, 0)
	var offers := RewardServiceScript.generate_candidates(content_db, weights, state.rng, STARTER_OFFER_COUNT, ["white", "blue"])
	if offers.size() != STARTER_OFFER_COUNT:
		errors.append("初始选卡需要至少六种白卡或蓝卡")
		return []
	var has_blue := false
	for id in offers:
		if content_db.cards[StringName(id)].quality_id == &"blue":
			has_blue = true
			break
	if not has_blue:
		var blues := RewardServiceScript.generate_candidates(content_db, weights, state.rng, 1, ["blue"])
		if blues.is_empty():
			errors.append("初始选卡需要至少一种蓝卡")
			return []
		offers[state.rng.randi_range(0, STARTER_OFFER_COUNT - 1)] = blues[0]
	_starter_candidates = offers
	return _starter_candidates.duplicate()


func confirm_initial_pick(selected: Array) -> Dictionary:
	if _starter_candidates.is_empty():
		return _fail("当前没有初始选卡")
	if selected.size() != STARTER_PICK_COUNT:
		return _fail("请选择三种人物")
	var distinct := {}
	for value in selected:
		var id := str(value)
		if not _starter_candidates.has(id) or distinct.has(id):
			return _fail("请选择三个不同的候选人物")
		distinct[id] = true

	var picks: Array[String] = []
	for id in _starter_candidates:
		if distinct.has(id):
			picks.append(id)
			_acquire_bundle(StringName(id), 3, &"deck")
	_starter_candidates.clear()
	state.metrics["starterPicks"] = picks
	_log("初始卡组：%s，各 3 张" % _join_ids(picks))
	_begin_battle_preparation()
	return {"ok": true}


func _initialize_run(db, seed_value: int, stat_scale_value: float, randomize_fixed_events: bool = false) -> bool:
	content_db = db
	errors.clear()
	_starter_candidates.clear()
	if content_db == null:
		errors.append("ContentDB 为空")
		return false
	if not content_db.errors.is_empty():
		errors.append_array(content_db.errors)
		return false

	state = StateScript.new()
	_deck_choices = DeckChoices.new()
	_battle_opened_node = -1
	_fill_target = -1
	_remaining_draws = 0
	_preparing = false
	_suppress_initial_draw_copy = false
	_pending_post_battle_report = {}
	state.seed = seed_value
	state.rng.seed = seed_value
	state.event_rng.seed = seed_value ^ 17331
	_events = EventServiceScript.new()
	state.map = content_db.map
	state.stat_scale = stat_scale_value
	state.battle_index = 1
	state.result = &""
	state.node_index = 0
	state.run_nodes = content_db.build_run_nodes(state.event_rng, randomize_fixed_events)
	_select_spawn_rows(seed_value)
	if not errors.is_empty():
		return false
	var first_node := current_node()
	if not first_node.is_empty() and first_node.has("battle"):
		state.battle_index = int(first_node.get("battle", 1))

	state.shop_rng.seed = seed_value + 999
	state.free_rerolls = 1
	state.paid_rerolls = 0
	state.shop_spent = 0
	state.shop_offers = []
	state.shop_active = false
	state.action_points = 8
	state.next_draw_bonus = 0
	state.pact_log = []
	state.metrics = {
		"seed": seed_value,
		"campaign": content_db.campaign_title if not content_db.campaign_title.is_empty() else "五节点快测",
		"nodeCount": state.run_nodes.size(),
		"startedAt": Time.get_unix_time_from_system(),
		"startedAtText": Time.get_datetime_string_from_system(),
		"battlesCompleted": 0,
		"battlesWon": 0,
		"battlesLost": 0,
		"damageToBase": 0,
		"goldEarned": 0,
		"goldSpent": 0,
		"cardsBought": 0,
		"cardsGained": 0,
		"cardsSold": 0,
		"rewardsClaimed": 0,
		"rewardsSkipped": 0,
		"eventsResolved": 0,
		"baseHpPaid": 0,
		"finalized": false,
		"result": "",
		"durationSec": 0.0,
		"reportPath": "",
		"peakPacts": {},
		"battleLog": [],
		"battleStartedAt": 0.0,
		"rewardPicks": {},
		"shopBuys": {},
		"eventLog": [],
	}

	ability_engine = AbilityEngineScript.new()
	_register_run_actions()
	state.max_action_points = 8
	state.draw_target = 4
	state.freeze_limit = _next_battle_draw_target()
	state.deploy_slots = 5
	state.hand_capacity = 10

	var run_values: Dictionary = content_db.baseline.get("run", {}) if content_db.baseline.get("run", {}) is Dictionary else {}
	if stat_scale_value <= 0.0:
		state.stat_scale = maxf(0.01, float(run_values.get("statScale", 4.0)))
	state.gold = maxi(0, int(run_values.get("startGold", state.gold)))
	var base_hp := maxi(1, int(run_values.get("baseHp", state.base_max_hp)))
	state.base_max_hp = maxi(base_hp, int(run_values.get("baseMaxHp", state.base_max_hp)))
	state.base_hp = base_hp
	state.hand_capacity = maxi(1, int(run_values.get("handCapacity", state.hand_capacity)))
	state.additional_merge_enabled = bool(run_values.get("additionalMergeEnabled", false))
	state.free_rerolls = maxi(0, int(run_values.get("freeRerolls", 1)))
	return true


func add_card_to_deck(def_id: StringName) -> int:
	var card = _create_card(def_id, &"deck")
	if card == null:
		return 0
	state.deck.append(card.uid)
	state.revision += 1
	return card.uid


func add_card_to_hand(def_id: StringName) -> int:
	var card = _create_card(def_id, &"hand")
	if card == null:
		return 0
	state.hand.append(card.uid)
	state.revision += 1
	return card.uid


func add_debug_character_to_hand(def_id: StringName, minimum_uid: int) -> Dictionary:
	if not content_db.cards.has(def_id):
		return {}
	state.next_uid = maxi(state.next_uid, minimum_uid)
	var uid := add_card_to_hand(def_id)
	return {} if uid == 0 else _battle_card_row(card(uid))


func terrain_of(card) -> StringName:
	var def = def_of(card)
	if def == null:
		return &"any"
	if card.kind == &"item":
		return def.terrain
	var leading := _will_deploy_as_wang_pei_main(card)
	var summoned := is_wang_pei_summon(card) and not leading
	return Geometry.deployment_terrain(
		&"any" if summoned else def.terrain,
		def.block, {} if summoned else def.skill, deployment_override_of(card),
	)


func deployment_override_of(card) -> Dictionary:
	var definition = def_of(card)
	if definition == null or card.kind == &"item": return {}
	var leading := _will_deploy_as_wang_pei_main(card)
	var summoned := is_wang_pei_summon(card) and not leading
	var overrides: Dictionary = {} if summoned else definition.deployment_override.duplicate()
	if not leading: overrides.merge(card.deployment_override,true)
	return overrides


func block_of(card) -> int:
	var def = def_of(card)
	return 0 if def == null or card.kind == &"item" else Geometry.deployment_block(def.block, card.deployment_override)


func hand_cards() -> Array:
	var out: Array = []
	for uid in state.hand:
		out.append(state.cards[uid])
	return out


func field_cards() -> Array:
	var out: Array = []
	for cell in state.field.keys():
		out.append(state.cards[state.field[cell]])
	return out


func card(uid: int):
	return state.cards.get(uid, null)


func def_of(card):
	if card == null or content_db == null:
		return null
	if card.kind == &"item":
		return content_db.items.get(card.def_id, null)
	return content_db.cards.get(card.def_id, null)


func name_of(card) -> String:
	var def = def_of(card)
	if def == null:
		return str(card.def_id)
	return def.name + "·召唤物" if is_wang_pei_summon(card) else def.name


func is_wang_pei_summon(card) -> bool:
	return card != null and card.def_id == &"B05" and card.uid != state.wang_pei_main_uid and (
		state.wang_pei_main_uid != 0 or card.is_retinue or card.is_wang_pei_battle_copy()
	)


func _will_deploy_as_wang_pei_main(card) -> bool:
	if card.def_id != &"B05" or card.zone != &"hand":
		return false
	var main = state.cards.get(state.wang_pei_main_uid)
	return main == null or main.zone != &"field"


func _assign_wang_pei_main(card, def) -> void:
	var health_fraction: float = card.hp / maxf(card.max_hp, 1.0)
	var was_battle_copy: bool = card.is_wang_pei_battle_copy()
	state.wang_pei_main_uid = card.uid
	card.is_retinue = false
	if was_battle_copy:
		card.flags.erase("wang_pei_battle_copy")
		card.flags.erase("cannot_merge")
		card.price_override = -1
		card.deployment_override = {}
	card.max_hp = _card_base_hp(card, def)
	card.hp = maxf(1.0, card.max_hp * health_fraction)


func _refresh_wang_pei_summons(def) -> void:
	for card in state.cards.values():
		if is_wang_pei_summon(card):
			_refresh_deployed_health(card, def)


func capacity_used() -> int:
	var total := 0
	for cell in state.field.keys():
		var card = state.cards[state.field[cell]]
		var def = def_of(card)
		if def != null:
			total += slot_cost(card, def)
	return total


func deploy_cost(card, def) -> int:
	if is_wang_pei_summon(card) and not _will_deploy_as_wang_pei_main(card):
		return 0
	var cost: int = def.deploy_cost
	if card.has_flag("free_deploy"):
		cost = content_db.economy_action_cost(
			"合成后金卡首次部署" if str(def.quality_id) == "gold" else "合成后白蓝首次部署",
			1 if str(def.quality_id) == "gold" else 0,
		)
	return cost


func slot_cost(card, def) -> int:
	if is_wang_pei_summon(card) and not _will_deploy_as_wang_pei_main(card):
		return 0
	return int(_run_value("goldSlotCost", 2) if str(def.quality_id) == "gold" else _run_value("normalSlotCost", 1))


func _run_value(key: String, default_value = null):
	var values: Dictionary = content_db.baseline.get("run", {}) if content_db.baseline.get("run", {}) is Dictionary else {}
	return values.get(key, default_value)


func keeps_items() -> bool:
	for uid in state.field.values():
		var def = def_of(state.cards[uid])
		if def != null and bool(def.skill.get("holdsItems", false)):
			return true
	return false


func hand_occupancy() -> int:
	var count: int = state.hand.size()
	if keeps_items():
		for uid in state.hand:
			if state.cards[uid].kind == &"item":
				count -= 1
	return count


func can_receive_item() -> bool:
	return keeps_items() or hand_occupancy() < state.hand_capacity


func frozen_count() -> int:
	var count := 0
	var keep_items := keeps_items()
	for uid in state.hand:
		var card = state.cards[uid]
		if card.is_frozen() and (card.kind != &"item" or not keep_items):
			count += 1
	return count


func draw_to(target: int) -> int:
	if has_pending_choice():
		return 0
	_fill_target = mini(target, state.hand_capacity)
	return _continue_fill()


func _continue_fill() -> int:
	var drawn := 0
	while not has_pending_choice() and hand_occupancy() < _fill_target and not state.deck.is_empty():
		var result = draw_one()
		if not bool(result.get("ok", false)):
			break
		drawn += 1
	if not has_pending_choice():
		_fill_target = -1
	_log("补牌：本次入手 %d 张（手牌占位 %d/%d）" % [drawn, hand_occupancy(), state.hand_capacity])
	return drawn


func draw_one() -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	if state.deck.is_empty():
		return _fail("牌组为空")
	var keep_items := keeps_items()
	if not keep_items and state.hand.size() >= state.hand_capacity:
		return _fail("手牌已满")

	var index: int = state.deck.find(state.preferred_draw_uid)
	if index < 0:
		index = state.rng.randi_range(0, state.deck.size() - 1)
	var uid: int = state.deck[index]
	var card = state.cards[uid]
	if not (keep_items and card.kind == &"item") and hand_occupancy() >= state.hand_capacity:
		return _fail("手牌已满")
	state.preferred_draw_uid = 0
	state.deck.remove_at(index)

	state.hand.append(uid)
	card.zone = &"hand"
	state.revision += 1
	_log("%s 进入手牌" % name_of(card))
	_fire_card_trigger(&"enter_hand", card, "hand", state.hand.size() - 1)
	return {"ok": true, "uid": uid}


func deploy(uid: int, cell: Vector2i) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	var card = state.cards.get(uid, null)
	if card == null or card.zone != &"hand":
		return _fail("卡不在手牌")
	if card.kind == &"item":
		return _fail("道具不能部署")
	if not cell_valid(cell, card):
		return _fail("格子不可部署（地形或位置不合法）")
	if state.field.has(cell):
		return _fail("格子已被占用")

	var def = def_of(card)
	if def == null:
		return _fail("卡牌定义缺失")
	var takes_lead := _will_deploy_as_wang_pei_main(card)
	var replaces_main: bool = takes_lead and state.wang_pei_main_uid != 0 and state.wang_pei_main_uid != uid
	var summoned := is_wang_pei_summon(card) and not takes_lead
	var cost: int = deploy_cost(card, def)
	var reason := _deployment_block_reason(card, def, cost)
	if not reason.is_empty():
		return _fail(reason)

	if takes_lead:
		_assign_wang_pei_main(card, def)
	state.action_points -= cost
	state.hand.erase(uid)
	card.zone = &"field"
	card.cell = cell
	card.deploy_order = state.next_deploy_order
	state.next_deploy_order += 1
	state.field[cell] = uid
	card.is_retinue = summoned
	if card.hp <= 0.0:
		card.hp = _card_base_hp(card, def)
	_refresh_deployed_health(card, def)
	if takes_lead:
		if replaces_main:
			card.hp = card.max_hp
		_refresh_wang_pei_summons(def)
	card.flags.erase("free_deploy")
	state.revision += 1
	_log("部署 %s 到 (%d,%d)，消耗 %d 行动点" % [def.name, cell.x, cell.y, cost])
	_fire_card_trigger(&"deploy", card, "field", card.deploy_order)
	return {"ok": true, "cost": cost}


func withdraw(uid: int) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	var card = state.cards.get(uid, null)
	if card == null or card.zone != &"field":
		return _fail("卡不在场上")

	state.field.erase(card.cell)
	card.is_retinue = false
	card.cell = Vector2i(-1, -1)
	if hand_occupancy() < state.hand_capacity:
		state.hand.append(uid)
		card.zone = &"hand"
		_log("撤离 %s 回手（0 行动点，保留当前生命）" % name_of(card))
	else:
		state.deck.append(uid)
		card.zone = &"deck"
		_log("撤离 %s：手牌已满，回牌组" % name_of(card))
	state.revision += 1
	return {"ok": true}


func auto_merge(preferred_uid: int = 0) -> Dictionary:
	_repair_b09_main_merge_flags()
	if has_pending_choice():
		return _fail("请先完成选牌")
	var candidates: Array = state.hand.duplicate()
	candidates.append_array(state.field.values())
	var preferred = state.cards.get(preferred_uid) if preferred_uid != 0 else null
	if preferred_uid != 0:
		if preferred != null and preferred.has_flag("cannot_merge"):
			return _fail("%s带有禁止合成标记，不能作为材料（祭契保护复制品）" % name_of(preferred))
		if preferred == null or not candidates.has(preferred_uid) or not _can_material_merge(preferred):
			return _fail("请选择手牌或场上可合成的人物")
		candidates.erase(preferred_uid)
		candidates.push_front(preferred_uid)

	var groups: Dictionary = {}
	for uid in candidates:
		var card = state.cards[uid]
		if not _can_material_merge(card):
			continue
		if preferred != null and card.def_id != preferred.def_id:
			continue
		var key := str(card.def_id)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(uid)

	for def_id in groups:
		var def = content_db.cards.get(StringName(def_id), null)
		if def == null:
			continue
		var group: Array = groups[def_id]
		if def_id == "B05" and state.wang_pei_main_uid != 0:
			var main_uid: int = state.wang_pei_main_uid
			if group.has(main_uid):
				var summons := group.filter(func(uid): return is_wang_pei_summon(state.cards[uid]))
				if summons.size() >= 2:
					return merge([main_uid, summons[0], summons[1]])
			continue
		var one_stars := group.filter(func(uid): return state.cards[uid].star == 1)
		var required: int = maxi(2, def.merge_required)
		if (preferred == null or preferred.star == 1) and one_stars.size() >= required:
			return merge(one_stars.slice(0, required))
		if state.additional_merge_enabled and one_stars.size() >= 2:
			for uid in group:
				if state.cards[uid].star == 2:
					return merge([uid, one_stars[0], one_stars[1]])

	if preferred != null and preferred.def_id == &"B05" and state.wang_pei_main_uid != 0:
		return _fail("王沛合成需要手牌或场上的本体和两张同名召唤物")
	if preferred != null:
		var blocked := 0
		var eligible := 0
		for uid in candidates:
			var material = state.cards.get(uid)
			if material != null and material.def_id == preferred.def_id and material.star == 1:
				if material.has_flag("cannot_merge"):
					blocked += 1
				elif _can_material_merge(material):
					eligible += 1
		if blocked > 0:
			return _fail("同名一星中 %d 张可合成、%d 张禁止合成；保护复制品不能作为材料" % [eligible, blocked])
	return _fail("手牌和场上的同名材料不足")


func _can_material_merge(card) -> bool:
	if is_wang_pei_summon(card):
		return state.wang_pei_main_uid != 0
	return card.kind == &"character" and not card.has_flag("cannot_merge") and (
		card.star == 1 or (card.star == 2 and state.additional_merge_enabled)
	)


# For additional merge, the two-star card is first, followed by its materials.
func _repair_b09_main_merge_flags() -> void:
	# Old self-protection copies were incorrectly marked as non-mergeable.
	for instance in state.cards.values():
		if instance.def_id == &"B09" and not instance.is_retinue and not instance.has_flag("protection_summon"):
			instance.flags.erase("cannot_merge")


func merge(uids: Array) -> Dictionary:
	_repair_b09_main_merge_flags()
	if has_pending_choice():
		return _fail("请先完成选牌")
	if uids.size() < 2:
		return _fail("材料不足")

	var first = state.cards.get(uids[0], null)
	if first == null:
		return _fail("材料不存在")
	var def = def_of(first)
	if def == null:
		return _fail("定义缺失")

	var wang_pei_merge: bool = def.id == &"B05" and state.wang_pei_main_uid != 0
	if wang_pei_merge:
		var main_uid: int = state.wang_pei_main_uid
		first = state.cards.get(main_uid)
		if first == null or not uids.has(main_uid):
			return _fail("王沛合成需要本体")
		uids = uids.duplicate()
		uids.erase(main_uid)
		uids.push_front(main_uid)

	var additional: bool = first.star == 2
	if additional and not state.additional_merge_enabled:
		return _fail("本局未启用追加合成")
	var required: int = 3 if additional else maxi(2, def.merge_required)
	if uids.size() < required:
		return _fail("材料数量不足")
	var materials: Array = uids.slice(0, required)
	var def_id = first.def_id
	var seen := {}

	for uid in materials:
		if seen.has(uid):
			return _fail("合成材料不能重复")
		seen[uid] = true
		var card = state.cards.get(uid, null)
		if card == null or card.kind == &"item":
			return _fail("道具不能作为合成材料")
		if card.def_id != def_id:
			return _fail("材料必须同名")
		if card.zone != &"hand" and card.zone != &"field":
			return _fail("材料必须在手牌或场上")
		if wang_pei_merge and uid != first.uid:
			if not is_wang_pei_summon(card):
				return _fail("王沛本体需要两张同名召唤物")
		else:
			if card.star != (2 if additional and uid == first.uid else 1):
				return _fail("合成需要对应数量的同名一星材料")
			if card.has_flag("cannot_merge") or is_wang_pei_summon(card):
				return _fail("材料禁止合成")

	var cost: int = def.merge_cost
	if state.action_points < cost:
		return _fail("合成行动点不足：需要 %d 点，当前 %d 点" % [cost, state.action_points])

	state.action_points -= cost
	for uid in materials:
		var card = state.cards[uid]
		if card.zone == &"hand":
			state.hand.erase(uid)
		elif card.zone == &"field":
			state.field.erase(card.cell)
		if not additional or uid != first.uid:
			state.cards.erase(uid)

	var merged = first if additional else _create_card(def_id, &"hand")
	if additional:
		merged.upgrades += 1
		merged.flags.erase("frozen")
	merged.star = 2
	merged.is_retinue = false
	merged.zone = &"hand"
	merged.cell = Vector2i(-1, -1)
	if wang_pei_merge:
		state.wang_pei_main_uid = merged.uid
		_refresh_wang_pei_summons(def)
	merged.max_hp = _card_base_hp(merged, def)
	merged.hp = merged.max_hp
	merged.flags["free_deploy"] = true
	var description := "追加合成" if additional else "合成二星"

	if hand_occupancy() < state.hand_capacity:
		state.hand.append(merged.uid)
		_log("%s %s，进入手牌（本次部署优惠）" % [def.name, description])
		_fire_card_trigger(&"enter_hand", merged, "hand", state.hand.size() - 1)
	else:
		merged.zone = &"deck"
		state.deck.append(merged.uid)
		_log("%s %s，手牌已满，进入牌组" % [def.name, description])

	if state.additional_merge_enabled:
		_acquire_bundle(def_id, 2, &"deck")

	state.revision += 1
	return {"ok": true, "uid": merged.uid, "cost": cost}


func toggle_freeze(uid: int) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	var card = state.cards.get(uid, null)
	if card == null or card.zone != &"hand":
		return _fail("只能冻结手牌")

	if card.is_frozen():
		card.flags.erase("frozen")
		_log("解冻 %s" % name_of(card))
	else:
		if card.kind == &"item" and keeps_items():
			return _fail("汤和在场，道具自动保留")
		if frozen_count() >= state.freeze_limit:
			return _fail("冻结数已达上限 %d" % state.freeze_limit)
		card.flags["frozen"] = true
		_log("冻结 %s" % name_of(card))

	state.revision += 1
	return {"ok": true, "frozen": card.is_frozen()}


func end_preparation() -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	for card in state.cards.values():
		card.flags.erase("free_deploy")
	var washed := 0
	var kept := 0
	var keep_items := keeps_items()
	for uid in state.hand.duplicate():
		var card = state.cards[uid]
		if card.is_frozen() or (keep_items and card.kind == &"item"):
			kept += 1
			continue
		state.hand.erase(uid)
		state.deck.append(uid)
		card.zone = &"deck"
		washed += 1

	state.revision += 1
	_log("关末洗牌：洗回 %d 张，保留 %d 张冻结" % [washed, kept])
	return {"ok": true, "washed": washed, "kept": kept}


func current_battle_row() -> Dictionary:
	if content_db == null or state == null:
		return {}
	for row in content_db.progression:
		if int(row.get("battle", 0)) == state.battle_index:
			return row
	return {}


func _select_spawn_rows(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 42589
	var groups := _select_spawn_groups(seed_value)
	for template in content_db.spawns:
		var battle := int(template["battle"])
		if template.has("group") and int(template.group) != groups.get(battle):
			continue
		var row: Dictionary = template.duplicate()
		if row.has("enemyPool"):
			var pool: Array = row["enemyPool"]
			row["enemyId"] = _weighted_enemy_from_pool(pool, rng)
			row.erase("enemyPool")
		if not state.spawn_rows_by_battle.has(battle):
			state.spawn_rows_by_battle[battle] = []
		state.spawn_rows_by_battle[battle].append(row)
	for progression in content_db.progression:
		if not progression is Dictionary or not progression.has("mutationRate"):
			continue
		var battle := int(progression.battle)
		var group := int(groups.get(battle, 0))
		if not MutationPlan.valid_rate(progression.mutationRate):
			errors.append("第 %d 场变异率须为 0–100" % battle)
			continue
		var mutation_seed := seed_value ^ 59179 ^ (battle * 15473) ^ (group * 3019)
		MutationPlan.assign(spawn_rows_for_battle(battle), float(progression.mutationRate), content_db.enemies, mutation_seed)


func _select_spawn_groups(seed_value: int) -> Dictionary:
	var options := {}
	for row in content_db.spawns:
		if row.has("group"):
			var battle := int(row.battle)
			if not options.has(battle):
				options[battle] = {}
			options[battle][int(row.group)] = true
	var rng := RandomNumberGenerator.new()
	var selected := {}
	for battle in options:
		var groups: Array = options[battle].keys()
		groups.sort()
		rng.seed = seed_value ^ 49003 ^ (battle * 7919)
		selected[battle] = groups[rng.randi_range(0, groups.size() - 1)]
	return selected


func _weighted_enemy_from_pool(pool: Array, rng: RandomNumberGenerator) -> String:
	var total := 0
	var weighted: Array[Dictionary] = []
	for raw_id in pool:
		var id := str(raw_id)
		var definition: Dictionary = content_db.bosses.get(StringName(id), {})
		var weight := maxi(0, int(definition.get("weight", 1)))
		if weight > 0:
			total += weight
			weighted.append({"id": id, "weight": weight})
	if total <= 0:
		return str(pool[rng.randi_range(0, pool.size() - 1)])
	var roll := rng.randi_range(1, total)
	var cursor := 0
	for row in weighted:
		cursor += int(row.weight)
		if roll <= cursor:
			return str(row.id)
	return str(weighted.back().id)


func spawn_rows_for_battle(battle: int) -> Array:
	return state.spawn_rows_by_battle.get(battle, [])


func reload_spawn_plan(db) -> String:
	var old_db = content_db
	var old_plan: Dictionary = state.spawn_rows_by_battle
	var error_count := errors.size()
	content_db = db
	state.spawn_rows_by_battle = {}
	_select_spawn_rows(state.seed)
	if errors.size() > error_count:
		var message := "；".join(errors.slice(error_count))
		errors.resize(error_count)
		state.spawn_rows_by_battle = old_plan
		content_db = old_db
		return message
	return ""


func spawn_group_for_battle(battle: int) -> int:
	for row in spawn_rows_for_battle(battle):
		if row.has("group"):
			return int(row.group)
	return 0


func spawn_mutation_count_for_battle(battle: int) -> int:
	var total := 0
	for row in spawn_rows_for_battle(battle):
		total += row.get("mutationSlots", []).size()
	return total


func mark_battle_started() -> void:
	if not state.metrics.is_empty() and float(state.metrics.get("battleStartedAt", 0.0)) <= 0.0:
		state.metrics["battleStartedAt"] = Time.get_unix_time_from_system()


func build_battle_loadout(mark_started: bool = true):
	if has_pending_choice():
		return null
	var row := current_battle_row()
	if row.is_empty():
		return null
	if _battle_opened_node != state.node_index:
		trigger_before_battle_choice()
		if has_pending_choice():
			return null

	if mark_started:
		mark_battle_started()

	var loadout = load("res://domain/battle/battle_loadout.gd").new()
	loadout.battle_index = state.battle_index
	loadout.mutation_rate = float(row.get("mutationRate", 0))
	loadout.deploy_slots = state.deploy_slots
	loadout.enemy_hp_multiplier = float(row.get("enemyHpMultiplier", 1.0))
	loadout.enemy_atk_multiplier = float(row.get("enemyAtkMultiplier", 1.0))
	loadout.base_hp = state.base_hp
	loadout.base_max_hp = state.base_max_hp
	loadout.seed = state.seed + state.battle_index * 1000
	loadout.stat_scale = 1.0
	loadout.map = content_db.map
	loadout.enemy_defs = content_db.enemies.duplicate()
	loadout.boss_defs = content_db.bosses
	loadout.card_defs = content_db.cards
	loadout.item_defs = content_db.items
	loadout.pact_defs = content_db.pacts
	loadout.pacts = state.pacts.duplicate(true)
	loadout.action_points = state.action_points
	loadout.purged_cards = state.purged_cards
	loadout.next_card_uid = state.next_uid
	loadout.wang_pei_seals = state.wang_pei_seals
	loadout.item_recovery_used = state.item_recovery_used
	for uid in state.spent_items:
		loadout.spent_items[uid] = state.spent_items[uid].def_id
	for uid in state.hand:
		loadout.hand.append(_battle_card_row(state.cards[uid]))
	for uid in state.deck:
		loadout.deck.append(_battle_card_row(state.cards[uid]))

	for cell in state.field.keys():
		var card = state.cards[state.field[cell]]
		if def_of(card) != null:
			loadout.allies.append(battle_unit_row(card))

	loadout.spawn_rows = spawn_rows_for_battle(state.battle_index).duplicate(true)

	return loadout


func trigger_before_battle_choice() -> bool:
	if ability_engine == null or state == null or has_pending_choice() or _battle_opened_node == state.node_index:
		return false
	var entries := run_ability_entries(["field", "hand"])
	var has_trigger := false
	for entry in entries:
		for ability in entry.get("abilities", []):
			if ability is Dictionary and str(ability.get("trigger", "")) == "before_battle":
				has_trigger = true
				break
		if has_trigger:
			break
	if not has_trigger:
		return false
	_battle_opened_node = state.node_index
	ability_engine.fire(&"before_battle", entries, {"time": state.battle_index})
	return has_pending_choice()


func _battle_card_row(card) -> Dictionary:
	var row := {"uid": card.uid, "card_id": card.def_id}
	if card.kind == &"character":
		row["unit"] = battle_unit_row(card)
	return row


func battle_unit_row(card) -> Dictionary:
	var def = def_of(card)
	var atk: float = (def.atk2 if card.star >= 2 else def.atk1) * _card_stat_scale(card)
	var summoned := is_wang_pei_summon(card)
	return {
		"cardId": str(card.def_id), "defId": str(card.def_id), "runUid": card.uid,
		"name": name_of(card), "cell": card.cell, "hp": card.hp,
		"maxHp": _card_base_hp(card, def), "carriedMaxHp": card.max_hp, "atk": atk,
		"interval": def.interval, "range": def.range_cells, "block": def.block,
		"kind": "melee" if def.range_cells <= 0.0 else "ranged",
		"terrain": &"any" if summoned else terrain_of(card),
		"skill": {} if summoned else def.skill.duplicate(true),
		"battlePassive": {} if summoned else def.battle_passive.duplicate(true),
		"deploymentOverride": deployment_override_of(card),
		"star": card.star, "priceOverride": card.price_override,
		"retinue": summoned, "targetPriority": 1 if summoned else 0,
		"protectionSummon": card.has_flag("protection_summon"),
	}


func apply_battle_tuning(layers: Dictionary, refresh_pact_health: bool) -> void:
	var row := current_battle_row()
	state.deploy_slots = int(row.get("deploySlots", state.deploy_slots))
	for pact in layers:
		if int(layers[pact]) > 0:
			state.pacts[str(pact)] = int(layers[pact])
		else:
			state.pacts.erase(str(pact))
	if refresh_pact_health or layers.has("A01") or layers.has("A08"):
		for field_card in field_cards():
			var definition = def_of(field_card)
			if definition != null:
				_refresh_deployed_health(field_card, definition)
	state.revision += 1


func apply_battle_report(report: Dictionary) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	if state.pending_reward or state.result != &"":
		return _fail("当前战斗已结算")
	if report.has("battle_index") and (report.battle_index != state.battle_index or not current_node().has("battle")):
		return _fail("战斗报告与当前节点不符")
	var entries: Array = report.get("allies", []) if report.get("allies", []) is Array else []
	var by_run_uid: Dictionary = {}
	for entry in entries:
		if entry is Dictionary:
			by_run_uid[int(entry.get("run_uid", 0))] = entry
	var card_plan := BattleCardSettlement.prepare(self, report, by_run_uid)
	if not card_plan.ok:
		return card_plan
	var item_result := _settle_battle_items(_report_item_actions(report))
	if not item_result.ok:
		return item_result

	state.base_hp = int(report.get("base_hp", state.base_hp))
	_metric("battlesCompleted", 1)
	_metric("damageToBase", int(report.get("damage_to_base", 0)))

	var battle_result := str(report.get("result", ""))
	if battle_result == "win":
		_apply_battle_pact_gains(report)

	for cell in state.field.keys().duplicate():
		var card = state.cards.get(state.field[cell], null)
		if card == null:
			continue
		var entry = by_run_uid.get(card.uid, null)
		if entry == null:
			continue
		if bool(entry.get("alive", false)):
			card.hp = float(entry.get("hp", card.hp))
			card.max_hp = float(entry.get("max_hp", card.max_hp))
		else:
			state.field.erase(cell)
			var exile_destination := str(entry.get("soul_exile_destination", "")) if bool(entry.get("soul_exiled", false)) else ""
			if card_plan.dead_discard.has(card.uid) or exile_destination == "removed":
				state.cards.erase(card.uid)
			else:
				_return_destroyed_card_to_deck(card)
				if exile_destination == "hand" and hand_occupancy() < state.hand_capacity:
					state.deck.erase(card.uid)
					card.zone = &"hand"
					state.hand.append(card.uid)
					_fire_card_trigger(&"enter_hand", card, "hand", state.hand.size() - 1)
	BattleCardSettlement.apply(self, card_plan)

	state.revision += 1
	if has_pending_choice():
		_pending_post_battle_report = report.duplicate(true)
		return {"ok": true, "choice_pending": true}
	return _complete_battle_after_cards(report)


func _complete_battle_after_cards(report: Dictionary) -> Dictionary:
	var battle_result := str(report.get("result", ""))
	if battle_result != "win":
		state.result = &"lose"
		_metric("battlesLost", 1)
		_log_battle(report, "lose", 0)
		_log("战斗失败")
		_finalize_run("lose")
		return {"ok": true, "lose": true}

	ability_engine.fire(&"post_battle", run_ability_entries(["field", "hand"]), {"time": state.battle_index, "sim": null})

	var row := current_battle_row()
	var rewards: Dictionary = row.get("rewards", {}) if row.get("rewards", {}) is Dictionary else {}
	var gold := int(rewards.get("baseGold", 30))
	if int(report.get("damage_to_base", 0)) == 0:
		gold += int(rewards.get("noDamageBase", 10))
	var ally_damage := 0.0
	var damage_map = report.get("damage_taken_by_ally", {})
	if damage_map is Dictionary:
		for value in damage_map.values():
			ally_damage += float(value)
	if ally_damage <= 0.0:
		gold += int(rewards.get("noDamageTower", 10))
	gold = ceili(gold * (1.0 + 0.01 * int(state.pacts.get("A04", 0)) * _pact_percent("A04", "teamGoldPct", 1.0)))
	state.gold += gold
	_metric("battlesWon", 1)
	_metric("goldEarned", gold)
	_record_peak_pacts()
	_log_battle(report, "win", gold)
	state.victories += 1
	state.reward_source_battle = state.battle_index

	state.reward_rounds_remaining = int(row.get("postBattlePicks", 0))
	state.pending_reward = state.reward_rounds_remaining > 0

	if state.pending_reward:
		_roll_rewards()
		_log("战后奖励：第 %d 场，%d 轮，获得 %d 金币" % [state.battle_index, state.reward_rounds_remaining, gold])
		return {
			"ok": true,
			"win": true,
			"reward_pending": true,
			"gold": gold,
			"rounds": state.reward_rounds_remaining,
		}

	var summary := finish_rewards()
	summary["win"] = true
	summary["gold"] = gold
	return summary


func _return_destroyed_card_to_deck(card) -> void:
	card.max_hp = _card_base_hp(card, def_of(card))
	card.hp = card.max_hp
	card.zone = &"deck"
	card.cell = Vector2i(-1, -1)
	card.is_retinue = false
	state.deck.append(card.uid)


func _apply_battle_pact_gains(report: Dictionary) -> void:
	var report_pacts = report.get("pacts", {})
	var initial_pacts = report.get("initial_pacts", {})
	if not initial_pacts is Dictionary:
		initial_pacts = {}
	if report_pacts is Dictionary:
		for pact in report_pacts:
			var delta := int(report_pacts[pact]) - int(initial_pacts.get(pact, 0))
			if delta > 0:
				add_pact_stacks(str(pact), delta, null, "战斗")


func _report_item_actions(report: Dictionary):
	if report.has("item_actions"):
		return report.item_actions
	var used = report.get("used_item_uids", [])
	if not used is Array:
		return null
	var actions := []
	for uid in used:
		var card = state.cards.get(uid)
		var cost := int(def_of(card).field("castCost", 1)) if card != null and card.kind == &"item" else -1
		actions.append({"kind": "use", "uid": uid, "cost": cost})
	return actions


func _settle_battle_items(actions) -> Dictionary:
	if not actions is Array:
		return _fail("战斗道具记录无效")
	if actions.is_empty():
		return {"ok": true}
	# Replay on local collections before changing the run or any card instance.
	var hand: Array = state.hand.duplicate()
	var archived: Dictionary = state.spent_items.duplicate()
	var used: Array[int] = []
	var restored := {}
	var spent := 0
	var recovery_used: bool = state.item_recovery_used
	var keeper := keeps_items()
	for action in actions:
		if not action is Dictionary:
			return _fail("战斗道具操作无效")
		match str(action.get("kind", "")):
			"use":
				var uid = action.get("uid")
				var card = restored.get(uid, state.cards.get(uid))
				if not uid is int or not hand.has(uid) or card == null or card.kind != &"item":
					return _fail("战斗道具记录与当前手牌不符")
				var cost = action.get("cost")
				var ordinary := int(def_of(card).field("castCost", 1))
				if not cost is int or cost < 0 or (cost != ordinary and not (keeper and cost == 0)):
					return _fail("战斗道具费用无效")
				spent += cost
				if spent > state.action_points:
					return _fail("战斗道具记录超过可用行动点")
				hand.erase(uid)
				used.append(uid)
				if not recovery_used:
					archived[uid] = card
			"recover":
				if not keeper or recovery_used:
					return _fail("本局道具恢复机会不可用")
				recovery_used = true
				restored = archived.duplicate()
				hand.append_array(restored.keys())
				archived.clear()
			_:
				return _fail("战斗道具操作类型无效")
	for uid in used:
		state.cards.erase(uid)
	for uid in restored:
		if hand.has(uid):
			var card = restored[uid]
			card.zone = &"hand"
			card.flags.erase("frozen")
			state.cards[uid] = card
	for card in archived.values():
		card.zone = &"spent"
	state.hand.assign(hand)
	state.spent_items = archived
	state.item_recovery_used = recovery_used
	state.action_points -= spent
	_metric("itemsUsed", used.size())
	_metric("itemsRecovered", restored.size())
	return {"ok": true}


func current_quality_weights() -> Dictionary:
	return RewardServiceScript.weights_for(content_db, state.victories)


func _roll_rewards() -> void:
	if state.reward_rounds_remaining <= 0:
		state.reward_candidates = []
		return
	var weights: Dictionary = current_quality_weights()
	state.reward_candidates = RewardServiceScript.generate_candidates(content_db, weights, state.rng, 3)
	_log("奖励候选：%s（白 %d / 蓝 %d / 金 %d）" % [
		_join_ids(state.reward_candidates),
		int(weights.get("white", 0)),
		int(weights.get("blue", 0)),
		int(weights.get("gold", 0)),
	])


func claim_reward(def_id: StringName) -> Dictionary:
	if not state.pending_reward:
		return _fail("当前没有奖励")
	if not state.reward_candidates.has(str(def_id)):
		return _fail("不在本轮候选中")

	_acquire_bundle(def_id, 3, &"deck")
	state.reward_rounds_remaining -= 1
	_metric("rewardsClaimed", 1)
	_metric("cardsGained", 3)
	var picks: Dictionary = state.metrics.get("rewardPicks", {}) if state.metrics.get("rewardPicks", {}) is Dictionary else {}
	picks[str(def_id)] = int(picks.get(str(def_id), 0)) + 1
	state.metrics["rewardPicks"] = picks
	_log("领取 %s ×3 进牌组" % str(def_id))

	if state.reward_rounds_remaining > 0:
		_roll_rewards()
		return {"ok": true, "more": true, "rounds": state.reward_rounds_remaining}

	var summary := finish_rewards()
	summary["done"] = true
	return summary


func skip_reward() -> Dictionary:
	if not state.pending_reward:
		return _fail("当前没有奖励")

	state.reward_rounds_remaining -= 1
	_metric("rewardsSkipped", 1)
	_log("跳过本轮奖励")

	if state.reward_rounds_remaining > 0:
		_roll_rewards()
		return {"ok": true, "more": true, "rounds": state.reward_rounds_remaining}

	var summary := finish_rewards()
	summary["done"] = true
	return summary


func current_node() -> Dictionary:
	if state == null or state.node_index < 0 or state.node_index >= state.run_nodes.size():
		return {}
	return state.run_nodes[state.node_index]


func advance_node() -> Dictionary:
	if state == null:
		return {"ok": false, "reason": "本局不存在"}
	if has_pending_choice():
		return _fail("请先完成选牌")

	state.node_index += 1
	state.revision += 1

	if state.node_index >= state.run_nodes.size():
		state.result = &"win"
		_log("本局通关")
		_finalize_run("win")
		return {"ok": true, "complete": true}

	var node := current_node()
	var kind := str(node.get("kind", ""))
	if kind == "event":
		_log("进入事件节点：%s" % str(node.get("eventId", "")))
		return {"ok": true, "event": true, "node": node}

	var battle := int(node.get("battle", state.battle_index))
	state.battle_index = battle
	state.result = &""
	_begin_battle_preparation()
	return {"ok": true, "battle": true, "battle_index": battle, "node": node}


func _begin_battle_preparation() -> void:
	var row := current_battle_row()
	state.shop_offers.clear()
	state.shop_active = false
	state.max_action_points = int(row.get("actionPoints", 8))
	state.action_points = state.max_action_points
	state.draw_target = int(row.get("drawTarget", 4))
	state.freeze_limit = _next_battle_draw_target()
	state.deploy_slots = int(row.get("deploySlots", 5))

	var draw_amount: int = state.draw_target + state.next_draw_bonus
	state.next_draw_bonus = 0
	_preparing = true
	_suppress_initial_draw_copy = state.battle_index == 1 and int(state.metrics.get("battlesCompleted", 0)) == 0 \
		and not state.metrics.get("starterPicks", []).is_empty()
	draw_to(draw_amount)
	if not has_pending_choice():
		_finish_preparation_start()


func _finish_preparation_start() -> void:
	_preparing = false
	_suppress_initial_draw_copy = false
	_prepare_shop_trait()
	prepare_start_effects()
	_log("进入第 %d 场准备" % state.battle_index)


func _prepare_shop_trait() -> void:
	if not shop_available():
		return
	var eligible: Array = field_cards()
	eligible.append_array(hand_cards())
	for card in eligible:
		if card.kind != &"character":
			continue
		var def = def_of(card)
		var step := int(def.skill.get("shopGoldPerStack", 0))
		if step > 0:
			var stacks := floori(float(state.gold) / step)
			add_pact_stacks("A04", stacks, card, def.name)
			break


func _next_battle_draw_target() -> int:
	for index in range(state.node_index + 1, state.run_nodes.size()):
		var node: Dictionary = state.run_nodes[index]
		if not node.has("battle"):
			continue
		for row in content_db.progression:
			if int(row.get("battle", 0)) == int(node.battle):
				return int(row.get("drawTarget", 0))
		break
	return 0


func _card_base_hp(card, definition) -> float:
	if definition == null:
		return card.max_hp
	var summoned := is_wang_pei_summon(card)
	var main = state.cards.get(state.wang_pei_main_uid) if summoned else null
	var template = main if main != null else card
	var hp: float = (definition.hp2 if template.star >= 2 else definition.hp1) * _card_stat_scale(template)
	return maxf(1.0, hp * CardScript.WANG_PEI_SUMMON_HP_RATIO) if summoned else hp


func _refresh_deployed_health(card, definition) -> void:
	var sacrifice := PactStats.sacrifice_stacks(
		int(state.pacts.get("A01", 0)), definition.pacts.has("A01"), state.purged_cards,
		_pact_percent("A01", "teamHpPct", 1.0), _pact_percent("A01", "purgeBonusPct", 1.0),
	)
	var maximum := PactStats.max_hp(
		_card_base_hp(card, definition), int(state.pacts.get("A08", 0)), sacrifice,
		_pact_percent("A08", "teamHpPct", 1.0),
	)
	card.hp = PactStats.resize_hp(card.hp, card.max_hp, maximum)
	card.max_hp = maximum


func _card_stat_scale(card) -> float:
	return state.stat_scale * card.base_scale * pow(1.2, card.upgrades)


func event_targets(event_id: String) -> Array:
	return _events.targets(self, event_id)


func event_purge_count(event_id: String, target_uid: int) -> int:
	return _events.purge_materials(self, event_id, target_uid).size()


func resolve_event(event_id: String, option: String, target = 0) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	if state == null or state.result != &"":
		return _fail("本局已结束")
	var node := current_node()
	if node.get("kind") != "event" or node.get("eventId") != event_id:
		return _fail("当前节点没有该事件")
	var event = content_db.events.get(StringName(event_id))
	if event == null:
		return _fail("未知事件 %s" % event_id)

	var outcome: Dictionary = _events.resolve(self, event_id, event, option, target)
	if not outcome.ok:
		return outcome
	state.revision += 1
	var message := str(outcome.get("message", ""))
	_log("事件 %s：%s" % [event_id, message])
	state.metrics["eventLog"].append({"id": event_id, "option": option, "baseHpAfter": state.base_hp, "goldAfter": state.gold})
	if outcome.get("stay", false):
		return outcome
	_metric("eventsResolved", 1)
	if outcome.get("lose", false):
		state.result = &"lose"
		_finalize_run("lose")
		return outcome

	var next := advance_node()
	next["message"] = message
	return next


func _copy_card(source, zone: StringName):
	var card = CardScript.new()
	card.uid = state.next_uid
	state.next_uid += 1
	card.def_id = source.def_id
	card.kind = source.kind
	card.star = source.star
	card.upgrades = source.upgrades
	card.zone = zone
	card.max_hp = source.max_hp
	card.hp = card.max_hp
	card.flags = source.flags.duplicate(true)
	card.flags.erase("frozen")
	card.flags.erase("free_deploy")
	card.price_override = source.price_override
	card.base_scale = source.base_scale
	card.deployment_override = source.deployment_override.duplicate()
	state.cards[card.uid] = card
	if is_wang_pei_summon(card):
		_refresh_deployed_health(card, def_of(card))
	if zone == &"deck":
		state.deck.append(card.uid)
	elif zone == &"hand":
		state.hand.append(card.uid)
	return card


func finish_rewards() -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	state.pending_reward = false
	state.reward_candidates = []
	state.reward_rounds_remaining = 0
	end_preparation()
	var outcome := advance_node()
	outcome["done"] = true
	return outcome


func _join_ids(ids: Array) -> String:
	var text := ""
	for id in ids:
		if text != "":
			text += ", "
		text += str(id)
	return text


func _register_run_actions() -> void:
	ability_engine.register_action("add_pact_stacks", _action_add_pact_stacks)
	ability_engine.register_action("add_to_highest_open_pact", _action_add_to_highest_open_pact)
	ability_engine.register_action("add_self_and_neighbor_pact_stacks", _action_add_self_and_neighbor_pact_stacks)
	ability_engine.register_action("add_pact_per_shop_spend", _action_add_pact_per_shop_spend)
	ability_engine.register_action("draw_cards", _action_draw_cards)
	ability_engine.register_action("increase_next_draw", _action_increase_next_draw)
	ability_engine.register_action("create_cards", _action_create_cards)
	ability_engine.register_action("request_choice", _action_request_choice)
	ability_engine.register_action("gain_free_reroll", _action_gain_free_reroll)
	ability_engine.register_action("return_source_to_hand", _action_return_source_to_hand)
	ability_engine.register_action("sell_source", _action_sell_source)


func has_pending_choice() -> bool:
	return _deck_choices.pending()


func pending_choice() -> Dictionary:
	return _deck_choices.view()


func resolve_choice(request_id: int, target_uid: int) -> Dictionary:
	var result := _deck_choices.resolve(self, request_id, target_uid)
	if not result.ok:
		return result
	_continue_action_draws()
	if not has_pending_choice():
		if _fill_target >= 0:
			_continue_fill()
		if _preparing and not has_pending_choice():
			_finish_preparation_start()
		if not _pending_post_battle_report.is_empty():
			var report := _pending_post_battle_report
			_pending_post_battle_report = {}
			result["post_battle"] = _complete_battle_after_cards(report)
	choice_changed.emit()
	return result


func purge_deck_cards(uids: Array) -> bool:
	var unique := {}
	for uid in uids:
		if unique.has(uid) or not state.deck.has(uid):
			return false
		unique[uid] = true
	for uid in uids:
		state.deck.erase(uid)
		state.cards.erase(uid)
		if uid == state.preferred_draw_uid:
			state.preferred_draw_uid = 0
	state.purged_cards += uids.size()
	state.revision += 1
	if int(state.pacts.get("A01", 0)) > 0:
		for card in field_cards():
			var definition = def_of(card)
			if definition.pacts.has("A01"):
				_refresh_deployed_health(card, definition)
	return true


func _action_request_choice(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var already_pending := has_pending_choice()
	_deck_choices.enqueue(self, action, str(entry.get("card_id", "")))
	if not already_pending and has_pending_choice():
		choice_changed.emit()
	return {"waiting": has_pending_choice()}


func _action_add_pact_stacks(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var card = entry.get("card", null)
	var pact := str(action.get("pact", ""))
	var amount := int(action.get("amount", 0))
	var next_draw := int(action.get("nextDrawBonus", 0))
	if next_draw > 0:
		next_draw += _pact_member_extra(card)
		state.next_draw_bonus += next_draw
	add_pact_stacks(pact, amount, card, str(entry.get("card_id", "")))
	return {"pact": pact, "amount": amount, "nextDrawBonus": next_draw}


func _action_add_to_highest_open_pact(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var highest := 0
	var candidates: Array[String] = []
	for pact in state.pacts:
		var stacks := int(state.pacts[pact])
		if stacks <= 0 or stacks < highest:
			continue
		if stacks > highest:
			highest = stacks
			candidates.clear()
		candidates.append(str(pact))
	if candidates.is_empty():
		return {}
	candidates.sort()
	var pact := candidates[0] if candidates.size() == 1 else candidates[state.rng.randi_range(0, candidates.size() - 1)]
	var amount := int(action.get("amount", 0))
	add_pact_stacks(pact, amount, entry.get("card"), str(entry.get("card_id", "")))
	return {"pact": pact, "amount": amount}


func _action_add_self_and_neighbor_pact_stacks(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var source = entry.get("card")
	if source == null or source.zone != &"field":
		return {}
	var offset := Geometry.behind_offset(source.cell, state.map.get("cells", []))
	if str(action.get("direction", "behind")) == "front":
		offset = -offset
	var recipients := [source]
	if offset != Vector2i.ZERO:
		var neighbor = card(int(state.field.get(source.cell + offset, 0)))
		if neighbor != null:
			recipients.append(neighbor)
	var amount := int(action.get("amount", 0))
	var extra := _pact_member_extra(source)
	var label := str(entry.get("card_id", ""))
	for recipient in recipients:
		for pact in def_of(recipient).pacts:
			_apply_pact_stacks(str(pact), amount, extra, label)
	return {"recipients": recipients.map(func(target): return target.uid), "amount": amount + extra}


func _action_draw_cards(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	_remaining_draws += maxi(0, int(action.get("count", 1)))
	return {"drawn": _continue_action_draws()}


func _action_add_pact_per_shop_spend(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var source = entry["card"]
	var threshold := maxi(1, int(action["goldPerStack"]))
	var spending := int(source.shop_spend_remainder) + int(env.payload.amount)
	var stacks: int = spending / threshold
	source.shop_spend_remainder = spending % threshold
	add_pact_stacks(str(action["pact"]), stacks, source, str(entry["card_id"]))
	return {"stacks": stacks, "remainder": source.shop_spend_remainder}


func _continue_action_draws() -> int:
	var drawn := 0
	while _remaining_draws > 0 and not has_pending_choice():
		_remaining_draws -= 1
		var result = draw_one()
		if not bool(result.get("ok", false)):
			_remaining_draws = 0
			break
		drawn += 1
	return drawn


func _action_increase_next_draw(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var amount := int(action.get("amount", 0))
	state.next_draw_bonus += amount
	return {"nextDrawBonus": state.next_draw_bonus}


func _action_create_cards(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var zone := str(action.get("zone", "deck"))
	var card_id := str(action.get("cardId", "self"))
	if _suppress_initial_draw_copy and bool(action.get("suppressOnInitialDraw", false)):
		return {"zone": zone, "cardId": card_id, "count": 0, "suppressed": true}
	var source = entry.get("card", null) if card_id == "self" else null
	if card_id == "self":
		card_id = str(entry.get("card_id", ""))
	var count := maxi(0, int(action.get("count", 1)))
	for _i in range(count):
		if zone == "deck" and source != null:
			var copy = _copy_card(source, &"deck")
			copy.price_override = int(action.get("priceOverride", copy.price_override))
			state.revision += 1
		elif zone == "deck":
			add_card_to_deck(StringName(card_id))
		elif zone == "hand":
			add_card_to_hand(StringName(card_id))
	return {"zone": zone, "cardId": card_id, "count": count}


func _action_gain_free_reroll(action: Dictionary, _entry: Dictionary, _env: Dictionary) -> Dictionary:
	var amount := maxi(0, int(action.get("amount", 1)))
	state.free_rerolls += amount
	return {"freeRerolls": state.free_rerolls}


func _action_return_source_to_hand(action: Dictionary, entry: Dictionary, _env: Dictionary) -> Dictionary:
	var source = entry.get("card")
	if source == null:
		return {"copied": false}
	var price_override := int(action.get("priceOverride", source.price_override))
	return _copy_source_to_card_zone(source, price_override)


func _action_sell_source(action: Dictionary, entry: Dictionary, env: Dictionary) -> Dictionary:
	var source = entry.get("card")
	if source == null:
		return {"copied": false}
	var price := maxi(0, int(env.get("payload", {}).get("price", 0)))
	var stacks := price / 20
	if stacks > 0:
		add_pact_stacks("A04", stacks, source, str(entry.get("card_id", "")))
	var copied := _copy_source_to_card_zone(source, source.price_override)
	copied["goldPerStack"] = stacks
	return copied


func _copy_source_to_card_zone(source, price_override: int) -> Dictionary:
	var zone: StringName = &"hand" if hand_occupancy() < state.hand_capacity else &"deck"
	var definition = def_of(source)
	if source.kind != &"character" or definition == null:
		return {"copied": false}
	var card = _copy_card(source, zone)
	card.price_override = price_override
	card.max_hp = _card_base_hp(card, definition)
	card.hp = card.max_hp
	state.revision += 1
	_metric("cardsGained", 1)
	if zone == &"hand":
		_fire_card_trigger(&"enter_hand", card, "hand", state.hand.size() - 1)
	return {"copied": true, "uid": card.uid, "zone": str(zone)}


func add_pact_stacks(pact: String, amount: int, source_card = null, source_label: String = "") -> void:
	_apply_pact_stacks(pact, amount, _pact_member_extra(source_card), source_label)


func _apply_pact_stacks(pact: String, amount: int, extra: int, source_label: String) -> void:
	if pact == "" or amount == 0:
		return
	var total := amount + extra
	state.pacts[pact] = maxi(0, int(state.pacts.get(pact, 0)) + total)
	if pact in ["A01", "A08"]:
		for card in field_cards():
			_refresh_deployed_health(card, def_of(card))
	state.pact_log.append({
		"pact": pact,
		"amount": total,
		"base": amount,
		"extra": extra,
		"source": source_label,
		"battle": state.battle_index,
	})
	if state.pact_log.size() > 120:
		state.pact_log.pop_front()
	_log("盟约 %s +%d（%s）" % [pact, total, source_label if source_label != "" else "未知来源"])


func _pact_member_extra(card) -> int:
	if card != null and card.kind == &"character":
		var definition = def_of(card)
		if definition != null and definition.pacts.has("A03"):
			var every := maxi(1, int(_pact_percent("A03", "memberExtraEvery", 20.0)))
			var amount := maxi(0, int(_pact_percent("A03", "memberExtraAmount", 1.0)))
			return int(state.pacts.get("A03", 0)) / every * amount
	return 0


func prepare_start_effects() -> void:
	if ability_engine == null or has_pending_choice():
		return

	var every := maxi(1, int(_pact_percent("A03", "pulseEvery", 5.0)))
	var amount := maxi(0, int(_pact_percent("A03", "pulseAmount", 1.0)))
	var pulse: int = int(state.pacts.get("A03", 0)) / every * amount
	if pulse > 0:
		var pact_ids: Array = state.pacts.keys()
		for pact in pact_ids:
			if str(pact) == "A03":
				continue
			if int(state.pacts.get(pact, 0)) <= 0:
				continue
			add_pact_stacks(str(pact), pulse, null, "A03回合推进")

	ability_engine.fire(&"round_start", run_ability_entries(["field", "hand"]), {"time": state.battle_index, "sim": null})


func _pact_percent(id: String, field: String, fallback: float) -> float:
	var definition = content_db.pacts.get(StringName(id), {})
	return float(definition.get(field, fallback)) if definition is Dictionary else fallback


func _fire_card_trigger(trigger: StringName, card, zone: String, order: int) -> void:
	if card.kind != &"character" or is_wang_pei_summon(card):
		return
	var def = def_of(card)
	if def == null or def.abilities.is_empty():
		return
	ability_engine.fire(trigger, [{
		"card_id": card.def_id,
		"zone": zone,
		"order": order,
		"card": card,
		"abilities": def.abilities,
	}], {"time": state.battle_index, "sim": null})


func run_ability_entries(zones: Array) -> Array:
	var entries: Array = []
	if zones.has("field"):
		var cards_on_field: Array = field_cards()
		cards_on_field.sort_custom(func(a, b): return a.deploy_order < b.deploy_order)
		for card in cards_on_field:
			if card.kind == &"item" or is_wang_pei_summon(card):
				continue
			var def = def_of(card)
			if def == null or not (def.abilities is Array) or def.abilities.is_empty():
				continue
			entries.append({
				"card_id": card.def_id,
				"zone": "field",
				"order": card.deploy_order,
				"card": card,
				"abilities": def.abilities,
			})
	if zones.has("hand"):
		for index in range(state.hand.size()):
			var card = state.cards[state.hand[index]]
			if card.kind == &"item" or is_wang_pei_summon(card):
				continue
			var def = def_of(card)
			if def == null or not (def.abilities is Array) or def.abilities.is_empty():
				continue
			entries.append({
				"card_id": card.def_id,
				"zone": "hand",
				"order": index,
				"card": card,
				"abilities": def.abilities,
			})
	return entries


func shop_available() -> bool:
	if state == null or state.result != &"" or state.pending_reward or has_pending_choice() or not current_node().has("battle"):
		return false
	var row := current_battle_row()
	return bool(row.get("shop", false))


func ensure_shop() -> bool:
	if not shop_available():
		state.shop_active = false
		return false
	if state.shop_offers.is_empty():
		_generate_shop()
	state.shop_active = true
	return true


func _generate_shop() -> void:
	var weights: Dictionary = current_quality_weights()
	var card_ids: Array = RewardServiceScript.generate_candidates(
		content_db, weights, state.shop_rng, int(_run_value("shopCardCount", 6))
	)
	var offers: Array = []

	for raw_id in card_ids:
		var def = content_db.cards.get(StringName(str(raw_id)), null)
		if def == null:
			continue
		offers.append({
			"kind": "card",
			"defId": str(raw_id),
			"name": def.name,
			"quality": str(def.quality_id),
			"price": int(def.price_three),
			"sold": false,
		})

	var item_ids: Array = []
	for id in content_db.items.keys():
		item_ids.append(str(id))
	_shuffle(item_ids)
	var item_count: int = mini(int(_run_value("shopItemCount", 3)), item_ids.size())
	for index in range(item_count):
		var item = content_db.items.get(StringName(item_ids[index]), null)
		if item == null:
			continue
		offers.append({
			"kind": "item",
			"defId": item_ids[index],
			"name": str(item.name),
			"price": int(item.price) * 3,
			"sold": false,
		})

	state.shop_offers = offers
	state.shop_version += 1
	_log("商店刷新：%d 个人物、%d 个道具" % [card_ids.size(), item_count])


func refresh_shop() -> Dictionary:
	if not ensure_shop():
		return _fail("本场不开放商店")

	if state.free_rerolls > 0:
		state.free_rerolls -= 1
		_generate_shop()
		_log("使用免费刷新，剩余 %d 次" % state.free_rerolls)
		return {"ok": true, "free": true, "freeLeft": state.free_rerolls}

	var cost: int = int(_run_value("paidRerollBase", 5)) * (state.paid_rerolls + 1)
	if state.gold < cost:
		return _fail("金币不足，刷新需要 %d" % cost)
	_spend_shop_gold(cost)
	state.paid_rerolls += 1
	_generate_shop()
	_log("付费刷新 %d 金币（第 %d 次）" % [cost, state.paid_rerolls])
	return {"ok": true, "cost": cost, "paid": state.paid_rerolls}


func buy_offer(index: int) -> Dictionary:
	if not ensure_shop():
		return _fail("本场不开放商店")
	if index < 0 or index >= state.shop_offers.size():
		return _fail("商品不存在")

	var offer: Dictionary = state.shop_offers[index]
	if bool(offer.get("sold", false)):
		return _fail("该格已售出")
	var price: int = int(offer.get("price", 0))
	if state.gold < price:
		return _fail("金币不足")

	_spend_shop_gold(price)
	_metric("cardsBought", 3)
	var buys: Dictionary = state.metrics.get("shopBuys", {}) if state.metrics.get("shopBuys", {}) is Dictionary else {}
	var buy_id := str(offer.get("defId", ""))
	buys[buy_id] = int(buys.get(buy_id, 0)) + 1
	state.metrics["shopBuys"] = buys

	if str(offer.get("kind")) == "card":
		_acquire_bundle(StringName(str(offer.get("defId", ""))), 3, &"deck")
		_log("购买 %s：3 张进牌组，花费 %d" % [str(offer.get("name", "")), price])
	else:
		_acquire_bundle(StringName(str(offer.get("defId", ""))), 3, &"deck")
		_log("购买道具 %s：3 张进牌组，花费 %d" % [str(offer.get("name", "")), price])

	offer["sold"] = true
	state.shop_offers[index] = offer
	state.revision += 1
	return {"ok": true, "price": price}


func _spend_shop_gold(amount: int) -> void:
	state.gold -= amount
	state.shop_spent += amount
	_metric("goldSpent", amount)
	if amount > 0:
		ability_engine.fire(&"shop_spend", run_ability_entries(["field", "hand"]), {
			"time": state.battle_index, "sim": null, "payload": {"amount": amount},
		})


func card_sell_price(card) -> int:
	if card != null and card.kind == &"item":
		if card.price_override >= 0:
			return card.price_override
		var item = content_db.items.get(card.def_id, null)
		return int(round(float(item.price) * 0.5)) if item != null else 0

	var def: CardDef = def_of(card)
	if def == null:
		return 0

	return def.sale_price(
		card.star, card.price_override, card.hp / maxf(1.0, card.max_hp), int(state.pacts.get("A04", 0)),
		_pact_percent("A04", "memberSellPct", 5.0),
	)


func sell_card(uid: int) -> Dictionary:
	if has_pending_choice():
		return _fail("请先完成选牌")
	var card = state.cards.get(uid, null)
	if card == null or card.zone != &"hand":
		return _fail("只能出售手牌")

	var def = def_of(card)
	var abilities: Array = []
	if card.kind == &"character" and def != null and def.abilities is Array:
		abilities = def.abilities
	var card_id = card.def_id

	var price: int = card_sell_price(card)
	state.hand.erase(uid)
	state.cards.erase(uid)
	state.gold += price
	_metric("goldEarned", price)
	_metric("cardsSold", 1)
	state.revision += 1
	_log("出售 %s，获得 %d" % [name_of(card), price])

	if not abilities.is_empty():
		ability_engine.fire(&"sell", [{
			"card_id": card_id,
			"zone": "hand",
			"order": 0,
			"card": card,
			"abilities": abilities,
		}], {"time": state.battle_index, "sim": null, "payload": {"price": price}})

	return {"ok": true, "price": price}


func _shuffle(arr: Array) -> void:
	for index in range(arr.size() - 1, 0, -1):
		var other: int = state.shop_rng.randi_range(0, index)
		var temp = arr[index]
		arr[index] = arr[other]
		arr[other] = temp


func cell_valid(cell: Vector2i, card = null) -> bool:
	return Geometry.can_deploy(state.map, cell, terrain_of(card))


func available_deploy_cells(card) -> Array:
	if card == null or card.zone != &"hand" or card.kind != &"character" or has_pending_choice():
		return []
	var def = def_of(card)
	if def == null or not _deployment_block_reason(card, def, deploy_cost(card, def)).is_empty():
		return []
	return valid_deploy_cells(card)


func _deployment_block_reason(card, def, cost: int) -> String:
	var summoned := is_wang_pei_summon(card) and not _will_deploy_as_wang_pei_main(card)
	if def.quality_id == &"gold" and not summoned:
		for deployed_uid in state.field.values():
			var deployed = state.cards[deployed_uid]
			if deployed.def_id == card.def_id and not is_wang_pei_summon(deployed):
				return "同名金卡最多部署一张"

	if state.action_points < cost:
		return "行动点不足"
	var slots: int = slot_cost(card, def)
	if slots > 0 and capacity_used() + slots > state.deploy_slots:
		return "部署位不足"

	return ""


func valid_deploy_cells(card = null) -> Array:
	if card != null and card.kind == &"item":
		return []
	var out: Array = []
	var rows: Array = state.map.get("cells", []) if state.map.get("cells", []) is Array else []
	for y in range(rows.size()):
		var row := str(rows[y])
		for x in range(row.length()):
			var cell := Vector2i(x, y)
			if not cell_valid(cell, card):
				continue
			if not state.field.has(cell):
				out.append(cell)
	return out


func invariants() -> Dictionary:
	var problems: Array[String] = []
	var seen: Dictionary = {}

	_check_zone(state.deck, &"deck", seen, problems)
	_check_zone(state.hand, &"hand", seen, problems)

	for cell in state.field.keys():
		var uid: int = state.field[cell]
		var card = state.cards.get(uid, null)
		if card == null:
			problems.append("场上 uid %d 不存在" % uid)
			continue
		if seen.has(uid):
			problems.append("uid %d 重复出现在多个区域" % uid)
		seen[uid] = true
		if card.zone != &"field":
			problems.append("uid %d 区域字段应为 field" % uid)
		if card.cell != cell:
			problems.append("uid %d 格子索引不一致" % uid)

	for uid in state.cards.keys():
		if not seen.has(uid):
			problems.append("uid %d 不在任何区域" % uid)

	for uid in state.spent_items:
		var card = state.spent_items[uid]
		if seen.has(uid) or state.cards.has(uid) or card.zone != &"spent" or card.kind != &"item":
			problems.append("已使用道具 %d 的归档区无效" % uid)
	if state.action_points < 0:
		problems.append("行动点为负")

	return {"ok": problems.is_empty(), "errors": problems}


func _check_zone(list: Array, zone: StringName, seen: Dictionary, problems: Array[String]) -> void:
	for uid in list:
		var card = state.cards.get(uid, null)
		if card == null:
			problems.append("区域 %s 含未知 uid %d" % [zone, uid])
			continue
		if seen.has(uid):
			problems.append("uid %d 重复出现在多个区域" % uid)
		seen[uid] = true
		if card.zone != zone:
			problems.append("uid %d 区域字段不符（应为 %s）" % [uid, zone])


func _acquire_bundle(def_id: StringName, count: int, zone: StringName) -> void:
	for _i in range(count):
		var card = _create_card(def_id, zone)
		if card == null:
			continue
		if zone == &"deck":
			state.deck.append(card.uid)
		elif zone == &"hand":
			state.hand.append(card.uid)


func _create_card(def_id: StringName, zone: StringName):
	var is_item: bool = content_db.items.has(def_id)
	var def = content_db.items.get(def_id, null) if is_item else content_db.cards.get(def_id, null)
	if def == null:
		errors.append("未知卡牌/道具 %s" % str(def_id))
		return null

	var card = CardScript.new()
	card.uid = state.next_uid
	state.next_uid += 1
	card.def_id = def_id
	card.kind = &"item" if is_item else &"character"
	card.star = 1
	card.zone = zone
	if is_item:
		card.max_hp = 0.0
		card.hp = 0.0
	else:
		card.max_hp = _card_base_hp(card, def)
		card.hp = card.max_hp
		if is_wang_pei_summon(card):
			_refresh_deployed_health(card, def)
	state.cards[card.uid] = card
	return card


func _move_to_hand_by_def(def_id: StringName, count: int) -> void:
	var remaining := count
	var index := 0
	while index < state.deck.size() and remaining > 0 and state.hand.size() < state.hand_capacity:
		var uid: int = state.deck[index]
		var card = state.cards[uid]
		if card.def_id == def_id:
			state.deck.remove_at(index)
			state.hand.append(uid)
			card.zone = &"hand"
			remaining -= 1
		else:
			index += 1


func _fail(reason: String) -> Dictionary:
	errors.append(reason)
	_log("失败：" + reason)
	return {"ok": false, "reason": reason}


func _metric(key: String, amount: int) -> void:
	if state == null or state.metrics.is_empty():
		return
	state.metrics[key] = int(state.metrics.get(key, 0)) + amount


func _record_peak_pacts() -> void:
	if state == null or state.metrics.is_empty():
		return
	var peak: Dictionary = state.metrics.get("peakPacts", {}) if state.metrics.get("peakPacts", {}) is Dictionary else {}
	for key in state.pacts.keys():
		peak[str(key)] = maxi(int(peak.get(str(key), 0)), int(state.pacts[key]))
	state.metrics["peakPacts"] = peak


func _log_battle(report: Dictionary, result: String, gold_gain: int) -> void:
	if state == null or state.metrics.is_empty():
		return
	var wall := 0.0
	var started := float(state.metrics.get("battleStartedAt", 0.0))
	if started > 0.0:
		wall = maxf(0.0, Time.get_unix_time_from_system() - started)
	var entries = report.get("allies", [])
	var alive := 0
	if entries is Array:
		for entry in entries:
			if entry is Dictionary and bool(entry.get("alive", false)):
				alive += 1
	var log: Array = state.metrics.get("battleLog", []) if state.metrics.get("battleLog", []) is Array else []
	log.append({
		"battle": state.battle_index,
		"node": state.node_index,
		"spawnGroup": spawn_group_for_battle(state.battle_index),
		"mutationCount": spawn_mutation_count_for_battle(state.battle_index),
		"result": result,
		"simSec": float(report.get("time", 0.0)),
		"wallSec": wall,
		"damageToBase": int(report.get("damage_to_base", 0)),
		"baseHpAfter": int(report.get("base_hp", state.base_hp)),
		"goldGain": gold_gain,
		"goldAfter": state.gold,
		"alliesAlive": alive,
		"alliesTotal": entries.size() if entries is Array else 0,
	})
	state.metrics["battleLog"] = log
	state.metrics["battleStartedAt"] = 0.0


func _finalize_run(result: String) -> void:
	if state == null or state.metrics.is_empty():
		return
	if bool(state.metrics.get("finalized", false)):
		return
	var now := Time.get_unix_time_from_system()
	var started := float(state.metrics.get("startedAt", now))
	state.metrics["finalized"] = true
	state.metrics["result"] = result
	state.metrics["durationSec"] = maxf(0.0, now - started)
	state.metrics["battleIndex"] = state.battle_index
	state.metrics["nodeIndex"] = state.node_index
	state.metrics["gold"] = state.gold
	state.metrics["baseHp"] = state.base_hp
	state.metrics["victories"] = state.victories
	state.metrics["purgedCards"] = state.purged_cards
	_record_peak_pacts()
	state.metrics["reportPath"] = ""


func _log(text: String) -> void:
	if state == null:
		return
	state.log.append(text)
	if state.log.size() > 120:
		state.log.pop_front()
