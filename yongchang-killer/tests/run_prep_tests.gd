extends SceneTree

## M3 headless 测试：
##   godot --headless --path yongchang-killer --script res://tests/run_prep_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const ContentValidator = preload("res://content/content_validator.gd")
const RunService = preload("res://domain/run/run_service.gd")

var _passed := 0
var _failed := 0


func _test_initial_pick(db) -> void:
	var service = RunService.new()
	# 将白卡权重设为 100，固定走蓝卡保底分支。
	var row: Dictionary = db.raw_design["economy"]["qualityWeights"][0]
	var original := row.duplicate()
	row["white"] = 100
	row["blue"] = 0
	var offers: Array = service.setup_initial_pick(db, 7, 1.0)
	row.merge(original, true)
	var blues := 0
	var unique := {}
	for id in offers:
		unique[id] = true
		if db.cards[StringName(id)].quality_id == &"blue":
			blues += 1
	_check(offers.size() == 6 and unique.size() == 6 and blues == 1, "初选六张不重名，纯白权重下仍保底一蓝", str(offers))
	if offers.size() != 6:
		return
	var picks: Array = offers.filter(func(id): return db.cards[StringName(id)].quality_id == &"white").slice(0, 3)
	_check(not service.confirm_initial_pick([offers[0], offers[0], offers[1]]).ok and service.state.cards.is_empty(), "重复选择不会发牌", "")
	_check(not service.confirm_initial_pick([offers[0], offers[1], "B06"]).ok and service.state.cards.is_empty(), "非候选人物不能入选", "")
	_check(service.confirm_initial_pick(picks).ok, "三个白卡候选也能开局", str(picks))
	_check(service.state.hand.size() == 4 and service.state.battle_index == 1, "首战按关卡配置补四张", "")
	_check(service.state.metrics.get("starterPicks", []).size() == 3, "报告记录初选人物", "")
	_check(not service.confirm_initial_pick(picks).ok and service.invariants().ok, "初选只结算一次", "")


func _test_obtain_and_deploy_triggers(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var forced_uid: int = service.add_card_to_deck(&"B29")
	# 留一张可抽卡以验证部署触发后的真实抽取。
	for uid in service.state.deck.duplicate():
		if uid != forced_uid:
			service.state.deck.erase(uid)
			service.state.cards.erase(uid)
	var b18_uid: int = service.add_card_to_hand(&"B18")
	var cells: Array = service.valid_deploy_cells(service.card(b18_uid))
	_check(not cells.is_empty() and service.deploy(b18_uid, cells[0]).ok, "B18 正常部署", "")
	_check(service.state.hand.has(forced_uid) and service.state.deck.size() == 1, "部署抽到 B29，立即复制一张进牌组", "")
	_check(int(service.state.pacts.get("A05", 0)) == 0, "部署过牌不重复触发准备开始", "")
	var other := [forced_uid, service.add_card_to_hand(&"B29"), service.add_card_to_hand(&"B29")]
	var merged: Dictionary = service.merge(other)
	_check(merged.ok and service.state.deck.size() == 2, "合成 B29 入手后额外复制一次", "")
	if merged.ok:
		var copy = service.card(service.state.deck.back())
		_check(copy.star == 2 and service.card_sell_price(copy) == 1, "B29 复制保留二星和固定售价", "")
	_check(service.invariants().ok, "获得与复制后区域一致", "")


func _test_initial_pick_b29_copy(db) -> void:
	var service = RunService.new()
	var picks: Array = []
	for seed_value in range(1, 100):
		var offers: Array = service.setup_initial_pick(db, seed_value)
		if offers.has("B29"):
			picks = ["B29"]
			for id in offers:
				if id != "B29" and picks.size() < RunService.STARTER_PICK_COUNT:
					picks.append(id)
			break
	_check(picks.size() == 3, "可找到包含照影·杜槐的初始候选", str(picks))
	if picks.size() != 3:
		return
	_check(service.confirm_initial_pick(picks).ok, "照影·杜槐初始选卡完成", "")
	var b29_count := 0
	for uid in service.state.cards:
		if service.card(uid).def_id == &"B29":
			b29_count += 1
	_check(b29_count == 3, "首轮开局不会触发照影·杜槐的入手指复制", str(b29_count))
	_check(service.state.deck.size() + service.state.hand.size() == 9, "首轮牌组与手牌合计保持九张", str(service.state.deck.size() + service.state.hand.size()))
	_check(service.invariants().ok, "首轮照影·杜槐的牌组区域一致", _join(service.invariants().errors))


func _initialize() -> void:
	print("== M3 preparation tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_opening(db)
	_test_deploy_withdraw_merge(db)
	_test_mixed_zone_merge(db)
	_test_wang_de_field_merge(db)
	_test_additional_merge(db)
	_test_merge_discount_expires(db)
	_test_terrain(db)
	_test_blockers_on_ground()
	_test_invalid_deploy(db)
	_test_freeze_and_wash(db)
	_test_items_as_cards(db)
	_test_hand_full(db)
	_test_initial_pick(db)
	_test_initial_pick_b29_copy(db)
	_test_obtain_and_deploy_triggers(db)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_opening(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_check(service.state.cards.size() == 9, "开局 9 张牌", str(service.state.cards.size()))
	_check(service.state.deck.size() == 5, "牌组 5", str(service.state.deck.size()))
	_check(service.state.hand.size() == 4, "手牌 4", str(service.state.hand.size()))
	_check(service.state.action_points == 8, "行动点 8", str(service.state.action_points))
	_check(_uids(service, &"B25", &"hand").size() == 3, "手牌 3 张 B25（地面）", "")
	_check(_uids(service, &"B24", &"hand").size() == 1, "手牌 1 张 B24（地面）", "")
	_check(service.invariants().ok, "开局不变量通过", _join(service.invariants().errors))


func _test_deploy_withdraw_merge(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var cell := Vector2i(5, 8)
	var b25_uids := _uids(service, &"B25", &"hand")
	var b24_uids := _uids(service, &"B24", &"hand")

	var result = service.deploy(b25_uids[0], cell)
	_check(result.ok, "部署 B25 成功", str(result))
	_check(service.state.action_points == 6, "白卡部署消耗 2 行动点", str(service.state.action_points))
	_check(service.state.hand.size() == 3 and service.state.field.size() == 1, "手牌-1 场上+1", "")
	_check(service.capacity_used() == 1, "白卡占 1 部署位", str(service.capacity_used()))

	result = service.withdraw(b25_uids[0])
	_check(result.ok and service.state.action_points == 6, "撤离 0 行动点并回手", str(service.state.action_points))
	_check(service.state.hand.size() == 4 and service.state.field.is_empty(), "撤离后回手", "")

	result = service.deploy(b25_uids[0], cell)
	_check(result.ok and service.state.action_points == 4, "重新部署再扣 2 点", str(service.state.action_points))
	service.withdraw(b25_uids[0])

	var merged = service.auto_merge()
	_check(merged.ok, "自动合成 B25", str(merged))
	if merged.ok:
		var card = service.card(merged.uid)
		_check(card.star == 2, "合成产物二星", str(card.star))
		_check(is_equal_approx(card.hp, 56.0), "产物按二星上限满血", str(card.hp))
		_check(card.has_flag("free_deploy"), "产物带一次免费部署", "")
		_check(service.state.action_points == 3, "白卡合成消耗 1 行动点", str(service.state.action_points))

		result = service.deploy(merged.uid, cell)
		_check(result.ok and service.state.action_points == 3, "首次部署白卡 0 点", str(service.state.action_points))
		service.withdraw(merged.uid)
		result = service.deploy(merged.uid, cell)
		_check(result.ok and service.state.action_points == 1, "优惠用掉后恢复 2 点", str(service.state.action_points))

	_check(b24_uids.size() == 1, "手牌保留 1 张 B24", str(b24_uids.size()))
	_check(service.invariants().ok, "操作后不变量通过", _join(service.invariants().errors))


func _test_wang_de_field_merge(db) -> void:
	var full_db = ContentDB.new()
	full_db.load_all()
	full_db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	var service = RunService.new()
	service.setup_demo(full_db)
	var materials: Array = []
	for index in 3:
		var uid: int = service.add_card_to_hand(&"B12")
		service.state.hand.erase(uid)
		var card = service.card(uid)
		card.zone = &"field"
		card.cell = Vector2i(5 + index, 8)
		service.state.field[card.cell] = uid
		materials.append(uid)
	service.state.action_points = 0
	var blocked: Dictionary = service.auto_merge(materials[0])
	_check(not blocked.ok and str(blocked.reason).contains("行动点不足"), "三张场上摄魂王德零行动点时说明原因", str(blocked))
	_check(materials.all(func(uid): return service.card(uid) != null), "失败保留三张摄魂王德", "")
	service.state.action_points = full_db.cards[&"B12"].merge_cost
	var result: Dictionary = service.auto_merge(materials[0])
	_check(result.ok and service.card(result.uid).star == 2, "三张场上摄魂王德可合成二星", str(result))


func _test_mixed_zone_merge(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var materials := _uids(service, &"B25", &"hand")
	var cell := Vector2i(5, 8)
	service.deploy(materials[0], cell)
	var ap: int = service.state.action_points
	var invalid: Dictionary = service.merge([materials[0], materials[0], materials[1]])
	_check(not invalid.ok and service.state.action_points == ap and service.state.field.has(cell), "重复材料不会扣行动点或撤下单位", "")
	var outcome: Dictionary = service.auto_merge()
	_check(outcome.ok, "场上一张和手牌两张可直接合成", str(outcome))
	if outcome.ok:
		var upgraded = service.card(outcome.uid)
		_check(upgraded.zone == &"hand" and upgraded.star == 2, "二星产物进入手牌", "")
		_check(not service.state.field.has(cell) and service.capacity_used() == 0, "合成释放场上格子和部署位", "")
		_check(materials.all(func(uid): return service.card(uid) == null), "三张原材料仅消耗一次", "")
	_check(service.invariants().ok, "联合合成后牌区一致", "")

	var pair = RunService.new()
	pair.setup_demo(db)
	var archer: int = _uids(pair, &"B24", &"hand")[0]
	var high_cell := Vector2i(5, 8)
	pair.deploy(archer, high_cell)
	_check(not pair.auto_merge(archer).ok and pair.state.field.has(high_cell), "选中材料只合成同名，牌组卡不参与", "")
	pair.add_card_to_hand(&"B24")
	var pair_result: Dictionary = pair.auto_merge(archer)
	_check(pair_result.ok and not pair.state.field.has(high_cell) and pair.card(pair_result.uid).star == 2, "B24 两张可跨场上和手牌合成", "")


func _test_additional_merge(db) -> void:
	var settings: Dictionary = db.baseline_run()
	var original = settings.get("additionalMergeEnabled", false)
	settings["additionalMergeEnabled"] = true
	var service := RunService.new()
	service.setup_demo(db)
	settings["additionalMergeEnabled"] = original

	var first := int(service.state.hand.back())
	var second := service.add_card_to_hand(&"B24")
	var deck_before: int = service.state.deck.size()
	var result := service.merge([first, second])
	_check(result.ok and service.state.deck.size() == deck_before + 2, "开局启用追加后首次合成返还两张普通一星", "")
	if not result.ok:
		return
	var card = service.card(result.uid)
	card.price_override = 7
	var high_cell := Vector2i(5, 8)
	service.deploy(card.uid, high_cell)
	var hp_before: float = card.max_hp
	var material: int = service.state.deck.back()
	service.state.preferred_draw_uid = material
	service.draw_one()
	_check(not service.auto_merge(card.uid).ok and card.zone == &"field", "B24 追加合成也需要两张一星，牌组不能充当材料", "")
	var second_material := service.add_card_to_hand(&"B24")
	result = service.auto_merge(card.uid)
	_check(result.ok and result.uid == card.uid and card.star == 2 and card.upgrades == 1, "追加合成保留原二星卡实例", "")
	_check(card.zone == &"hand" and not service.state.field.has(high_cell) and service.card(material) == null and service.card(second_material) == null, "手牌和场上的追加材料正确结算", "")
	_check(is_equal_approx(card.hp, hp_before * 1.2) and card.hp == card.max_hp and service.card_sell_price(card) == 7, "追加合成乘 120%、恢复满血并保留特殊定价", "")
	var returned = service.card(service.state.deck.back())
	_check(returned.star == 1 and returned.upgrades == 0 and returned.price_override == -1, "返还材料使用一星初始属性和售价", "")

	service.add_card_to_hand(&"B24")
	service.add_card_to_hand(&"B24")
	result = service.auto_merge(card.uid)
	service.deploy(card.uid, high_cell)
	var loadout = service.build_battle_loadout()
	var def = service.def_of(card)
	_check(result.ok and card.upgrades == 2 and is_equal_approx(card.hp, hp_before * 1.44) and is_equal_approx(loadout.allies[0].atk, def.atk2 * 1.44), "追加可重复，生命与实际战斗攻击不逐次取整", "")
	_check(service.invariants().ok, "追加后每份卡仍在唯一牌区", "")


func _test_merge_discount_expires(db) -> void:
	var service := RunService.new()
	service.setup_demo(db)
	var deck_before: int = service.state.deck.size()
	var outcome := service.auto_merge()
	_check(outcome.ok and service.state.deck.size() == deck_before, "默认合成无额外返还", "")
	if not outcome.ok:
		return
	var card = service.card(outcome.uid)
	service.toggle_freeze(card.uid)
	service.end_preparation()
	_check(card.zone == &"hand" and card.is_frozen() and service.deploy_cost(card, service.def_of(card)) == 2, "冻结跨关保留，合成部署优惠到期", "")

	var gold := service.add_card_to_hand(&"B06")
	var another := service.add_card_to_hand(&"B06")
	service.deploy(gold, Vector2i(5, 8))
	var ap: int = service.state.action_points
	_check(not service.deploy(another, Vector2i(6, 8)).ok and service.state.action_points == ap and service.capacity_used() == 2, "第二张同名金卡部署失败，不消耗行动点", "")


func _test_terrain(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var b25_uid: int = _uids(service, &"B25", &"hand")[0]

	var result = service.deploy(b25_uid, Vector2i(5, 8))
	_check(result.ok, "地面卡可放地面 D", str(result))
	service.withdraw(b25_uid)
	result = service.deploy(b25_uid, Vector2i(5, 4))
	_check(not result.ok, "地面卡不能放高台 G", str(result.get("reason", "")))

	var b17_uid: int = service.add_card_to_hand(&"B28")
	result = service.deploy(b17_uid, Vector2i(5, 4))
	_check(result.ok, "高台卡可放高台 G", str(result))
	service.withdraw(b17_uid)
	result = service.deploy(b17_uid, Vector2i(5, 8))
	_check(not result.ok, "高台卡不能放地面 D", str(result.get("reason", "")))

	var high_cells: Array = service.valid_deploy_cells(service.card(b17_uid))
	var rows: Array = service.state.map["cells"]
	var all_high := true
	for cell in high_cells:
		if str(rows[cell.y]).substr(cell.x, 1) != "G":
			all_high = false
	_check(high_cells.size() > 0 and all_high, "高台卡的高亮格全为 G", str(high_cells.size()))


func _test_blockers_on_ground() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	var run := RunService.new()
	run.setup_demo(db)
	var liaoyuan := run.add_card_to_hand(&"B11")
	var boming := run.add_card_to_hand(&"B23")
	var platform := Vector2i(9, 7)
	_check(not run.deploy(liaoyuan, platform).ok and run.deploy(liaoyuan, Vector2i(6, 8)).ok, "B11 在试玩落点的地面格可部署，拒绝高台", "")
	_check(not run.deploy(boming, platform).ok and run.deploy(boming, Vector2i(9, 8)).ok, "B23 改为地面部署，拒绝旧高台落点", "")
	var skill_blocker = db.cards[&"B24"]
	skill_blocker.terrain = &"high"
	skill_blocker.skill["blockBonus"] = 1
	var b24: int = _uids(run, &"B24", &"hand")[0]
	_check(run.terrain_of(run.card(b24)) == &"ground" and not run.deploy(b24, platform).ok, "只有技能提供阻挡的人物也按地面判定", "")
	var report := ContentValidator.new().validate(db)
	_check(report.errors.has("B24: 有阻挡能力的人物须使用地面地形"), "内容校验报告高台人物的阻挡配置冲突", str(report.errors))


func _test_invalid_deploy(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var uid: int = service.state.hand[0]

	var result = service.deploy(uid, Vector2i(0, 0))
	_check(not result.ok, "道路/墙格不可部署", str(result.get("reason", "")))

	var cell := Vector2i(5, 8)
	result = service.deploy(uid, cell)
	_check(result.ok, "第一次部署成功", str(result))
	var second: int = service.state.hand[0]
	result = service.deploy(second, cell)
	_check(not result.ok, "同一格不能重复部署", str(result.get("reason", "")))

	service.state.action_points = 0
	var third: int = service.state.hand[0]
	result = service.deploy(third, Vector2i(6, 8))
	_check(not result.ok, "行动点不足不能部署", str(result.get("reason", "")))


func _test_freeze_and_wash(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var b24_uid: int = _uids(service, &"B24", &"hand")[0]

	var result = service.toggle_freeze(b24_uid)
	_check(result.ok and service.frozen_count() == 1, "冻结一张手牌", str(service.frozen_count()))
	service.draw_one()
	var before_hand: int = service.state.hand.size()
	var end = service.end_preparation()
	_check(end.get("washed", -1) == before_hand - 1, "未冻结手牌洗回牌组", str(end))
	_check(end.get("kept", -1) == 1, "冻结手牌保留", str(end))
	_check(service.state.cards[b24_uid].zone == &"hand", "B24 仍在手牌", "")
	_check(service.state.cards[b24_uid].is_frozen(), "B24 仍为冻结", "")
	_check(service.invariants().ok, "洗牌后不变量通过", _join(service.invariants().errors))


func _test_items_as_cards(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var uid: int = service.add_card_to_hand(&"ITEM_HEAL")
	var card = service.card(uid)
	_check(card != null and card.kind == &"item", "道具是 CardInstance", str(card.kind if card != null else "null"))
	_check(service.valid_deploy_cells(card).is_empty(), "道具没有可部署格", str(service.valid_deploy_cells(card).size()))

	var deploy = service.deploy(uid, Vector2i(5, 8))
	_check(not deploy.get("ok", false), "道具不能部署", str(deploy.get("reason", "")))

	var freeze = service.toggle_freeze(uid)
	_check(freeze.get("ok", false) and card.is_frozen(), "道具可冻结", "")
	service.end_preparation()
	_check(card.zone == &"hand" and card.is_frozen(), "冻结道具跨洗牌保留", str(card.zone))

	var wash_uid: int = service.add_card_to_hand(&"ITEM_SLOW")
	service.end_preparation()
	_check(service.state.cards[wash_uid].zone == &"deck", "未冻结道具洗回牌组", str(service.state.cards[wash_uid].zone))


func _test_hand_full(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.draw_to(10)
	_check(service.state.hand.size() == 9, "补到 9 张（牌组只剩 0）", str(service.state.hand.size()))

	service.add_card_to_deck(&"B24")
	service.add_card_to_deck(&"B24")
	service.draw_one()
	_check(service.state.hand.size() == 10, "手牌补到 10", str(service.state.hand.size()))
	_check(service.state.deck.size() == 1, "牌组剩 1", str(service.state.deck.size()))
	var specified: int = service.state.deck[0]
	service.state.preferred_draw_uid = specified

	var result = service.draw_one()
	_check(not result.ok, "满手时抽牌失败", str(result.get("reason", "")))
	_check(service.state.hand.size() == 10, "满手不再增加", str(service.state.hand.size()))
	_check(service.state.deck.size() == 1, "抽到的卡回牌组", str(service.state.deck.size()))
	_check(service.state.cards[service.state.deck[0]].zone == &"deck", "回牌组的卡区域为 deck", "")
	_check(service.state.preferred_draw_uid == specified, "满手时保留事件 H 指定实例", "")
	service.deploy(_uids(service, &"B25", &"hand")[0], Vector2i(5, 8))
	_check(service.draw_one().get("uid", 0) == specified and service.state.preferred_draw_uid == 0, "腾出一格后实际抽取才消耗事件 H 指定", "")
	_check(service.invariants().ok, "满手后不变量通过", _join(service.invariants().errors))


func _uids(service, def_id: StringName, zone: StringName) -> Array:
	var out: Array = []
	var list: Array = service.state.hand if zone == &"hand" else service.state.deck
	for uid in list:
		if service.state.cards[uid].def_id == def_id:
			out.append(uid)
	return out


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
