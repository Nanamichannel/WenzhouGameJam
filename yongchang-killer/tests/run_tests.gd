extends SceneTree

## M0 headless 测试：
##   godot --headless --path yongchang-killer --script res://tests/run_tests.gd

const ContentDB = preload("res://content/content_db.gd")
const ContentValidator = preload("res://content/content_validator.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	print("== M0 content tests ==")

	var db = ContentDB.new()
	db.load_all()

	_check(db.errors.is_empty(), "design/manifest/abilities 无加载错误", _join(db.errors))
	_check(db.schema_version == 2, "schemaVersion == 2", str(db.schema_version))
	_check(not db.raw_design.is_empty(), "design.json 已解析", "")
	_check(db.cards.size() == 13, "Demo 卡牌 13 张", str(db.cards.size()))
	_check(db.enemies.size() == 5, "五类普通敌人的定义均已加载", str(db.enemies.size()))
	_check(db.bosses.size() == 1, "Demo Boss 1 个", str(db.bosses.size()))
	_check(db.pacts.size() == 8, "Demo 加载八盟约定义", str(db.pacts.size()))
	_check(db.items.size() == 6, "Demo 道具 6 个", str(db.items.size()))
	_check(db.events.size() == 8, "Demo 事件 8 个", str(db.events.size()))
	_check(db.statuses.size() >= 2, "状态定义 >= 2", str(db.statuses.size()))
	_check(db.progression.size() == 4, "Demo 战斗 4 场", str(db.progression.size()))
	_check(db.run_nodes.size() == 5, "Demo 节点 5 个", str(db.run_nodes.size()))
	_check(db.spawns.size() > 0, "出怪表非空", str(db.spawns.size()))
	_check(db.route_ids().size() >= 3, "至少有 3 条路线", str(db.route_ids().size()))

	_check(db.cards.has(&"B06") and str(db.cards[&"B06"].quality_id) == "gold", "B06 是金卡", "")
	_check(db.cards.has(&"B24") and db.cards[&"B24"].merge_required == 2, "B24 两张合一", str(db.cards[&"B24"].merge_required if db.cards.has(&"B24") else -1))
	_check(db.cards.has(&"B06") and db.cards[&"B06"].pacts == ["A08", "A07"], "B06 盟约名已映射为 ID", str(db.cards[&"B06"].pacts if db.cards.has(&"B06") else []))

	_check(db.enemies.has(&"WARRIOR") and is_equal_approx(db.enemies[&"WARRIOR"].hp, 100.0), "WARRIOR hp=base+add=100", "")
	_check(db.enemies.has(&"ARCHER") and db.enemies[&"ARCHER"].attack_kind == &"ranged", "ARCHER 为远程", "")
	_check(db.enemies.has(&"TANK") and db.enemies[&"TANK"].attack_kind == &"melee", "TANK 为近战", "")

	_check(db.enemies[&"WARRIOR"].attack_heal_on_damage == 10.0, "战士读取普攻回血配置", "")
	_check(db.enemies[&"TANK"].blocker_stun_cooldown == 15.0 and db.enemies[&"TANK"].blocker_stun_duration == 5.0,
		"肉盾读取阻挡眩晕冷却和时长", "")
	_check(db.enemies[&"ARCHER"].attack_heal_on_damage == 0.0 and db.enemies[&"ARCHER"].blocker_stun_cooldown == 0.0,
		"未配置这些能力的敌人保留默认行为", "")
	var archer = db.enemies[&"ARCHER"]
	_check(archer.attack_splash_damage == 10.0 and archer.attack_damage_over_time == {"damage": 5.0, "duration": 5.0},
		"射手读取溅射与箭伤参数", "")
	_check(db.enemies[&"ASSASSIN"].blink_cooldown == 10.0, "刺客继续读取已有闪现配置", "")

	var run: Dictionary = db.baseline_run()
	_check(int(run.get("startGold", -1)) == 40, "baseline startGold=40", str(run.get("startGold", null)))
	_check(int(run.get("baseHp", -1)) == 10, "baseline baseHp=10", str(run.get("baseHp", null)))
	_check(int(run.get("handCapacity", -1)) == 10, "baseline handCapacity=10", str(run.get("handCapacity", null)))

	var report: Dictionary = ContentValidator.new().validate(db)
	_check(report.errors.is_empty(), "校验 0 错误", _join(report.get("errors", [])))
	print("warnings=%d" % report.get("warnings", []).size())
	for warning in report.get("warnings", []):
		print("  warn: ", warning)

	# 重载两次，确认没有累积状态。
	var db2 = ContentDB.new()
	db2.load_all()
	_check(db2.cards.size() == db.cards.size(), "重载后卡牌数量一致", "")
	_check(db2.spawns.size() == db.spawns.size(), "重载后出怪数量一致", "")

	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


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
