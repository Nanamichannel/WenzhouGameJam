extends SceneTree

## M10 headless 测试：本局指标、结算落盘、报告 JSON。

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const RunReport = preload("res://infrastructure/run_report.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M10 metrics tests ==")
	var db = ContentDB.new()
	db.load_all()

	_test_initial_metrics(db)
	_test_win_metrics(db)
	_test_reward_metrics(db)
	_test_shop_metrics(db)
	_test_loss_finalize(db)
	_test_complete_finalize(db)

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_initial_metrics(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	var m: Dictionary = service.state.metrics
	_check(not m.is_empty(), "指标已初始化", str(m))
	_check(int(m.get("battlesCompleted", -1)) == 0, "初始战斗数为 0", str(m.get("battlesCompleted")))
	_check(float(m.get("startedAt", 0.0)) > 0.0, "记录开始时间", str(m.get("startedAt")))
	_check(not bool(m.get("finalized", true)), "初始未结算", str(m.get("finalized")))
	_check((m.get("peakPacts", null) is Dictionary), "盟约峰值为字典", str(m.get("peakPacts")))


func _test_win_metrics(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_win(service, 0)
	var m: Dictionary = service.state.metrics
	_check(int(m.get("battlesCompleted", 0)) == 1, "完成战斗 +1", str(m.get("battlesCompleted")))
	_check(int(m.get("battlesWon", 0)) == 1, "胜场 +1", str(m.get("battlesWon")))
	_check(int(m.get("battlesLost", 0)) == 0, "负场仍为 0", str(m.get("battlesLost")))
	_check(int(m.get("goldEarned", 0)) == 50, "战斗金币入账 50", str(m.get("goldEarned")))
	_check(int(m.get("damageToBase", -1)) == 0, "大本营承伤 0", str(m.get("damageToBase")))
	var log: Array = m.get("battleLog", [])
	_check(log.size() == 1, "战斗日志 +1", str(log.size()))
	if log.size() == 1:
		_check(str(log[0].get("result", "")) == "win", "战斗日志记录胜利", str(log[0]))
		_check(int(log[0].get("goldGain", 0)) == 50, "战斗日志金币 50", str(log[0]))


func _test_reward_metrics(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	_win(service, 2)
	var candidate := str(service.state.reward_candidates[0])
	service.claim_reward(StringName(candidate))
	var m: Dictionary = service.state.metrics
	_check(int(m.get("rewardsClaimed", 0)) == 1, "奖励领取 +1", str(m.get("rewardsClaimed")))
	_check(int(m.get("cardsGained", 0)) == 3, "奖励卡牌 +3", str(m.get("cardsGained")))
	_check(int(m.get("damageToBase", -1)) == 2, "承伤记录 2", str(m.get("damageToBase")))
	var picks: Dictionary = m.get("rewardPicks", {})
	_check(int(picks.get(candidate, 0)) == 1, "记录奖励选择", str(picks))


func _test_shop_metrics(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.gold = 999
	service.ensure_shop()
	var bought = service.buy_offer(0)
	_check(bool(bought.get("ok", false)), "购买成功", str(bought))
	var m: Dictionary = service.state.metrics
	_check(int(m.get("cardsBought", 0)) == 3, "购买卡牌 +3", str(m.get("cardsBought")))
	_check(int(m.get("goldSpent", 0)) == int(bought.get("price", 0)), "金币支出记录", str(m.get("goldSpent")))
	var buys: Dictionary = m.get("shopBuys", {})
	_check(not buys.is_empty(), "记录商店购买", str(buys))

	var hand_uid: int = service.state.hand[0]
	var before_gold: int = int(m.get("goldEarned", 0))
	var sold = service.sell_card(hand_uid)
	_check(bool(sold.get("ok", false)), "出售成功", str(sold))
	_check(int(m.get("cardsSold", 0)) == 1, "出售卡牌 +1", str(m.get("cardsSold")))
	_check(int(m.get("goldEarned", 0)) == before_gold + int(sold.get("price", 0)), "出售金币入账", str(m.get("goldEarned")))


func _test_loss_finalize(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.apply_battle_report({
		"result": "lose",
		"base_hp": 0,
		"damage_to_base": 10,
		"damage_taken_by_ally": {},
		"allies": [],
	})
	var m: Dictionary = service.state.metrics
	_check(bool(m.get("finalized", false)), "失败后结算", str(m.get("finalized")))
	_check(str(m.get("result", "")) == "lose", "结果记录为 lose", str(m.get("result")))
	_check(int(m.get("battlesLost", 0)) == 1, "负场 +1", str(m.get("battlesLost")))
	_check(int(m.get("damageToBase", 0)) == 10, "承伤记录 10", str(m.get("damageToBase")))
	_check(float(m.get("durationSec", -1.0)) >= 0.0, "时长非负", str(m.get("durationSec")))

	_check(str(m.get("reportPath", "")) == "", "domain 不直接写文件", str(m.get("reportPath")))
	var path := RunReport.save(m)
	_check(path != "" and FileAccess.file_exists(path), "报告文件可写入", path)
	if path != "" and FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		_check(parsed is Dictionary, "报告是 JSON 对象", type_string(typeof(parsed)))
		if parsed is Dictionary:
			_check(str(parsed.get("result", "")) == "lose", "报告含结果", str(parsed.get("result")))
			_check(int(parsed.get("battlesLost", 0)) == 1, "报告含负场", str(parsed.get("battlesLost")))
		DirAccess.remove_absolute(path)


func _test_complete_finalize(db) -> void:
	var service = RunService.new()
	service.setup_demo(db)
	service.state.battle_index = db.progression.size()
	service.state.node_index = service.state.run_nodes.size() - 1
	_win(service, 0)
	var m: Dictionary = service.state.metrics
	_check(str(service.state.result) == "win", "本局通关", str(service.state.result))
	_check(bool(m.get("finalized", false)), "通关后结算", str(m.get("finalized")))
	_check(str(m.get("result", "")) == "win", "结果记录为 win", str(m.get("result")))
	_check(bool(m.get("finalized", false)), "通关指标已封口", str(m.get("finalized")))


func _win(service, damage: int) -> void:
	var entries: Array = []
	for card in service.field_cards():
		entries.append({
			"run_uid": card.uid,
			"hp": card.hp,
			"max_hp": card.max_hp,
			"alive": true,
		})
	service.apply_battle_report({
		"result": "win",
		"base_hp": 10,
		"damage_to_base": damage,
		"damage_taken_by_ally": {},
		"allies": entries,
	})


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
