extends SceneTree

const ContentDBScript = preload("res://content/content_db.gd")
const ContentValidatorScript = preload("res://content/content_validator.gd")
const RunServiceScript = preload("res://domain/run/run_service.gd")
const BattleSimScript = preload("res://domain/battle/battle_sim.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	var db := ContentDBScript.new()
	db.load_campaign("res://content/campaigns/choice_trial.json")
	var validation := ContentValidatorScript.new().validate(db)
	_check(validation.errors.is_empty(), "选择试验配置通过校验")
	_test_interrupted_fill(db)
	_test_other_obtain_flows(db)
	_test_battle_gate(db)
	_test_no_target(db)
	print("RESULT: %d passed, %d failed" % [passed, failed])
	quit(int(failed != 0))


func _test_interrupted_fill(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	run.end_preparation()
	var survivor := run.add_card_to_hand(&"B17")
	_force_draw(run, &"B09")
	run._begin_battle_preparation()
	var request := run.pending_choice()
	_check(not request.is_empty() and run.state.hand.size() == 2 and run.state.pacts.get("A08", 0) == 0, "B09 入手后当场暂停补牌和准备开始")
	if request.is_empty():
		return
	var target := _option_for(run, request, &"B32")
	_check(target != 0 and not run.resolve_choice(request.id, survivor).ok and run.state.purged_cards == 0, "手牌不能作为剔除目标")
	_check(not run.draw_one().ok and not run.deploy(survivor, Vector2i(5, 5)).ok and not run.advance_node().ok, "选牌期间不能继续抽牌、部署和推进节点")
	var result := run.resolve_choice(request.id, target)
	_check(result.ok and run.state.pacts.get("A05", 0) == 3 and run.state.pacts.get("A01", 0) == 0, "B09 白卡材料只给目标所属盟约三层")
	_check(run.card(target) == null and run.state.purged_cards == 1 and run.state.hand.size() == 4 and run.state.pacts.get("A08", 0) == 10, "确认后继续补满，并只结算一次准备开始")
	_check(not run.resolve_choice(request.id, target).ok and run.invariants().ok, "旧选择无法重复提交，牌区一致")


func _test_other_obtain_flows(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	var source := run.add_card_to_hand(&"B18")
	_force_draw(run, &"B09")
	run.deploy(source, Vector2i(5, 8))
	var request := run.pending_choice()
	_check(not request.is_empty(), "部署过牌抽到 B09 也暂停")
	if request.is_empty():
		return
	var target := _option_for(run, request, &"B24")
	_check(run.resolve_choice(request.id, target).ok and run.card(target) == null and run.state.pacts.is_empty(), "无盟约人物可以剔除，只计张数")

	var first: int = run.state.hand.back()
	var second := run.add_card_to_hand(&"B09")
	var third := run.add_card_to_hand(&"B09")
	var blue := run.add_card_to_deck(&"B18")
	var merged := run.merge([first, second, third])
	request = run.pending_choice()
	_check(merged.ok and not request.is_empty() and run.card(merged.uid).star == 2, "B09 合成产物实际回手后触发一次获得选择")
	if request.is_empty():
		return
	_check(run.resolve_choice(request.id, blue).ok and run.state.pacts.get("A05", 0) == 5, "B09 剔除蓝卡给予五层")
	var gold := run.add_card_to_deck(&"B06")
	_force_draw(run, &"B09")
	run.draw_one()
	request = run.pending_choice()
	_check(not request.is_empty() and _option_for(run, request, &"B06") == gold, "金色人物也会出现在单张剔除列表")
	if not request.is_empty():
		run.resolve_choice(request.id, gold)
	_check(run.state.pacts.get("A07", 0) == 10 and run.state.pacts.get("A08", 0) == 10 and run.card(gold) == null, "B09 按金卡给两个盟约各十层，只剔除选中的实例")


func _test_battle_gate(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	var deployed := run.add_card_to_hand(&"B01")
	run.deploy(deployed, Vector2i(5, 5))
	run.add_card_to_hand(&"B01")
	var first := run.add_card_to_deck(&"B25")
	var merged := run.add_card_to_deck(&"B25")
	run.card(merged).star = 2
	var spare := run.add_card_to_deck(&"B25")
	run.state.preferred_draw_uid = merged

	_check(run.trigger_before_battle_choice() and run.has_pending_choice()
		and run.state.metrics.battleStartedAt == 0.0,
		"杜槐在准备阶段触发后立刻弹出剔除选择")
	_check(run.build_battle_loadout() == null and run.state.metrics.battleStartedAt == 0.0,
		"杜槐剔除选择完成前不给战斗输入也不计时")
	var request := run.pending_choice()
	if request.is_empty():
		return
	_check(run.build_battle_loadout() == null and run.pending_choice().id == request.id, "重复点开战不追加选择")
	_check(request.options.any(func(option): return option.value == first and "一星" in option.text)
		and request.options.any(func(option): return option.value == merged and "二星" in option.text),
		"同名一星和二星分别作为独立候选")
	var result := run.resolve_choice(request.id, merged)
	_check(result.ok and result.purged == 1 and run.state.pacts.get("A01", 0) == 6, "杜槐只剔除选中的二星一张，按该张结算献祭")
	_check(run.card(first) != null and run.card(merged) == null and run.card(spare) != null and run.state.preferred_draw_uid == 0
		and run.hand_cards().any(func(card): return card.def_id == &"B25"), "保留同名牌组和手牌，清除被剔除的指定抽牌")

	var second := run.pending_choice()
	_check(not second.is_empty() and second.id != request.id and run.build_battle_loadout() == null
		and not second.options.any(func(option): return option.value == merged), "多张杜槐依序选择，下一张读取剩余牌组")
	if second.is_empty():
		return
	_check(run.resolve_choice(second.id, first).ok and run.card(first) == null and run.card(spare) != null
		and run.state.pacts.get("A01", 0) == 8 and run.state.purged_cards == 2, "选一星也只剔除选中的一张")
	var loadout = run.build_battle_loadout()
	var sim := BattleSimScript.new()
	_check(loadout != null and sim.setup(loadout) and sim.pacts.A01 == 8 and sim.state.director.spawned_count() == 0, "选完之后才建立战斗，携带献祭层进场")
	if loadout != null and sim.state != null:
		sim.step(1.0 / 30.0)
		_check(sim.state.director.spawned_count() == 1, "出怪从战斗第一步开始")
	_check(run.build_battle_loadout() != null and not run.has_pending_choice() and run.invariants().ok, "同一场重建不重复剔除")


func _test_no_target(db) -> void:
	var run := RunServiceScript.new()
	run.setup_demo(db)
	run.draw_to(9)
	var empty_target := run.add_card_to_deck(&"ITEM_HEAL")
	_force_draw(run, &"B09")
	_check(run.draw_one().ok and not run.has_pending_choice(), "B09 牌组只有道具时自动跳过")
	run.add_card_to_hand(&"B01")
	_check(run.build_battle_loadout() != null and run.card(empty_target) != null, "B01 无人物目标时直接开战，保留道具")


func _force_draw(run, card_id: StringName) -> void:
	run.state.preferred_draw_uid = run.add_card_to_deck(card_id)


func _option_for(run, request: Dictionary, card_id: StringName) -> int:
	for option in request.options:
		if run.card(option.value).def_id == card_id:
			return int(option.value)
	return 0


func _check(condition: bool, message: String) -> void:
	print("PASS  " if condition else "FAIL  ", message)
	if condition:
		passed += 1
	else:
		failed += 1
