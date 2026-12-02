extends SceneTree

## M8 headless 测试：节点推进、事件 A/D、事件不触发准备开始、通关。
##   godot --headless --path yongchang-killer --script res://tests/run_node_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M8 node tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_plan(db)
	_test_battle_advance(db)
	_test_event_leave(db)
	_test_event_a(db)
	_test_event_d(db)
	_test_extra_events(db)
	_test_completion(db)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_plan(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_check(service.state.run_nodes.size() == 5, "5 个节点", str(service.state.run_nodes.size()))
	var first = service.current_node()
	_check(str(first.get("kind", "")) == "battle" and int(first.get("battle", 0)) == 1, "第 1 个节点是第 1 场", str(first))
	var event_node: Dictionary = service.state.run_nodes[2]
	_check(str(event_node.get("kind", "")) == "event" and str(event_node.get("eventId", "")) == "EV_A", "第 3 个节点是 EV_A", str(event_node))
	var boss_node: Dictionary = service.state.run_nodes[4]
	_check(str(boss_node.get("kind", "")) == "boss" and int(boss_node.get("battle", 0)) == 4, "最后节点是 Boss", str(boss_node))


func _test_battle_advance(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.apply_battle_report(_win_report(service))
	service.finish_rewards()
	_check(service.state.node_index == 1, "第 1 场后到节点 2", str(service.state.node_index))
	_check(service.state.battle_index == 2, "下一场是第 2 场", str(service.state.battle_index))
	_check(str(service.current_node().get("kind", "")) == "battle", "节点 2 是战斗", str(service.current_node()))
	_check(service.state.action_points == 8, "节点 2 行动点 8", str(service.state.action_points))
	_check(service.state.freeze_limit == 5, "冻结上限跳过事件，读取下一场基础补牌数", str(service.state.freeze_limit))

	service.apply_battle_report(_win_report(service))
	service.finish_rewards()
	_check(service.state.node_index == 2, "第 2 场后到事件节点", str(service.state.node_index))
	_check(str(service.current_node().get("kind", "")) == "event", "当前是事件", str(service.current_node()))
	_check(service.state.battle_index == 2, "事件节点不推进战斗序号", str(service.state.battle_index))


func _test_event_leave(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.node_index = 2
	var base_before := int(service.state.base_hp)
	var gold_before := int(service.state.gold)
	var victories_before := int(service.state.victories)

	var outcome = service.resolve_event("EV_A", "leave")
	_check(outcome.get("ok", false), "不执行成功", str(outcome))
	_check(service.state.node_index == 3, "不执行后到节点 4", str(service.state.node_index))
	_check(service.state.battle_index == 3, "下一场是第 3 场", str(service.state.battle_index))
	_check(service.state.base_hp == base_before and service.state.gold == gold_before, "不执行不扣资源", "")
	_check(service.state.victories == victories_before, "事件不增加胜场/权重", str(service.state.victories))
	_check(not service.shop_available(), "第 3 场不开放商店", "")


func _test_event_a(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.node_index = 2
	var base_before := int(service.state.base_hp)
	var gold_before := int(service.state.gold)

	var outcome = service.resolve_event("EV_A", "execute")
	_check(outcome.get("ok", false), "事件 A 执行成功", str(outcome))
	_check(service.state.base_hp == base_before - 2, "事件 A 扣 2 生命", str(service.state.base_hp))
	_check(service.state.gold == gold_before + 80, "事件 A 加 80 金币", str(service.state.gold))
	_check(service.state.node_index == 3 and service.state.battle_index == 3, "事件 A 后进入第 3 场", "")

	var dying = RunService.new()
	dying.setup_demo(db)
	dying.state.node_index = 2
	dying.state.base_hp = 2
	var lose = dying.resolve_event("EV_A", "execute")
	_check(lose.get("lose", false) and str(dying.state.result) == "lose", "支付后归零立即失败", str(lose))


func _test_event_d(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.node_index = 2
	service.current_node()["eventId"] = "EV_D"

	var target_uid := 0
	for uid in service.state.deck:
		if service.state.cards[uid].kind == &"character":
			target_uid = uid
			break
	_check(target_uid != 0, "牌组有人物卡", "")
	if target_uid == 0:
		return

	var def_id = service.state.cards[target_uid].def_id
	var cards_before: int = service.state.cards.size()
	var def_before: int = _count_def(service, def_id)
	var base_before := int(service.state.base_hp)

	var outcome = service.resolve_event("EV_D", "copy", target_uid)
	_check(outcome.get("ok", false), "事件 D 执行成功", str(outcome))
	_check(service.state.base_hp == base_before - 2, "事件 D 扣 2 生命", str(service.state.base_hp))
	_check(service.state.cards.size() == cards_before + 3, "总卡数 +3", str(service.state.cards.size()))
	_check(_count_def(service, def_id) == def_before + 3, "同名卡 +3", str(_count_def(service, def_id)))
	_check(service.state.cards.has(target_uid), "原卡保留", "")
	_check(service.state.cards[target_uid].def_id == def_id, "复制同名", "")
	_check(service.state.node_index == 3 and service.state.battle_index == 3, "事件 D 后进入第 3 场", "")


func _test_extra_events(db) -> void:
	var merchant = _open_event(db, "EV_B")
	var offers: Array = merchant.event_targets("EV_B")
	_check(offers.size() == 3 and offers == merchant.event_targets("EV_B"), "事件 B 三个候选，重开界面不刷新", str(offers))
	if offers.is_empty():
		return
	_check(not merchant.resolve_event("EV_B", "buy", offers[0]).ok and merchant.state.gold == 40, "事件 B 钱不够时保留金币与节点", "")
	merchant.state.gold = 60
	_check(merchant.resolve_event("EV_B", "buy", offers[0]).ok and merchant.state.cards.size() == 12, "事件 B 支付 60 获得三张人物", "")
	_check(merchant.state.shop_spent == 0 and not merchant.resolve_event("EV_B", "buy", offers[0]).ok, "事件费用不计入商店且不能重复领取", "")

	var bridge = _open_event(db, "EV_C")
	var deck_size: int = bridge.state.deck.size()
	var target: int = bridge.event_targets("EV_C")[0]
	_check(not bridge.resolve_event("EV_D", "copy", target).ok, "不能从其他事件执行复制", "")
	_check(bridge.resolve_event("EV_C", "reroll").get("stay", false) and bridge.state.base_hp == 9 and bridge.state.deck.size() == deck_size, "吊桥付一点生命重选，原卡仍在牌组", "")
	var doomed: int = bridge.event_targets("EV_C")[0]
	_check(bridge.resolve_event("EV_C", "purge").ok and bridge.state.purged_cards == 1 and not bridge.state.cards.has(doomed), "吊桥只剔除当前展示的实例", "")
	var fatal = _open_event(db, "EV_C")
	fatal.state.base_hp = 1
	_check(fatal.resolve_event("EV_C", "reroll").get("lose", false) and fatal.state.purged_cards == 0, "吊桥重选付到零血立即失败", "")

	var item_vendor = _open_event(db, "EV_E")
	var items: Array = item_vendor.event_targets("EV_E")
	_check(items.size() == 3 and items == item_vendor.event_targets("EV_E"), "事件 E 道具候选固定", "")
	var before_cards: int = item_vendor.state.cards.size()
	_check(item_vendor.resolve_event("EV_E", "buy", items[0]).ok and item_vendor.state.cards.size() == before_cards + 1 and item_vendor.state.gold == 25, "事件 E 花费 15 获得一份道具", "")

	var healer = _open_event(db, "EV_F")
	healer.state.base_hp = 9
	var same_name: Array = []
	for uid in healer.state.deck:
		if healer.state.cards[uid].def_id == &"B24":
			same_name.append(uid)
	var in_hand: int = healer.state.hand.back()
	var two_star: int = healer.add_card_to_deck(&"B24")
	healer.card(two_star).star = 2
	var pair_target: int = same_name[0]
	_check(same_name.size() == 2 and healer.event_targets("EV_F").has(pair_target)
		and healer.event_purge_count("EV_F", pair_target) == 2, "事件 F 的一星材料只从牌组取，手牌和同名二星都不计入", "")
	var spare: int = healer.add_card_to_deck(&"B24")
	var selected: int = healer.add_card_to_deck(&"B24")
	_check(healer.event_targets("EV_F").has(selected) and healer.resolve_event("EV_F", "purge", selected).ok and healer.state.base_hp == 10 and healer.state.purged_cards == 3, "事件 F 点一张一星即自动剔除三张，回血不超过上限", "")
	_check(healer.card(selected) == null and same_name.all(func(uid): return healer.card(uid) == null) and healer.card(spare) != null, "同名一星超过三张时，剔除所选实例及按牌组顺序补足的两张", "")
	_check(healer.card(in_hand) != null and healer.card(two_star) != null and healer.invariants().ok, "事件 F 保留手牌和二星同名卡", "")

	var after_sale = _open_event(db, "EV_F")
	var sold_uid: int = after_sale.state.hand.back()
	var remaining: Array = after_sale.state.deck.filter(func(uid): return after_sale.card(uid).def_id == &"B24")
	after_sale.state.base_hp = 6
	_check(after_sale.card(sold_uid).def_id == &"B24" and after_sale.sell_card(sold_uid).ok
		and remaining.size() == 2 and after_sale.resolve_event("EV_F", "purge", remaining[0]).ok
		and after_sale.state.purged_cards == 2 and after_sale.state.base_hp == 9
		and remaining.all(func(uid): return after_sale.card(uid) == null) and after_sale.invariants().ok,
		"卖掉一张之后，事件 F 剔除剩余两张同名一星并回血一次", "")

	var covenant = _open_event(db, "EV_G")
	var marked: int = covenant.add_card_to_deck(&"B18")
	covenant.state.cards[marked].star = 2
	var nonmember: int = covenant.add_card_to_deck(&"B24")
	covenant.card(nonmember).star = 2
	_check(not covenant.event_targets("EV_G").has(nonmember) and not covenant.resolve_event("EV_G", "purge", nonmember).ok, "事件 G 的二星材料也要有所属盟约", "")
	_check(covenant.resolve_event("EV_G", "purge", marked).ok and covenant.state.purged_cards == 1 and covenant.state.pacts.get("A05", 0) == 10, "事件 G 单选二星只剔除这一张并计一份蓝卡盟约收益", "")

	var covenant_group = _open_event(db, "EV_G")
	var blue: int = covenant_group.add_card_to_deck(&"B18")
	covenant_group.add_card_to_deck(&"B18")
	covenant_group.add_card_to_deck(&"B18")
	_check(covenant_group.resolve_event("EV_G", "purge", blue).ok and covenant_group.state.purged_cards == 3 and covenant_group.state.pacts.get("A05", 0) == 10, "事件 G 单选一星自动剔除三张，只结算一次整组收益", "")

	var covenant_single = _open_event(db, "EV_G")
	var only_copy: int = covenant_single.add_card_to_deck(&"B18")
	_check(covenant_single.event_targets("EV_G").has(only_copy)
		and covenant_single.event_purge_count("EV_G", only_copy) == 1
		and covenant_single.resolve_event("EV_G", "purge", only_copy).ok
		and covenant_single.card(only_copy) == null and covenant_single.state.purged_cards == 1
		and covenant_single.state.pacts.get("A05", 0) == 10, "事件 G 只剩一张同名一星时也可剔除并正常获得盟约收益", "")

	var guide = _open_event(db, "EV_H")
	var desired: int = guide.add_card_to_deck(&"ITEM_HEAL")
	guide.add_card_to_hand(&"B17")
	_check(guide.resolve_event("EV_H", "mark", desired).ok and guide.state.deck.has(desired), "下关手牌够用时保留指定道具", "")
	_check(guide.draw_one().get("uid", 0) == desired and guide.state.preferred_draw_uid == 0, "下一次真实抽取优先拿指定实例并消耗指定", "")


func _open_event(db, id: String):
	var service = RunService.new()
	service.setup_demo(db)
	service.state.node_index = 2
	service.current_node()["eventId"] = id
	return service


func _test_completion(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.node_index = service.state.run_nodes.size() - 1
	service.state.battle_index = 4
	var summary = service.apply_battle_report(_win_report(service))
	_check(summary.get("complete", false), "Boss 后本局通关", str(summary))
	_check(str(service.state.result) == "win", "本局状态为通关", str(service.state.result))


func _count_def(service, def_id: StringName) -> int:
	var count := 0
	for uid in service.state.cards:
		if service.state.cards[uid].def_id == def_id:
			count += 1
	return count


func _win_report(service) -> Dictionary:
	var entries: Array = []
	for card in service.field_cards():
		entries.append({
			"run_uid": card.uid,
			"hp": card.hp,
			"max_hp": card.max_hp,
			"alive": true,
		})
	return {
		"result": "win",
		"base_hp": 10,
		"damage_to_base": 0,
		"damage_taken_by_ally": {},
		"allies": entries,
		"pacts": {},
		"initial_pacts": {},
	}


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
