extends SceneTree

## M4 headless 测试：准备阶段 → 战斗 loadout → 结算回写。
##   godot --headless --path yongchang-killer --script res://tests/run_loop_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")
const Geometry = preload("res://domain/battle/geometry.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M4 loop tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_loadout_from_run(db)
	_test_apply_win(db)
	_test_apply_lose(db)
	_test_completion(db)
	_test_hp_carryover(db)
	_test_b05_retinue_carryover()
	_test_b05_copy_deployment()
	_test_b05_merge_and_successor()
	_test_job_blocking()

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_b05_retinue_carryover() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/b05_trial.json")
	var run := RunService.new()
	run.setup_demo(db)
	var materials := [run.add_card_to_hand(&"B05"), run.add_card_to_hand(&"B05"), run.add_card_to_hand(&"B05")]
	var owner_uid: int = run.merge(materials).uid
	run.deploy(owner_uid, Vector2i(9, 7))
	var deck_uid := run.add_card_to_deck(&"B05")
	var hand_uid := run.add_card_to_hand(&"B05")
	var item := run.add_card_to_hand(&"ITEM_HEAL")
	var copy_uid: int = run.state.next_uid
	run.state.wang_pei_seals = 19
	run.add_pact_stacks("A05", 20)
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	_check(sim.setup(loadout) and sim.deck.size() == loadout.deck.size() + 2 and sim.retinue.actions.size() == 2, "B05 开战复制两张进战斗牌组", str(sim.errors))
	_check(run.state.next_uid == copy_uid and not run.state.cards.has(copy_uid), "B05 战斗预演没有提前向本局发牌", "")
	var owner = _unit_for_card(sim, owner_uid)
	sim._update_energy(3.0)
	_check(owner.enhanced_ready and sim.retinue.seals == 19 and not sim.retinue.summoned_this_battle, "B05 空场充满技力不增加印章", "")
	sim.step(1.0 / 30.0)
	var target = sim.state.get_unit(sim.state.enemy_uids()[0])
	target.pos = Geometry.cell_to_world(Vector2i(10, 8))
	sim._target_allies()
	owner.attack_progress = 1.0
	var initial_enemy_hp: float = target.hp
	sim._attack(0.0)
	_check(is_equal_approx(target.hp, maxf(0.0, initial_enemy_hp - 80.0)) and sim.retinue.seals == 0 and sim.retinue.summoned_this_battle, "B05 第一次强化先加印章再召集，70% 加攻与 20% 盟约相加", "")
	var from_deck = _unit_for_card(sim, deck_uid)
	var from_hand = _unit_for_card(sim, hand_uid)
	var copy = _unit_for_card(sim, copy_uid)
	_check(sim.retinue.actions.size() == 6 and from_deck.cell == Vector2i(10, 8) and from_hand.is_retinue and copy.is_retinue, "B05 同名的牌组、手牌和两张开战复制都进场，第一张用最近的格", "")
	_check(from_deck.hp == 14.0 and from_deck.max_hp == 14.0
		and from_deck.energy_required == 0.0 and from_deck.target_priority == 1
		and copy.star == 2 and copy.hp == 14.0 and copy.max_hp == 14.0 and copy.base_atk == 42.0,
		"B05 普通同名卡和开战复制品的生命上限都是二星本体的 10%", "")
	_check(owner.block_capacity == 0 and from_deck.block_capacity == 0 and from_hand.block_capacity == 0 and copy.block_capacity == 1 and _unit_for_card(sim, copy_uid + 1).block_capacity == 1, "B05 只有开战复制品在召集时获得 1 点阻挡", "")
	_check(not sim.deck.any(func(row): return sim._card_id_of(row) == "B05") and not sim.hand.any(func(row): return row.uid == hand_uid), "B05 原实例从战斗的手牌与牌组移走", "")

	sim.deck.append("B05")
	sim.retinue.seals = 22
	sim._update_energy(3.0)
	sim._perform_attack(owner, target)
	_check(sim.retinue.seals == 23 and sim.deck.has("B05") and sim.retinue.actions.size() == 6, "B05 同场即使再次达到 20 且有新同名牌，也只加印章", "")
	from_deck.hp = 13.0
	var carried_cell: Vector2i = from_deck.cell
	sim._apply_damage(null, from_hand, 999.0)
	_check(not from_hand.alive and owner.alive and sim.retinue.seals == 0
		and sim.pacts.A05 == 25 and sim.pacts.A06 == 5, "B05 召唤物阵亡结算本体的两项盟约与清印章效果", "")
	_check(sim.use_item(item, Vector2i(8, 8)).ok, "B05 与同场道具操作共存", "")
	sim.state.result = &"win"
	var report := sim.build_report()
	var invalid := report.duplicate(true)
	invalid.card_actions.append({"kind": "summon_card", "uid": deck_uid})
	_check(not run.apply_battle_report(invalid).ok and run.state.next_uid == copy_uid and run.state.hand.has(item) and run.state.wang_pei_seals == 19, "B05 重复召集报告在道具或角色扣改前整体拒绝", "")
	_check(run.apply_battle_report(report).ok and run.state.battle_index == 2 and run.state.wang_pei_seals == 0 and not run.state.cards.has(item), "B05 合法报告回写印章、牌区和道具后推进下一关", "")
	_check(run.invariants().ok and run.state.field[carried_cell] == deck_uid and run.card(deck_uid).hp == 13.0 and run.capacity_used() == 2, "B05 存活者保留原编号、血量与位置，不占部署位", "")
	_check(run.card(hand_uid).zone != &"field" and run.is_wang_pei_summon(run.card(hand_uid))
		and run.card(hand_uid).hp == 14.0, "B05 召唤物阵亡回牌后仍保持召唤物身份与生命上限", "")
	_check(run.card(copy_uid).star == 2 and run.card(copy_uid).is_wang_pei_battle_copy()
		and run.card_sell_price(run.card(copy_uid)) == 0, "B05 战斗复制品继承星级、售价为零并保留来源", "")
	_check(not run.apply_battle_report(report).ok, "进入新节点后拒绝上一场战斗报告重放", "")

	var next := BattleSim.new()
	_check(next.setup(run.build_battle_loadout()) and next.retinue.actions.size() == 2 and next.retinue.seals == 0 and not next.retinue.summoned_this_battle, "B05 下一关继承清零后的印章，只有主卡复制，重新开放一次召集", str(next.errors))
	var carried = _unit_for_card(next, deck_uid)
	_check(carried.hp == 13.0 and carried.cell == carried_cell and carried.is_retinue and carried.energy_required == 0.0 and carried.target_priority == 1, "B05 地面召集单位下一场仍保留嘲讽和无技能状态", "")
	_check(_unit_for_card(next, copy_uid).block_capacity == 1 and _unit_for_card(next, copy_uid + 1).block_capacity == 1, "B05 复制的召集单位跨关保留 1 点阻挡", "")
	next.step(1.0 / 30.0)
	owner = _unit_for_card(next, owner_uid)
	target = next.state.get_unit(next.state.enemy_uids()[0])
	next._update_energy(3.0)
	next._perform_attack(owner, target)
	_check(not next.retinue.summoned_this_battle and next.retinue.seals == 1, "B05 未达 20 枚时强化攻击只积攒印章", "")
	next.retinue.seals = 19
	next._update_energy(3.0)
	next._perform_attack(owner, target)
	_check(next.retinue.summoned_this_battle and next.retinue.seals == 0, "B05 满 20 枚后召集现有的两张开战复制品和一张返场召唤物", "")
	_check(next.retinue.actions.size() == 5, "B05 实际只有三张候选时召集三张，不凭空补到四张", str(next.retinue.actions.size()))
	next._apply_damage(null, owner, 999.0)
	_check(next.retinue.seals == 0 and next.pacts.A05 == 30 and next.pacts.A06 == 10 and carried.alive, "B05 本体被摧毁时两盟约各再加五层，已有召唤物留场", "")


func _test_b05_copy_deployment() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/b05_trial.json")
	var run := RunService.new()
	run.setup_demo(db)
	var ground := Vector2i(10, 8)
	var high := Vector2i(9, 7)
	var owner_cell := Vector2i(5, 5)
	var owner_uid := run.add_card_to_hand(&"B05")
	var copy_uid: int = run.state.next_uid
	var sim := BattleSim.new()
	_check(not run.deploy(owner_uid, ground).ok and run.deploy(owner_uid, owner_cell).ok and sim.setup(run.build_battle_loadout()), "B05 原卡仍限高台并正常生成复制品", str(sim.errors))
	sim.state.result = &"win"
	_check(run.apply_battle_report(sim.build_report()).ok, "B05 未召集的复制品战后入牌组", "")
	var copy = run.card(copy_uid)
	if copy.zone == &"deck":
		run.state.preferred_draw_uid = copy_uid
		run.draw_one()
	var cells := run.valid_deploy_cells(copy)
	_check(copy.zone == &"hand" and run.block_of(copy) == 1 and ground in cells and high in cells, "B05 抽到的复制品同时标记可部署的地面和高台", "")
	run.state.action_points = 0
	run.state.deploy_slots = run.capacity_used()
	_check(run.deploy(copy_uid, ground).ok and run.state.action_points == 0
		and run.capacity_used() == run.state.deploy_slots and sim.setup(run.build_battle_loadout())
		and sim.retinue.actions.size() == 2, "B05 满部署位且零行动点时，复制品可与本体同时部署且不再次复制", str(sim.errors))
	sim.step(1.0 / 30.0)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	enemy.pos = Geometry.cell_to_world(ground)
	var unit = _unit_for_card(sim, copy_uid)
	var blocks_enemy: bool = sim._find_blocker(enemy) == unit
	unit.blocking.append(enemy.uid)
	_check(blocks_enemy and sim._find_blocker(enemy) == null, "B05 地面复制品有一个可用阻挡位", "")
	_check(run.withdraw(copy_uid).ok and run.deploy(copy_uid, high).ok, "B05 复制品可手动部署到高台", "")
	var loadout = run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 2, "enemyId": "WARRIOR", "routeId": "R4", "time": 0.0, "count": 2, "interval": 0.0}]
	_check(sim.setup(loadout) and _unit_for_card(sim, copy_uid).block_capacity == 1, "B05 高台复制品保留 1 点阻挡", str(sim.errors))
	sim.step(1.0 / 30.0)
	unit = _unit_for_card(sim, copy_uid)
	var first = sim.state.get_unit(sim.state.enemy_uids()[0])
	var second = sim.state.get_unit(sim.state.enemy_uids()[1])
	for warrior in [first, second]:
		warrior.route_distance = 2.7 * Geometry.CELL_SIZE
	sim._move_and_block(0.0)
	_check(first.blocked_by == unit.uid and second.blocked_by == 0 and unit.blocking.size() == 1, "B05 高台复制品能阻挡相邻道路上的一个战士", "")
	_check(Geometry.cell_mark(sim.state.map, Geometry.world_to_cell(first.pos)) == "D", "B05 高台发生阻挡时战士仍在地面", "")
	sim._apply_damage(null, first, 999.0)
	sim._move_and_block(0.0)
	_check(second.blocked_by == unit.uid and unit.blocking.size() == 1, "前一个战士阵亡后释放一个阻挡位", "")
	sim.retinue.seals = 17
	sim._apply_damage(null, unit, 999.0)
	_check(_unit_for_card(sim, owner_uid).alive and sim.pacts.A05 == 5 and sim.pacts.A06 == 5
		and sim.retinue.seals == 0, "B05 手动部署的复制品阵亡也只结算本体阵亡效果", "")

	run.state.hand_capacity = 20
	var second_copy := copy_uid + 1
	if run.card(second_copy).zone == &"deck":
		run.state.preferred_draw_uid = second_copy
		run.draw_one()
	run.state.action_points = 8
	var result := run.auto_merge(copy_uid)
	_check(result.ok and run.card(result.uid).star == 2 and run.card(owner_uid) == null
		and run.card(copy_uid) == null and run.card(second_copy) == null,
		"B05 本体可与两张实际开战生成的同名复制品合成二星", str(result))


func _test_b05_merge_and_successor() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/b05_trial.json")
	var run := RunService.new()
	run.setup_demo(db)
	var main_uid := run.add_card_to_hand(&"B05")
	var field_summon := run.add_card_to_hand(&"B05")
	var hand_summon := run.add_card_to_hand(&"B05")
	var deck_summon := run.add_card_to_deck(&"B05")
	run.add_pact_stacks("A08", 20)
	var main_cell := Vector2i(9, 7)
	var summon_cell := Vector2i(10, 8)
	_check(run.deploy(main_uid, main_cell).ok and run.deploy(field_summon, summon_cell).ok
		and run.is_wang_pei_summon(run.card(hand_summon)) and run.is_wang_pei_summon(run.card(deck_summon)),
		"B05 部署本体后，已有手牌和牌组同名卡自动归为召唤物", "")
	var one_star_max: float = run.card(main_uid).max_hp
	var new_summon := run.add_card_to_hand(&"B05")
	_check(run.is_wang_pei_summon(run.card(new_summon))
		and is_equal_approx(run.card(new_summon).max_hp, run.card(main_uid).max_hp * 0.1),
		"B05 后续获得的同名卡及盟约加成均按本体实际生命上限计算", "")
	_check(not run.merge([field_summon, hand_summon, new_summon]).ok
		and not run.merge([main_uid, hand_summon, deck_summon]).ok,
		"B05 三张纯召唤物和牌组里的材料无法合成", "")
	var merged := run.auto_merge(field_summon)
	_check(merged.ok and run.card(merged.uid).star == 2 and run.card(main_uid) == null
		and run.card(hand_summon) == null and run.card(field_summon) == null
		and run.state.wang_pei_main_uid == merged.uid and run.is_wang_pei_summon(run.card(new_summon)),
		"B05 选择召唤物也能合成手牌与场上的本体加两张同名召唤物", str(merged))
	if not merged.ok:
		return
	_check(run.deploy(merged.uid, main_cell).ok and run.withdraw(merged.uid).ok, "B05 合成后的本体可部署和撤回", "")
	var two_star_max: float = run.card(merged.uid).max_hp
	run.card(new_summon).hp *= 0.5
	var wounded_hp: float = run.card(new_summon).hp
	run.state.action_points = 0
	_check(not run.deploy(new_summon, main_cell).ok and run.state.wang_pei_main_uid == merged.uid
		and is_equal_approx(run.card(new_summon).hp, wounded_hp),
		"B05 接任本体沿用普通部署费用，失败时保持原身份", "")
	run.state.action_points = 8
	var promoted := run.deploy(new_summon, main_cell)
	_check(promoted.ok and run.state.wang_pei_main_uid == new_summon
		and run.is_wang_pei_summon(run.card(merged.uid)) and not run.is_wang_pei_summon(run.card(new_summon)),
		"B05 本体撤回后，下次部署的同名卡接任本体", str(promoted))
	if not promoted.ok:
		return
	var first_successor = run.card(new_summon)
	_check(first_successor.star == 1 and is_equal_approx(first_successor.max_hp, one_star_max)
		and is_equal_approx(first_successor.hp, one_star_max) and not is_equal_approx(one_star_max, two_star_max),
		"B05 受伤一星召唤物在二星本体撤回后按自身一星上限满血接任", str(first_successor.hp))
	var sim := BattleSim.new()
	if not sim.setup(run.build_battle_loadout()):
		_check(false, "B05 新本体开战", str(sim.errors))
		return
	var first_successor_unit = _unit_for_card(sim, new_summon)
	_check(is_equal_approx(first_successor_unit.hp, one_star_max) and is_equal_approx(first_successor_unit.max_hp, one_star_max),
		"B05 新本体以准备阶段的满血状态进入战斗", str(first_successor_unit.hp))
	sim._apply_damage(null, first_successor_unit, 999.0)
	sim.state.result = &"win"
	_check(run.apply_battle_report(sim.build_report()).ok and run.card(new_summon).zone != &"field",
		"B05 主卡真正阵亡后回牌区", "")
	run.state.hand_capacity = 20
	if run.card(merged.uid).zone == &"deck":
		run.state.preferred_draw_uid = merged.uid
		run.draw_one()
	var second_successor = run.card(merged.uid)
	second_successor.hp *= 0.5
	_check(run.deploy(merged.uid, main_cell).ok and run.state.wang_pei_main_uid == merged.uid
		and run.is_wang_pei_summon(run.card(new_summon)) and run.invariants().ok,
		"B05 本体真正阵亡后，下次部署的同名卡也可接任", "")
	_check(second_successor.star == 2 and is_equal_approx(second_successor.max_hp, two_star_max)
		and is_equal_approx(second_successor.hp, two_star_max),
		"B05 受伤二星召唤物在一星本体阵亡后按自身二星上限满血接任", str(second_successor.hp))


func _test_job_blocking() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	_check(db.cards[&"B03"].block == 3 and db.cards[&"B06"].block == 2 and db.cards[&"B14"].block == 1 and db.cards[&"B25"].block == 4, "我方肉盾、战士、刺客基础阻挡为 3、2、1，固守·史际的特性额外加 1", "")


func _unit_for_card(sim, uid: int):
	for battle_uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(battle_uid)
		if unit.run_uid == uid:
			return unit
	return null


func _test_hp_carryover(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	service.state.base_hp = 7
	service.add_pact_stacks("A08", 20)

	var first = BattleSim.new()
	first.setup(service.build_battle_loadout())
	var unit = first.state.get_unit(first.state.ally_uids()[0])
	unit.hp -= 9.0
	first.state.result = &"win"
	service.apply_battle_report(first.build_report())
	service.skip_reward()

	var second = BattleSim.new()
	second.setup(service.build_battle_loadout())
	var carried = second.state.get_unit(second.state.ally_uids()[0])
	_check(is_equal_approx(carried.hp, 39.0) and is_equal_approx(carried.max_hp, 48.0), "跨关保留伤势，盟约最大生命只加一次", str(carried.hp))
	_check(second.state.base_hp == 7 and second.state.base_max_hp == 10, "跨关保留大本营当前生命及原上限", "")


func _test_loadout_from_run(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)

	var loadout = service.build_battle_loadout()
	_check(loadout != null, "从本局构建 BattleLoadout", "")
	if loadout == null:
		return
	_check(loadout.battle_index == 1, "第 1 场 loadout", str(loadout.battle_index))
	_check(loadout.allies.size() == 3, "3 个场上卡进入 loadout", str(loadout.allies.size()))
	_check(loadout.spawn_rows.size() == 3, "第 1 场 3 条出怪", str(loadout.spawn_rows.size()))
	_check(is_equal_approx(float(loadout.allies[0].get("maxHp", 0.0)), 40.0), "B25 一星上限 40", str(loadout.allies[0].get("maxHp", null)))

	var sim = BattleSim.new()
	var ok: bool = sim.setup(loadout)
	_check(ok, "BattleSim 接受本局 loadout", str(sim.errors))
	_check(sim.state.ally_uids().size() == 3, "战斗内 3 个友方", str(sim.state.ally_uids().size()))
	var report = sim.build_report()
	_check(report["allies"].size() == 3, "报告含 3 个友方", str(report["allies"].size()))


func _test_apply_win(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	var cards = service.field_cards()
	var dead_uid: int = cards[2].uid

	var entries: Array = []
	for index in range(cards.size()):
		var card = cards[index]
		entries.append({
			"run_uid": card.uid,
			"hp": 30.0 if index < 2 else 0.0,
			"max_hp": card.max_hp,
			"alive": index < 2,
		})

	var summary = service.apply_battle_report({
		"result": "win",
		"base_hp": 10,
		"damage_to_base": 0,
		"damage_taken_by_ally": {},
		"allies": entries,
	})

	_check(summary.get("win", false), "胜利结算", str(summary))
	_check(summary.get("reward_pending", false), "胜利后进入奖励", str(summary))
	_check(service.state.gold == 90, "金币 40+50", str(service.state.gold))
	_check(service.state.battle_index == 1, "奖励领取前仍停在第 1 场", str(service.state.battle_index))
	_check(service.state.pending_reward, "奖励待领取", "")
	_check(service.field_cards().size() == 2, "阵亡卡离场", str(service.field_cards().size()))
	_check(service.state.cards[dead_uid].zone != &"field", "阵亡卡不在场上", str(service.state.cards[dead_uid].zone))
	_check(is_equal_approx(service.state.cards[dead_uid].hp, service.state.cards[dead_uid].max_hp), "阵亡卡满血回牌组", "")

	var cards_before: int = service.state.cards.size()
	var candidate := str(service.state.reward_candidates[0])
	var reward = service.claim_reward(StringName(candidate))
	_check(reward.get("done", false), "领取后进入下一场", str(reward))
	_check(not service.state.pending_reward, "奖励已结束", "")
	_check(service.state.battle_index == 2, "推进到第 2 场", str(service.state.battle_index))
	_check(service.state.node_index == 1, "节点推进到第 2 个", str(service.state.node_index))
	_check(service.state.action_points == 8, "第 2 场行动点 8", str(service.state.action_points))
	_check(service.state.cards.size() == cards_before + 3, "领取 3 张同名进牌组", str(service.state.cards.size()))
	_check(service.invariants().ok, "结算后不变量通过", _join(service.invariants().errors))


func _test_apply_lose(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)

	var summary = service.apply_battle_report({
		"result": "lose",
		"base_hp": 0,
		"damage_to_base": 10,
		"damage_taken_by_ally": {},
		"allies": [],
	})
	_check(summary.get("lose", false), "失败结算", str(summary))
	_check(str(service.state.result) == "lose", "本局状态为失败", str(service.state.result))
	_check(service.state.gold == 40, "失败不发金币", str(service.state.gold))


func _test_completion(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	service.state.battle_index = db.progression.size()
	service.state.node_index = service.state.run_nodes.size() - 1

	var cards = service.field_cards()
	var entries: Array = []
	for card in cards:
		entries.append({
			"run_uid": card.uid,
			"hp": card.hp,
			"max_hp": card.max_hp,
			"alive": true,
		})

	var summary = service.apply_battle_report({
		"result": "win",
		"base_hp": 10,
		"damage_to_base": 0,
		"damage_taken_by_ally": {},
		"allies": entries,
	})
	_check(summary.get("complete", false), "最后一场后本局通关", str(summary))
	_check(str(service.state.result) == "win", "本局状态为通关", str(service.state.result))


func _deploy_three(service) -> void:
	var b25_uids: Array = []
	var b24_uid := 0
	for uid in service.state.hand:
		var card = service.state.cards[uid]
		if card.def_id == &"B25":
			b25_uids.append(uid)
		elif card.def_id == &"B24":
			b24_uid = uid

	service.deploy(b25_uids[0], Vector2i(5, 8))
	service.deploy(b25_uids[1], Vector2i(4, 8))
	service.deploy(b24_uid, Vector2i(5, 4))


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)


func _join(lines: Array) -> String:
	var text := ""
	for line in lines:
		text += "\n    " + str(line)
	return text
