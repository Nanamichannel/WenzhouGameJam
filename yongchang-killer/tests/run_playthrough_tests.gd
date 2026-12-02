extends SceneTree

const ContentDBScript = preload("res://content/content_db.gd")
const RunServiceScript = preload("res://domain/run/run_service.gd")
const BattleSimScript = preload("res://domain/battle/battle_sim.gd")
const PREFER := ["B25", "B24", "B11", "B21", "B18", "B13", "B32", "B17", "B22", "B23", "B30", "B19", "B31"]
const STANDS := [
	Vector2i(9, 8), Vector2i(8, 8), Vector2i(6, 8), Vector2i(5, 8),
	Vector2i(9, 7), Vector2i(7, 7), Vector2i(7, 9), Vector2i(6, 9),
	Vector2i(8, 10), Vector2i(7, 10), Vector2i(10, 7), Vector2i(5, 10),
]
const LONG_RUN_STANDS := [
	Vector2i(9, 8), Vector2i(5, 8), Vector2i(11, 8), Vector2i(7, 10),
	Vector2i(5, 10), Vector2i(11, 7), Vector2i(7, 7), Vector2i(7, 9),
	Vector2i(5, 5), Vector2i(10, 7), Vector2i(6, 8), Vector2i(8, 8),
]
const DT := 1.0 / 30.0
const UPPER_ROUTE_STANDS := [
	Vector2i(8, 4), Vector2i(9, 4), Vector2i(8, 5), Vector2i(9, 5),
]


func _initialize() -> void:
	var db = ContentDBScript.new()
	db.load_all()
	var passed := 0
	for seed_value in [7, 55, 20261125]:
		if _play(db, seed_value, 4):
			passed += 1
	var extended := ContentDBScript.new()
	extended.load_campaign("res://tests/fixtures/campaign_24.json")
	if _play(extended, 55, 20):
		passed += 1
	var formal := ContentDBScript.new()
	# Preserve the calibrated long-run scenarios. Workbook groups have their own
	# complete route and settlement checks in run_campaign_tests.gd.
	formal.load_campaign("res://tests/fixtures/campaign_preview_balance.json")
	for case in [[9, "BOSS_A"], [5, "BOSS_B"], [13, "BOSS_C"]]:
		if _play(formal, case[0], 9, case[1]):
			passed += 1
	print("RESULT: %d passed, %d failed" % [passed, 7 - passed])
	quit(int(passed != 7))


func _play(db, seed_value: int, wins: int, final_boss: String = "") -> bool:
	var run = RunServiceScript.new()
	var offers: Array = run.setup_initial_pick(db, seed_value)
	offers.sort_custom(func(a, b): return _rank(a) < _rank(b))
	var picks := offers.slice(0, 3)
	print("seed %d 选卡 %s" % [seed_value, str(picks)])
	if not run.confirm_initial_pick(picks).ok:
		return false
	for _node in range(run.state.run_nodes.size()):
		var node: Dictionary = run.current_node()
		if node.get("kind") == "event":
			var choice := "execute" if str(node.eventId) == "EV_A" and run.state.base_hp >= 6 else "leave"
			if not run.resolve_event(str(node.eventId), choice).ok:
				return false
			continue
		_buy_healing(run)
		if not final_boss.is_empty():
			_merge_cards(run)
		if not final_boss.is_empty() and node.kind == "boss":
			_relocate_upper_route(run)
		else:
			_deploy(run, STANDS if final_boss.is_empty() else LONG_RUN_STANDS)
		if node.kind == "boss":
			var boss_ids: Array = run.spawn_rows_for_battle(node.battle).map(func(row): return row.enemyId)
			print("    Boss 候选结果 ", boss_ids)
			if not final_boss.is_empty() and int(node.battle) == wins and not boss_ids.has(final_boss):
				return false
		var battle = BattleSimScript.new()
		if not battle.setup(run.build_battle_loadout()):
			print(battle.errors)
			return false
		for tick in range(6000):
			battle.step(DT)
			if battle.state.result != &"":
				break
			if tick % 30 == 0:
				_cast_heal_if_needed(battle)
		print("  第 %d 场 %s · %.1fs · 基地 %d · 盟友 %d" % [
			run.state.battle_index, str(battle.state.result), battle.state.time,
			battle.state.base_hp, battle.state.ally_uids().size(),
		])
		if battle.state.result != &"win" or not run.apply_battle_report(battle.build_report()).ok:
			return false
		while run.state.pending_reward:
			var choices: Array = run.state.reward_candidates.duplicate()
			if choices.is_empty():
				run.skip_reward()
				continue
			choices.sort_custom(func(a, b): return _rank(a) < _rank(b))
			if not run.claim_reward(StringName(choices[0])).ok:
				return false
		if not run.invariants().ok:
			return false
	return run.state.result == &"win" and run.state.metrics.battlesWon == wins


func _rank(value) -> int:
	var index := PREFER.find(str(value))
	return index if index >= 0 else PREFER.size()


func _buy_healing(run) -> void:
	if run.state.battle_index <= 1 or not run.ensure_shop():
		return
	for index in range(run.state.shop_offers.size()):
		var offer: Dictionary = run.state.shop_offers[index]
		if offer.defId == "ITEM_HEAL" and int(offer.price) <= run.state.gold:
			run.buy_offer(index)
			return


func _deploy(run, stands: Array) -> void:
	var cards: Array = run.hand_cards()
	cards.sort_custom(func(a, b): return _rank(a.def_id) < _rank(b.def_id))
	for card in cards:
		if card.kind != &"character":
			continue
		for cell in stands:
			if run.cell_valid(cell, card) and not run.state.field.has(cell):
				run.deploy(card.uid, cell)
				break


func _relocate_upper_route(run) -> void:
	var shifted := 0
	for card in run.field_cards():
		if card.def_id in [&"B24", &"B32"] and shifted < 2:
			if run.withdraw(card.uid).ok:
				shifted += 1
	_deploy(run, UPPER_ROUTE_STANDS + LONG_RUN_STANDS)


func _merge_cards(run) -> void:
	var by_id := {}
	var cards: Array = run.hand_cards()
	cards.append_array(run.field_cards())
	for card in cards:
		if card.kind != &"character" or card.star != 1:
			continue
		if not by_id.has(card.def_id):
			by_id[card.def_id] = []
		by_id[card.def_id].append(card.uid)
	for id in PREFER:
		var materials: Array = by_id.get(StringName(id), [])
		if materials.is_empty():
			continue
		var def = run.def_of(run.card(materials[0]))
		if materials.size() >= def.merge_required:
			run.merge(materials)


func _cast_heal_if_needed(battle) -> void:
	for item in battle.available_items():
		if item.name != "治疗药水":
			continue
		for uid in battle.state.ally_uids():
			var ally = battle.state.get_unit(uid)
			if ally.hp > 0.0 and ally.hp < 0.65 * ally.max_hp and battle.can_target_item(ally.cell):
				battle.use_item(item.uid, ally.cell)
				return
