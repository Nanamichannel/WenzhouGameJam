extends Control

## M10 本局结算：展示指标、盟约峰值，并给出报告文件位置。

const RunReportScript = preload("res://infrastructure/run_report.gd")

var _service


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		_service = app.current_run
	_ensure_report()
	_build_ui()


func _ensure_report() -> void:
	if _service == null or _service.state == null:
		return
	var metrics: Dictionary = _service.state.metrics
	if metrics.is_empty() or not bool(metrics.get("finalized", false)):
		return
	if str(metrics.get("reportPath", "")) != "":
		return
	metrics["reportPath"] = RunReportScript.save(metrics)


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var title := Label.new()
	title.text = "本局结算"
	title.position = Vector2(0, 30)
	title.custom_minimum_size = Vector2(1280, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.93, 0.95, 0.98))
	add_child(title)

	var body := Label.new()
	body.position = Vector2(120, 100)
	body.custom_minimum_size = Vector2(1040, 400)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 18)
	body.add_theme_color_override("font_color", Color(0.84, 0.88, 0.93))
	body.text = _summary_text()
	add_child(body)

	var again := Button.new()
	again.text = "再来一局"
	again.position = Vector2(120, 540)
	again.custom_minimum_size = Vector2(180, 46)
	again.pressed.connect(_on_new_run)
	add_child(again)

	var menu := Button.new()
	menu.text = "返回菜单"
	menu.position = Vector2(320, 540)
	menu.custom_minimum_size = Vector2(180, 46)
	menu.pressed.connect(_on_menu)
	add_child(menu)



func _summary_text() -> String:
	if _service == null or _service.state == null:
		return "没有可结算的局。"
	var state = _service.state
	var metrics: Dictionary = state.metrics if state.metrics is Dictionary else {}
	if metrics.is_empty():
		return "本局没有指标数据。"

	var result := str(metrics.get("result", state.result))
	var result_text := "通关" if result == "win" else ("失败" if result == "lose" else "进行中")
	var duration := float(metrics.get("durationSec", 0.0))
	var lines: Array[String] = []
	lines.append("结果：%s" % result_text)
	lines.append("用时：%s" % _format_time(duration))
	lines.append("战斗：完成 %d 场 · 胜 %d · 负 %d" % [
		int(metrics.get("battlesCompleted", 0)),
		int(metrics.get("battlesWon", 0)),
		int(metrics.get("battlesLost", 0)),
	])
	lines.append("节点：%d/%d · 最后一战：第 %d 场" % [
		mini(int(state.node_index) + 1, state.run_nodes.size()),
		state.run_nodes.size(),
		int(metrics.get("battleIndex", state.battle_index)),
	])
	lines.append("大本营：%d/%d（战斗承伤 %d，事件支付 %d）" % [
		int(state.base_hp),
		int(state.base_max_hp),
		int(metrics.get("damageToBase", 0)),
		int(metrics.get("baseHpPaid", 0)),
	])
	lines.append("金币：剩余 %d · 获得 %d · 花费 %d" % [
		int(state.gold),
		int(metrics.get("goldEarned", 0)),
		int(metrics.get("goldSpent", 0)),
	])
	lines.append("卡牌：购买 %d · 获得 %d · 出售 %d" % [
		int(metrics.get("cardsBought", 0)),
		int(metrics.get("cardsGained", 0)),
		int(metrics.get("cardsSold", 0)),
	])
	lines.append("奖励：领取 %d 轮 · 跳过 %d 轮" % [
		int(metrics.get("rewardsClaimed", 0)),
		int(metrics.get("rewardsSkipped", 0)),
	])
	lines.append("事件：%d 个" % int(metrics.get("eventsResolved", 0)))
	lines.append("盟约峰值：%s" % _pact_text(metrics.get("peakPacts", {})))
	var path := str(metrics.get("reportPath", ""))
	if path != "":
		lines.append("")
		lines.append("数据文件：%s" % path)
	return "\n".join(PackedStringArray(lines))


func _pact_text(raw) -> String:
	if not (raw is Dictionary) or raw.is_empty():
		return "无"
	var keys: Array = raw.keys()
	keys.sort()
	var parts: Array[String] = []
	for key in keys:
		parts.append("%s×%d" % [str(key), int(raw[key])])
	return "  ".join(PackedStringArray(parts))


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	return "%02d:%02d" % [total / 60, total % 60]


func _on_new_run() -> void:
	var path: String = _service.content_db.campaign_path if _service != null else ""
	get_node("/root/App").open_initial_pick(path)


func _on_menu() -> void:
	get_tree().change_scene_to_file("res://app/main.tscn")
