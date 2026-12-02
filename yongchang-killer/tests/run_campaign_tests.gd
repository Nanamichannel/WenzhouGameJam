extends SceneTree

const ContentDBScript = preload("res://content/content_db.gd")
const ContentValidatorScript = preload("res://content/content_validator.gd")
const RunServiceScript = preload("res://domain/run/run_service.gd")
const BattleSimScript = preload("res://domain/battle/battle_sim.gd")
const SpawnRequestScript = preload("res://domain/spawn/spawn_request.gd")
const Geometry = preload("res://domain/battle/geometry.gd")
const FORMAL := "res://content/campaigns/formal_preview.json"
const EXTENDED := "res://tests/fixtures/campaign_24.json"
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	var formal = _load(FORMAL)
	var extended = _load(EXTENDED)
	if formal != null:
		_verify_layout(formal, 9, 3, 1, range(1, 9), formal.events.keys())
		_verify_boss_selection(formal)
		_verify_spawn_groups(formal)
		_drive_run(formal, [3, 5, 7], 9, 9)
		_verify_mutation_validation(formal)
	if extended != null:
		_verify_layout(extended, 20, 4, 2, [1, 4, 6, 9, 11, 14, 16, 19], ["EV_A", "EV_C", "EV_D", "EV_H"])
		_drive_run(extended, [4, 8, 12, 16, 19], 20, 20)
		_verify_validation(extended)
	print("RESULT: %d passed, %d failed" % [passed, failed])
	quit(int(failed != 0))


func _load(path: String):
	var db := ContentDBScript.new()
	db.load_campaign(path)
	var errors: Array = ContentValidatorScript.new().validate(db).errors
	_check(errors.is_empty(), "%s 配置通过校验 %s" % [path, str(errors)])
	return db if errors.is_empty() else null


func _verify_layout(db, battles: int, events: int, bosses: int, gaps: Array, pool: Array) -> void:
	var rng := RandomNumberGenerator.new()
	var reproducible := true
	var layouts := {}
	var legal := true
	for seed_value in range(64):
		rng.seed = seed_value
		var nodes: Array = db.build_run_nodes(rng, true)
		rng.seed = seed_value
		reproducible = reproducible and nodes == db.build_run_nodes(rng, true)
		var found_events := {}
		var positions := []
		var last_battle := 0
		var found_bosses := 0
		var previous_was_event := false
		for node in nodes:
			if node.kind == "event":
				legal = legal and not previous_was_event and gaps.has(last_battle) and pool.has(node.eventId) and not found_events.has(node.eventId)
				found_events[node.eventId] = true
				positions.append(last_battle)
			else:
				last_battle += 1
				legal = legal and node.battle == last_battle
				if node.kind == "boss":
					found_bosses += 1
			previous_was_event = node.kind == "event"
		legal = legal and nodes.size() == battles + events and last_battle == battles and found_bosses == bosses and found_events.size() == events and nodes.back().kind == "boss"
		layouts[str(positions)] = true
	_check(reproducible and layouts.size() > 1, "%s：64 个种子可复现，事件位置随种子变化" % db.campaign_title)
	_check(legal, "%s：节点数、Boss 数、事件插入范围与互斥均正确" % db.campaign_title)


func _drive_run(db, shops: Array, wins: int, reward_rounds: int) -> void:
	var run := RunServiceScript.new()
	var offers := run.setup_initial_pick(db, 55)
	if not run.confirm_initial_pick(offers.slice(0, 3)).ok:
		_check(false, "%s：可正常初选开局" % db.campaign_title)
		return
	var opened := []
	var progress_matches := true
	var waves_valid := true
	var events_keep_progress := true
	var completed := 0
	for index in range(run.state.run_nodes.size()):
		if run.state.node_index != index or run.current_node().is_empty():
			_check(false, "%s：未到达节点 %d" % [db.campaign_title, index + 1])
			return
		var node := run.current_node()
		if node.kind == "event":
			events_keep_progress = events_keep_progress and not run.shop_available() and run.state.battle_index == completed and run.state.action_points == 1
			if not run.resolve_event(str(node.eventId), "leave").ok:
				_check(false, "%s：事件未能结算" % db.campaign_title)
				return
			events_keep_progress = events_keep_progress and run.state.battle_index == completed + 1 and run.state.victories == completed
			continue
		var row: Dictionary = db.progression[node.battle - 1]
		progress_matches = progress_matches and run.state.battle_index == node.battle and run.state.deploy_slots == row.deploySlots and run.state.action_points == row.actionPoints and run.state.draw_target == row.drawTarget
		if run.ensure_shop():
			opened.append(node.battle)
		var sim := BattleSimScript.new()
		var loadout = run.build_battle_loadout()
		waves_valid = waves_valid and sim.setup(loadout)
		if db.campaign_path == FORMAL and run.spawn_group_for_battle(node.battle) > 0:
			var count: int = loadout.spawn_rows.reduce(func(total, wave): return total + int(wave.count), 0)
			waves_valid = waves_valid and sim.state.director.total_count() == count
		run.state.action_points = 1
		var outcome := run.apply_battle_report({"result": "win", "base_hp": run.state.base_hp, "allies": []})
		if not outcome.ok:
			_check(false, "%s：第 %d 场无法结算" % [db.campaign_title, node.battle])
			return
		if db.campaign_path == FORMAL:
			var count := run.spawn_mutation_count_for_battle(node.battle)
			waves_valid = waves_valid and int(run.state.metrics.battleLog.back().get("mutationCount", -1)) == count
		for _round in range(int(row.postBattlePicks)):
			if not run.skip_reward().ok:
				_check(false, "%s：无法完成战后奖励" % db.campaign_title)
				return
		completed += 1
	_check(progress_matches and opened == shops and waves_valid, "%s：逐场进度、开店位置、加载和波次记录通过" % db.campaign_title)
	_check(events_keep_progress, "%s：事件有独立节点进度" % db.campaign_title)
	_check(run.state.result == &"win" and run.state.victories == wins and run.state.metrics.rewardsSkipped == reward_rounds and run.state.metrics.finalized, "%s：全程结算，未截断胜场数" % db.campaign_title)


func _verify_spawn_groups(db) -> void:
	var grouped := {}
	for row in db.spawns:
		if row.has("group"):
			var key := Vector2i(int(row.battle), int(row.group))
			if not grouped.has(key):
				grouped[key] = []
			grouped[key].append(row)
	_check(grouped.size() == 32 and db.spawns.size() == 361 and db.enemies.has(&"SUPPORT"), "工作簿 32 组、357 条指令和第九场四条备用出怪均已加载")
	var reproduced := true
	var seen := {}
	var differs_by_seed := false
	var run := RunServiceScript.new()
	var replay := RunServiceScript.new()
	for seed_value in range(64):
		run.setup_demo(db, seed_value)
		replay.setup_demo(db, seed_value)
		for battle in range(1, 9):
			var key := Vector2i(battle, run.spawn_group_for_battle(battle))
			var picked := run.spawn_rows_for_battle(battle)
			var workbook_rows := picked.duplicate(true)
			for row in workbook_rows:
				row.erase("mutationSlots")
			reproduced = reproduced and grouped.get(key) == workbook_rows and replay.spawn_rows_for_battle(battle) == picked
			if seen.has(key) and seen[key] != picked:
				differs_by_seed = true
			seen[key] = picked
	_check(reproduced and seen.size() == 32, "64 个种子覆盖全部候选组，时点、路线和数量对应工作簿，同种子变异分配一致")
	_check(differs_by_seed, "不同种子可在同组选择不同的实际变异出场序号")
	for key in grouped:
		run.state.battle_index = key.x
		var loadout = run.build_battle_loadout()
		loadout.spawn_rows = seen.get(key, [])
		var expected: int = grouped[key].reduce(func(total, wave): return total + int(wave.count), 0)
		loadout.base_hp = expected + 1
		loadout.base_max_hp = expected + 1
		var expected_mutations: int = loadout.spawn_rows.reduce(func(total, wave): return total + wave.mutationSlots.size(), 0)
		var result := _simulate_route_clear(loadout, expected, expected_mutations)
		_check(result, "第 %d 场第 %d 组：按表入场 %d 个、变异 %d 个，路线与漏怪结算有效" % [key.x, key.y, expected, expected_mutations])


func _simulate_route_clear(loadout, expected: int, expected_mutations: int) -> bool:
	var sim := BattleSimScript.new()
	if not sim.setup(loadout) or sim.state.director.total_count() != expected:
		return false
	var spawn_times: Array[float] = []
	var expected_times: Array[float] = []
	var mutation_times: Array[float] = []
	var expected_mutation_times: Array[float] = []
	for row in loadout.spawn_rows:
		for index in range(int(row.count)):
			var time := float(row.time) + index * float(row.interval)
			expected_times.append(time)
			if row.mutationSlots.has(index):
				expected_mutation_times.append(time)
	expected_times.sort()
	expected_mutation_times.sort()
	var elapsed := [0.0]
	sim.state.director.spawn_requested.connect(func(request):
		spawn_times.append(elapsed[0])
		if request.stats == SpawnRequestScript.Stats.MUTATED:
			mutation_times.append(elapsed[0])
	)
	for step in range(5400):
		elapsed[0] = (step + 1) / 30.0
		sim.step(1.0 / 30.0)
		for uid in sim.state.enemy_uids():
			var enemy = sim.state.get_unit(uid)
			if enemy.alive and Geometry.cell_mark(sim.state.map, Geometry.world_to_cell(enemy.pos)) not in Geometry.ENEMY_TERRAIN:
				return false
			if enemy.def_id == &"SUPPORT_DECOY":
				sim._kill(enemy)
		if sim.state.result != &"":
			break
	if sim.state.result != &"win" or spawn_times.size() != expected or sim.state.damage_to_base != expected:
		return false
	if mutation_times.size() != expected_mutations or expected_mutation_times.size() != expected_mutations:
		return false
	for index in range(expected):
		if absf(spawn_times[index] - expected_times[index]) > 1.0 / 30.0 + 0.00001:
			return false
	for index in range(expected_mutations):
		if absf(mutation_times[index] - expected_mutation_times[index]) > 1.0 / 30.0 + 0.00001:
			return false
	return true


func _verify_boss_selection(db) -> void:
	var chosen := {}
	var matches := true
	for seed_value in range(32):
		var run := RunServiceScript.new()
		run.setup_demo(db, seed_value)
		var preview := run.spawn_rows_for_battle(9)
		chosen[preview[0].enemyId] = true
		run.state.battle_index = 9
		var loadout = run.build_battle_loadout()
		run.setup_demo(db, seed_value)
		matches = matches and preview == loadout.spawn_rows and preview == run.spawn_rows_for_battle(9)
	_check(matches and chosen.has("BOSS_A") and chosen.has("BOSS_B") and chosen.has("BOSS_C"), "终局可抽取三位 Boss，同种子预览、重开和开战一致")


func _verify_mutation_validation(db) -> void:
	var rows := [{"enemyId": "SUPPORT", "count": 3}, {"enemyId": "BOSS_A", "count": 1}]
	var empty := rows.duplicate(true)
	MutationPlan.assign(rows, 100, db.enemies, 13)
	MutationPlan.assign(empty, 0, db.enemies, 13)
	_check(rows[0].mutationSlots == [0, 1, 2] and not rows[1].has("mutationSlots") and empty[0].mutationSlots.is_empty(),
		"变异率端点适用于辅助，Boss 本体不参与")
	db.progression[1]["mutationRate"] = 101
	db.progression[8]["mutationRate"] = -1
	var messages := "\n".join(ContentValidatorScript.new().validate(db).errors)
	_check("第 2 场变异率" in messages and "第 9 场变异率" in messages,
		"超出 0–100 的变异率在内容校验阶段报错")


func _verify_validation(db) -> void:
	for spawn in db.spawns:
		if spawn.battle == 19:
			spawn["routeId"] = "BAD_ROUTE"
			spawn["enemyId"] = "BAD_ENEMY"
		if spawn.battle == 20:
			spawn["battle"] = 19
	var messages := "\n".join(ContentValidatorScript.new().validate(db).errors)
	_check("BAD_ROUTE" in messages and "BAD_ENEMY" in messages and "第 20 场缺少出怪配置" in messages, "错误波次会报告路线、怪物 ID 和缺失场次")


func _check(condition: bool, message: String) -> void:
	print("PASS  " if condition else "FAIL  ", message)
	if condition:
		passed += 1
	else:
		failed += 1
