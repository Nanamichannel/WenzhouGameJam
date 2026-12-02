extends SceneTree

## M6 headless 测试：商店生成、购买、出售价格、刷新、道具、关闭场次。
##   godot --headless --path yongchang-killer --script res://tests/run_shop_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M6 shop tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_generation(db)
	_test_buy(db)
	_test_sell_price(db)
	_test_refresh(db)
	_test_shop_across_battles(db)
	_test_items(db)
	_test_insufficient_and_closed(db)
	var formal := ContentDB.new()
	formal.load_campaign("res://content/campaigns/formal_preview.json")
	_test_b08_spending(formal)
	_test_b08_event_spending(formal)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_b08_spending(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	for _i in range(run.state.run_nodes.size()):
		if run.state.battle_index == 3:
			break
		run.advance_node()
	var early := run.add_card_to_hand(&"B08")
	run.deploy(early, Vector2i(5, 8))
	var late := run.add_card_to_deck(&"B08")
	var unused := run.add_card_to_deck(&"B08")
	run.state.gold = 1000
	run.ensure_shop()
	run.ensure_shop()
	var free := run.refresh_shop()
	_check(free.get("free", false) and run.state.shop_spent == 0 and run.card(early).shop_spend_remainder == 0, "开关商店与免费刷新都不累计 B08 消费", "")
	run.refresh_shop()
	run.refresh_shop()
	_check(run.card(early).shop_spend_remainder == 15 and run.card(late).shop_spend_remainder == 0 and not run.state.pacts.has("A07"), "付费刷新累计在场 B08 的余数，牌组 B08 无记录", "")
	run.state.preferred_draw_uid = late
	run.draw_one()
	_check(run.card(late).zone == &"hand" and run.card(late).shop_spend_remainder == 0, "B08 抽到后从零开始累计此前无资格的消费", "")
	run.refresh_shop()
	_check(run.state.pacts.A07 == 1 and run.card(early).shop_spend_remainder == 10 and run.card(late).shop_spend_remainder == 15 and run.card(unused).shop_spend_remainder == 0, "同一笔消费分别给场上、手牌 B08 累计，各自结算余数", "")
	# 保持下一家商店只有这两张已记录消费的王叔臬。
	run.purge_deck_cards([unused])
	run.toggle_freeze(late)
	run.end_preparation()
	for _i in range(run.state.run_nodes.size()):
		if run.state.battle_index == 5:
			break
		run.advance_node()
	var next := run.refresh_shop()
	_check(next.get("cost", 0) == 20 and run.state.pacts.A07 == 3 and run.card(early).shop_spend_remainder == 10 and run.card(late).shop_spend_remainder == 15, "B08 的消费余数跨第三场、第五场商店保留", "")
	for kind in ["card", "item"]:
		var index := _first_offer_index(run, kind)
		var price := int(run.state.shop_offers[index].price)
		var early_total := int(run.card(early).shop_spend_remainder) + price
		var late_total := int(run.card(late).shop_spend_remainder) + price
		var old_stacks := int(run.state.pacts.A07)
		var spending := int(run.state.shop_spent)
		var bought := run.buy_offer(index)
		var expected := old_stacks + floori(early_total / 20.0) + floori(late_total / 20.0)
		_check(bought.ok and run.state.pacts.A07 == expected and run.state.shop_spent == spending + price and run.card(early).shop_spend_remainder == early_total % 20 and run.card(late).shop_spend_remainder == late_total % 20, "B08 购买 %s 按成交价结算完整组数与余数" % kind, "")
		_check(not run.buy_offer(index).ok and run.state.pacts.A07 == expected and run.state.shop_spent == spending + price, "B08 已售出的 %s 无法重复计费" % kind, "")
	var spend_before := int(run.state.shop_spent)
	var pact_before := int(run.state.pacts.A07)
	var sold := run.sell_card(late)
	_check(sold.ok and run.state.shop_spent == spend_before and run.state.pacts.A07 == pact_before, "出售进账不触发 B08 消费", "")
	run.state.gold = 0
	_check(not run.refresh_shop().ok and run.state.shop_spent == spend_before and run.state.pacts.A07 == pact_before, "付费刷新失败不计消费", "")


func _test_b08_event_spending(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var watcher := run.add_card_to_hand(&"B08")
	run.deploy(watcher, Vector2i(5, 8))
	for _i in range(run.state.run_nodes.size()):
		if run.current_node().kind == "event":
			break
		run.advance_node()
	run.current_node()["eventId"] = "EV_B"
	run.state.gold = 60
	var offers := run.event_targets("EV_B")
	_check(not offers.is_empty() and run.resolve_event("EV_B", "buy", offers[0]).ok and run.state.gold == 0 and run.state.shop_spent == 0 and run.card(watcher).shop_spend_remainder == 0 and not run.state.pacts.has("A07"), "事件真实花费 60 金仍不计入 B08 商店消费", "")


func _test_shop_across_battles(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.ensure_shop()
	service.refresh_shop()
	service.refresh_shop()
	var old_version: int = service.state.shop_version
	service.state.shop_offers[0]["sold"] = true
	service.advance_node()
	_check(service.ensure_shop() and service.state.shop_version == old_version + 1, "下一商店回合重新生成现货", "")
	_check(not service.state.shop_offers[0].sold, "上一场的售出状态不跨场", "")
	_check(service.state.free_rerolls == 0 and service.state.paid_rerolls == 1, "刷新次数保留，换商店不重置", "")


func _test_generation(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_check(service.shop_available(), "第 1 场开放商店", "")
	_check(service.ensure_shop(), "ensure_shop 成功", "")
	_check(service.state.shop_offers.size() == 9, "9 个商品", str(service.state.shop_offers.size()))

	var cards := 0
	var items := 0
	var card_names := {}
	var item_names := {}
	for offer in service.state.shop_offers:
		if str(offer.get("kind")) == "card":
			cards += 1
			card_names[str(offer.get("name"))] = true
			var def = db.cards.get(StringName(str(offer.get("defId"))), null)
			_check(def != null and int(offer.get("price")) == int(def.price_three), "人物价格匹配品质", str(offer))
		else:
			items += 1
			item_names[str(offer.get("name"))] = true
			var item_def = db.items.get(StringName(str(offer.get("defId"))), null)
			_check(item_def != null and int(offer.get("price")) == int(item_def.price) * 3, "道具价格 = 单份×3", str(offer))
	_check(cards == 6, "6 个人物", str(cards))
	_check(items == 3, "3 个道具", str(items))
	_check(card_names.size() == 6, "人物名称不重复", str(card_names.size()))
	_check(item_names.size() == 3, "道具名称不重复", str(item_names.size()))

	var version: int = service.state.shop_version
	service.ensure_shop()
	_check(service.state.shop_version == version, "再次进入不重新生成", str(service.state.shop_version))


func _test_buy(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.ensure_shop()
	service.state.gold = 1000

	var index := _first_offer_index(service, "card")
	var offer: Dictionary = service.state.shop_offers[index]
	var price := int(offer.get("price"))
	var cards_before: int = service.state.cards.size()

	var result = service.buy_offer(index)
	_check(result.get("ok", false), "购买人物成功", str(result))
	_check(service.state.gold == 1000 - price, "扣除金币", str(service.state.gold))
	_check(service.state.cards.size() == cards_before + 3, "3 张同名进牌组", str(service.state.cards.size()))
	_check(bool(service.state.shop_offers[index].get("sold", false)), "该格已售出", "")

	var again = service.buy_offer(index)
	_check(not again.get("ok", false), "同一格不能重复购买", str(again.get("reason", "")))


func _test_sell_price(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var card = service.hand_cards()[0]

	card.hp = card.max_hp
	_check(service.card_sell_price(card) == 5, "满血白卡卖 5", str(service.card_sell_price(card)))
	card.hp = card.max_hp * 0.5
	_check(service.card_sell_price(card) == 3, "半血白卡卖 3", str(service.card_sell_price(card)))
	card.hp = 0.0
	_check(service.card_sell_price(card) == 1, "零血白卡卖 1", str(service.card_sell_price(card)))

	card.hp = card.max_hp
	var gold_before: int = service.state.gold
	var hand_before: int = service.state.hand.size()
	var result = service.sell_card(card.uid)
	_check(result.get("ok", false), "出售手牌成功", str(result))
	_check(service.state.gold == gold_before + 5, "出售获得 5 金", str(service.state.gold))
	_check(service.state.hand.size() == hand_before - 1, "手牌减少 1", str(service.state.hand.size()))


func _test_refresh(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.ensure_shop()
	var gold_before: int = service.state.gold
	var version_before: int = service.state.shop_version

	var free = service.refresh_shop()
	_check(free.get("ok", false) and free.get("free", false), "第一次刷新免费", str(free))
	_check(service.state.free_rerolls == 0, "免费次数用掉", str(service.state.free_rerolls))
	_check(service.state.gold == gold_before, "免费刷新不扣金币", str(service.state.gold))
	_check(service.state.shop_version > version_before, "免费刷新重新生成", str(service.state.shop_version))

	var paid1 = service.refresh_shop()
	_check(paid1.get("ok", false) and int(paid1.get("cost", 0)) == 5, "第二次刷新 5 金", str(paid1))
	_check(service.state.gold == gold_before - 5, "扣 5 金", str(service.state.gold))

	var paid2 = service.refresh_shop()
	_check(paid2.get("ok", false) and int(paid2.get("cost", 0)) == 10, "第三次刷新 10 金", str(paid2))
	_check(service.state.gold == gold_before - 15, "累计扣 15 金", str(service.state.gold))


func _test_items(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.ensure_shop()
	service.state.gold = 1000

	var index := _first_offer_index(service, "item")
	var offer: Dictionary = service.state.shop_offers[index]
	var item_id := str(offer.get("defId"))
	var price := int(offer.get("price"))
	var item_def = db.items.get(StringName(item_id), null)
	_check(item_def != null, "道具定义存在", item_id)

	var cards_before: int = service.state.cards.size()
	var buy = service.buy_offer(index)
	_check(buy.get("ok", false), "购买道具成功", str(buy))
	_check(service.state.cards.size() == cards_before + 3, "道具购买 3 张进牌组", str(service.state.cards.size()))
	_check(service.state.gold == 1000 - price, "道具扣金币", str(service.state.gold))

	var item_cards: Array = []
	for uid in service.state.deck:
		var card = service.state.cards[uid]
		if card.def_id == StringName(item_id) and card.kind == &"item":
			item_cards.append(uid)
	_check(item_cards.size() == 3, "牌组里有 3 张道具卡", str(item_cards.size()))

	var sell_deck = service.sell_card(item_cards[0])
	_check(not sell_deck.get("ok", false), "刚买的道具在牌组，不能直接卖", str(sell_deck.get("reason", "")))

	var hand_uid: int = service.add_card_to_hand(StringName(item_id))
	var sell_price: int = service.card_sell_price(service.card(hand_uid))
	_check(sell_price == int(round(float(item_def.price) * 0.5)), "道具卡售价 50%", str(sell_price))
	var gold_before: int = service.state.gold
	var sell = service.sell_card(hand_uid)
	_check(sell.get("ok", false), "手牌道具可出售", str(sell))
	_check(service.state.gold == gold_before + sell_price, "出售返还正确", str(service.state.gold))


func _test_insufficient_and_closed(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.ensure_shop()
	service.state.gold = 0
	var result = service.buy_offer(_first_offer_index(service, "card"))
	_check(not result.get("ok", false), "金币不足不能购买", str(result.get("reason", "")))

	service.state.battle_index = 3
	_check(not service.shop_available(), "第 3 场不开放商店", "")
	_check(not service.ensure_shop(), "关闭场次 ensure_shop=false", "")


func _first_offer_index(service, kind: String) -> int:
	for index in range(service.state.shop_offers.size()):
		if str(service.state.shop_offers[index].get("kind")) == kind:
			return index
	return 0


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
