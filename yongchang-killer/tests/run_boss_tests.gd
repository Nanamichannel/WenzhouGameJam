extends SceneTree

## M9 headless 测试：Boss 生成、半血锁血/无敌、技能冷却、清场胜负、失败优先。
##   godot --headless --path yongchang-killer --script res://tests/run_boss_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const BattleLoadout = preload("res://domain/battle/battle_loadout.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M9 boss tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_spawn(db)
	_test_phase(db)
	_test_skills(db)
	_test_clear_after_boss(db)
	_test_loss_priority(db)
	var formal := ContentDB.new()
	formal.load_campaign("res://content/campaigns/formal_preview.json")
	_test_boss_b(formal)
	_test_boss_c(formal)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_spawn(db) -> void:
	var sim = _make_boss_sim(db)
	var boss = _boss(sim)
	_check(boss != null, "Boss 已生成", "")
	if boss == null:
		return
	_check(boss.is_boss, "单位标记为 Boss", "")
	_check(is_equal_approx(boss.max_hp, float(db.bosses[&"BOSS_A"].hp)), "Boss 血量沿用已加载的定义", str(boss.max_hp))
	_check(boss.boss_skills.size() == 2, "Boss 两个技能", str(boss.boss_skills.size()))


func _test_phase(db) -> void:
	var sim = _make_boss_sim(db)
	var boss = _boss(sim)
	if boss == null:
		_check(false, "Boss 不存在", "")
		return

	boss.hp = boss.max_hp * boss.boss_half_threshold
	sim.step(1.0 / 30.0)
	_check(boss.boss_phase_triggered, "半血触发", "")
	_check(boss.boss_invuln_until > sim.state.time, "半血后无敌窗口", str(boss.boss_invuln_until))
	_check(is_equal_approx(boss.hp, boss.max_hp * boss.boss_half_threshold), "锁血在半血", str(boss.hp))

	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	sim._apply_damage(ally, boss, 100.0)
	_check(is_equal_approx(boss.hp, boss.max_hp * boss.boss_half_threshold), "无敌期间不受伤害", str(boss.hp))

	_step_for(sim, 10.5)
	_check(boss.boss_after_applied, "无敌结束后进入阶段二", "")
	_check(absf(boss.interval - 1.0) < 0.05, "攻击间隔减半", str(boss.interval))
	_check(absf(boss.move_speed - 1.0) < 0.05, "移速翻倍", str(boss.move_speed))


func _test_skills(db) -> void:
	var sim = _make_boss_sim(db)
	var boss = _boss(sim)
	if boss == null:
		_check(false, "Boss 不存在", "")
		return

	var allies: Array = []
	for uid in sim.state.ally_uids():
		var ally = sim.state.get_unit(uid)
		ally.max_hp = 1000.0
		ally.hp = 1000.0
		allies.append(ally)
	if allies.size() < 2:
		_check(false, "需要两个友方", str(allies.size()))
		return

	boss.pos = allies[0].pos
	boss.target_uid = allies[0].uid
	boss.blocked_by = 0
	_check(not sim._cast_boss_skill(boss, boss.boss_skills[1]), "没有阻挡者时不能对远处目标使用阻挡重击", "")
	boss.blocked_by = allies[0].uid
	boss.boss_cooldowns = [0.0, 0.0]
	sim._update_bosses(0.1)

	var text := ""
	for line in sim.state.boss_log:
		text += str(line) + " "
	_check(text.contains("八格范围伤害"), "范围技能释放", text)
	_check(text.contains("阻挡重击"), "重击技能释放", text)
	_check(allies[0].hp < 1000.0, "技能造成伤害", str(allies[0].hp))
	_check(float(boss.boss_cooldowns[0]) > 0.0 and float(boss.boss_cooldowns[1]) > 0.0, "技能进入冷却", str(boss.boss_cooldowns))


func _test_clear_after_boss(db) -> void:
	var data := {
		"battle": 4,
		"baseHp": 10,
		"seed": 1,
		"statScale": 1.0,
		"allies": [{"cardId": "B25", "cell": [8, 9]}],
		"spawns": [
			{"battle": 4, "time": 0.0, "enemyId": "BOSS_A", "count": 1, "routeId": "R3", "interval": 0.0},
			{"battle": 4, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0},
		],
	}
	var loadout = BattleLoadout.from_dict(data, db)
	var sim = BattleSim.new()
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var boss = _boss(sim)
	sim._kill(boss)
	sim.step(1.0 / 30.0)
	_check(str(sim.state.result) != "win", "Boss 死后仍有小怪不判胜", str(sim.state.result))

	var add = null
	for uid in sim.state.enemy_uids():
		var unit = sim.state.get_unit(uid)
		if not unit.is_boss:
			add = unit
			break
	if add != null:
		sim._kill(add)
	sim.step(1.0 / 30.0)
	_check(str(sim.state.result) == "win", "清场后胜利", str(sim.state.result))


func _test_loss_priority(db) -> void:
	var sim = _make_boss_sim(db)
	sim.state.base_hp = 1
	sim.state.base_hp -= 1
	sim.step(1.0 / 30.0)
	_check(str(sim.state.result) == "lose", "大本营归零优先失败", str(sim.state.result))


func _test_boss_b(db) -> void:
	var sim = _make_boss_sim(db, "BOSS_B")
	var boss = _boss(sim)
	_check(boss != null and boss.max_hp == 7500.0 and boss.range_cells == 3.0, "Boss B 正式终战为 7500 生命、药配射程", "")
	if boss == null:
		return
	var target = sim.state.get_unit(1)
	var distant = sim.state.get_unit(2)
	sim.add_pact_stacks("A05", 20)
	target.hp = 200.0
	target.max_hp = 200.0
	boss.pos = target.pos
	distant.pos += Vector2(230.0, 0.0)
	sim._update_bosses(0.0)
	_check(is_equal_approx(sim.effective_atk(target), target.base_atk * 0.7) and is_equal_approx(sim.effective_atk(distant), distant.base_atk * 1.2), "Boss B 只减范围内攻击，减 50% 与加攻同乘区", "")
	_check(boss.boss_cooldowns[0] == 20.0, "Boss B 减攻冷却 20 秒", "")

	var began: float = sim.state.time
	sim._deal_damage(boss, target)
	sim.state.time = began + 0.5
	sim._deal_damage(boss, target)
	_check(target.hp == 120.0 and sim.has_status(target, "poison"), "普攻追加毒，重新命中刷新且不立即跳伤", "")
	sim.state.time = began + 1.0
	sim._update_statuses()
	_check(target.hp == 110.0, "同一个毒刷新后仍按原时点每秒扣 10", "")
	sim.state.time = began + 5.5
	sim._update_statuses()
	_check(target.hp == 70.0 and not sim.has_status(target, "poison"), "毒剂按刷新后时长结束，不叠加跳伤", "")
	sim.state.time = began + 10.0
	sim._update_statuses()
	_check(is_equal_approx(sim.effective_atk(target), target.base_atk * 1.2), "减攻持续 10 秒后恢复", "")

	sim._apply_damage(null, boss, boss.max_hp)
	_check(boss.hp == 3750.0 and boss.boss_invuln_until == sim.state.time + 5.0, "半血锁血与 5 秒无敌", "")
	sim._apply_damage(null, boss, 50.0)
	_check(boss.hp == 3750.0, "锁血期间免疫伤害", "")
	sim.state.time = boss.boss_invuln_until
	sim._update_bosses(0.0)
	_check(boss.hp == 3750.0, "第二阶段第一秒之前不治疗", "")
	sim.state.time += 2.0
	sim._update_bosses(2.0)
	_check(boss.hp == 3850.0 and boss.interval == 3.0 and boss.move_speed == 0.4, "第二阶段每秒恢复 50，速度沿用 Boss B 配置", "")


func _test_boss_c(db) -> void:
	var sim = _make_boss_sim(db, "BOSS_C")
	var boss = _boss(sim)
	_check(boss != null and boss.max_hp == db.bosses[&"BOSS_C"].hp and boss.boss_summon_count == 0, "Boss C 加载，入场不会立即召唤", "")
	if boss == null:
		return
	boss.route_distance = 100.0
	boss.pos = boss.route.position_at(boss.route_distance)
	var max_hp: float = boss.max_hp
	boss.hp -= 30.0
	sim.state.time = boss.boss_spawned_at + 10.0
	sim._update_bosses(10.0)
	var other: Array = sim.state.enemy_uids().filter(func(uid): return uid != boss.uid)
	_check(other.size() == 3 and boss.boss_summon_count == 1 and boss.hp == max_hp - 30.0, "首次召唤从难度 1 开始，先前空场秒数不补回血", "")
	_check(other.all(func(uid): return sim.state.get_unit(uid).pos == boss.pos), "召唤沿用 Boss 所在路线和当前位置", "")
	_check(sim.effective_atk(boss) == 46.0, "三名存活敌人提供 6 点攻击", "")
	sim.state.time += 1.0
	sim._update_bosses(1.0)
	_check(boss.hp == max_hp - 15.0, "三名存活敌人每秒提供 15 治疗", "")
	sim._kill(sim.state.get_unit(other[0]))
	_check(sim.effective_atk(boss) == 44.0, "随从死亡立刻移除对应攻击加成", "")

	sim._apply_damage(null, boss, max_hp)
	_check(boss.hp == max_hp * 0.5, "Boss C 半血锁血", "")
	sim.state.time = boss.boss_invuln_until
	sim._update_bosses(5.0)
	_check(boss.boss_summon_count == 2 and sim.state.alive_enemy_count() == 6 and boss.hp == max_hp * 0.5, "无敌结束额外召唤第二组，锁血期间不回血", "")
	sim.state.time += 4.0
	sim._update_bosses(4.0)
	_check(boss.boss_summon_count == 3, "半血额外召唤推进难度，定时召唤沿原时间触发", "")
	boss.boss_summon_count = 10
	var alive_before: int = sim.state.alive_enemy_count()
	sim._summon_boss_group(boss)
	_check(sim.state.alive_enemy_count() == alive_before + 5, "超过第 7 组后沿用末组配置", "")
	sim._kill(boss)
	sim._check_result()
	_check(sim.state.result == &"", "有召唤物存活时 Boss 死亡仍未清场", "")
	for uid in sim.state.enemy_uids():
		sim._kill(sim.state.get_unit(uid))
	sim._check_result()
	_check(sim.state.result == &"win", "动态随从清空后才判胜", "")


func _make_boss_sim(db, boss_id: String = "BOSS_A"):
	var data := {
		"battle": 4,
		"baseHp": 10,
		"seed": 1,
		"statScale": 1.0,
		"allies": [
			{"cardId": "B25", "cell": [8, 9]},
			{"cardId": "B25", "cell": [9, 9]},
		],
		"spawns": [
			{"battle": 4, "time": 0.0, "enemyId": boss_id, "count": 1, "routeId": "R3", "interval": 0.0},
		],
	}
	var loadout = BattleLoadout.from_dict(data, db)
	var sim = BattleSim.new()
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	return sim


func _boss(sim):
	for uid in sim.state.enemy_uids():
		var unit = sim.state.get_unit(uid)
		if unit.is_boss:
			return unit
	return null


func _step_for(sim, seconds: float) -> void:
	var steps := int(round(seconds * 30.0))
	for _i in range(steps):
		if str(sim.state.result) != "":
			return
		sim.step(1.0 / 30.0)


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
