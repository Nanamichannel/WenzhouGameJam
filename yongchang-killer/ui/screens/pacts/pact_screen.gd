extends Control

## M7 盟约面板：层数、每层效果、成员、最近加层来源。

const ContentDBScript = preload("res://content/content_db.gd")

var _service
var _content
var _rows: VBoxContainer
var _log: RichTextLabel


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		_service = app.current_run
		_content = app.run_content()
	if _content == null:
		var db = ContentDBScript.new()
		db.load_all()
		_content = db

	_build_ui()
	_refresh()


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var title := Label.new()
	title.text = "盟约"
	title.position = Vector2(0, 24)
	title.custom_minimum_size = Vector2(1280, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.92, 0.94, 0.97))
	add_child(title)

	_rows = VBoxContainer.new()
	_rows.position = Vector2(40, 88)
	_rows.custom_minimum_size = Vector2(1200, 0)
	_rows.add_theme_constant_override("separation", 8)
	add_child(_rows)

	_log = RichTextLabel.new()
	_log.position = Vector2(40, 320)
	_log.custom_minimum_size = Vector2(1200, 320)
	_log.scroll_active = true
	_log.scroll_following = true
	_log.add_theme_font_size_override("normal_font_size", 12)
	add_child(_log)

	var close := Button.new()
	close.text = "返回准备"
	close.position = Vector2(540, 664)
	close.custom_minimum_size = Vector2(200, 36)
	close.pressed.connect(_on_close)
	add_child(close)


func _refresh() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()

	if _service == null or _service.state == null:
		var label := Label.new()
		label.text = "没有进行中的局"
		_rows.add_child(label)
		_log.text = ""
		return

	for raw_id in _content.pacts.keys():
		var pact_id := str(raw_id)
		var pact: Dictionary = _content.pacts[raw_id]
		var stacks := int(_service.state.pacts.get(pact_id, 0))
		var label := Label.new()
		label.text = "%s %s    层数 %d    每层：%s    成员：%s" % [
			pact_id,
			str(pact.get("name", "")),
			stacks,
			str(pact.get("teamPerStack", "")),
			_members_of(pact_id),
		]
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", Color(0.86, 0.9, 0.95))
		_rows.add_child(label)

	var lines: Array = []
	var entries: Array = _service.state.pact_log
	var start: int = maxi(0, entries.size() - 20)
	for index in range(start, entries.size()):
		var entry: Dictionary = entries[index]
		var extra := ""
		if int(entry.get("extra", 0)) > 0:
			extra = "（额外 %d）" % int(entry.get("extra", 0))
		lines.append("第%d场  %-14s  %s +%d%s" % [
			int(entry.get("battle", 0)),
			str(entry.get("source", "")),
			str(entry.get("pact", "")),
			int(entry.get("amount", 0)),
			extra,
		])
	_log.text = _join(lines, "\n")


func _members_of(pact_id: String) -> String:
	var names: Array = []
	for raw_id in _content.cards.keys():
		var card = _content.cards[raw_id]
		if card.pacts.has(pact_id):
			names.append(str(raw_id))
	return _join(names, ", ")


func _join(parts: Array, separator: String) -> String:
	var text := ""
	for index in range(parts.size()):
		if index > 0:
			text += separator
		text += str(parts[index])
	return text


func _on_close() -> void:
	get_tree().change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
