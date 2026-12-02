extends CanvasLayer

## M0 调试覆盖层：内容统计、校验结果、卡牌/敌人/出怪预览。
## F1 展开详情，F5 由 AppRoot 负责重载。

var _panel: PanelContainer
var _status: RichTextLabel
var _details: RichTextLabel
var _expanded := false


func _ready() -> void:
	layer = 100
	visible = false
	_build()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	_panel.custom_minimum_size = Vector2(660, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)

	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.05, 0.06, 0.08, 0.9)
	background.set_corner_radius_all(8)
	background.set_border_width_all(1)
	background.border_color = Color(1, 1, 1, 0.12)
	_panel.add_theme_stylebox_override("panel", background)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	_status = RichTextLabel.new()
	_status.bbcode_enabled = true
	_status.fit_content = true
	_status.scroll_active = false
	_status.custom_minimum_size = Vector2(636, 0)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_status)

	_details = RichTextLabel.new()
	_details.bbcode_enabled = true
	_details.fit_content = true
	_details.scroll_active = true
	_details.custom_minimum_size = Vector2(636, 300)
	_details.visible = false
	_details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_details)



func toggle_visible() -> void:
	visible = not visible


func toggle_details() -> void:
	_expanded = not _expanded
	if _details != null:
		_details.visible = _expanded


func refresh(db, report: Dictionary) -> void:
	if _status == null or db == null:
		return

	var counts: Dictionary = db.counts()
	var run: Dictionary = db.baseline_run()
	var errors: Array = report.get("errors", [])
	var warnings: Array = report.get("warnings", [])

	var text := "[b]Yongchang Killer · M0[/b]\n"
	text += "schema [color=#8fd3ff]%d[/color]    source %s\n" % [int(db.schema_version), str(db.source)]
	text += "cards [b]%d[/b]  enemies [b]%d[/b]  bosses [b]%d[/b]  pacts [b]%d[/b]  items [b]%d[/b]  events [b]%d[/b]\n" % [
		counts.get("cards", 0), counts.get("enemies", 0), counts.get("bosses", 0),
		counts.get("pacts", 0), counts.get("items", 0), counts.get("events", 0),
	]
	text += "spawns [b]%d[/b]  battles [b]%d[/b]  demo nodes [b]%d[/b]\n" % [
		counts.get("spawns", 0), counts.get("battles", 0), counts.get("nodes", 0),
	]
	text += "startGold [b]%d[/b]    baseHp [b]%d[/b]    hand [b]%d[/b]\n" % [
		int(run.get("startGold", 0)), int(run.get("baseHp", 0)), int(run.get("handCapacity", 0)),
	]

	if errors.is_empty():
		text += "[color=#7ee787]errors 0[/color]    warnings %d\n" % warnings.size()
	else:
		text += "[color=#ff6b6b]errors %d[/color]    warnings %d\n\n" % [errors.size(), warnings.size()]
		for error in errors:
			text += "[color=#ff6b6b]· %s[/color]\n" % str(error)

	if not warnings.is_empty():
		var shown := mini(5, warnings.size())
		for index in shown:
			text += "[color=#ffc857]· %s[/color]\n" % str(warnings[index])
		if warnings.size() > shown:
			text += "[color=#ffc857]… 其余 %d 条见日志[/color]\n" % (warnings.size() - shown)

	_status.text = text
	_details.text = _build_details(db)


func _build_details(db) -> String:
	var text := "[b]卡牌（%d）[/b]\n" % db.cards.size()
	var card_ids: Array = db.cards.keys()
	card_ids.sort()
	for id in card_ids:
		var card = db.cards[id]
		text += "  %s  %-8s  %s/%s  血 %d→%d  攻 %d  费 %d\n" % [
			str(id), card.name, str(card.quality_id), card.job,
			int(card.hp1), int(card.hp2), int(card.atk1), int(card.deploy_cost),
		]

	text += "\n[b]敌人（%d）[/b]\n" % db.enemies.size()
	var enemy_ids: Array = db.enemies.keys()
	enemy_ids.sort()
	for id in enemy_ids:
		var enemy = db.enemies[id]
		text += "  %s  %-6s  血 %d  攻 %d  移速 %.2f  间隔 %.2f  %s" % [
			str(id), str(enemy.name), int(enemy.hp), int(enemy.atk),
			enemy.speed, enemy.interval, str(enemy.attack_kind),
		]
		if enemy.attack_heal_on_damage > 0.0:
			text += "  普攻回血 +%.0f" % enemy.attack_heal_on_damage
		if enemy.attack_splash_damage > 0.0:
			text += "  八格溅射 %s" % enemy.attack_splash_damage
		if not enemy.attack_damage_over_time.is_empty():
			var wound: Dictionary = enemy.attack_damage_over_time
			text += "  箭伤 %s/秒，持续 %s 秒" % [wound.damage, wound.duration]
		if enemy.blocker_stun_cooldown > 0.0:
			text += "  眩晕阻挡者 %s 秒，冷却 %s 秒" % [enemy.blocker_stun_duration, enemy.blocker_stun_cooldown]
		if enemy.blink_cooldown > 0.0:
			text += "  闪现冷却 %s 秒" % enemy.blink_cooldown
		if not enemy.support_skills.is_empty():
			var pulse: Dictionary = enemy.support_skills.pulse
			var summon: Dictionary = enemy.support_skills.summon
			text += "  八格鼓舞／削弱 %s 秒，召唤 %s 生命的诱饵" % [pulse.duration, summon.hp]
		text += "\n"

	text += "\n[b]出怪预览（%d 行）[/b]\n" % db.spawns.size()
	for row in db.spawns:
		if row is Dictionary:
			text += "  第%d场 %6.1fs  %-7s x%-2d  %s  间隔 %.1f\n" % [
				int(row.get("battle", 0)), float(row.get("time", 0.0)),
				str(row.get("enemyId", "")), int(row.get("count", 0)),
				str(row.get("routeId", "")), float(row.get("interval", 0.0)),
			]

	return text
