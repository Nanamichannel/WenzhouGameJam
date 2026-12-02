extends SceneTree

## M1 headless 测试：
##   godot --headless --path yongchang-killer --script res://tests/run_battle_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const BattleLoadout = preload("res://domain/battle/battle_loadout.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")
const SpawnDirector = preload("res://domain/spawn/spawn_director.gd")
const SpawnEvent = preload("res://domain/spawn/spawn_event.gd")
const SpawnCatalog = preload("res://domain/spawn/spawn_catalog.gd")
const BattleClock = preload("res://kernel/clock.gd")
const BattleBoard = preload("res://ui/screens/battle/battle_board.gd")
const Geometry = preload("res://domain/battle/geometry.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M1 battle tests ==")

	var db = ContentDB.new()
	db.load_all()

	_test_scenario(db)
	_test_scenario_finishes(db)
	_test_b06_range_and_pacts(db)
	_test_b06_timed_attack(db)
	_test_b24_high_ground_attacks(db)
	_test_area_attack_and_charge_heal(db)
	_test_timed_skills(db)
	_test_heal_uses_and_two_targets(db)
	_test_battle_terrain(db)
	_test_route_terrain(db)
	_test_enemy_override(db)
	_test_enemy_mutation_stats(db)
	_test_round_start_stacks(db)
	_test_trigger_order(db)
	_test_b29_enter_hand(db)
	_test_b19_enhanced(db)
	_test_b30_enhanced(db)
	_test_b32_stun(db)
	_test_director_zero_interval()
	_test_director_interval()
	_test_director_cap_and_idempotent()
	_test_director_order()
	_test_block_holds(db)
	_test_block_and_win(db)
	_test_leak_and_lose(db)
	_test_ranged_enemy(db)
	_test_ranged_enemy_advance(db)
	_test_archer_splash_and_wound(db)
	_test_enemy_support_skills(db)
	_test_enemy_support_waits(db)
	_test_assassin_blink(db)
	_test_enemy_skills_trial(db)
	_test_tank_waits_for_blocker(db)
	_test_frame_pacing(db)
	_test_determinism(db)
	var formal := ContentDB.new()
	formal.load_campaign("res://content/campaigns/formal_preview.json")
	# These ability fixtures place enemies at explicit 56px offsets, independent
	# of the authored map's nonuniform visual mesh. Actual fort pixel geometry
	# and all 32 attack boundaries are covered by test_map_pixel_ranges.gd.
	formal.map=formal.map.duplicate(true)
	formal.map.erase("layout")
	_test_b02_death_observer(formal)
	_test_b02_summon_positions(formal)
	_test_b02_tower_attack(formal)
	_test_b02_blast(formal)
	_test_b03_guard_expiry(formal)
	_test_b03_guard_death(formal)
	_test_warrior_heals_on_redirected_attack(formal)
	_test_b07_speed_aura(formal)
	_test_b08_escalating_skill(formal)
	_test_b11_charged_attack(formal)
	_test_b11_burn_refresh(formal)
	_test_b11_kill_credit(formal)
	_test_b21_shop_scaling(formal)
	_test_b22_charge(formal)
	_test_b23_reflection(formal)
	_test_b14_ranged_skill(formal)
	_test_b29_timed_heal(formal)
	_test_b13_defense(formal)
	_test_b31_first_attack(formal)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_b06_range_and_pacts(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B06", "cell": [8, 8]}], [_row("WARRIOR", "R4", 1)], {
		"enemyOverrides": {"WARRIOR": {"hp": 1000}}, "pacts": {"A08": 1, "A07": 1},
	})
	sim.step(1.0 / 30.0)
	var fighter = sim.state.get_unit(1)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	_check(fighter.energy_mode == &"natural" and fighter.energy_required == 20.0, "B06 自然回复，技能需要 20 技力", "")
	_check(sim.effective_interval(fighter) == 2.0 and sim._pact_bonus(fighter, "damage") == 0.0, "B06 生命与回转各一层时不跨盟约凑两层", "")
	sim.add_pact_stacks("A08", 2)
	sim.add_pact_stacks("A07", 2)
	_check(is_equal_approx(sim.effective_interval(fighter), 2.0 / 1.02) and sim.effective_atk(fighter) == 50.0, "B06 两个盟约分别计整组，伤害加成与攻击力分开", "")
	var hits_circle := true
	for offset in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.ONE]:
		enemy.pos = fighter.pos + offset * 56.0
		hits_circle = hits_circle and sim._in_attack_range(fighter, enemy)
	enemy.pos = fighter.pos
	var hits_center: bool = sim._in_attack_range(fighter, enemy)
	enemy.pos = fighter.pos + Vector2(1.6, 0) * 56.0
	_check(hits_circle and hits_center and not sim._in_attack_range(fighter, enemy),
		"B06 普攻以人物为中心，覆盖直径三格的圆", "")
	enemy.pos = fighter.pos + Vector2(56, 0)
	sim._target_allies()
	fighter.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(enemy.blocked_by == 0 and enemy.hp == 949.0, "B06 普攻可打到范围内未阻挡的敌人，伤害为 51", "")


func _test_b06_timed_attack(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B06", "cell": [8, 8]}, {"cardId": "B28", "cell": [9, 7]},
		{"cardId": "B24", "cell": [9, 8]}, {"cardId": "B25", "cell": [4, 8]},
	], [_row("WARRIOR", "R4", 6)], {"enemyOverrides": {"WARRIOR": {"hp": 1000}}, "pacts": {"A08": 3, "A07": 3}})
	sim.step(1.0 / 30.0)
	var fighter = sim.state.get_unit(1)
	var archer = sim.state.get_unit(2)
	var second_ally = sim.state.get_unit(3)
	var far_ally = sim.state.get_unit(4)
	var enemies: Array = []
	for uid in sim.state.enemy_uids():
		enemies.append(sim.state.get_unit(uid))
	var first = enemies[0]
	var offsets := [Vector2(56, 0), Vector2(56, -56), Vector2(0, 56), Vector2(0, -56), Vector2(224, 0), Vector2(-224, 0)]
	for i in range(enemies.size()):
		enemies[i].pos = fighter.pos + offsets[i]
		enemies[i].route_distance = 600.0 - 60.0 * i
	fighter.energy = 0.0
	sim._update_energy(10.0)
	_check(is_equal_approx(fighter.energy, 10.3) and fighter.skill_until == 0.0, "B06 自然回复使用全队回转率", "")
	sim._update_energy(10.0)
	_check(is_equal_approx(fighter.skill_until - sim.state.time, 10.0) and sim.effective_range(fighter) == 1.5 and sim.effective_range_pattern(fighter) == &"", "B06 到达20技力开启10秒技能，攻击直径保持3格", "")
	sim._target_allies()
	fighter.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(_count_damaged(enemies) == 4 and first.hp == 949.0, "B06 技能回合对每个命中的敌人独立出伤", "")
	_check(archer.next_attack_stun == 0.5 and archer.hp == archer.max_hp and archer.statuses.is_empty() and second_ally.next_attack_stun == 0.0, "B06 敌人优先，剩余名额给友方且只赋予下击眩晕", "")
	_check(sim._status_value(first, "slow") == 0.5 and sim._status_value(first, "vulnerability") == 0.3, "B06 技能命中附带 50% 减速、30% 易伤", "")
	sim.state.time += 1.0
	sim._perform_attack(fighter, first)
	_land_projectiles(sim)
	_check(first.hp == 883.0 and first.statuses.size() == 2 and archer.next_attack_stun == 0.5, "B06 伤害乘上先前易伤后取整；重复施加只刷新", "")
	_check(is_equal_approx(first.statuses[0].expires_at, sim.state.time + 1.5) and is_equal_approx(first.statuses[1].expires_at, sim.state.time + 1.5), "B06 两个敌方状态各持续 1.5 秒", "")
	sim._apply_status(first, "slow", 0.4, 0.3, archer.uid)
	sim._apply_status(first, "vulnerability", 0.4, 0.2, archer.uid)
	_check(is_equal_approx(sim._status_value(first, "slow"), 0.8) and sim._status_value(first, "vulnerability") == 0.5, "不同来源减速、易伤按状态类型相加", "")
	sim.state.time += 0.5
	sim._update_statuses()
	_check(sim._status_value(first, "slow") == 0.5 and sim._status_value(first, "vulnerability") == 0.3, "不同来源减速、易伤分别到期", "")
	archer.energy = archer.energy_required
	archer.enhanced_ready = true
	sim._perform_attack(archer, first)
	_land_projectiles(sim)
	_check(archer.next_attack_stun == 0.0 and sim.has_status(first, "stun") and sim.has_status(enemies[1], "stun"), "友方下击眩晕作用于强化攻击的两个目标，消耗一次", "")
	sim.state.time += 0.6
	sim._update_statuses()
	sim._perform_attack(archer, first)
	_land_projectiles(sim)
	_check(not sim.has_status(first, "stun"), "友方后续普攻没有下击眩晕", "")
	enemies[4].pos = fighter.pos + Vector2(-56, 0)
	enemies[5].pos = fighter.pos + Vector2(-40, -40)
	sim._perform_attack(fighter, first)
	_land_projectiles(sim)
	_check(_count_damaged(enemies) == 5 and archer.next_attack_stun == 0.0 and second_ally.next_attack_stun == 0.0, "B06 最多攻击五个目标，五个以上敌人在范围内时耗尽名额", "")
	for enemy in enemies:
		enemy.pos = fighter.pos + Vector2(224, 0)
	sim._target_allies()
	fighter.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(archer.next_attack_stun == 0.5 and second_ally.next_attack_stun == 0.5 and fighter.next_attack_stun == 0.0 and far_ally.next_attack_stun == 0.0, "B06 空场也能攻击范围内其他友方", "")
	sim.state.time = fighter.skill_until
	sim._tick_timed_skill(fighter)
	_check(sim.effective_range_pattern(fighter) == &"" and is_equal_approx(sim.effective_range(fighter), 1.5)
		and archer.next_attack_stun == 0.5, "B06 技能到期回到直径三格的圆，未使用的下击效果保留", "")


func _count_damaged(units: Array) -> int:
	var count := 0
	for unit in units:
		if unit.hp < unit.max_hp:
			count += 1
	return count


func _test_b02_death_observer(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B02", "cell": [9, 8]}, {"cardId": "B11", "cell": [8, 8]}, {"cardId": "B12", "cell": [7, 8]},
	], [_row("WARRIOR", "R4", 4)], {"hand": ["B02"], "deck": ["B02", "B02"]})
	sim.step(1.0 / 30.0)
	var owner = sim.state.get_unit(1)
	var attacker = sim.state.get_unit(2)
	var defender = sim.state.get_unit(3)
	var enemies: Array = sim.state.enemy_uids()
	sim._apply_damage(attacker, sim.state.get_unit(enemies[0]), 1000.0)
	_check(sim.pacts.A02 == 8, "B02 在场和手牌各叠 2 层，B11 的亲手击杀另加 4 层", "")
	sim._start_active_skill(defender)
	sim._apply_damage(attacker, sim.state.get_unit(enemies[1]), 1000.0)
	_check(sim.pacts.A02 == 14 and sim.pacts.A08 == 2 and sim.effective_pact_stacks("A02") == 34, "B12 改写击杀归属以后，B02 的敌人死亡监听仍独立结算", "")
	sim._leak(sim.state.get_unit(enemies[2]))
	_check(sim.pacts.A02 == 14, "B02 不监听漏怪", "")
	sim._kill(owner)
	sim.state.time = defender.skill_until
	sim._update_energy(0.0)
	sim._apply_damage(null, sim.state.get_unit(enemies[3]), 1000.0)
	_check(sim.pacts.A02 == 16 and sim.build_report().pacts.A02 == 16, "B02 阵亡后仅手牌副本继续见证，非人物伤害击杀也生效", "")


func _test_b02_summon_positions(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B02", "cell": [9, 8]}, {"cardId": "B24", "cell": [10, 8]}], _dummy_spawn())
	var owner = sim.state.get_unit(1)
	sim._update_energy(21.9)
	_check(sim.state.ally_uids().size() == 2 and owner.energy_required == 22.0 and sim.effective_range(owner) == 1.5, "B02本体攻击直径3格，未到22技力不召唤", "")
	sim._update_energy(0.1)
	var first = sim.state.get_unit(3)
	var second = sim.state.get_unit(4)
	_check(first != null and second != null and first.cell == Vector2i(9, 9) and second.cell == Vector2i(9, 7), "B02前格被占时依次用右、左格，小塔可落地面或高台", "")
	_check(first.base_max_hp == 200.0 and first.base_atk == 10.0 and first.base_interval == 1.2 and first.range_cells == 1.5 and first.block_capacity == 0 and first.target_priority == 1, "B02 小塔基础属性与嘲讽符合策划", "")
	_check(sim.build_report().allies.size() == 2 and first.run_uid == 0 and first.card_id == &"" and first.summoner_uid == owner.uid, "B02 小塔独立于本局卡牌和战后报告", "")

	var outer_sim = _make_card_sim(db, [{"cardId": "B02", "cell": [9, 8]}], [_row("ARCHER", "R4", 1)])
	outer_sim.step(1.0 / 30.0)
	owner = outer_sim.state.get_unit(1)
	outer_sim.state.map = {"width": 13, "height": 11, "cells": []}
	for _y in range(11):
		outer_sim.state.map.cells.append("D".repeat(13))
	for offset in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT,
			Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		outer_sim._create_ally(_ally("BLOCKER", owner.cell + offset, 100.0, 0.0, 0.0, 0, "melee"))
	var archer = outer_sim.state.get_unit(outer_sim.state.enemy_uids()[0])
	outer_sim._start_active_skill(owner)
	var tower_ids: Array = outer_sim.state.ally_uids().filter(
		func(uid): return outer_sim.state.get_unit(uid).summoner_uid == owner.uid)
	first = outer_sim.state.get_unit(tower_ids[0])
	second = outer_sim.state.get_unit(tower_ids[1])
	_check(first.cell != second.cell and owner.cell.distance_to(first.cell) >= 2.0 and owner.cell.distance_to(first.cell) <= 3.0 and owner.cell.distance_to(second.cell) <= 3.0, "B02 内圈用完后按本场种子从外圈找合法落点", "")
	archer.pos = first.pos + (first.pos - owner.pos).normalized() * 70.0
	_check(not Geometry.in_cells(owner.pos, archer.pos, 1.5) and outer_sim._pick_ranged_target(owner) == 0, "B02地面本体不借用小塔射程攻击远处敌人", "")
	archer.pos = owner.pos + Vector2(0, 10)
	archer.range_cells = 4.0
	var taunted = outer_sim._find_nearest_ally_in_range(archer)
	archer.range_cells = 0.3
	_check(taunted != null and taunted.summoner_uid == owner.uid and outer_sim._find_nearest_ally_in_range(archer) == owner, "敌方远程在有效范围内优先攻击嘲讽小塔", "")
	outer_sim._kill(first)
	_check(not outer_sim.watchtowers.reaches(outer_sim.state, owner.uid, first.pos + (first.pos - second.pos).normalized() * 84.0) and not outer_sim.watchtowers.ranges(outer_sim.state, owner.uid).is_empty(), "B02 阵亡小塔的射程立即移除，另一座仍在场", "")


func _test_b02_tower_attack(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B02", "cell": [9, 8]}], [_row("WARRIOR", "R4", 3)], {"enemyOverrides": {"WARRIOR": {"hp": 2000}}})
	sim.step(1.0 / 30.0)
	var owner = sim.state.get_unit(1)
	var uids: Array = sim.state.enemy_uids()
	var high_hp = sim.state.get_unit(uids[0])
	var second = sim.state.get_unit(uids[1])
	var low_max_hp = sim.state.get_unit(uids[2])
	high_hp.pos = owner.pos + Vector2(56, 0)
	second.pos = owner.pos + Vector2(70, 0)
	low_max_hp.pos = owner.pos + Vector2(0, 56)
	high_hp.hp = 100.0
	second.max_hp = 1700.0
	second.hp = 600.0
	low_max_hp.max_hp = 1500.0
	low_max_hp.hp = 900.0
	low_max_hp.target_priority = 1
	sim._start_active_skill(owner)
	_check(sim._pick_ranged_target(owner) == high_hp.uid and is_equal_approx(sim.effective_interval(owner), 1.5 / 1.3) and sim.effective_atk(owner) == 40.0, "B02 技能优先最大生命绝对值，提升攻速与伤害乘区", "")
	sim._perform_attack(owner, high_hp)
	_land_projectiles(sim)
	_check(high_hp.hp == 28.0 and second.hp == 528.0 and low_max_hp.hp == 900.0, "B02 主塔同时命中两个最大生命最高的目标，各造成 72 伤害", "")


func _test_b02_blast(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B02", "cell": [9, 8]}], [_row("WARRIOR", "R4", 5)], {"enemyOverrides": {"WARRIOR": {"hp": 2000}}})
	sim.step(1.0 / 30.0)
	var owner = sim.state.get_unit(1)
	var uids: Array = sim.state.enemy_uids()
	var outside = sim.state.get_unit(uids[0])
	var primary = sim.state.get_unit(uids[1])
	var edge = sim.state.get_unit(uids[2])
	var fragile = sim.state.get_unit(uids[3])
	var immune = sim.state.get_unit(uids[4])
	sim._start_active_skill(owner)
	var towers: Array = sim.state.ally_uids().slice(1)
	var left_tower = sim.state.get_unit(towers[0])
	var right_tower = sim.state.get_unit(towers[1])
	outside.pos = left_tower.pos
	primary.pos = outside.pos + Vector2(0, 56)
	edge.pos = primary.pos + Vector2(42, 0)
	fragile.pos = primary.pos + Vector2(20, 0)
	immune.pos = primary.pos + Vector2(0, 28)
	sim._perform_attack(left_tower, outside)
	_land_projectiles(sim)
	_check(outside.hp == 1990.0 and sim.watchtowers.zone.center == outside.pos and is_equal_approx(sim.effective_move_speed(outside), 0.425), "B02 小塔命中生成半径 0.75 的圆区，范围内减速 15%", "")
	sim._perform_attack(right_tower, primary)
	_land_projectiles(sim)
	_check(sim.watchtowers.zone.center == primary.pos and sim.effective_move_speed(outside) == 0.5, "B02 第二座塔命中替换全场上一块圆区", "")
	fragile.hp = 10.0
	sim._apply_status(edge, "vulnerability", 2.0, 0.5, owner.uid)
	sim._apply_status(immune, "time_stop", 2.0, 0.0, 0)
	sim._hit_targets(owner, [primary], 1.0)
	_land_projectiles(sim)
	_check(sim.watchtowers.zone.is_empty() and primary.hp == 1630.0 and edge.hp == 1568.0 and outside.hp == 1990.0 and not fragile.alive and sim.pacts.A02 == 2, "B02 引爆两段使用同一攻强快照，覆盖圆边，击杀加攻留给下一次", "")
	_check(sim.has_status(primary, "stun") and is_equal_approx(primary.statuses[0].expires_at, sim.state.time + 0.1) and immune.hp == 2000.0 and not sim.has_status(immune, "stun"), "B02 第二段眩晕 0.1 秒，时停免疫伤害与命中控制", "")
	sim._perform_attack(left_tower, outside)
	_land_projectiles(sim)
	var hp_before: float = outside.hp
	sim.state.time = sim.watchtowers.zone.until
	sim.watchtowers.advance(sim.state.time)
	_check(sim.watchtowers.zone.is_empty() and outside.hp == hp_before, "B02 圆区自然到期直接消失", "")
	sim.state.time = owner.skill_until - 0.25
	sim._perform_attack(left_tower, outside)
	_land_projectiles(sim)
	hp_before = outside.hp
	var blast_segment := roundf(sim.effective_atk(owner) * 2.0 * 1.8)
	sim.drain_fx()
	sim.state.time = owner.skill_until
	sim._update_energy(0.0)
	var effects: Array = sim.drain_fx()
	_check(outside.hp == hp_before - blast_segment * 2.0 and not left_tower.alive and not right_tower.alive and owner.skill_until == 0.0 and effects.filter(func(row): return row.kind == "watchtower_blast").size() == 1, "B02 技能到期用技能伤害倍率引爆，仅结算一次并移除小塔", "")
	_check(effects.all(func(row): return row.kind != "ally_died") and not sim.watchtowers.reaches(sim.state, owner.uid, outside.pos), "B02 自然退场无摧毁事件，延伸射程随之撤掉", "")
	sim._start_active_skill(owner)
	var fresh = sim.state.get_unit(sim.state.ally_uids()[-1])
	sim._perform_attack(fresh, outside)
	_land_projectiles(sim)
	hp_before = outside.hp
	sim._kill(fresh)
	_check(outside.hp == hp_before - blast_segment * 2.0 and sim.watchtowers.zone.is_empty(), "B02 小塔被敌击毁时也引爆现有圆区", "")
	var remaining = sim.state.get_unit(fresh.uid - 1)
	sim._perform_attack(remaining, outside)
	_land_projectiles(sim)
	hp_before = outside.hp
	sim._kill(owner)
	_check(not remaining.alive and outside.hp == hp_before - blast_segment * 2.0 and sim.watchtowers.zone.is_empty(), "B02 主塔提前阵亡时随技能收回小塔并结算剩余圆区", "")


func _test_b03_guard_expiry(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B03", "cell": [8, 8]}, {"cardId": "B13", "cell": [9, 8]}, {"cardId": "B30", "cell": [9, 7]},
	], [_row("TANK", "R4", 1), _row("WARRIOR", "R4", 1)], {
		"pacts": {"A08": 20, "A05": 100},
		"enemyOverrides": {"TANK": {"hp": 1000}, "WARRIOR": {"hp": 800, "atk": 50}},
	})
	sim.step(1.0 / 30.0)
	var guard = sim.state.get_unit(1)
	var fighter = sim.state.get_unit(2)
	var trinket = sim.state.get_unit(3)
	var enemies: Array = sim.state.enemy_uids()
	var tank = sim.state.get_unit(enemies[0])
	var strong = sim.state.get_unit(enemies[1])
	guard.hp = 160.0
	guard.energy = 20.0
	sim._update_energy(0.0)
	_check(guard.hp == 550.0 and guard.max_hp == 550.0 and guard.energy == 0.0 and is_equal_approx(guard.skill_until - sim.state.time, 10.0), "B03 开技能增加一份基础生命上限，并回满生命", "")
	sim._start_active_skill(fighter)
	fighter.hp = fighter.max_hp * 0.5
	sim._apply_damage(strong, fighter, 20.0)
	_check(fighter.hp == 64.0 and strong.hp == 796.0 and guard.guard_damage_taken == 0.0, "B03 恰好半血不转移，即使该次伤害后跌破阈值", "")
	sim._apply_status(guard, "vulnerability", 20.0, 0.5, strong.uid)
	sim._apply_damage(strong, fighter, 50.0)
	_check(fighter.hp == 64.0 and strong.hp == 796.0 and guard.hp == 515.0 and guard.guard_damage_redirected == 35.0, "B03 承接原目标减伤后的一份伤害，原目标不扣血或反伤", "")
	sim._apply_damage(strong, guard, 20.0)
	_check(guard.hp == 485.0 and guard.guard_damage_taken == 65.0 and guard.guard_damage_redirected == 35.0, "B03 自身受击读自身易伤，也纳入总承伤", "")
	trinket.hp = 5.0
	trinket.energy = trinket.energy_required
	sim._perform_attack(trinket, tank)
	_land_projectiles(sim)
	_check(trinket.hp == 5.0 and guard.hp == 483.0 and guard.guard_damage_taken == 67.0 and guard.guard_damage_redirected == 37.0, "B03 在队友低于半血时同样承接自损", "")
	trinket.hp = 13.0
	var tank_before: float = tank.hp
	sim._apply_status(tank, "vulnerability", 20.0, 0.25, strong.uid)
	sim.state.time = guard.skill_until
	sim._tick_timed_skill(guard)
	_check(tank.hp == tank_before - 168.0 and strong.hp == 762.0, "B03 到期按承伤分别打生命和攻击最高的敌人，应用目标易伤后取整", "")
	_check(trinket.hp == trinket.max_hp and fighter.hp == 64.0, "B03 用转移量治疗当前生命绝对值最低的友军，生命不溢出", "")
	_check(guard.max_hp == 300.0 and guard.hp == 263.0 and sim.build_report().allies[0].max_hp == 300.0, "B03 到期按比例收回临时生命上限", "")
	sim._apply_damage(strong, fighter, 10.0)
	_check(fighter.hp == 57.0 and guard.hp == 263.0, "B03 技能结束后停止承伤转移", "")


func _test_b03_guard_death(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B03", "cell": [8, 8]}, {"cardId": "B25", "cell": [9, 8]},
	], [_row("TANK", "R4", 1), _row("WARRIOR", "R4", 1)], {
		"enemyOverrides": {"TANK": {"hp": 2000, "atk": 50}, "WARRIOR": {"hp": 1500}},
	})
	sim.step(1.0 / 30.0)
	var guard = sim.state.get_unit(1)
	var ally = sim.state.get_unit(2)
	var enemies: Array = sim.state.enemy_uids()
	var tank = sim.state.get_unit(enemies[0])
	var other = sim.state.get_unit(enemies[1])
	sim._start_active_skill(guard)
	ally.hp = 10.0
	var expiry: float = guard.skill_until
	sim._apply_damage(tank, ally, 600.0)
	_check(not guard.alive and guard.guard_damage_taken == 600.0 and guard.guard_damage_redirected == 600.0, "B03 承伤致死时记录完整过量伤害", "")
	var effects: Array = sim.drain_fx()
	var retaliations := effects.filter(func(fx): return fx.kind == "hit" and fx.from == guard.uid)
	_check(tank.hp == 500.0 and other.hp == 1500.0 and retaliations.map(func(fx): return fx.amount) == [1200.0, 300.0], "B03 提前阵亡也结算，双目标重合时独立计算两笔", "")
	var incoming := effects.filter(func(fx): return fx.kind == "hit" and fx.to == guard.uid)
	_check(ally.hp == ally.max_hp and incoming.size() == 1 and incoming[0].from == tank.uid, "B03 阵亡治疗存活友军，转移伤害保留攻击来源", "")
	sim.state.time = expiry + 1.0
	sim._update_energy(0.0)
	_check(sim.drain_fx().is_empty() and tank.hp == 500.0, "B03 阵亡已结算，原定到期不重复执行", "")
	sim._apply_damage(tank, ally, 1.0)
	_check(ally.hp == ally.max_hp - 1.0, "B03 阵亡后关闭保护", "")


func _test_b07_speed_aura(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B07", "cell": [9, 7]}, {"cardId": "B06", "cell": [8, 7]},
	], [_row("WARRIOR", "R4", 2)], {"enemyOverrides": {"WARRIOR": {"hp": 3000}}, "pacts": {"A05": 100}})
	sim.step(1.0 / 30.0)
	var caster = sim.state.get_unit(1)
	var uids: Array = sim.state.enemy_uids()
	var near = sim.state.get_unit(uids[0])
	var far = sim.state.get_unit(uids[1])
	near.pos = caster.pos + Vector2(0, 3.0 * 56)
	far.pos = caster.pos + Vector2(0, 3.0 * 56 + 1)
	_check(caster.energy_required == 30.0 and caster.block_capacity == 0 and sim.effective_range(caster) == 3.0, "B07高台辅助，普通攻击直径6格，30技力", "")
	caster.energy = 30.0
	sim._update_energy(0.0)
	_check(is_equal_approx(caster.skill_until - sim.state.time, 15.0) and sim.effective_range(caster) == 3.0 and sim.effective_move_speed(near) == 0.5, "B07 开技能保持半径 3 格，第一秒才开始减速", "")
	caster.target_uid = near.uid
	caster.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(near.hp == 3000.0 and caster.attack_progress == 1.0, "B07 技能期间停止普通攻击", "")
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(is_equal_approx(sim.effective_move_speed(near), 0.4) and is_equal_approx(1.0 / sim.effective_interval(near), 0.6), "B07 圆形范围包含边缘，移速与每秒攻击次数分别向下保留一位", "")
	_check(sim.effective_move_speed(far) == 0.5 and sim.effective_interval(far) == 1.5 and not sim.has_speed_aura_penalty(far), "B07 圆外敌人速度不变", "")
	for _second in range(2):
		sim.state.time += 1.0
		sim._update_energy(0.0)
	_check(is_equal_approx(sim.effective_move_speed(near), 0.2) and near.hp == 3000.0, "B07 使用当前速度逐秒累减，移速等于 0.2 不触发伤害", "")
	sim._apply_status(near, "vulnerability", 20.0, 0.25, caster.uid)
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(near.hp == 2820.0 and is_equal_approx(sim.effective_move_speed(near), 0.2) and sim.state.damage_by_ally.get(caster.uid) == 180.0, "B07 低于阈值造成最高友方生命 80% 的伤害，读取易伤并归属王诤，随后返还 0.1 移速", "")
	sim.add_pact_stacks("A08", 25)
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(near.hp == 2595.0, "B07 下一跳实时读取友方更高的最大生命，伤害基数独立于攻击力", "")
	for _second in range(2):
		sim.state.time += 1.0
		sim._update_energy(0.0)
	_check(is_inf(sim.effective_interval(near)), "B07 敌人攻速降至零时暂停攻击", "")
	near.pos = far.pos
	near.attack_progress = 0.4
	sim._prune_speed_aura_targets()
	_check(sim.effective_move_speed(near) == 0.5 and sim.effective_interval(near) == 1.5 and near.attack_progress == 0.4, "B07 离开范围恢复速度，并保留原攻击进度", "")
	near.pos = caster.pos + Vector2(56, 0)
	var hp_before: float = near.hp
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(is_equal_approx(sim.effective_move_speed(near), 0.4) and near.hp == hp_before, "B07 再进范围按初次重新累加", "")
	sim.state.time = caster.skill_until - 1.0
	sim._update_energy(0.0)
	hp_before = near.hp
	sim.state.time = caster.skill_until
	sim._update_energy(0.0)
	_check(near.hp == hp_before - 225.0 and sim.effective_move_speed(near) == 0.5 and sim.effective_interval(near) == 1.5, "B07 第十五次先结算伤害再撤销累积减速", "")
	sim._start_active_skill(caster)
	sim.state.time += 1.0
	sim._update_energy(0.0)
	sim._apply_damage(null, caster, 9999.0)
	_check(not sim.has_speed_aura_penalty(near) and sim.effective_move_speed(near) == 0.5, "B07 阵亡时立即撤销速度影响", "")


func _test_b08_escalating_skill(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B08", "cell": [8, 8]}, {"cardId": "B25", "cell": [6, 8]},
	], [_row("WARRIOR", "R4", 2)], {"enemyOverrides": {"WARRIOR": {"hp": 1000}}})
	sim.step(1.0 / 30.0)
	var caster = sim.state.get_unit(1)
	var ally = sim.state.get_unit(2)
	var enemies: Array = sim.state.enemy_uids()
	var first = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	_check(caster.energy_required == 10.0 and caster.block_capacity == 2 and sim.effective_atk(caster) == 50.0, "B08 地面战士拥有基础技力 10、阻挡 2 与攻击 50", "")
	sim._update_energy(9.9)
	_check(caster.skill_cast_count == 0 and first.hp == 1000.0, "B08 技力不足不释放技能", "")
	sim._apply_status(caster, "stun", 0.5, 0.0, first.uid)
	sim._update_energy(0.1)
	_check(caster.energy == 10.0 and caster.skill_cast_count == 0, "B08 眩晕中照常蓄能，等眩晕结束才发动", "")
	sim.state.time += 0.6
	sim._update_statuses()
	sim._apply_status(second, "time_stop", 0.5, 0.0, 0)
	caster.next_attack_stun = 0.5
	sim._update_energy(0.0)
	_check(first.hp == 975.0 and second.hp == 1000.0 and ally.hp == ally.max_hp and caster.hp == caster.max_hp, "B08 首次全场造成 50% 攻击伤害，只打敌人，时停免疫", "")
	_check(caster.energy == 0.0 and caster.energy_required == 11.0 and sim.state.team_attack_bonus == 0.0 and caster.next_attack_stun == 0.5, "B08 首次施放清空技力，下次需 11，独立技能保留下击效果", "")
	sim.state.time += 0.6
	sim._update_statuses()
	sim._update_energy(10.99)
	_check(caster.skill_cast_count == 1 and first.hp == 975.0, "B08 下一次达到 11 技力才释放", "")
	sim._update_energy(0.01)
	_check(first.hp == 935.0 and second.hp == 960.0 and caster.energy_required == 12.0 and is_equal_approx(sim.effective_atk(ally), ally.base_atk * 1.01), "B08 第二次全场 80% 出伤，随后全队加攻 1%", "")
	sim._apply_status(second, "vulnerability", 2.0, 0.5, caster.uid)
	sim._update_energy(12.0)
	_check(first.hp == 879.0 and second.hp == 877.0 and caster.energy_required == 13.0 and caster.skill_cast_count == 3, "B08 第三次读取已有加攻与各目标易伤，计算伤害后才加新一份", "")
	_check(is_equal_approx(sim.state.team_attack_bonus, 0.03) and is_equal_approx(sim.effective_atk(caster), 51.5), "B08 第三次额外加攻 2%，共加攻 3%", "")
	var loadout = sim.loadout
	sim._apply_damage(null, caster, 999.0)
	_check(not caster.alive and is_equal_approx(sim.effective_atk(ally), ally.base_atk * 1.03), "B08 离场后队友保留已获得的本场加攻", "")
	sim.setup(loadout)
	var redeployed = sim.state.get_unit(1)
	_check(redeployed.skill_cast_count == 0 and redeployed.energy == 0.0 and redeployed.energy_required == 10.0 and sim.state.team_attack_bonus == 0.0, "B08 新战斗从 10 技力重新计数，旧加攻不跨关", "")
	sim._update_energy(10.0)
	sim._update_energy(11.0)
	_check(sim.state.enemy_uids().is_empty() and redeployed.skill_cast_count == 2 and sim.state.team_attack_bonus == 0.01, "B08 空场能正常发动并推进次数与加攻", "")


func _test_b11_charged_attack(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B11", "cell": [8, 8]}], [_row("WARRIOR", "R4", 4)], {
		"enemyOverrides": {"WARRIOR": {"hp": 1000}},
	})
	sim.step(1.0 / 30.0)
	var fighter = sim.state.get_unit(1)
	var enemies: Array = sim.state.enemy_uids()
	var primary = sim.state.get_unit(enemies[0])
	var edge = sim.state.get_unit(enemies[1])
	var outside = sim.state.get_unit(enemies[2])
	var immune = sim.state.get_unit(enemies[3])
	primary.pos = fighter.pos + Vector2(28, 0)
	edge.pos = primary.pos + Vector2(84, 0)
	outside.pos = primary.pos + Vector2(85, 0)
	immune.pos = primary.pos + Vector2(56, 0)
	sim._apply_status(immune, "time_stop", 1.0, 0.0, 0)
	sim._update_energy(20.0)
	_check(fighter.energy == 8.0 and fighter.enhanced_ready and primary.hp == 1000.0, "B11 自然充满两份技力，未攻击时保留充能", "")
	sim._perform_attack(fighter, primary)
	_land_projectiles(sim)
	_check(fighter.energy == 4.0 and fighter.enhanced_ready, "B11 强化普攻消耗一份技力，保留第二份", "")
	_check(primary.hp == 928.0 and edge.hp == 973.0 and outside.hp == 1000.0, "B11 主目标 220% 加首跳，半径边缘只受 70% 和首跳，范围外不受影响", "")
	_check(primary.statuses.size() == 1 and edge.statuses.size() == 1 and not sim.has_status(immune, "burn") and immune.hp == 1000.0, "B11 命中的存活敌人灼烧，时停免掉伤害时不附加", "")
	sim.add_pact_stacks("A05", 50)
	sim._apply_status(primary, "vulnerability", 0.7, 0.5, fighter.uid)
	var start: float = sim.state.time
	sim.state.time = start + 0.49
	sim._update_statuses()
	_check(primary.hp == 928.0, "B11 首跳后等满半秒才继续结算", "")
	for tick in range(1, 7):
		sim.state.time = start + tick * 0.5
		sim._update_statuses()
	_check(primary.hp == 889.0 and edge.hp == 937.0 and not sim.has_status(primary, "burn"), "B11 加首跳共七跳，后续加攻不改变快照，易伤只作用在有效期内", "")
	sim._update_energy(2.0)
	sim._perform_attack(fighter, outside)
	_land_projectiles(sim)
	_check(fighter.energy == 2.0 and not fighter.enhanced_ready and outside.hp == 892.0 and sim.has_status(outside, "burn"), "B11 第二次施放后保留未充满的进度", "")


func _test_b11_burn_refresh(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B11", "cell": [8, 8]}, {"cardId": "B11", "cell": [7, 8]},
	], [_row("WARRIOR", "R4", 1)], {"enemyOverrides": {"WARRIOR": {"hp": 1000}}})
	sim.step(1.0 / 30.0)
	var first = sim.state.get_unit(1)
	var second = sim.state.get_unit(2)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	first.base_atk = 60.0
	sim._update_energy(4.0)
	var start: float = sim.state.time
	sim._perform_attack(first, enemy)
	_land_projectiles(sim)
	sim.state.time = start + 0.5
	sim._update_statuses()
	sim.state.time = start + 0.75
	sim._perform_attack(second, enemy)
	_land_projectiles(sim)
	_check(enemy.hp == 772.0 and enemy.statuses.size() == 1 and enemy.statuses[0].source_uid == second.uid and enemy.statuses[0].value == 6.0, "B11 重新施加立即跳一次，以新的弱灼烧替换旧数值和来源", "")
	sim.state.time = start + 1.0
	sim._update_statuses()
	_check(enemy.hp == 772.0 and is_equal_approx(enemy.statuses[0].expires_at, start + 3.75), "B11 刷新从这次施加重算时长，取消旧的下一跳", "")
	sim._kill(second)
	sim._cleanup()
	enemy.hp = 6.0
	sim.state.time = start + 1.25
	sim._update_statuses()
	var deaths: Array = sim.drain_fx().filter(func(row): return row.kind == "enemy_died")
	_check(not enemy.alive and sim.pacts.A02 == 4 and deaths.size() == 1 and deaths[0].killer == second.uid, "B11 阵亡后已施加的灼烧继续结算，保留新施法者的击杀归属", "")


func _test_b11_kill_credit(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B11", "cell": [8, 8]}, {"cardId": "B12", "cell": [7, 8]},
	], [_row("WARRIOR", "R4", 5)])
	sim.step(1.0 / 30.0)
	var fighter = sim.state.get_unit(1)
	var defender = sim.state.get_unit(2)
	var enemies: Array = sim.state.enemy_uids()
	var primary = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	var third = sim.state.get_unit(enemies[2])
	var leaked = sim.state.get_unit(enemies[3])
	var at_expiry = sim.state.get_unit(enemies[4])
	primary.hp = 50.0
	var second_hp: float = second.hp
	second.pos = primary.pos + Vector2(56, 0)
	third.pos = primary.pos + Vector2(112, 0)
	leaked.pos = primary.pos + Vector2(112, 0)
	at_expiry.pos = primary.pos + Vector2(112, 0)
	sim._update_energy(4.0)
	sim._perform_attack(fighter, primary)
	_land_projectiles(sim)
	_check(not primary.alive and second.hp == second_hp - 27.0 and sim.pacts.A02 == 4 and is_equal_approx(sim.effective_atk(fighter), 33.6), "B11 每次亲手击杀加四层，主目标死亡增加的攻击等下一次出伤", "")
	sim._apply_damage(fighter, third, 1000.0)
	_check(sim.pacts.A02 == 8, "B11 同场多次击杀各自增加四层", "")
	sim._start_active_skill(defender)
	second.hp = 6.0
	sim.state.time += 0.5
	sim._update_statuses()
	_check(not second.alive and sim.pacts.A02 == 10 and sim.pacts.A08 == 2 and sim.effective_pact_stacks("A02") == 30, "B12 改写灼烧击杀，只领取自己的两层杀人书与生命", "")
	sim._leak(leaked)
	_check(sim.pacts.A02 == 10 and sim.pacts.A08 == 2, "漏怪没有触发 B11 或 B12 的击杀叠层", "")
	var expiry: float = defender.skill_until
	sim.state.time = expiry - 0.5
	at_expiry.hp = 12.0
	sim._apply_periodic_damage(at_expiry, fighter, "burn", fighter.skill_config.periodicOnHit, 6.0, true)
	sim.state.time = expiry
	sim._update_statuses()
	sim._update_energy(0.0)
	_check(not at_expiry.alive and sim.pacts.A02 == 12 and sim.pacts.A08 == 4 and sim.effective_pact_stacks("A02") == 12, "同刻先结算灼烧击杀，再撤掉 B12 临时层", "")


func _test_b21_shop_scaling(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B21", "cell": [4, 8]}, {"cardId": "B12", "cell": [5, 8]}], [_row("WARRIOR", "R4", 3)], {
		"enemyOverrides": {"WARRIOR": {"hp": 1000}}, "pacts": {"A04": 10},
	})
	sim.step(1.0 / 30.0)
	var archer = sim.state.get_unit(1)
	var guard = sim.state.get_unit(2)
	var enemies: Array = sim.state.enemy_uids()
	var first = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	var outside = sim.state.get_unit(enemies[2])
	first.pos = archer.pos
	second.pos = archer.pos + Vector2(56, 0)
	outside.pos = archer.pos + Vector2(240, 0)
	_check(is_equal_approx(sim.effective_atk(archer), 27.5) and db.cards[&"B21"].pacts.is_empty(), "B21 读取商店盟约攻击加成，不获得成员身份", "")
	sim._start_active_skill(guard)
	_check(is_equal_approx(sim.effective_atk(archer), 32.5), "B21 实时读取 B12 提供的临时商店层", "")
	for _attack in range(5):
		sim._perform_attack(archer, first)
		_land_projectiles(sim)
	var hp: float = first.hp
	_check(archer.enhanced_ready and second.hp == second.max_hp, "B21 普攻五次后才准备强化", "")
	sim._perform_attack(archer, first)
	_land_projectiles(sim)
	_check(is_equal_approx(hp - first.hp, 65.0) and second.hp == 935.0 and outside.hp == 1000.0 and archer.energy == 0.0, "B21 强化同时命中两个有效目标，攻击后技力归零", "")


func _test_b22_charge(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B22", "cell": [5, 8]}], [_row("WARRIOR", "R4", 3)], {
		"enemyOverrides": {"WARRIOR": {"hp": 1000}}, "pacts": {"A03": 20, "A07": 10},
	})
	sim.step(1.0 / 30.0)
	var caster = sim.state.get_unit(1)
	var enemies: Array = sim.state.enemy_uids()
	var first = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	var outside = sim.state.get_unit(enemies[2])
	var distant: Vector2 = caster.pos + Vector2(240, 0)
	for enemy in [first, second, outside]:
		enemy.pos = distant
	caster.energy = 0.0
	sim._update_energy(10.0)
	_check(is_equal_approx(caster.energy, 13.0), "B22 自然回复同时读取全队回转和自身回合层", "")
	sim._update_energy(100.0)
	_check(caster.energy == 60.0 and caster.skill_until == 0.0, "B22 空场蓄到两段上限仍不放技能", "")

	first.pos = caster.pos
	second.pos = caster.pos + Vector2(56, 0)
	caster.energy = 59.0
	sim._update_energy(0.0)
	_check(caster.energy == 29.0 and caster.skill_until > sim.state.time and caster.active_skill_overrides.is_empty(), "B22 59 点有目标立刻使用普通版，保留 29 点", "")
	sim._perform_attack(caster, first)
	_land_projectiles(sim)
	_check(first.hp == 980.0 and second.hp == 980.0 and outside.hp == 1000.0 and is_equal_approx(sim._status_value(first, "slow"), 0.3), "B22 普通版群攻附带 30% 减速", "")
	sim._update_energy(1.0)
	_check(caster.energy == 29.0, "B22 技能期间不回复技力", "")
	sim.state.time = caster.skill_until
	sim._update_statuses()
	sim._update_energy(1.0)
	_check(is_equal_approx(caster.energy, 0.3) and caster.skill_until > sim.state.time, "B22 到期从保留的 29 点继续回复", "")

	sim.state.time = caster.skill_until
	caster.energy = 60.0
	sim._update_energy(0.0)
	sim._perform_attack(caster, first)
	_land_projectiles(sim)
	_check(caster.energy == 0.0 and first.hp == 954.0 and sim.has_status(first, "root") and not sim.has_status(first, "slow"), "B22 两段版扣 60，攻击 +30% 并把减速替换为束缚", "")
	var prior_distance: float = first.route_distance
	sim._move_and_block(1.0 / 30.0)
	_check(first.route_distance == prior_distance and not sim._cannot_act(first), "束缚只阻止移动，保留攻击和技能权限", "")
	sim.state.time += 1.01
	sim._update_statuses()
	_check(not sim.has_status(first, "root"), "B22 每次命中的束缚只维持一秒", "")


func _test_b23_reflection(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B23", "cell": [9, 8]}], [_row("WARRIOR", "R4", 1)], {
		"enemyOverrides": {"WARRIOR": {"hp": 1000}}, "pacts": {"A08": 100},
	})
	sim.step(1.0 / 30.0)
	var defender = sim.state.get_unit(1)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	enemy.pos = defender.pos + Vector2(27, 0)
	_check(sim._find_blocker(enemy) == defender and is_equal_approx(defender.block_range,0.5), "B23在直径1格攻击范围内阻挡", "")
	sim._perform_attack(defender, enemy)
	_land_projectiles(sim)
	_check(enemy.hp == 970.0, "B23 的普通伤害在 100 层生命时必定翻倍", "")
	sim._start_active_skill(defender)
	defender.target_uid = enemy.uid
	defender.attack_progress = 1.0
	enemy.blocked_by = defender.uid
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(enemy.hp == 970.0 and defender.block_capacity == 4, "B23 技能期间停止普攻并增加一格阻挡", "")
	enemy.skill_config = {"reflectRatio": 2.0}
	enemy.skill_until = sim.state.time + 10.0
	sim._apply_status(enemy, "vulnerability", 1.0, 0.5, defender.uid)
	sim._apply_damage(enemy, defender, 50.0)
	_check(defender.hp == 150.0 and enemy.hp == 670.0, "B23 的反伤可暴击、受目标易伤影响且不会反弹回来", "")
	sim._apply_damage(enemy, defender, 0.0)
	_check(enemy.hp == 670.0, "B23 零伤不触发反伤", "")


func _test_b14_ranged_skill(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B14", "cell": [5, 5]}], [_row("WARRIOR", "R4", 3)])
	sim.step(BattleClock.STEP)
	var fighter = sim.state.get_unit(1)
	var enemies: Array = sim.state.enemy_uids()
	for index in range(enemies.size()):
		sim.state.get_unit(enemies[index]).pos = fighter.pos + Vector2.RIGHT * Geometry.CELL_SIZE * (index + 1)
	sim._target_allies()
	_check(fighter.target_uid in enemies, "B14未开技能时在直径6格内选取目标", "")
	fighter.energy = 30.0
	sim._update_energy(0.0)
	sim._target_allies()
	fighter.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	var hits := 0
	for uid in enemies:
		var enemy = sim.state.get_unit(uid)
		if enemy.hp < enemy.max_hp:
			hits += 1
	_check(hits == 2 and is_equal_approx(sim.effective_range(fighter), 3.0)
		and is_equal_approx(sim.effective_atk(fighter), fighter.base_atk * 1.5)
		and is_equal_approx(sim.effective_interval(fighter), fighter.base_interval / 1.7),
		"B14技能保持直径6格，同时攻击两人，攻速和攻击分别生效", "")
	sim.state.time = fighter.skill_until
	sim._tick_timed_skill(fighter)
	_check(is_equal_approx(sim.effective_range(fighter), 3.0) and sim.effective_range_pattern(fighter) == &"",
		"B14技能到期保持直径6格", "")


func _test_b29_timed_heal(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B29", "cell": [5, 5]},
		{"cardId": "B20", "cell": [5, 4]},
		{"cardId": "B25", "cell": [5, 8]},
	], [_row("WARRIOR", "R4", 1)])
	sim.step(BattleClock.STEP)
	var healer = sim.state.get_unit(1)
	var nearby = sim.state.get_unit(2)
	var outside = sim.state.get_unit(3)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	enemy.pos = healer.pos
	healer.energy = 20.0
	sim._update_energy(0.0)
	healer.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(healer.attack_progress == 1.0 and enemy.hp == enemy.max_hp, "B29 无可治疗目标时等待，技能期间停止伤害攻击", "")
	nearby.hp = 10.0
	outside.hp = 1.0
	outside.pos=healer.pos+Vector2(4.0*56.0,0)
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(nearby.hp == 15.0 and outside.hp == 1.0 and healer.heal_uses_left == 0
		and is_equal_approx(healer.skill_until - sim.state.time, 15.0),
		"B29 只治疗范围内目标，每次恢复 50% 攻击力，持续 15 秒", "")
	sim.state.time = healer.skill_until
	sim._tick_timed_skill(healer)
	sim._target_allies()
	healer.attack_progress = 1.0
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(enemy.hp < enemy.max_hp, "B29 治疗到期恢复普通攻击", "")


func _test_b13_defense(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B13", "cell": [5, 8]}], [_row("WARRIOR", "R4", 1)], {"enemyOverrides": {"WARRIOR": {"hp": 1000}}})
	sim.step(1.0 / 30.0)
	var guard = sim.state.get_unit(1)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	sim._start_active_skill(guard)
	sim._apply_damage(enemy, guard, 100.0)
	_check(guard.hp == 60.0 and enemy.hp == 979.0, "B13 先减伤 30% 再按实际伤害的 30% 反弹", "")
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(guard.hp == 63.0 and guard.energy == 0.0, "B13 每秒按最大生命恢复 2% 后取整，技能中不回技力", "")


func _test_b31_first_attack(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B31", "cell": [5, 8]}], [_row("WARRIOR", "R4", 1)], {"enemyOverrides": {"WARRIOR": {"hp": 1000}}})
	sim.step(1.0 / 30.0)
	var guard = sim.state.get_unit(1)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	sim.state.time = 40.0
	sim._attack(2.0)
	_land_projectiles(sim)
	_check(guard.skill_until == 0.0 and not guard.first_attack_started, "B31 空场不消耗首次攻击的持续时间", "")
	enemy.pos=guard.pos+Vector2(20,0)
	enemy.blocked_by = guard.uid
	guard.target_uid = enemy.uid
	sim._attack(0.0)
	_land_projectiles(sim)
	_check(enemy.hp == 992.0 and guard.skill_until == 70.0 and sim.effective_interval(guard) == 1.0, "B31 首次攻击前加 50% 攻击和 100% 攻速", "")
	sim.state.time = 71.0
	sim._update_energy(0.0)
	sim._attack(2.0)
	_land_projectiles(sim)
	_check(enemy.hp == 987.0 and guard.skill_until == 0.0 and sim.effective_interval(guard) == 2.0, "B31 增益到期后不重复触发", "")


func _test_scenario(db) -> void:
	var loadout = BattleLoadout.from_scenario("res://content/demo/scenarios/sandbox_01.json", db)
	_check(loadout.errors.is_empty(), "沙盒场景加载无错误", _join(loadout.errors))

	var sim = BattleSim.new()
	var ok: bool = sim.setup(loadout)
	_check(ok, "BattleSim.setup 成功", _join(sim.errors))
	_check(sim.state.routes.size() == 6, "6 条路线", str(sim.state.routes.size()))
	_check(sim.state.ally_uids().size() == 4, "4 个友方", str(sim.state.ally_uids().size()))
	_check(sim.state.director.total_count() == 5, "共 5 个敌人", str(sim.state.director.total_count()))


func _test_scenario_finishes(db) -> void:
	var loadout = BattleLoadout.from_scenario("res://content/demo/scenarios/sandbox_01.json", db)
	var sim = BattleSim.new()
	sim.setup(loadout)
	_step_for(sim, 120.0)
	print("  scenario: result=%s time=%.1fs base=%d" % [str(sim.state.result), sim.state.time, sim.state.base_hp])
	_check(str(sim.state.result) != "", "沙盒在 120s 内分出胜负", str(sim.state.result))


func _test_b24_high_ground_attacks(db) -> void:
	var sim = _make_card_sim(
		db,
		[{"cardId": "B24", "cell": [6, 8]}],
		[{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}],
		{"enemyOverrides": {"WARRIOR": {"hp": 9999, "atk": 0}}}
	)
	_step_for(sim, 25.0)
	var dealt := 0.0
	for value in sim.state.damage_by_ally.values():
		dealt += float(value)
	_check(dealt > 0.0, "地面近战B24能攻击", str(dealt))


func _test_area_attack_and_charge_heal(db) -> void:
	var placements := [
		{"cardId": "B24", "cell": [6, 8]},
		{"cardId": "B25", "cell": [5, 8]},
		{"cardId": "B25", "cell": [4, 8]},
	]
	var sim = _make_card_sim(db, placements, [_row("WARRIOR", "R4", 3)])
	sim.step(1.0 / 30.0)
	var allies: Array = sim.state.ally_uids()
	var archer = sim.state.get_unit(allies[0])
	var healer = sim.state.get_unit(allies[1])
	var teammate = sim.state.get_unit(allies[2])
	var enemies: Array = sim.state.enemy_uids()
	var first = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	var outside = sim.state.get_unit(enemies[2])
	first.pos = archer.pos
	second.pos = archer.pos + Vector2(56, 0)
	outside.pos = archer.pos + Vector2(224, 0)
	archer.energy = 30.0
	sim._update_energy(0.0)
	_check(archer.skill_until > sim.state.time and archer.energy == 0.0, "B24 满技力开启群攻并清空技力", "")
	sim._perform_attack(archer, first)
	_land_projectiles(sim)
	_check(first.hp < first.max_hp and second.hp < second.max_hp and outside.hp == outside.max_hp, "B24 群攻只命中范围内所有敌人", "")
	sim._update_energy(1.0)
	_check(archer.energy == 0.0, "群攻期间不回复技力", "")
	sim.state.time = archer.skill_until
	sim._update_energy(1.0)
	_check(archer.energy == 1.0, "群攻到期恢复技力回复", "")
	_check(healer.block_capacity == 4 and is_equal_approx(healer.energy, 2.0 + 1.0 / 30.0), "B25 阻挡 4 并自然回复技力", "")
	sim._update_energy(30.0)
	_check(healer.energy == 20.0, "满血友军时储存两份充能", "")
	teammate.energy = 0.0
	healer.hp = 20.0
	teammate.hp = 10.0
	sim._update_energy(0.0)
	_check(teammate.hp == 15.0 and healer.hp == 20.0, "B25 优先治疗范围内当前生命最低的友军", "")
	_check(healer.energy == 10.0, "成功治疗仅消耗一份充能", "")


func _test_timed_skills(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B18", "cell": [5, 4]},
		{"cardId": "B20", "cell": [5, 6]},
		{"cardId": "B26", "cell": [5, 5]},
	], [_row("WARRIOR", "R4", 1), _row("ARCHER", "R4", 1)], {"enemyOverrides": {"ARCHER": {"hp": 100}}})
	sim.step(1.0 / 30.0)
	var allies: Array = sim.state.ally_uids()
	var fighter = sim.state.get_unit(allies[0])
	var bruiser = sim.state.get_unit(allies[1])
	var archer = sim.state.get_unit(allies[2])
	for _hit in range(20):
		sim._apply_damage(null, fighter, 1.0)
	bruiser.hp = 35.0
	bruiser.energy = 30.0
	archer.energy = 30.0
	sim._update_energy(0.0)
	_check(is_equal_approx(sim.effective_atk(fighter), fighter.base_atk * 1.5), "B18 受击回技力并开启攻击增益", "")
	_check(bruiser.hp == 105.0 and bruiser.max_hp == 140.0, "B20 生命翻倍保持已损生命", "")
	var report: Dictionary = sim.build_report()
	_check(report.allies[1].hp == 53.0 and report.allies[1].max_hp == 70.0, "战后报告按比例撤掉 B20 临时生命", "")
	sim.state.time += 1.0
	sim._update_energy(0.0)
	_check(fighter.hp == 63.0 and fighter.energy == 0.0, "B18 每秒恢复上限的 4% 后取整，期间不回复技力", "")
	var enemies: Array = sim.state.enemy_uids()
	var melee = sim.state.get_unit(enemies[0])
	var ranged = sim.state.get_unit(enemies[1])
	melee.pos = archer.pos
	ranged.pos = archer.pos + Vector2(56, 0)
	melee.route_distance = 300.0
	_check(sim._pick_ranged_target(archer) == ranged.uid, "B26 开技能优先攻击范围内远程", "")
	var hp: float = ranged.hp
	sim._deal_damage(archer, ranged)
	_check(hp - ranged.hp == 29.0, "B26 加攻与对远程增伤相乘后再取整", "")
	sim.state.time = archer.skill_until
	sim._tick_timed_skill(archer)
	hp = ranged.hp
	sim._deal_damage(archer, ranged)
	_check(hp - ranged.hp == 20.0 and sim.effective_atk(archer) == 15.0, "B26 技能结束后保留对远程增伤特性", "")


func _test_heal_uses_and_two_targets(db) -> void:
	var sim = _make_card_sim(db, [
		{"cardId": "B17", "cell": [5, 8]},
		{"cardId": "B28", "cell": [5, 4]},
	], [_row("WARRIOR", "R4", 2)], {"enemyOverrides": {"WARRIOR": {"hp": 100}}})
	sim.step(1.0 / 30.0)
	var allies: Array = sim.state.ally_uids()
	var healer = sim.state.get_unit(allies[0])
	var archer = sim.state.get_unit(allies[1])
	healer.energy = 25.0
	sim._update_energy(0.0)
	sim._attack_as_healer(healer, 2.0)
	_land_projectiles(sim)
	_check(healer.heal_uses_left == 5, "B17 没有伤员时不消耗治疗次数", "")
	healer.hp = 30.0
	for _pulse in range(5):
		sim._attack_as_healer(healer, 2.0)
		_land_projectiles(sim)
	_check(healer.heal_uses_left == 0 and healer.hp == 50.0, "B17 五次治疗后结束技能", "")
	var enemies: Array = sim.state.enemy_uids()
	var first = sim.state.get_unit(enemies[0])
	var second = sim.state.get_unit(enemies[1])
	first.pos = archer.pos
	second.pos = archer.pos + Vector2(56, 0)
	sim._gain_energy(archer, 5.0)
	sim._perform_attack(archer, first)
	_land_projectiles(sim)
	_check(first.hp == 77.0 and second.hp == 77.0 and archer.energy == 0.0, "B28 强化普攻命中两目标且只结算一次技力", "")


func _test_battle_terrain(db) -> void:
	var data := {
		"battle": 1,
		"baseHp": 10,
		"seed": 1,
		"statScale": 1.0,
		"allies": [{"cardId": "B28", "cell": [5, 8]}],
		"spawns": _dummy_spawn(),
	}
	var loadout = BattleLoadout.from_dict(data, db)
	var sim = BattleSim.new()
	var ok: bool = sim.setup(loadout)
	_check(not ok and not sim.errors.is_empty(), "高台卡放在地面会被拒绝", str(sim.errors))
	loadout.allies[0]["cell"] = Vector2i(5, 5)
	loadout.allies[0]["skill"]["blockBonus"] = 1
	_check(not sim.setup(loadout) and sim.state.ally_uids().is_empty(), "战斗入口拒绝技能开启后才有阻挡的高台落点", str(sim.errors))


func _test_route_terrain(db) -> void:
	var waves := []
	for route_id in db.route_ids():
		waves.append(_row("WARRIOR", str(route_id), 1))
	var sim = _make_sim(db, waves, [], 10)
	var walkable := true
	for _tick in range(2400):
		sim.step(1.0 / 30.0)
		for uid in sim.state.enemy_uids():
			var enemy = sim.state.get_unit(uid)
			var mark := Geometry.cell_mark(sim.state.map, Geometry.world_to_cell(enemy.pos))
			walkable = walkable and mark in Geometry.ENEMY_TERRAIN
		if sim.state.result != &"":
			break
	_check(walkable and sim.state.director.spawned_count() == 6 and sim.state.damage_to_base == 6, "六条路线实际行走均只经过地面、入口和大本营", str(sim.errors))

	var loadout = sim.loadout
	loadout.map = db.map.duplicate(true)
	var row: String = loadout.map.cells[8]
	loadout.map.cells[8] = row.substr(0, 8) + "G" + row.substr(9)
	var ok: bool = sim.setup(loadout)
	sim.step(1.0 / 30.0)
	_check(not ok and _join(sim.errors).contains("R4 经过高台 G (8,8)") and sim.state.tick == 0, "折线路段中间出现高台时拒绝启动战斗", str(sim.errors))

	var corner := {"cells": ["DG", "DD"], "routes": [{"id": "T", "pathXY": [{"x": 0, "y": 0}, {"x": 1, "y": 1}]}]}
	_check(not Geometry.route_terrain_errors(corner).is_empty(), "斜着擦过高台角的路线也会被校验", "")


func _test_enemy_override(db) -> void:
	var data := {
		"battle": 1,
		"baseHp": 10,
		"enemyOverrides": {"WARRIOR": {"hp": 999, "atk": 7}},
		"allies": [],
		"spawns": [],
	}
	var loadout = BattleLoadout.from_dict(data, db)
	_check(loadout.errors.is_empty(), "enemyOverrides 无错误", _join(loadout.errors))
	_check(loadout.enemy_defs[&"WARRIOR"].hp == 999.0, "WARRIOR hp 覆盖为 999", str(loadout.enemy_defs[&"WARRIOR"].hp))
	_check(loadout.enemy_defs[&"WARRIOR"].atk == 7.0, "WARRIOR atk 覆盖为 7", str(loadout.enemy_defs[&"WARRIOR"].atk))
	_check(loadout.enemy_defs[&"ARCHER"].hp == 40.0, "未覆盖的 ARCHER 保持 40", str(loadout.enemy_defs[&"ARCHER"].hp))

	var partial := {
		"battle": 1, "baseHp": 10,
		"enemyOverrides": {"WARRIOR": {"hp": 999}},
		"allies": [], "spawns": [],
	}
	var partial_loadout = BattleLoadout.from_dict(partial, db)
	_check(partial_loadout.enemy_defs[&"WARRIOR"].atk == 20.0, "只覆盖 hp 时 atk 保持 20", str(partial_loadout.enemy_defs[&"WARRIOR"].atk))


func _test_enemy_mutation_stats(db) -> void:
	var cases := [
		["WARRIOR", [50.0, 10.0, 1.5], [100.0, 20.0, 1.5]],
		["ARCHER", [40.0, 15.0, 1.5], [40.0, 30.0, 1.5]],
		["ASSASSIN", [60.0, 15.0, 1.0], [60.0, 15.0, 0.75]],
		["TANK", [100.0, 10.0, 2.0], [200.0, 10.0, 2.0]],
		["SUPPORT", [50.0, 10.0, 2.0], [50.0, 10.0, 2.0]],
	]
	var rows: Array = []
	for row in cases:
		var wave := _row(row[0], "R4", 2)
		wave["mutationSlots"] = [1]
		rows.append(wave)
	rows.append(_row("WARRIOR", "R4", 1))
	var sim = _make_sim(db, rows, [], 10)
	sim.step(BattleClock.STEP)
	if not sim.errors.is_empty() or sim.state.enemy_uids().size() != 11:
		_check(false, "变异比较场加载并按序入场", str(sim.errors))
		return
	for i in range(cases.size()):
		var normal = sim.state.get_unit(2 * i + 1)
		var mutant = sim.state.get_unit(2 * i + 2)
		_check(not normal.mutated and mutant.mutated and mutant.name.begins_with("精英·")
			and [normal.hp, normal.atk, normal.interval] == cases[i][1]
			and [mutant.hp, mutant.atk, mutant.interval] == cases[i][2],
			"%s 普通用基础属性，第二个实例应用原表增量" % cases[i][0], "")
	var normal_wave = sim.state.get_unit(11)
	_check(normal_wave.hp == 50.0 and normal_wave.atk == 10.0 and not normal_wave.mutated,
		"未指定精英的旧波次使用小怪面板", "")
	var preview: Array = sim.state.director.preview()
	_check(preview[0].mutationSlots == [1] and sim.state.get_unit(2).attack_heal_on_damage == 10.0
		and sim.state.get_unit(4).attack_splash_damage == 10.0 and sim.state.get_unit(6).blink_cooldown == 10.0
		and sim.state.get_unit(8).blocker_stun_cooldown == 15.0 and sim.enemy_support._casters.has(10),
		"各职业的精英获得专用技能，包括面板无增量的辅助", "")
	_check(sim.state.get_unit(1).attack_heal_on_damage == 0.0 and sim.state.get_unit(3).attack_splash_damage == 0.0
		and sim.state.get_unit(3).attack_damage_over_time.is_empty() and sim.state.get_unit(5).blink_cooldown == 0.0
		and sim.state.get_unit(7).blocker_stun_cooldown == 0.0 and not sim.enemy_support._casters.has(9),
		"五个职业的小怪入场时均不获得技能", "")
	var invalid := _row("WARRIOR", "R4", 1)
	invalid["mutationSlots"] = [0, 0]
	var invalid_sim = _make_sim(db, [invalid], [], 10)
	_check(not invalid_sim.errors.is_empty(), "相同出场序号重复标记会被拒绝", str(invalid_sim.errors))


func _test_round_start_stacks(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B17", "cell": [5, 8]}], _dummy_spawn(), {"hand": ["B18"]})
	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	var base_atk: float = ally.base_atk
	sim.simulate_round_start()
	_check(int(sim.pacts.get("A08", 0)) == 10, "B17 准备开始 A08+10", str(sim.pacts.get("A08", 0)))
	_check(int(sim.pacts.get("A05", 0)) == 10, "B18 手牌准备开始 A05+10", str(sim.pacts.get("A05", 0)))
	_check(is_equal_approx(sim.effective_atk(ally), base_atk * 1.1), "A05 10 层使攻击 +10%", str(sim.effective_atk(ally)))


func _test_trigger_order(db) -> void:
	var sim = _make_card_sim(db, [{"cardId": "B17", "cell": [5, 8]}], _dummy_spawn(), {"hand": ["B18"]})
	sim.simulate_round_start()
	var cards: Array = []
	for record in sim.ability_engine.log:
		cards.append(record["card"])
	_check(cards.size() >= 2 and cards[0] == "B17" and cards[1] == "B18", "场上先于手牌", str(cards))


func _test_b29_enter_hand(db) -> void:
	var sim = _make_card_sim(db, [], _dummy_spawn(), {"hand": ["B29"], "deck": []})
	var before: int = sim.deck.size()
	_check(sim.simulate_enter_hand(&"B29"), "模拟 B29 入手", "")
	_check(sim.deck.size() == before + 1, "B29 入手复制一张进牌组", str(sim.deck.size()))
	var logged := false
	for record in sim.ability_engine.log:
		if record["card"] == "B29" and record["trigger"] == "enter_hand":
			logged = true
	_check(logged, "B29 触发 enter_hand 日志", "")


func _test_b19_enhanced(db) -> void:
	var sim = _make_card_sim(
		db,
		[{"cardId": "B19", "cell": [6, 8]}],
		[{"battle": 1, "time": 0.0, "enemyId": "ARCHER", "count": 1, "routeId": "R5", "interval": 0.0}],
		{"enemyOverrides": {"ARCHER": {"hp": 9999, "atk": 0}}, "pacts": {"A07": 0}}
	)
	var found := false
	for _i in range(30 * 30):
		sim.step(1.0 / 30.0)
		for record in sim.ability_engine.log:
			if record["card"] == "B19" and record["trigger"] == "skill_activate":
				found = true
				break
		if found:
			break
	_check(found, "B19 强化普攻触发 skill_activate", "")
	_check(int(sim.pacts.get("A07", 0)) == 5, "B19 技能开启 A07+5", str(sim.pacts.get("A07", 0)))
	_step_for(sim, 0.7)
	var slowed := false
	for uid in sim.state.enemy_uids():
		if sim.has_status(sim.state.get_unit(uid), "slow"):
			slowed = true
	_check(slowed, "B19 命中施加减速", "")


func _test_b30_enhanced(db) -> void:
	var sim = _make_card_sim(
		db,
		[{"cardId": "B30", "cell": [6, 9]}],
		[{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}],
		{"enemyOverrides": {"WARRIOR": {"hp": 9999, "atk": 0}}}
	)
	# Check the moment an empowered shot fires. At an arbitrary later time the
	# next shot may already be charged while the target has left the new range.
	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	for _i in range(30 * 30):
		sim.step(1.0 / 30.0)
		if ally.hp < ally.max_hp - 0.5:
			break
	_check(ally != null and ally.hp < ally.max_hp - 0.5, "B30 强化攻击自损约 10%", "%s/%s" % [ally.hp if ally != null else -1, ally.max_hp if ally != null else -1])
	_check(ally != null and not ally.enhanced_ready, "B30 强化攻击后清空准备", "")


func _test_b32_stun(db) -> void:
	var sim = _make_card_sim(
		db,
		[{"cardId": "B32", "cell": [6, 9]}],
		[{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "count": 1, "routeId": "R4", "interval": 0.0}],
		{"enemyOverrides": {"WARRIOR": {"hp": 9999, "atk": 0}}}
	)
	var found := false
	for _i in range(30 * 30):
		sim.step(1.0 / 30.0)
		for record in sim.ability_engine.log:
			if record["card"] == "B32" and record["trigger"] == "skill_activate":
				found = true
				break
		if found:
			break
	_check(found, "B32 强化普攻触发 skill_activate", "")
	_check(int(sim.pacts.get("A05", 0)) == 1, "B32 技能开启 A05+1", str(sim.pacts.get("A05", 0)))
	_step_for(sim, 0.35)
	var stunned := false
	for uid in sim.state.enemy_uids():
		if sim.has_status(sim.state.get_unit(uid), "stun"):
			stunned = true
	_check(stunned, "B32 命中施加眩晕", "")


func _test_director_zero_interval() -> void:
	var event = SpawnEvent.new({
		"battle": 1, "time": 0.0, "enemyId": "WARRIOR",
		"routeId": "R4", "count": 3, "interval": 0.0,
	}, 1)
	var director = SpawnDirector.new()
	director.setup([event])
	director.start()
	director.advance(1.0 / 30.0)

	var requests = director.drain_requests()
	_check(requests.size() == 3, "interval=0 同一 tick 连发 3 个", str(requests.size()))
	_check(director.is_all_spawned(), "全部已生成", "")
	_check(not director.is_cleared(), "未清空前 is_cleared=false", "")

	for request in requests:
		director.notify_enemy_finished(request.token)
	_check(director.is_cleared(), "全部结束后 is_cleared=true", "")


func _test_director_interval() -> void:
	var event = SpawnEvent.new({
		"battle": 1, "time": 0.0, "enemyId": "WARRIOR",
		"routeId": "R4", "count": 3, "interval": 1.5,
	}, 1)
	var director = SpawnDirector.new()
	director.setup([event])
	director.start()

	var times: Array[float] = []
	var elapsed := 0.0
	for _i in range(150):
		director.advance(1.0 / 30.0)
		elapsed += 1.0 / 30.0
		for request in director.drain_requests():
			times.append(elapsed)

	_check(times.size() == 3, "interval=1.5 共生成 3 个", str(times.size()))
	if times.size() == 3:
		_check(absf(times[1] - times[0] - 1.5) < 0.05, "第二只在 1.5s 后", "%s" % [times])
		_check(absf(times[2] - times[0] - 3.0) < 0.05, "第三只在 3.0s 后", "%s" % [times])


func _test_director_cap_and_idempotent() -> void:
	var event = SpawnEvent.new({
		"battle": 1, "time": 0.0, "enemyId": "WARRIOR",
		"routeId": "R4", "count": 3, "interval": 0.0,
	}, 1)
	var director = SpawnDirector.new()
	director.setup([event], 1)
	director.start()

	var cleared_box := [0]
	director.cleared.connect(func(): cleared_box[0] += 1)

	director.advance(1.0 / 30.0)
	var first = director.drain_requests()
	_check(first.size() == 1, "enemy_cap=1 只发 1 个", str(first.size()))

	director.notify_enemy_finished(first[0].token)
	director.notify_enemy_finished(first[0].token)
	director.advance(1.0 / 30.0)
	var second = director.drain_requests()
	_check(second.size() == 1, "腾出位置后继续发", str(second.size()))

	director.notify_enemy_finished(second[0].token)
	director.advance(1.0 / 30.0)
	var third = director.drain_requests()
	_check(third.size() == 1, "第三次继续发", str(third.size()))

	director.notify_enemy_finished(third[0].token)
	_check(cleared_box[0] == 1, "cleared 只发一次", str(cleared_box[0]))
	_check(director.active_count() == 0, "重复通知不会把存活数减成负数", str(director.active_count()))


func _test_director_order() -> void:
	var rows := [
		{"battle": 1, "time": 0.0, "enemyId": "ARCHER", "routeId": "R5", "count": 1, "interval": 0.0},
		{"battle": 1, "time": 0.0, "enemyId": "WARRIOR", "routeId": "R4", "count": 1, "interval": 0.0},
	]
	var events = SpawnCatalog.build(rows, 1)
	var director = SpawnDirector.new()
	director.setup(events)
	director.start()
	director.advance(1.0 / 30.0)
	var requests = director.drain_requests()
	_check(requests.size() == 2, "同时间两条事件都发", str(requests.size()))
	if requests.size() == 2:
		_check(str(requests[0].enemy_id) == "ARCHER", "同一时间按表内行号排序", str(requests[0].enemy_id))


func _test_block_holds(db) -> void:
	var allies := [_ally("T", Vector2i(5, 8), 1000.0, 1.0, 0.0, 2, "melee")]
	var rows := [_row("WARRIOR", "R4", 1)]
	var sim = _make_sim(db, rows, allies, 10)
	_step_for(sim, 16.0)

	var blocked := 0
	for uid in sim.state.enemy_uids():
		if sim.state.get_unit(uid).blocked_by != 0:
			blocked += 1
	_check(blocked > 0, "敌人被 (5,8) 的友方挡住", str(blocked))


func _test_block_and_win(db) -> void:
	var allies := [_ally("T", Vector2i(5, 8), 1000.0, 100.0, 0.0, 2, "melee")]
	var rows := [_row("WARRIOR", "R4", 1)]
	var sim = _make_sim(db, rows, allies, 10)
	_check(sim.state.remaining_enemy_count() == 1 and sim.state.enemies_killed == 0, "开战时剩余怪物包含未出场与存活敌人", "")
	_step_for(sim, 30.0)
	_check(str(sim.state.result) == "win", "阻挡者击杀后胜利", str(sim.state.result))
	_check(sim.state.remaining_enemy_count() == 0 and sim.state.enemies_killed == 1, "击杀敌人后剩余归零并累计击杀", "")
	_check(float(sim.state.damage_by_ally.get(sim.state.ally_uids()[0], 0.0)) > 0.0, "伤害记在友方身上", "")


func _test_leak_and_lose(db) -> void:
	var rows := [_row("WARRIOR", "R4", 1)]
	var sim = _make_sim(db, rows, [], 1)
	_check(sim.state.remaining_enemy_count() == 1 and sim.state.enemies_killed == 0, "漏怪前剩余怪物为 1", "")
	_step_for(sim, 30.0)
	_check(str(sim.state.result) == "lose", "漏怪导致失败", str(sim.state.result))
	_check(sim.state.base_hp <= 0, "大本营归零", str(sim.state.base_hp))
	_check(sim.state.damage_to_base == 1, "漏怪扣 1 血", str(sim.state.damage_to_base))
	_check(sim.state.remaining_enemy_count() == 0 and sim.state.enemies_killed == 0, "漏怪不计入击杀但会减少剩余", "")


func _test_ranged_enemy(db) -> void:
	var allies := [_ally("B", Vector2i(7, 7), 1000.0, 0.0, 0.0, 0, "melee")]
	var rows := [_row("ARCHER", "R5", 1)]
	var sim = _make_sim(db, rows, allies, 10)
	_step_for(sim, 20.0)

	var ally = sim.state.get_unit(sim.state.ally_uids()[0])
	_check(ally != null and ally.hp < ally.max_hp, "远程敌人停下并攻击友方", "%s/%s" % [ally.hp if ally != null else -1, ally.max_hp if ally != null else -1])


func _test_ranged_enemy_advance(db) -> void:
	var sim := BattleSim.new()
	sim.setup(BattleLoadout.from_scenario("res://content/demo/scenarios/archer_01.json", db))
	var target = sim.state.get_unit(1)
	while target.hp == target.max_hp and sim.state.time < 4.0:
		sim.step(BattleClock.STEP)
	var archer = sim.state.get_unit(5)
	var start: float = archer.route_distance
	var hp_after_shot: float = target.hp
	_check(hp_after_shot < target.max_hp and archer.motion_state==&"recover",
		"射手每发普攻后先进入回正", "")
	sim._move_and_block(0.25)
	_check(archer.route_distance == start and target.hp == hp_after_shot,
		"射手回正时保持站定", "")
	_check(archer.motion_state==&"recover" and archer.stopped,
		"射手射后先站定回正，不在发射动作中滑行", "")
	sim.state.time=maxf(sim.state.time,archer.attack_recovery_until+0.001)
	sim._move_and_block(0.10)
	_check(archer.route_distance>start and archer.motion_state==&"walk",
		"回正后冷却期间继续行进", "")
	archer.attack_progress=1.0
	sim._move_and_block(BattleClock.STEP)
	sim._attack(0.30) # The reacquired target now gets a real aiming windup.
	_land_projectiles(sim)
	_check(target.hp < hp_after_shot and archer.motion_state==&"recover" and archer.route_distance-start<Geometry.CELL_SIZE,
		"下一发就绪后重新瞄准攻击，无需走满两格", "")


func _test_archer_splash_and_wound(db) -> void:
	var scenario = BattleLoadout.from_scenario("res://content/demo/scenarios/archer_01.json", db)
	var second_wave := _row("ARCHER", "R4", 1)
	second_wave.time = 2.0
	second_wave["mutationSlots"] = [0]
	scenario.spawn_rows.append(second_wave)
	var sim := BattleSim.new()
	if not sim.setup(scenario):
		_check(false, "射手试验场景加载", str(sim.errors))
		return
	var primary = sim.state.get_unit(1)
	var cardinal = sim.state.get_unit(2)
	var diagonal = sim.state.get_unit(3)
	var outside = sim.state.get_unit(4)
	for _tick in range(90):
		sim.step(BattleClock.STEP)
		if primary.hp < primary.max_hp:
			break
	var archer = sim.state.get_unit(5)
	_check(primary.hp == 970.0 and cardinal.hp == 990.0 and diagonal.hp == 990.0 and outside.hp == 1000.0,
		"射手首发命中主目标，正邻格和斜邻格各受固定 10 伤，外圈保持满血", "")
	_check(sim.has_status(primary, "arrow_wound") and cardinal.statuses.is_empty() and diagonal.statuses.is_empty(),
		"只有实际扣血的主目标获得箭伤", "")
	sim._apply_status(archer, "stun", 10.0, 0.0, 0)
	_step_for(sim, 0.9)
	_check(primary.hp == 970.0, "首次命中满一秒前没有箭伤跳伤", str(primary.hp))
	var second_archer = sim.state.get_unit(6)
	sim._apply_status(second_archer, "stun", 10.0, 0.0, 0)
	sim._perform_attack(second_archer, primary)
	_land_projectiles(sim)
	_step_for(sim, 0.1)
	_check(primary.hp == 935.0 and primary.statuses.size() == 1 and primary.statuses[0].source_uid == second_archer.uid
		and primary.statuses[0].stacks == 1,
		"另一名射手刷新同一份箭伤及来源，保留首次命中的每秒跳伤时点", str(primary.hp))
	_step_for(sim, 5.0)
	_check(primary.hp == 915.0 and not sim.has_status(primary, "arrow_wound"),
		"停止补箭后，持续效果按刷新时长到期", str(primary.hp))

	sim._apply_status(primary, "time_stop", 1.0, 0.0, 0)
	sim._perform_attack(archer, primary)
	_land_projectiles(sim)
	_check(primary.hp == 915.0 and not sim.has_status(primary, "arrow_wound") and cardinal.hp == 970.0,
		"主目标免疫自身伤害和箭伤，邻格仍独立结算溅射", "")
	_step_for(sim, 1.1)
	primary.hp = 1.0
	sim._perform_attack(archer, primary)
	_land_projectiles(sim)
	_check(not primary.alive and cardinal.hp == 960.0 and outside.hp == 1000.0,
		"主目标被一箭击倒时保留该次邻格溅射", "")


func _test_enemy_support_skills(db) -> void:
	var sim := BattleSim.new()
	var scenario = BattleLoadout.from_scenario("res://content/demo/scenarios/support_01.json", db)
	if not sim.setup(scenario):
		_check(false, "辅助试验场景加载", str(sim.errors))
		return
	sim.step(BattleClock.STEP)
	var nearby = sim.state.get_unit(1)
	var outside = sim.state.get_unit(2)
	var support = sim.state.get_unit(3)
	var warrior = sim.state.get_unit(4)
	nearby.pos = support.pos + Vector2(2.4 * Geometry.CELL_SIZE, 0)
	outside.pos = support.pos + Vector2(2.6 * Geometry.CELL_SIZE, 0)
	nearby.move_speed = 0.6
	sim.state.time = 9.9
	sim.enemy_support.advance(sim)
	_check(nearby.statuses.is_empty() and warrior.statuses.is_empty(), "入场未满十秒时辅助不会施放鼓舞和削弱", "")
	sim.state.time = 10.1
	sim.enemy_support.advance(sim)
	_check(sim.effective_atk(warrior) == 15.0 and is_equal_approx(sim.effective_move_speed(warrior), 0.7)
		and sim.effective_atk(support) == 10.0 and support.statuses.is_empty(),
		"鼓舞覆盖吟游范围内的其他敌人", "")
	_check(sim.effective_atk(nearby) == 5.0 and is_equal_approx(sim.effective_move_speed(nearby), 0.4)
		and outside.statuses.is_empty() and sim.effective_atk(outside) == 10.0,
		"削弱覆盖吟游范围内的我方，范围外保持原属性", "")
	_check(sim.state.alive_enemy_count() == 2, "召唤在十五秒独立触发", "")
	sim.state.time = 15.2
	sim._update_statuses()
	sim.enemy_support.advance(sim)
	_check(nearby.statuses.is_empty() and warrior.statuses.is_empty(), "鼓舞和削弱五秒后到期", "")
	var decoys: Array = sim.state.units.values().filter(func(unit): return unit.summoner_uid == support.uid)
	var valid_decoys := decoys.all(func(unit):
		return unit.hp == 10.0 and unit.attack_kind == &"none" and unit.target_priority == 1 \
			and unit.route_id == support.route_id and unit.route_distance > support.route_distance \
			and Geometry.cell_mark(sim.state.map, unit.cell) in ["D", "R"]
	)
	_check(decoys.size() == 3 and valid_decoys, "在同一路线召唤三个不同落点的十血嘲讽诱饵", "")
	var cells := {}
	for unit in decoys:
		cells[unit.cell] = unit.pos
	sim._kill(support)
	sim._kill(warrior)
	sim.state.time = 45.0
	sim.enemy_support.advance(sim)
	sim._move_and_block(BattleClock.STEP)
	var stationary := decoys.all(func(unit):
		return unit.alive and unit.pos == cells[unit.cell] and sim.effective_move_speed(unit) == 0.0)
	_check(cells.size() == 3 and stationary, "诱饵持续存在、不移动，直到被消灭", "")
	for unit in decoys:
		sim._kill(unit)
	_check(sim.state.alive_enemy_count() == 0, "诱饵能被消灭并计入清场", "")


func _test_enemy_support_waits(db) -> void:
	var sim := BattleSim.new()
	sim.setup(BattleLoadout.from_scenario("res://content/demo/scenarios/support_01.json", db))
	sim.step(BattleClock.STEP)
	var caster = sim.state.get_unit(3)
	var first = sim.state.get_unit(1)
	first.pos = caster.pos + Vector2(0, Geometry.CELL_SIZE)
	sim._apply_status(caster, "stun", 12.0, 0.0, 0)
	sim.state.time = 10.1
	sim.enemy_support.advance(sim)
	_check(first.statuses.is_empty(), "辅助被眩晕时保留已就绪技能", "")
	sim.state.time = 12.2
	sim._update_statuses()
	sim.enemy_support.advance(sim)
	_check(sim.has_status(first, "flat_attack_down"), "控制结束后辅助可继续施放", "")


func _test_assassin_blink(db) -> void:
	var scenario = BattleLoadout.from_scenario("res://content/demo/scenarios/assassin_01.json", db)
	var sim = BattleSim.new()
	_check(sim.setup(scenario), "刺客试验场景加载", str(sim.errors))
	_step_for(sim, 8.0)
	var ally_ids: Array = sim.state.ally_uids()
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	_check(enemy.blocked_by == ally_ids[0], "闪现冷却期间刺客可被第一道防线阻挡", "")
	var old_distance: float = enemy.route_distance
	for _tick in range(150):
		sim.step(BattleClock.STEP)
		if enemy.route_distance > old_distance + 56.0:
			break
	var expected: Vector2 = enemy.route.position_at(enemy.route_distance)
	_check(enemy.pos.is_equal_approx(expected) and enemy.pos.distance_to(enemy.previous_pos) < 4.0, "刺客闪现从落点开始插值", "")
	_step_for(sim, 5.0)
	_check(enemy.route_distance > old_distance + 56.0 and enemy.blocked_by == ally_ids[1], "刺客越过第一道防线后可被下一个单位阻挡", "")
	_check(enemy.target_priority == -1, "刺客拥有负嘲讽优先级", "")


func _test_enemy_skills_trial(db) -> void:
	var scenario = BattleLoadout.from_scenario("res://content/demo/scenarios/enemy_skills_01.json", db)
	var sim = BattleSim.new()
	if not sim.setup(scenario):
		_check(false, "战士与肉盾试验场景加载", str(sim.errors))
		return
	_step_for(sim, 10.0)
	var warrior_blocker = sim.state.get_unit(1)
	var tank_blocker = sim.state.get_unit(2)
	var warrior = sim.state.get_unit(3)
	var tank = sim.state.get_unit(4)
	_check(warrior.blocked_by == warrior_blocker.uid and tank.blocked_by == tank_blocker.uid,
		"两类敌人在不同路线各自被训练盾兵阻挡", "")
	var healed: bool = sim.drain_fx().any(func(event): return event.kind == "heal" and event.to == warrior.uid and event.amount == 10.0)
	_check(healed, "正常战斗中战士普攻后实际恢复 10 点并产生回血反馈", "")

	warrior.hp = warrior.max_hp - 3.0
	sim._perform_attack(warrior, warrior_blocker)
	_land_projectiles(sim)
	_check(warrior.hp == warrior.max_hp, "战士吸血受生命上限限制", "")
	warrior.hp = warrior.max_hp - 30.0
	sim._apply_damage(warrior, warrior_blocker, 20.0)
	var hp_before: float = warrior.hp
	sim._apply_status(warrior_blocker, "time_stop", 1.0, 0.0, 0)
	var blocker_hp_before: float = warrior_blocker.hp
	sim._perform_attack(warrior, warrior_blocker)
	_land_projectiles(sim)
	_check(hp_before == warrior.max_hp - 30.0 and warrior.hp == hp_before and warrior_blocker.hp == blocker_hp_before,
		"非普攻伤害或免疫的普攻均不触发战士吸血", "")

	_step_for(sim, 5.0)
	_check(not sim.has_status(tank_blocker, "stun"), "肉盾入场满 15 秒前不施放眩晕", "")
	var attack_progress: float = tank_blocker.attack_progress
	var adjacent := BattleUnit.new()
	adjacent.side = &"ally"
	adjacent.cell = tank_blocker.cell + Vector2i.RIGHT
	sim.state.add_unit(adjacent)
	var diagonal := BattleUnit.new()
	diagonal.side = &"ally"
	diagonal.cell = tank_blocker.cell + Vector2i(1, 1)
	sim.state.add_unit(diagonal)
	sim.step(BattleClock.STEP)
	var next_cast_at: float = tank.next_blocker_stun_at
	_check(sim.has_status(tank_blocker, "stun") and not sim.has_status(warrior_blocker, "stun")
		and sim.has_status(adjacent, "stun") and not sim.has_status(diagonal, "stun")
		and is_equal_approx(next_cast_at - sim.state.time, 15.0),
		"肉盾眩晕阻挡者及其十字邻格，并开始下一轮 15 秒冷却", "")
	sim.state.units.erase(adjacent.uid)
	sim.state.units.erase(diagonal.uid)
	_step_for(sim, 4.9)
	_check(sim.has_status(tank_blocker, "stun") and tank_blocker.attack_progress == attack_progress and tank.blocked_by == tank_blocker.uid,
		"眩晕期间攻击准备暂停，阻挡仍占位", "")
	_step_for(sim, 0.2)
	_check(not sim.has_status(tank_blocker, "stun") and tank_blocker.attack_progress != attack_progress,
		"5 秒眩晕到期后阻挡者恢复攻击", "")
	_step_for(sim, 10.0)
	_check(sim.has_status(tank_blocker, "stun") and tank.next_blocker_stun_at > next_cast_at,
		"持续阻挡时肉盾会在下一次冷却结束后再次施放", "")


func _test_tank_waits_for_blocker(db) -> void:
	var allies := [_ally("盾兵", Vector2i(8, 8), 1000.0, 0.0, 0.0, 1, "melee")]
	var wave := _row("TANK", "R3", 1)
	wave["mutationSlots"] = [0]
	var sim = _make_sim(db, [wave], allies, 10)
	_step_for(sim, 17.0)
	var blocker = sim.state.get_unit(1)
	var tank = sim.state.get_unit(2)
	_check(tank.blocked_by == 0 and tank.next_blocker_stun_at < sim.state.time and not sim.has_status(blocker, "stun"),
		"肉盾未被阻挡时保留已就绪的眩晕", "")
	_step_for(sim, 3.0)
	_check(tank.blocked_by == blocker.uid and sim.has_status(blocker, "stun"),
		"已就绪的肉盾建立阻挡后立即施放", "")


func _test_warrior_heals_on_redirected_attack(db) -> void:
	var wave := _row("WARRIOR", "R4", 1)
	wave["mutationSlots"] = [0]
	var sim = _make_card_sim(db, [
		{"cardId": "B03", "cell": [8, 8]}, {"cardId": "B13", "cell": [9, 8]},
	], [wave], {
		"enemyOverrides": {"WARRIOR": {"hp": 800, "atk": 20}},
	})
	sim.step(BattleClock.STEP)
	var guard = sim.state.get_unit(1)
	var target = sim.state.get_unit(2)
	var warrior = sim.state.get_unit(3)
	sim._start_active_skill(guard)
	target.hp = target.max_hp * 0.4
	warrior.hp -= 30.0
	var guard_hp_before: float = guard.hp
	var target_hp_before: float = target.hp
	sim._perform_attack(warrior, target)
	_land_projectiles(sim)
	_check(guard.hp < guard_hp_before and target.hp == target_hp_before and warrior.hp == warrior.max_hp - 20.0,
		"战士普攻被史际承伤转移时按实际扣血回血，数值覆盖不丢失吸血能力", "")


func _test_frame_pacing(db) -> void:
	var sim = _make_sim(db, [_row("WARRIOR", "R4", 1)], [], 10)
	var clock := BattleClock.new()
	clock.advance(BattleClock.STEP, sim)
	var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
	var start: Vector2 = enemy.route.position_at(0.0)
	_check(enemy.previous_pos.is_equal_approx(start) and not enemy.pos.is_equal_approx(start), "新敌人从路线起点插值", "")
	var end: Vector2 = enemy.pos
	var board := BattleBoard.new()
	sim.drain_fx()
	var steps := clock.advance(BattleClock.STEP * 0.5, sim)
	board.update_positions(clock.interpolation_weight(), steps > 0)
	_check(steps == 0 and sim.state.fx.is_empty() and board.display_position(enemy).is_equal_approx(start.lerp(end, 0.5)), "无特效且无逻辑步的画面仍绘制走路中间位置", "")
	board.free()

	clock.paused = true
	_check(clock.advance(1.0, sim) == 0 and is_equal_approx(clock.interpolation_weight(), 0.5), "暂停不累积帧时间", "")
	clock.paused = false
	_check(clock.advance(2.0, sim) == clock.max_steps_per_frame and clock.advance(0.0, sim) == 0, "长掉帧的步数受限，恢复后无积压", "")


func _test_determinism(db) -> void:
	var allies := [_ally("T", Vector2i(5, 8), 500.0, 20.0, 0.0, 2, "melee")]
	var rows := [
		_row("WARRIOR", "R4", 2),
		{"battle": 1, "time": 2.0, "enemyId": "ARCHER", "routeId": "R5", "count": 2, "interval": 1.0},
	]
	var sim_a = _make_sim(db, rows, allies, 10)
	var sim_b = _make_sim(db, rows, allies, 10)
	_step_for(sim_a, 14.0)
	_step_for(sim_b, 14.0)
	_check(sim_a.state_hash() == sim_b.state_hash(), "同 seed 同操作结果一致", "")


func _make_card_sim(db, allies: Array, rows: Array, options: Dictionary = {}):
	var data := {
		"battle": 1,
		"baseHp": int(options.get("baseHp", 10)),
		"seed": 123,
		"statScale": float(options.get("statScale", 1.0)),
		"allies": allies,
		"spawns": rows,
		"pacts": options.get("pacts", {}),
		"hand": options.get("hand", []),
		"deck": options.get("deck", []),
		"enemyOverrides": options.get("enemyOverrides", {}),
	}
	var loadout = BattleLoadout.from_dict(data, db)
	var sim = BattleSim.new()
	sim.setup(loadout)
	return sim


func _dummy_spawn() -> Array:
	return [{"battle": 1, "time": 999.0, "enemyId": "WARRIOR", "routeId": "R4", "count": 1, "interval": 0.0}]


func _make_sim(db, rows: Array, allies: Array, base_hp: int):
	var loadout = BattleLoadout.new()
	loadout.battle_index = 1
	loadout.base_hp = base_hp
	loadout.seed = 123456
	loadout.map = db.map
	loadout.enemy_defs = db.enemies
	loadout.spawn_rows = rows
	loadout.allies = allies

	var sim = BattleSim.new()
	sim.setup(loadout)
	return sim


func _ally(def_id: String, cell: Vector2i, hp: float, atk: float, attack_range: float, block: int, kind: String) -> Dictionary:
	return {
		"defId": def_id,
		"name": def_id,
		"cell": cell,
		"hp": hp,
		"atk": atk,
		"interval": 0.5,
		"range": attack_range,
		"block": block,
		"kind": kind,
	}


func _row(enemy_id: String, route_id: String, count: int) -> Dictionary:
	return {
		"battle": 1,
		"time": 0.0,
		"enemyId": enemy_id,
		"routeId": route_id,
		"count": count,
		"interval": 0.0,
	}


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


func _join(lines: Array) -> String:
	var text := ""
	for line in lines:
		text += "\n    " + str(line)
	return text


# Direct ability probes assert impact results; flight timing has separate coverage.
func _land_projectiles(sim) -> void:
	for shot in sim._pending_skill_projectiles:
		shot.at = sim.state.time
	sim._resolve_skill_projectiles()
