extends SceneTree

## M7 headless 测试：准备开始/出售/战后触发、A03 推进与成员额外、战斗回写。
##   godot --headless --path yongchang-killer --script res://tests/run_pact_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")
const Geometry = preload("res://domain/battle/geometry.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M7 pact tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_round_start(db)
	_test_a03_pulse(db)
	_test_member_extra(db)
	_test_sell(db)
	_test_post_battle(db)
	_test_battle_delta(db)
	_test_persistence(db)
	var formal := ContentDB.new()
	formal.load_campaign("res://tests/fixtures/campaign_preview_balance.json")
	_test_b03_post_battle(formal)
	_test_b07_post_battle(formal)
	_test_sourced_stacks(formal)
	_test_b27_battle_start(formal)
	_test_b13_post_battle(formal)
	_test_b31_sell_health(formal)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_b03_post_battle(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var guard := run.add_card_to_hand(&"B03")
	var front := run.add_card_to_hand(&"B14")
	var behind := run.add_card_to_hand(&"B06")
	run.deploy(guard, Vector2i(8, 8))
	run.deploy(front, Vector2i(9, 8))
	run.deploy(behind, Vector2i(7, 8))
	run.state.pacts = {"A03": 19}
	run.apply_battle_report(_win_report(run))
	var parts: Array = run.state.pact_log.filter(func(row): return row.source == "B03")
	_check(run.state.pacts == {"A03": 39} and parts.size() == 2 and parts.all(func(row): return row.amount == 10), "B03 只为自身与身前相邻人物战后叠层，共享层数加两份并锁定额外值", "")

	var lost := RunService.new()
	lost.setup_demo(db)
	lost.deploy(lost.add_card_to_hand(&"B03"), Vector2i(8, 8))
	lost.add_card_to_hand(&"B03")
	var report := _win_report(lost)
	report.allies[0].alive = false
	lost.apply_battle_report(report)
	_check(lost.state.pacts.is_empty(), "B03 阵亡和手牌副本均不执行站场战后效果", "")


func _test_b07_post_battle(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var cell := Vector2i(9, 7)
	_check(Geometry.behind_offset(cell, db.map.cells) == Vector2i.LEFT, "永昌堡以大本营所处区域计算身后", "")
	_check(Geometry.behind_offset(Vector2i(2, 2), ["XXXXX", "XXXXX", "XXXXX", "XBXXX", "XXBXX"]) == Vector2i.DOWN, "对角线划过的大本营格平分给两个方向", "")
	run.deploy(run.add_card_to_hand(&"B07"), cell)
	run.deploy(run.add_card_to_hand(&"B14"), cell + Vector2i.LEFT)
	run.deploy(run.add_card_to_hand(&"B17"), cell + Vector2i.RIGHT)
	run.add_card_to_hand(&"B14")
	run.state.pacts = {"A03": 19}
	run.apply_battle_report(_win_report(run))
	var logs: Array = run.state.pact_log.filter(func(row): return row.source == "B07")
	_check(logs.size() == 2 and logs.all(func(row): return row.pact == "A03" and row.amount == 10), "B07 自己和紧邻身后的角色共享盟约也加两份，额外层快照固定", "")
	_check(run.state.pacts.A03 == 45 and run.state.next_draw_bonus == 3 and not run.state.pacts.has("A08"), "B07 先于手牌 B14 结算，身前人物不加层", "")

	var multi := RunService.new()
	multi.setup_demo(db)
	multi.deploy(multi.add_card_to_hand(&"B07"), cell)
	multi.deploy(multi.add_card_to_hand(&"B06"), cell + Vector2i.LEFT)
	multi.state.pacts = {"A03": 39}
	multi.apply_battle_report(_win_report(multi))
	_check(multi.state.pacts.A03 == 50 and multi.state.pacts.A07 == 11 and multi.state.pacts.A08 == 11, "B07 给双盟约邻居的每个盟约都加层，统一使用发动前的额外值", "")

	var loss := RunService.new()
	loss.setup_demo(db)
	loss.deploy(loss.add_card_to_hand(&"B07"), cell)
	loss.deploy(loss.add_card_to_hand(&"B06"), Vector2i(6, 8))
	loss.apply_battle_report(_win_report(loss))
	_check(loss.state.pacts.A03 == 10 and not loss.state.pacts.has("A07") and not loss.state.pacts.has("A08"), "没有正后方相邻人物时，B07 只处理自身盟约", "")

	var defeated := RunService.new()
	defeated.setup_demo(db)
	defeated.deploy(defeated.add_card_to_hand(&"B07"), cell)
	defeated.add_card_to_hand(&"B07")
	var report := _win_report(defeated)
	report.allies[0].alive = false
	defeated.apply_battle_report(report)
	_check(defeated.state.pacts.is_empty(), "战斗胜利时 B07 阵亡和手牌副本均不触发叠层", "")


func _test_b13_post_battle(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var deployed := run.add_card_to_hand(&"B13")
	run.deploy(deployed, Vector2i(5, 8))
	run.add_card_to_hand(&"B13")
	run.state.pacts = {"A03": 20, "A05": 30, "A06": 30, "A08": 0}
	run.apply_battle_report(_win_report(run))
	var first: int = run.state.pacts["A05"]
	var second: int = run.state.pacts["A06"]
	_check(first + second == 82 and maxi(first, second) == 52 and run.state.pacts.A08 == 0, "B13手牌与场上各触发一次，并列最高只选一个，包含回合成员加成", "")

	var closed := RunService.new()
	closed.setup_demo(db)
	closed.add_card_to_hand(&"B13")
	closed.apply_battle_report(_win_report(closed))
	_check(closed.state.pacts.is_empty(), "B13 不开启零层盟约", "")


func _test_b31_sell_health(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var defender: int = run.state.hand[0]
	run.deploy(defender, Vector2i(5, 8))
	var card = run.card(defender)
	card.hp = 20.0
	var sale := run.add_card_to_hand(&"B31")
	_check(run.sell_card(sale).ok and run.state.pacts.A08 == 5 and card.hp == 22.0 and card.max_hp == 42.0, "B31 出售后立即上调场上生命上限，保留已损生命", "")
	var sim := BattleSim.new()
	sim.setup(run.build_battle_loadout())
	var unit = sim.state.get_unit(1)
	_check(unit.hp == 22.0 and unit.max_hp == 42.0, "进入战斗后永久生命加成不会重复累加", "")


func _test_sourced_stacks(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	run.deploy(run.add_card_to_hand(&"B12"), Vector2i(5, 8))
	run.deploy(run.add_card_to_hand(&"B12"), Vector2i(6, 8))
	run.deploy(run.state.hand[0], Vector2i(7, 8))
	run.state.pacts = {"A02": 10, "A08": 10, "A05": 0}
	var sim := BattleSim.new()
	if not sim.setup(run.build_battle_loadout()):
		_check(false, "B12 加载进入战斗", str(sim.errors))
		return
	sim.step(1.0 / 30.0)
	var first = sim.state.get_unit(1)
	var second = sim.state.get_unit(2)
	var nonmember = sim.state.get_unit(3)
	_check(is_equal_approx(sim.effective_atk(first), first.base_atk * 1.3) and is_equal_approx(sim.effective_atk(nonmember), nonmember.base_atk * 1.1), "杀人书攻强：成员每层 3%，其余 1%", "")
	_check(is_equal_approx(sim.effective_interval(first), first.base_interval / 1.3), "杀人书攻速同一倍率，按比例调整间隔", "")

	sim._start_active_skill(first)
	sim.state.time += 1.0
	sim._start_active_skill(second)
	_check(sim.effective_pact_stacks("A02") == 50 and sim.effective_pact_stacks("A05") == 0 and is_equal_approx(nonmember.max_hp, nonmember.base_max_hp * 1.5), "两个 B12 独立叠加，零层不被开启", "")
	sim.add_pact_stacks("A05", 1)
	_check(sim.effective_pact_stacks("A05") == 1, "技能期间新开启的盟约不补临时层", "")
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	second.target_uid = enemy.uid
	second.attack_progress = 1.0
	var old_hp: float = enemy.hp
	sim._attack(0.0)
	_check(enemy.hp == old_hp and second.attack_progress == 1.0, "B12 开技能期间停止普攻", "")
	sim._apply_damage(nonmember, enemy, 10000.0)
	var report := sim.build_report()
	_check(sim.effective_pact_stacks("A02") == 52 and report.pacts.A02 == 12 and report.pacts.A08 == 12, "多个 B12 只承接一次击杀，报告只保存永久层", "")
	_check(is_equal_approx(report.allies[2].max_hp, nonmember.base_max_hp * 1.12), "战后恢复携带上限，剥离临时生命层", "")

	sim.state.time = first.skill_until
	sim._update_energy(0.0)
	_check(sim.effective_pact_stacks("A02") == 32, "首个 B12 到期只移除自己的临时份额", "")
	sim._apply_damage(null, second, 10000.0)
	_check(sim.effective_pact_stacks("A02") == 12 and sim.effective_pact_stacks("A08") == 12, "技能来源阵亡，撤掉它的临时层并保留永久层", "")
	var report_after := sim.build_report()
	report_after["result"] = "win"
	run.apply_battle_report(report_after)
	_check(run.state.pacts.A02 == 12 and run.state.pacts.A08 == 12 and run.state.pacts.A05 == 1, "战斗产生的永久层正确写回本局", "")


func _test_b27_battle_start(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	run.deploy(run.add_card_to_hand(&"B27"), Vector2i(5, 8))
	run.add_card_to_hand(&"B27")
	run.add_card_to_deck(&"B27")
	var sim := BattleSim.new()
	if not sim.setup(run.build_battle_loadout()):
		_check(false, "B27 加载进入战斗", str(sim.errors))
		return
	_check(sim.effective_pact_stacks("A07") == 6 and run.state.pacts.get("A07", 0) == 0, "B27 开战只读取手牌和场上，准备阶段不提前加层", "")
	sim.step(1.0 / 30.0)
	var unit = sim.state.get_unit(1)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	unit.hp = 10.0
	sim._gain_energy(unit, 8.0)
	var hp_before: float = enemy.hp
	sim._perform_attack(unit, enemy)
	_check(is_equal_approx(enemy.hp, hp_before - 15.0) and unit.hp == 14.0 and unit.energy == 0.0, "B27 强化普攻造成 150% 伤害并恢复自身 10% 最大生命", "")


func _test_round_start(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.add_card_to_hand(&"B18")
	service.prepare_start_effects()
	_check(int(service.state.pacts.get("A05", 0)) == 10, "B18 准备开始 A05+10", str(service.state.pacts.get("A05", 0)))

	var service2 = RunService.new()
	service2.setup_demo(db)
	service2.add_card_to_hand(&"B17")
	service2.prepare_start_effects()
	_check(int(service2.state.pacts.get("A08", 0)) == 10, "B17 准备开始 A08+10", str(service2.state.pacts.get("A08", 0)))


func _test_a03_pulse(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.pacts = {"A03": 20, "A05": 1, "A06": 1, "A08": 0}
	service.prepare_start_effects()
	_check(int(service.state.pacts.get("A05", 0)) == 5, "A03 20 层给 A05 +4", str(service.state.pacts.get("A05", 0)))
	_check(int(service.state.pacts.get("A06", 0)) == 5, "A03 20 层给 A06 +4", str(service.state.pacts.get("A06", 0)))
	_check(int(service.state.pacts.get("A08", 0)) == 0, "A03 不给 0 层盟约开启", str(service.state.pacts.get("A08", 0)))
	_check(int(service.state.pacts.get("A03", 0)) == 20, "A03 不给自己加层", str(service.state.pacts.get("A03", 0)))


func _test_member_extra(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.pacts["A03"] = 20
	service.add_card_to_hand(&"B14")
	service.apply_battle_report(_win_report(service))
	_check(int(service.state.pacts.get("A03", 0)) == 26, "B14 战后 A03+5，成员额外+1", str(service.state.pacts.get("A03", 0)))
	_check(service.state.next_draw_bonus == 3, "B14 下次补牌+2，使用相同的成员额外值", str(service.state.next_draw_bonus))


func _test_sell(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var uid: int = service.add_card_to_hand(&"B20")
	var deck_before: int = service.state.deck.size()
	var result = service.sell_card(uid)
	_check(result.get("ok", false), "出售 B20 成功", str(result))
	_check(int(service.state.pacts.get("A06", 0)) == 10, "B20 出售 A06+10", str(service.state.pacts.get("A06", 0)))
	_check(service.state.deck.size() == deck_before - 1, "B20 出售后抽一张", str(service.state.deck.size()))


func _test_post_battle(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.add_card_to_hand(&"B28")
	service.apply_battle_report(_win_report(service))
	_check(int(service.state.pacts.get("A06", 0)) == 3, "B28 手牌战后 A06+3", str(service.state.pacts.get("A06", 0)))


func _test_battle_delta(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.pacts["A05"] = 10
	service.apply_battle_report(_win_report(service, {"A05": 15}, {"A05": 10}))
	_check(int(service.state.pacts.get("A05", 0)) == 15, "战斗内 A05 +5 回写", str(service.state.pacts.get("A05", 0)))


func _test_persistence(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.add_card_to_hand(&"B18")
	service.prepare_start_effects()
	var before := int(service.state.pacts.get("A05", 0))
	service.end_preparation()
	_check(before == 10, "B18 给出 A05 10 层", str(before))
	_check(int(service.state.pacts.get("A05", 0)) == 10, "洗牌后盟约层数保留", str(service.state.pacts.get("A05", 0)))


func _win_report(service, pacts: Dictionary = {}, initial: Dictionary = {}) -> Dictionary:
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
		"pacts": pacts,
		"initial_pacts": initial,
	}


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
