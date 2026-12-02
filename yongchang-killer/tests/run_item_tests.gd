extends SceneTree

const ContentDBScript = preload("res://content/content_db.gd")
const RunServiceScript = preload("res://domain/run/run_service.gd")
const BattleSimScript = preload("res://domain/battle/battle_sim.gd")
const BattleUnitScript = preload("res://domain/battle/battle_unit.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	var db = ContentDBScript.new()
	db.load_all()
	var service = RunServiceScript.new()
	service.setup_demo(db)
	var tile := Vector2i(5, 8)
	service.deploy(service.state.hand[0], tile)
	var heal: int = service.add_card_to_hand(&"ITEM_HEAL")
	var heal_2: int = service.add_card_to_hand(&"ITEM_HEAL")
	var strength: int = service.add_card_to_hand(&"ITEM_STRENGTH")
	var strength_2: int = service.add_card_to_hand(&"ITEM_STRENGTH")
	var slow: int = service.add_card_to_hand(&"ITEM_SLOW")
	var held_in_deck: int = service.add_card_to_deck(&"ITEM_HEAL")
	service.toggle_freeze(heal)
	var loadout = service.build_battle_loadout()
	var sim = BattleSimScript.new()
	_check(sim.setup(loadout), "带道具的真实本局可以开战")
	_check(sim.available_items().size() == 5, "仅显示手牌中的五个道具实例")
	_check(not sim.use_item(held_in_deck, tile).ok and not sim.use_item(heal, Vector2i(99, 99)).ok, "牌组道具和非法地块均不能施放")
	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	ally.max_hp = 100.0
	ally.hp = 10.0
	var initial_ap: int = sim.action_points
	_check(sim.use_item(heal, tile).ok and not sim.use_item(heal, tile).ok, "同一实例只能消耗一次")
	_check(ally.hp == 10.0 and sim.action_points == initial_ap - 1, "治疗从下一秒开始，施放只扣一点")
	sim.state.time = 0.5
	_check(sim.use_item(heal_2, tile).ok, "第二份同名治疗可独立施放")
	sim.state.time = 1.5
	sim.item_zones.advance(sim.state)
	_check(ally.hp == 20.0, "同名区域错开施放也只采用最早区域的跳疗时点")
	sim.state.time = 7.0
	sim.item_zones.advance(sim.state)
	_check(ally.hp == 80.0, "首个区域结算全部七次治疗")
	sim.state.time = 7.5
	sim.item_zones.advance(sim.state)
	_check(ally.hp == 90.0, "最早区域到期后仍按第二个区域的节奏跳疗")
	sim.pacts["A05"] = 30
	var base_attack: float = ally.base_atk
	var first_strength: bool = sim.use_item(strength, tile).ok
	var second_strength: bool = sim.use_item(strength_2, tile).ok
	_check(first_strength and second_strength, "两张力量药水可在同一格施放")
	_check(is_equal_approx(sim.effective_atk(ally), base_attack * 1.8), "力量只加一份，并与攻击盟约加算")
	var enemy = load("res://domain/battle/battle_unit.gd").new()
	enemy.side = &"enemy"
	enemy.interval = 1.5
	enemy.pos = ally.pos
	_check(sim.use_item(slow, tile).ok, "可在空目标的地面投放减速药水")
	_check(is_equal_approx(sim.effective_interval(enemy), 2.5), "减速区域内敌人攻速下降 40%")
	enemy.pos.x += 100.0
	_check(is_equal_approx(sim.effective_interval(enemy), 1.5), "离开减速区域恢复间隔")
	sim.action_points = 0
	var retry = BattleSimScript.new()
	retry.setup(loadout)
	_check(retry.available_items().size() == 5 and retry.action_points == initial_ap, "重开还原本场未结算的道具和行动点")
	retry.action_points = 0
	_check(not retry.use_item(heal, tile).ok and retry.available_items().size() == 5, "行动点不足时不消耗道具")
	sim.state.result = &"win"
	var report: Dictionary = sim.build_report()
	_check(service.apply_battle_report(report).ok, "战斗报告将消耗回写本局")
	_check(not service.state.cards.has(heal) and not service.state.cards.has(slow) and service.state.deck.has(held_in_deck), "已用道具离局，冻结不能留住已使用的实例")
	_check(service.invariants().ok and int(service.state.metrics.get("itemsUsed", 0)) == 5, "道具回写保持牌区一致并记入报告")
	_test_impact_items(db)
	var formal := ContentDBScript.new()
	formal.load_campaign("res://content/campaigns/formal_preview.json")
	_test_tanghe_items(formal)
	_test_tanghe_shop(formal)
	print("RESULT: %d passed, %d failed" % [passed, failed])
	quit(int(failed > 0))


func _test_impact_items(db) -> void:
	var service = RunServiceScript.new()
	service.setup_demo(db)
	var tile := Vector2i(8, 8)
	service.deploy(service.state.hand[0], tile)
	var rage: int = service.add_card_to_hand(&"ITEM_RAGE")
	var stop: int = service.add_card_to_hand(&"ITEM_TIMESTOP")
	var bomb: int = service.add_card_to_hand(&"ITEM_CHERRY")
	var second_bomb: int = service.add_card_to_hand(&"ITEM_CHERRY")
	var sim = BattleSimScript.new()
	sim.setup(service.build_battle_loadout())
	sim.step(1.0 / 30.0)
	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	enemy.hp = 800.0
	enemy.max_hp = 800.0
	enemy.route_distance = 4.0 * 56.0
	enemy.pos = enemy.route.position_at(enemy.route_distance)
	enemy.attack_progress = 0.4
	_check(sim.use_item(rage, tile).ok and is_equal_approx(sim.effective_interval(ally), ally.base_interval / 1.4), "狂暴只提高友方攻击速度")
	_check(sim.use_item(stop, tile).ok and sim.has_status(enemy, "time_stop"), "时停捕获施放瞬间范围内敌人")
	var before: float = enemy.route_distance
	sim.step(1.0 / 30.0)
	_check(enemy.route_distance == before and is_equal_approx(enemy.attack_progress, 0.4), "时停保留移动位置与攻击进度")
	_check(sim.use_item(bomb, tile).ok and enemy.hp == 800.0 and enemy.route_distance == before, "时停免疫炸弹伤害和击退")
	sim.state.time += 10.0
	sim._update_statuses()
	_check(sim.use_item(second_bomb, tile).ok and enemy.hp == 500.0 and enemy.route_distance == before - 56.0, "时停结束后炸弹造成固定伤害并沿原路线击退")


func _test_tanghe_items(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	var tile := Vector2i(5, 8)
	var old_heal := run.add_card_to_hand(&"ITEM_HEAL")
	var first := BattleSimScript.new()
	first.setup(run.build_battle_loadout())
	var ap: int = first.action_points
	_check(first.use_item(old_heal, tile).ok and first.action_points == ap - 1, "汤和未出场，道具按常规收费")
	first.state.result = &"win"
	var invalid := first.build_report()
	invalid.item_actions.append({"kind": "use", "uid": old_heal, "cost": 1})
	_check(not run.apply_battle_report(invalid).ok and run.state.hand.has(old_heal) and run.state.spent_items.is_empty(), "道具回写发现重复使用时整批回滚")
	_check(run.apply_battle_report(first.build_report()).ok and run.state.spent_items.has(old_heal), "已使用道具从牌区移出，保留可恢复身份")
	run.finish_rewards()
	if run.current_node().kind == "event":
		run.resolve_event(String(run.current_node().eventId), "leave")

	var keeper := run.add_card_to_hand(&"B04")
	_check(run.deploy(keeper, tile).ok, "长局汤和能正常部署")
	var intended_occupancy: int = run.hand_occupancy()
	run.state.hand_capacity = intended_occupancy
	var later_heal := run.add_card_to_deck(&"ITEM_HEAL")
	run.state.preferred_draw_uid = later_heal
	_check(run.draw_one().ok and run.hand_occupancy() == intended_occupancy and run.frozen_count() == 0, "汤和在场时道具可进入满手且不占位")
	var slow := run.add_card_to_hand(&"ITEM_SLOW")
	run.end_preparation()
	_check(run.state.hand.has(later_heal) and run.state.hand.has(slow), "汤和在场时未冻结道具跨关保留")
	run.state.action_points = 0
	var sim := BattleSimScript.new()
	sim.setup(run.build_battle_loadout())
	var ally = sim.state.get_unit(1)
	_check(sim.use_item(later_heal, tile).ok and sim.action_points == 0, "汤和在场，0 行动点也能用道具")
	sim._start_active_skill(ally)
	var items := sim.available_items()
	_check(ally.block_capacity == 3 and items.any(func(item): return item.uid == old_heal) and items.any(func(item): return item.uid == later_heal), "首次技能加阻挡并恢复前一场和本场用过的同名道具")
	_check(sim.use_item(old_heal, tile).ok, "恢复的原实例可以再次施放")
	var blockers := []
	for _index in range(3):
		var enemy := BattleUnitScript.new()
		enemy.side = &"enemy"
		enemy.hp = 200.0
		enemy.max_hp = 200.0
		enemy.blocked_by = ally.uid
		sim.state.add_unit(enemy)
		ally.blocking.append(enemy.uid)
		blockers.append(enemy)
	sim._perform_attack(ally, blockers[0])
	_check(blockers.all(func(enemy): return enemy.hp == 120.0), "汤和技能的每次攻击对所有阻挡目标造成 200% 伤害")
	sim.state.time = ally.skill_until
	sim._update_energy(0.0)
	_check(ally.block_capacity == 2 and ally.blocking.size() == 2 and blockers[2].blocked_by == 0, "技能结束恢复基础阻挡并释放超出的一名敌人")
	sim._start_active_skill(ally)
	_check(not sim.available_items().any(func(item): return item.uid == old_heal), "后续技能不会再恢复道具")
	sim._apply_damage(null, ally, 10000.0)
	_check(not sim.use_item(slow, tile).ok and sim.available_items()[0].cost == 1, "汤和阵亡后仍保留现有手牌，施放恢复收费")
	sim.state.result = &"win"
	var outcome := run.apply_battle_report(sim.build_report())
	_check(outcome.ok and run.state.item_recovery_used and run.state.hand.has(later_heal) and run.state.spent_items.is_empty(), "恢复和再次消费按顺序跨场结算")
	_check(run.state.metrics.itemsUsed == 3 and run.state.metrics.itemsRecovered == 2 and run.invariants().ok, "使用与恢复分别计数，牌区保持唯一")
	run.end_preparation()
	_check(run.state.deck.has(slow) and run.state.deck.has(later_heal), "离场后未冻结道具正常洗回牌组")


func _test_tanghe_shop(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	var keeper := run.add_card_to_hand(&"B04")
	run.add_card_to_hand(&"B04")
	for index in range(run.state.run_nodes.size()):
		if run.state.run_nodes[index].get("battle") == 3:
			run.state.node_index = index
			break
	run.state.battle_index = 3
	run.state.gold = 79
	run._begin_battle_preparation()
	run.ensure_shop()
	run.ensure_shop()
	_check(run.state.pacts.get("A04", 0) == 3 and run.card_sell_price(run.card(keeper)) == 46, "汤和在补牌后的商店回合只按金币加层一次，成员售价立即生效")


func _check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
		print("PASS ", message)
	else:
		failed += 1
		print("FAIL ", message)
