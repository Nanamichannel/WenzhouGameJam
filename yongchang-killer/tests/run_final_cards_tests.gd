extends SceneTree

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")
const Geometry = preload("res://domain/battle/geometry.gd")
const TRIAL := "res://content/campaigns/final_cards_trial.json"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== B01/B09/B10/B15/B16 final card tests ==")
	var db := ContentDB.new()
	db.load_campaign(TRIAL)
	_test_configuration(db)
	_test_b10_skill_and_destroyed(db)
	_test_b15_gain_sell_and_destroyed(db)
	_test_b16_dynamic_block(db)
	_test_b16_sale(db)
	_test_b09_protection(db)
	_test_b01_soul_towers(db)
	_test_b01_special_returns()
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_configuration(db) -> void:
	var formal := ContentDB.new()
	formal.load_campaign("res://content/campaigns/formal_preview.json")
	_check(formal.errors.is_empty() and formal.cards.size() == 32 and formal.cards.has(&"B01") and formal.cards.has(&"B09") and formal.cards.has(&"B10") and formal.cards.has(&"B15") and formal.cards.has(&"B16"),
		"正式预览集齐 B01 至 B32 共 32 张人物卡", "%d / %s" % [formal.cards.size(), str(formal.errors)])
	_check(db.errors.is_empty() and db.cards.has(&"B01") and db.cards.has(&"B10") and db.cards.has(&"B15") and db.cards.has(&"B16"), "收尾试验的卡牌进入内容库并完成校验", str(db.errors))
	_check(int(db.cards[&"B10"].skill.get("required", 0)) == 20 and is_equal_approx(float(db.cards[&"B10"].skill.selfDamageRatio), 0.025), "B10 的技力、持续时间与自损参数来自配置", "")
	_check(int(db.cards[&"B16"].battle_passive.get("blockOnLink", 0)) == 1, "B16 的建立阻挡加一来自被动配置", "")


func _test_b10_skill_and_destroyed(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var uid := run.add_card_to_hand(&"B10")
	_check(run.deploy(uid, Vector2i(6, 8)).ok, "B10 可部署到地面", "")
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 4, "routeId": "R4", "interval": 0.0}]
	_check(sim.setup(loadout), "B10 战斗加载", str(sim.errors))
	sim.step(1.0 / 30.0)
	var unit = _unit_for_run_uid(sim, uid)
	sim.add_pact_stacks("A05", 20)
	var attack_before := sim.effective_atk(unit)
	sim._update_energy(20.0)
	_check(is_equal_approx(sim.effective_atk(unit), attack_before * 1.5), "B10 的基础攻击先乘 150%，再应用攻击盟约", "")
	_check(unit.skill_until > sim.state.time and is_equal_approx(sim.effective_interval(unit), unit.base_interval / 1.3), "B10 充满 20 技力开启 10 秒技能并增加 30% 攻速", "")
	var hp_before: float = unit.hp
	for _tick in range(90):
		sim.step(1.0 / 30.0)
	_check(is_equal_approx(unit.hp, hp_before - 3.0), "B10 技能每秒损失 2.5% 最大生命，三次结算", str(unit.hp))
	var enemies: Array = sim.state.enemy_uids()
	unit.blocking = enemies.duplicate()
	for index in range(enemies.size()):
		var enemy = sim.state.get_unit(enemies[index])
		enemy.pos = unit.pos + Vector2(0.1 * (index + 1), 0.0)
		enemy.blocked_by = unit.uid
	var hp_map := {}
	for enemy_uid in enemies:
		hp_map[enemy_uid] = sim.state.get_unit(enemy_uid).hp
	unit.attack_progress = 1.0
	sim._perform_attack(unit, sim.state.get_unit(enemies[0]))
	_check(_damaged_count(sim, enemies, hp_map) == 2, "一星 B10 技能普攻同时命中 2 人", str(_damaged_count(sim, enemies, hp_map)))
	unit.star = 2
	hp_map.clear()
	for enemy_uid in enemies:
		hp_map[enemy_uid] = sim.state.get_unit(enemy_uid).hp
	unit.attack_progress = 1.0
	sim._perform_attack(unit, sim.state.get_unit(enemies[0]))
	_check(_damaged_count(sim, enemies, hp_map) == 4, "二星 B10 技能普攻同时命中 4 人", str(_damaged_count(sim, enemies, hp_map)))
	var killer = sim.state.get_unit(enemies[0])
	sim._apply_damage(killer, unit, 999.0)
	sim.state.result = &"win"
	var report := sim.build_report()
	_check(report.card_actions.any(func(action): return action.kind == "copy_on_destroyed" and int(action.source_uid) == uid), "B10 阵亡报告包含一张零价回手复制", str(report.card_actions))
	var deck_before: int = run.state.deck.size()
	_check(run.apply_battle_report(report).ok, "B10 阵亡报告可由本局原子结算")
	var copy = _card_with_override(run, &"B10", 0)
	_check(run.state.pacts.A01 == 5 and run.state.pacts.A07 == 5, "B10 阵亡给献祭与回转各 5 层", str(run.state.pacts))
	_check(copy != null and copy.star == 1 and run.state.deck.has(uid) and run.state.deck.size() >= deck_before + 1, "B10 原卡满血回牌组，零价复制进入手牌", "")


func _test_b15_gain_sell_and_destroyed(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var uid := run.add_card_to_deck(&"B15")
	run.state.preferred_draw_uid = uid
	_check(run.draw_one().ok and run.card(uid).zone == &"hand", "B15 从牌组实际抽入手牌", "")
	_check(run.state.pacts.A04 == 5 and run.state.next_draw_bonus == 2 and run.state.free_rerolls == 2, "B15 到手使商店 +5、下次补牌 +2、免费刷新 +1", "")
	var gold_before: int = run.state.gold
	var sold := run.sell_card(uid)
	var after_sale_copy = _copied_card_from(run, &"B15", uid)
	_check(sold.ok and run.state.gold > gold_before and after_sale_copy != null, "B15 出售后实际回手，不返还牌组", "")
	_check(run.state.pacts.A04 == 10 and run.state.next_draw_bonus == 4 and run.state.free_rerolls == 3, "B15 出售回手再次触发获得", "")

	var battle_run := RunService.new()
	battle_run.setup_demo(db)
	var battle_uid := battle_run.add_card_to_hand(&"B15")
	battle_run.deploy(battle_uid, Vector2i(7, 8))
	var sim := BattleSim.new()
	var loadout = battle_run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}]
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var unit = _unit_for_run_uid(sim, battle_uid)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	sim._apply_damage(enemy, unit, 999.0)
	sim.state.result = &"win"
	var report := sim.build_report()
	_check(battle_run.apply_battle_report(report).ok, "B15 战斗阵亡报告结算")
	_check(not battle_run.state.cards.has(battle_uid) and not battle_run.state.deck.has(battle_uid), "B15 战斗阵亡后原卡直接离场，不额外回牌组", "")
	_check(_copied_card_from(battle_run, &"B15", battle_uid) != null and battle_run.state.pacts.A04 == 5, "B15 战斗阵亡回手并触发一次获得", "")


func _test_b16_dynamic_block(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var uid := run.add_card_to_hand(&"B16")
	run.deploy(uid, Vector2i(6, 8))
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 4, "routeId": "R4", "interval": 0.0}]
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var unit = _unit_for_run_uid(sim, uid)
	var enemies: Array = sim.state.enemy_uids()
	for enemy_uid in enemies:
		var enemy = sim.state.get_unit(enemy_uid)
		enemy.route_distance = 5.5 * Geometry.CELL_SIZE
		enemy.pos = enemy.route.position_at(enemy.route_distance)
	sim._move_and_block(0.0)
	_check(unit.blocking.size() == 4 and unit.block_capacity == 7, "B16 每建立一名敌人的阻挡临时增加 1 点容量", "%d / %d" % [unit.blocking.size(), unit.block_capacity])
	var first = sim.state.get_unit(unit.blocking[0])
	sim._unblock(first)
	_check(unit.blocking.size() == 3 and unit.block_capacity == 6, "敌人离开时撤销对应的临时阻挡", "%d / %d" % [unit.blocking.size(), unit.block_capacity])
	first.pos = unit.pos
	first.route_distance = 5.5 * Geometry.CELL_SIZE
	sim._move_and_block(0.0)
	_check(first.blocked_by == unit.uid and unit.blocking.size() == 4 and unit.block_capacity == 7, "B16 再次建立关系重新获得临时阻挡", "")


func _test_b16_sale(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var uid := run.add_card_to_hand(&"B16")
	run.card(uid).hp = 50.0
	run.deploy(uid, Vector2i(6, 8))
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}]
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var unit = _unit_for_run_uid(sim, uid)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	sim._apply_damage(enemy, unit, 999.0)
	sim.state.result = &"lose"
	sim.state.base_hp = 0
	var report := sim.build_report()
	var sale_action: Dictionary = report.card_actions.filter(func(action): return action.kind == "copy_on_destroyed" and int(action.source_uid) == uid).front()
	var sale_price := int(sale_action.goldGain)
	var gold_before: int = run.state.gold
	_check(sale_price == 3 and run.apply_battle_report(report).ok,
		"B16 半血时受到致死伤害，按零血蓝卡档出售为 3 金", str(sale_action))
	_check(run.state.gold == gold_before + sale_price and int(run.state.pacts.get("A04", 0)) == sale_price / 20, "B16 阵亡售出金币与每满 20 金商店层数结算", "%d gold, %s pacts" % [run.state.gold - gold_before, run.state.pacts])
	_check(not run.state.cards.has(uid) and not run.state.deck.has(uid) and _copied_card_from(run, &"B16", uid) != null, "B16 阵亡不返还原卡，另复制一张手牌", "")

	var manual := RunService.new()
	manual.setup_demo(db)
	var hand_uid := manual.add_card_to_hand(&"B16")
	var expected := manual.card_sell_price(manual.card(hand_uid))
	var manual_gold: int = manual.state.gold
	_check(manual.sell_card(hand_uid).ok and manual.state.gold == manual_gold + expected, "B16 主动出售使用同一售价", "")
	_check(int(manual.state.pacts.get("A04", 0)) == expected / 20 and _copied_card_from(manual, &"B16", hand_uid) != null, "B16 主动出售按售价加商店层并回手一张", "")


func _test_b09_protection(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	run.deploy(run.add_card_to_hand(&"B09"), Vector2i(9, 7))
	var victim_uid := run.add_card_to_hand(&"B10")
	run.deploy(victim_uid, Vector2i(6, 8))
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}]
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	sim._apply_damage(enemy, _unit_for_run_uid(sim, victim_uid), 999.0)
	sim.state.result = &"win"
	var report := sim.build_report()
	var victim_actions: Array = report.card_actions.filter(func(action): return int(action.get("source_uid", 0)) == victim_uid)
	_check(victim_actions.size() == 1 and is_equal_approx(float(victim_actions[0].baseScale), 0.5) and not bool(victim_actions[0].discardDead),
		"B09 替换受害 B10 的原回手，只生成一张 50% 复制且原卡回牌组", str(victim_actions))
	var summary: Dictionary = run.apply_battle_report(report)
	var non_self_copy = _card_with_base_scale(run, &"B10", 0.5)
	_check(summary.ok and not summary.get("choice_pending", false) and non_self_copy != null and non_self_copy.has_flag("cannot_merge") and run.state.deck.has(victim_uid),
		"B09 普通保护结算：零价复制不可合成，原卡回牌组", str(summary))
	_check(non_self_copy != null and non_self_copy.has_flag("protection_summon"),
		"B09 保护其他人物生成的召唤物保留标记", "")

	var self_run := RunService.new()
	self_run.setup_demo(db)
	var b09_uid := self_run.add_card_to_hand(&"B09")
	self_run.card(b09_uid).base_scale = 1.1
	self_run.deploy(b09_uid, Vector2i(9, 7))
	var self_sim := BattleSim.new()
	var self_loadout = self_run.build_battle_loadout()
	self_loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}]
	self_sim.setup(self_loadout)
	self_sim.step(1.0 / 30.0)
	enemy = self_sim.state.get_unit(self_sim.state.enemy_uids()[0])
	self_sim._apply_damage(enemy, _unit_for_run_uid(self_sim, b09_uid), 999.0)
	self_sim.state.result = &"win"
	var self_report := self_sim.build_report()
	var self_action: Dictionary = self_report.card_actions.filter(func(action): return int(action.get("source_uid", 0)) == b09_uid).front()
	_check(is_equal_approx(float(self_action.baseScale), 1.1), "B09 自救复制按原基础属性 110% 生成", str(self_action))
	var paused: Dictionary = self_run.apply_battle_report(self_report)
	_check(paused.ok and paused.get("choice_pending", false) and self_run.has_pending_choice(), "B09 自救复制实际入手后暂停战后流程等待剔除选择", str(paused))
	var request: Dictionary = self_run.pending_choice()
	var target: int = request.get("options", [])[0].value
	var resolved: Dictionary = self_run.resolve_choice(int(request.id), target)
	var self_copy = _card_with_base_scale(self_run, &"B09", 1.21)
	_check(not self_run.has_pending_choice() and resolved.get("post_battle", {}).get("complete", false) and self_copy != null and not self_copy.has_flag("cannot_merge"),
		"已有 110% 的 B09 再次自救后基础属性为 121%，选牌结束后继续战后结算", str(resolved))
	if self_copy != null:
		_check(not self_copy.has_flag("protection_summon"), "B09 自救复制为主卡而非召唤物", "")
		var materials: Array = [self_copy.uid]
		for index in 2:
			materials.append(self_run.add_card_to_hand(&"B09"))
			while self_run.has_pending_choice():
				var pending := self_run.pending_choice()
				self_run.resolve_choice(pending.id, pending.options[0].value)
		for uid in materials:
			self_run.state.hand.erase(uid)
			self_run.state.deck.erase(uid)
			var material = self_run.card(uid)
			material.zone = &"field"
			material.cell = Vector2i(5 + materials.find(uid), 8)
			self_run.state.field[material.cell] = uid
		# Simulate a legacy main copy already present in the current run.
		self_copy.flags["cannot_merge"] = true
		self_run.state.action_points = 20
		var merged := self_run.auto_merge(self_copy.uid)
		_check(merged.ok and self_run.card(merged.uid).star == 2,
			"旧局自救主卡与两张同名一星在场上可合成二星", str(merged))


func _test_b01_soul_towers(db) -> void:
	var run := RunService.new()
	run.setup_demo(db)
	var b01_uid := run.add_card_to_hand(&"B01")
	var b25_uid := run.add_card_to_hand(&"B25")
	var b32_uid := run.add_card_to_hand(&"B32")
	run.deploy(b01_uid, Vector2i(9, 7))
	run.deploy(b25_uid, Vector2i(6, 8))
	run.deploy(b32_uid, Vector2i(5, 8))
	var sim := BattleSim.new()
	var loadout = run.build_battle_loadout()
	if run.has_pending_choice():
		var request: Dictionary = run.pending_choice()
		run.resolve_choice(int(request.id), int(request.get("options", [])[0].value))
		loadout = run.build_battle_loadout()
	_check(loadout != null, "B01 完成开战剔除后构建战斗输入", str(run.errors))
	if loadout == null:
		return
	loadout.spawn_rows = [{"battle": 1, "time": 0.0, "enemyId": "TANK", "count": 2, "routeId": "R4", "interval": 0.0}]
	sim.setup(loadout)
	sim.step(1.0 / 30.0)
	var owner = _unit_for_run_uid(sim, b01_uid)
	_check(is_equal_approx(sim.effective_range(owner), 3.0), "B01 常规攻击范围为直径 6 格，即半径 3 格", str(sim.effective_range(owner)))
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	var other_enemy = sim.state.get_unit(sim.state.enemy_uids()[1])
	enemy.pos = Geometry.cell_to_world(Vector2i(6, 8))
	other_enemy.pos = enemy.pos
	sim._update_energy(20.0)
	_check(is_equal_approx(sim.effective_range(owner), 3.0), "B01 释放技能后攻击范围保持直径 6 格，即半径 3 格", str(sim.effective_range(owner)))
	var demons := _b01_demons(sim)
	_check(sim.state.get_unit(_battle_uid_for_run_uid(sim, b25_uid)) == null and sim.state.get_unit(_battle_uid_for_run_uid(sim, b32_uid)) == null,
		"B01 发动时暂时移出两座普通友方塔", "")
	_check(demons.size() == 2 and is_equal_approx(float(owner.active_skill_overrides.attackBonus), 1.0) and is_equal_approx(float(owner.active_skill_overrides.speedBonus), 0.35) and int(owner.active_skill_overrides.targets) == 3,
		"两座一星塔分别贡献 50% 攻击、17.5% 攻速和 1 个目标数", str(owner.active_skill_overrides))
	_check(enemy.hp < enemy.max_hp and sim.has_status(enemy, "stun"), "塔魔生成时造成 150% 范围伤害并眩晕两秒", "")
	var blast_target_hp: float = enemy.hp
	var other_hp: float = other_enemy.hp
	var snapshot_attack: float = sim.effective_atk(demons[0])
	var snapshot_interval: float = sim.effective_interval(demons[0])
	var snapshot_hp: float = demons[0].max_hp
	for pact in ["A05", "A06", "A08"]:
		sim.add_pact_stacks(pact, 20)
	_check(sim.effective_atk(demons[0]) == snapshot_attack and sim.effective_interval(demons[0]) == snapshot_interval
		and demons[0].max_hp == snapshot_hp, "塔魔保留换塔时原塔的数值快照", "")
	sim._link_block(demons[0], enemy)
	sim._receive_damage(enemy, demons[0], 0.0)
	for _hit in range(9):
		sim._receive_damage(enemy, demons[0], 1.0)
	_check(demons[0].alive and demons[0].b01_damage_hits == 9, "塔魔前九次有效伤害不自爆", "")
	sim._receive_damage(enemy, demons[0], 1.0)
	_check(not demons[0].alive and enemy.hp == blast_target_hp - roundf(snapshot_attack * 3.0) and other_enemy.hp == other_hp
		and is_equal_approx(enemy.statuses[0].expires_at - sim.state.time, 3.0),
		"第十次有效伤害只向塔魔攻击范围内目标造成 300% 伤害和三秒眩晕", "%s hp" % enemy.hp)
	var restored = _unit_for_run_uid(sim, b25_uid)
	_check(restored != null and restored.alive and restored.cell == Vector2i(6, 8)
		and restored.hp == restored.max_hp and restored.energy == 0.0 and _unit_for_run_uid(sim, b32_uid) == null,
		"自爆立即原位复位对应原塔，另一座原塔仍留在牌组", "")
	if restored == null:
		return
	restored.hp -= 7.0
	var wounded_hp: float = restored.hp
	sim.state.time = owner.skill_until
	sim._tick_timed_skill(owner)
	_check(is_equal_approx(sim.effective_range(owner), 3.0), "B01 技能结束后保持直径 6 格的常规攻击范围", str(sim.effective_range(owner)))
	_check(sim.state.get_unit(_battle_uid_for_run_uid(sim, b25_uid)) != null and sim.state.get_unit(_battle_uid_for_run_uid(sim, b32_uid)) != null and _b01_demons(sim).is_empty(),
		"B01 技能结束清除塔魔并把原塔满血复位", "")
	_check(_unit_for_run_uid(sim, b25_uid) == restored and restored.hp == wounded_hp
		and _unit_for_run_uid(sim, b32_uid).hp == _unit_for_run_uid(sim, b32_uid).max_hp,
		"技能到期只复位剩余原塔，已归位原塔保留伤势", "")


func _test_b01_special_returns() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	var run := RunService.new()
	run.setup_demo(db)
	var b01 := run.add_card_to_hand(&"B01")
	var b15 := run.add_card_to_hand(&"B15")
	var b16 := run.add_card_to_hand(&"B16")
	run.deploy(b01, Vector2i(9, 7))
	run.deploy(b15, Vector2i(6, 8))
	run.deploy(b16, Vector2i(5, 8))
	var loadout = run.build_battle_loadout()
	if run.has_pending_choice():
		var request: Dictionary = run.pending_choice()
		run.resolve_choice(int(request.id), int(request.options[0].value))
		loadout = run.build_battle_loadout()
	var sim := BattleSim.new()
	if not sim.setup(loadout):
		_check(false, "B01 和 D1／D2 组合可开战", str(sim.errors))
		return
	sim.step(1.0 / 30.0)
	var owner = _unit_for_run_uid(sim, b01)
	sim._start_active_skill(owner)
	var demons := _b01_demons(sim)
	if demons.size() != 2:
		_check(false, "D1／D2 成功转换为两座塔魔", str(demons.size()))
		return

	var deck_index: int = sim.deck.find_custom(func(row): return row is Dictionary and int(row.get("uid", 0)) == b15)
	_check(deck_index >= 0, "换下的 D1 在战斗牌组保有原卡编号", "")
	if deck_index < 0:
		return
	sim._append_hand_card(sim.deck.pop_at(deck_index))
	for _hit in range(10):
		sim._receive_damage(null, demons[1], 1.0)
	_check(_unit_for_run_uid(sim, b16) != null, "D2 原塔自爆后可在同一场继续战斗", "")
	sim._apply_damage(null, owner, 9999.0)
	sim.state.result = &"win"
	var result := run.apply_battle_report(sim.build_report())
	var restored_d2 = run.card(b16)
	var moved_d1 = run.card(b15)
	var d2_copy = _copied_card_from(run, &"B16", b16)
	var d1_copy = _copied_card_from(run, &"B15", b15)
	_check(result.ok and restored_d2.zone == &"field" and d2_copy != null and d2_copy.zone == &"hand"
		and moved_d1.zone == &"hand" and d1_copy != null and d1_copy.zone == &"hand",
		"战后保留复位的 D2、已抽走的 D1 以及两张特殊回手牌", str(result))


func _unit_for_run_uid(sim, uid: int):
	for battle_uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(battle_uid)
		if unit.run_uid == uid:
			return unit
	return null


func _battle_uid_for_run_uid(sim, run_uid: int) -> int:
	for uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(uid)
		if unit.run_uid == run_uid:
			return uid
	return 0


func _b01_demons(sim) -> Array:
	var demons: Array = []
	for uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(uid)
		if unit.alive and unit.b01_demon:
			demons.append(unit)
	demons.sort_custom(func(a, b): return a.uid < b.uid)
	return demons


func _damaged_count(sim, uids: Array, before: Dictionary) -> int:
	var count := 0
	for uid in uids:
		var unit = sim.state.get_unit(uid)
		if unit != null and unit.hp < float(before.get(uid, unit.hp)):
			count += 1
	return count


func _copied_card_from(run, def_id: StringName, source_uid: int):
	for card in run.state.cards.values():
		if card.def_id == def_id and card.uid != source_uid:
			return card
	return null


func _card_with_override(run, def_id: StringName, price_override: int):
	for card in run.state.cards.values():
		if card.def_id == def_id and card.price_override == price_override:
			return card
	return null


func _card_with_base_scale(run, def_id: StringName, base_scale: float):
	for card in run.state.cards.values():
		if card.def_id == def_id and is_equal_approx(card.base_scale, base_scale):
			return card
	return null


func _check(condition: bool, name: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
