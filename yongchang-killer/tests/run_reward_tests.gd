extends SceneTree

## M5 headless 测试：品质权重、候选生成、领取/跳过、两轮奖励。
##   godot --headless --path yongchang-killer --script res://tests/run_reward_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const RewardService = preload("res://domain/run/reward_service.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M5 reward tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_weights(db)
	_test_roll_distribution(db)
	_test_candidates(db)
	_test_claim(db)
	_test_two_rounds(db)
	_test_skip(db)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_weights(db) -> void:
	var w0 = RewardService.weights_for(db, 0)
	_check(w0.get("white") == 90 and w0.get("blue") == 10 and w0.get("gold") == 0, "初始 90/10/0", str(w0))
	var w1 = RewardService.weights_for(db, 1)
	_check(w1.get("white") == 70 and w1.get("blue") == 30 and w1.get("gold") == 0, "1 胜 70/30/0", str(w1))
	var w2 = RewardService.weights_for(db, 2)
	_check(w2.get("white") == 60 and w2.get("blue") == 40 and w2.get("gold") == 0, "2 胜 60/40/0", str(w2))
	var w8 = RewardService.weights_for(db, 8)
	_check(w8.get("white") == 18 and w8.get("blue") == 40 and w8.get("gold") == 42, "8 胜 18/40/42", str(w8))


func _test_roll_distribution(db) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	var available := {"white": ["x"], "blue": ["x"], "gold": ["x"]}
	var weights = RewardService.weights_for(db, 0)
	var counts := {"white": 0, "blue": 0, "gold": 0}
	for _i in range(2000):
		var quality := RewardService.roll_quality(weights, rng, available)
		counts[quality] += 1
	_check(counts["white"] > 1700 and counts["white"] < 1900, "白色约 90%", str(counts))
	_check(counts["blue"] > 100 and counts["blue"] < 300, "蓝色约 10%", str(counts))
	_check(counts["gold"] == 0, "0 权重不出金", str(counts))


func _test_candidates(db) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	var candidates = RewardService.generate_candidates(db, RewardService.weights_for(db, 1), rng, 3)
	_check(candidates.size() == 3, "生成 3 个候选", str(candidates.size()))
	var unique := {}
	for id in candidates:
		unique[id] = true
		_check(db.cards.has(StringName(id)), "候选卡存在", str(id))
	_check(unique.size() == 3, "候选名称不重复", str(unique.size()))


func _test_claim(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	service.apply_battle_report(_win_report(service))
	_check(service.state.pending_reward, "胜利后有奖励", "")
	_check(service.state.reward_candidates.size() == 3, "候选 3 个", str(service.state.reward_candidates.size()))

	var candidate := str(service.state.reward_candidates[0])
	var def_id := StringName(candidate)
	var before := _count_def(service, def_id)
	var summary = service.claim_reward(def_id)
	_check(summary.get("done", false), "单轮领取结束", str(summary))
	_check(_count_def(service, def_id) == before + 3, "领取 3 张同名", str(_count_def(service, def_id) - before))
	_check(service.state.battle_index == 2, "推进到第 2 场", str(service.state.battle_index))


func _test_two_rounds(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	service.apply_battle_report(_win_report(service))
	service.claim_reward(StringName(str(service.state.reward_candidates[0])))
	_check(service.state.battle_index == 2, "第 1 场奖励后到第 2 场", str(service.state.battle_index))

	var summary = service.apply_battle_report(_win_report(service))
	_check(summary.get("reward_pending", false), "第 2 场胜利进入奖励", str(summary))
	_check(service.state.reward_rounds_remaining == 2, "第 2 场两轮奖励", str(service.state.reward_rounds_remaining))

	var first = service.claim_reward(StringName(str(service.state.reward_candidates[0])))
	_check(first.get("more", false), "第一轮后还有一轮", str(first))
	_check(service.state.reward_rounds_remaining == 1, "剩余 1 轮", str(service.state.reward_rounds_remaining))
	_check(service.state.reward_candidates.size() == 3, "第二轮重新生成候选", str(service.state.reward_candidates.size()))

	var second = service.claim_reward(StringName(str(service.state.reward_candidates[0])))
	_check(second.get("done", false), "第二轮领取结束", str(second))
	_check(service.state.node_index == 2, "第 2 场后进入事件节点", str(service.state.node_index))
	_check(str(service.current_node().get("kind", "")) == "event", "当前节点是事件", str(service.current_node()))

	service.resolve_event("EV_A", "leave")
	_check(service.state.battle_index == 3, "事件后进入第 3 场", str(service.state.battle_index))


func _test_skip(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_deploy_three(service)
	service.apply_battle_report(_win_report(service))
	var cards_before: int = service.state.cards.size()
	var summary = service.skip_reward()
	_check(summary.get("done", false), "跳过奖励结束", str(summary))
	_check(service.state.cards.size() == cards_before, "跳过不增加卡牌", str(service.state.cards.size()))
	_check(service.state.battle_index == 2, "跳过仍推进到第 2 场", str(service.state.battle_index))


func _deploy_three(service) -> void:
	var b25_uids: Array = []
	var b24_uid := 0
	for uid in service.state.hand:
		var card = service.state.cards[uid]
		if card.def_id == &"B25":
			b25_uids.append(uid)
		elif card.def_id == &"B24":
			b24_uid = uid

	service.deploy(b25_uids[0], Vector2i(5, 8))
	service.deploy(b25_uids[1], Vector2i(4, 8))
	service.deploy(b24_uid, Vector2i(5, 4))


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
	}


func _count_def(service, def_id: StringName) -> int:
	var count := 0
	for uid in service.state.cards:
		if service.state.cards[uid].def_id == def_id:
			count += 1
	return count


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
