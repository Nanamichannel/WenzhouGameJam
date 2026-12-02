extends Control

## 显示当前事件的选项，领域服务负责验证和结算。

const CardInfo = preload("res://ui/card_info.gd")

var _service
var _event_id := "EV_A"
var _selected = null

var _title: Label
var _subtitle: Label
var _options: VBoxContainer
var _deck_label: Label
var _deck_scroll: ScrollContainer
var _deck_box: VBoxContainer
var _message: Label
var _card_details: VBoxContainer
var _card_name: Label
var _card_pacts: Label
var _card_skill: Label


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		_service = app.current_run

	if _service == null:
		_back_to_map()
		return
	var node: Dictionary = _service.current_node()
	if str(node.get("kind", "")) != "event":
		_back_to_map()
		return

	_event_id = str(node.get("eventId", "EV_A"))
	_build_ui()
	_refresh()


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_title = Label.new()
	_title.position = Vector2(0, 26)
	_title.custom_minimum_size = Vector2(1280, 40)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", Color(0.92, 0.94, 0.97))
	add_child(_title)

	_subtitle = Label.new()
	_subtitle.position = Vector2(0, 78)
	_subtitle.custom_minimum_size = Vector2(1280, 26)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_size_override("font_size", 15)
	_subtitle.add_theme_color_override("font_color", Color(0.65, 0.72, 0.8))
	add_child(_subtitle)

	_options = VBoxContainer.new()
	_options.position = Vector2(40, 150)
	_options.custom_minimum_size = Vector2(560, 0)
	_options.add_theme_constant_override("separation", 10)
	add_child(_options)

	_deck_label = Label.new()
	_deck_label.position = Vector2(660, 122)
	_deck_label.add_theme_font_size_override("font_size", 14)
	_deck_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
	add_child(_deck_label)

	_deck_scroll = ScrollContainer.new()
	_deck_scroll.position = Vector2(660, 152)
	_deck_scroll.custom_minimum_size = Vector2(580, 450)
	_deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_deck_scroll)

	_deck_box = VBoxContainer.new()
	_deck_box.custom_minimum_size = Vector2(560, 0)
	_deck_box.add_theme_constant_override("separation", 6)
	_deck_scroll.add_child(_deck_box)

	_card_details = VBoxContainer.new()
	_card_details.position = Vector2(40, 325)
	_card_details.custom_minimum_size.x = 560
	_card_details.add_theme_constant_override("separation", 8)
	add_child(_card_details)
	_card_name = CardInfo.add_label(_card_details, "", 24, Color.WHITE)
	_card_pacts = CardInfo.add_label(_card_details, "", 16, Color("#dec287"))
	_card_skill = CardInfo.add_label(_card_details, "", 17, Color("#e1e5ee"))

	_message = Label.new()
	_message.position = Vector2(40, 620)
	_message.custom_minimum_size = Vector2(1180, 24)
	_message.add_theme_font_size_override("font_size", 14)
	_message.add_theme_color_override("font_color", Color(0.95, 0.65, 0.45))
	add_child(_message)


func _make_button(parent: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(240, 40)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _refresh() -> void:
	var scroll_position := _deck_scroll.scroll_vertical
	for container in [_options, _deck_box]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()

	var event: Dictionary = _service.content_db.events.get(StringName(_event_id), {})
	var state = _service.state
	var display_names: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://content/campaigns/display_names.json"))
	_title.text = "事件 · %s" % str(display_names.events.get(_event_id,event.get("name", _event_id)))
	_subtitle.text = "大本营 %d/%d    金币 %d" % [state.base_hp, state.base_max_hp, state.gold]
	_message.text = ""

	var eligible: Array = _service.event_targets(_event_id)
	if not eligible.has(_selected):
		_selected = null
	_deck_label.visible = _event_id != "EV_A"
	_deck_scroll.visible = _deck_label.visible
	_deck_label.text = "可选目标"
	for target in eligible:
		var label_text := _target_label(target)
		var def = _character_def(target)
		if _event_id == "EV_C":
			CardInfo.add_label(_deck_box, label_text, 18, CardInfo.name_color(def.quality_id) if def != null else Color.WHITE)
			if def != null:
				CardInfo.add_label(_deck_box, CardInfo.preview_text(def, _service.content_db), 15, Color("#e1e5ee"))
		else:
			var button := _make_button(_deck_box, label_text, _on_target.bind(target))
			if def != null and _event_id == "EV_B":
				button.text = ""
				button.custom_minimum_size.y = 154
				CardInfo.fill_button(button, def, _service.content_db)
			elif def != null:
				CardInfo.color_button(button, def.quality_id)
				CardInfo.attach_hover(button,def,_service.content_db)
			if _selected == target:
				button.toggle_mode = true
				button.set_pressed_no_signal(true)
	_deck_scroll.set_deferred("scroll_vertical", scroll_position)

	var has_selection := _selected != null
	var selected_def = _character_def(_selected)
	_card_details.visible = selected_def != null and _event_id != "EV_B"
	if _card_details.visible:
		_card_name.text = _target_label(_selected)
		_card_name.add_theme_color_override("font_color", CardInfo.name_color(selected_def.quality_id))
		_card_pacts.text = CardInfo.pacts_text(selected_def, _service.content_db)
		_card_skill.text = CardInfo.skill_text(selected_def)
	var life_cost := int(event.get("baseHpCost", 2))
	var gold_cost := int(event.get("goldCost", 0))
	match _event_id:
		"EV_A":
			_add_option("消耗 %d 生命，获得 %d 金币" % [life_cost, int(event.get("goldGain", 80))], "execute", 0, state.base_hp >= life_cost)
		"EV_B", "EV_E":
			var reward := "三张同名人物进牌组" if _event_id == "EV_B" else "取一份道具"
			_add_option("花费 %d 金币，%s" % [gold_cost, reward], "buy", _selected, has_selection and state.gold >= gold_cost)
		"EV_C":
			var reroll_cost := int(event.get("rerollHpCost", 1))
			_add_option("跨越，永久剔除展示的卡", "purge", 0, not eligible.is_empty())
			_add_option("消耗 %d 生命，重选展示卡" % reroll_cost, "reroll", 0, not eligible.is_empty() and state.base_hp >= reroll_cost)
		"EV_D":
			_add_option("消耗 %d 生命，复制 %d 张进牌组" % [life_cost, int(event.get("copyCount", 3))], "copy", _selected, has_selection and state.base_hp >= life_cost)
		"EV_F", "EV_G":
			var reward := "恢复 %d 点大本营生命" % int(event.get("heal", 3)) if _event_id == "EV_F" else "提升所选人物的所属盟约"
			var material := "牌组材料"
			if has_selection:
				var count: int = _service.event_purge_count(_event_id, _selected)
				if _service.card(_selected).star == 2:
					material = "这张二星"
				else:
					material = "%s张同名一星" % ["零", "一", "两", "三"][count]
			_add_option("剔除%s，%s" % [material, reward], "purge", _selected, has_selection)
		"EV_H":
			_add_option("下次实际抽牌优先取所选卡", "mark", _selected, has_selection)
	_add_option("不执行", "leave")

	if eligible.is_empty() and _event_id != "EV_A":
		_message.text = "当前没有可选目标。"
	elif _event_id in ["EV_B", "EV_E"] and state.gold < gold_cost:
		_message.text = "金币不足。"


func _character_def(target):
	if target is String:
		return _service.content_db.cards.get(StringName(target)) if _event_id != "EV_E" else null
	if target == null:
		return null
	var card = _service.card(int(target))
	return _service.def_of(card) if card != null and card.kind == &"character" else null


func _target_label(target) -> String:
	if target is String:
		var definitions: Dictionary = _service.content_db.items if _event_id == "EV_E" else _service.content_db.cards
		var def = definitions.get(StringName(target))
		return "%s    %s" % [def.name, def.effect] if _event_id == "EV_E" else def.name
	var card = _service.card(int(target))
	var subtype: String = "道具" if card.kind == &"item" else ("二星" if card.star >= 2 else "一星")
	return "%s    %s" % [_service.name_of(card), subtype]


func _on_target(target) -> void:
	_selected = null if _selected == target else target
	_refresh()


func _add_option(label_text: String, option: String, target = 0, enabled := true) -> void:
	_make_button(_options, label_text, _resolve.bind(option, target)).disabled = not enabled


func _resolve(option: String, target) -> void:
	var outcome: Dictionary = _service.resolve_event(_event_id, option, target)
	if not outcome.get("ok", false):
		_message.text = str(outcome.get("reason", "事件执行失败"))
		return
	if outcome.get("stay", false):
		_refresh()
		_message.text = str(outcome.get("message", ""))
	elif outcome.get("lose", false) or outcome.get("complete", false):
		get_tree().change_scene_to_file("res://ui/screens/summary/run_summary.tscn")
	else:
		get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")


func _back_to_map() -> void:
	get_tree().call_deferred("change_scene_to_file", "res://ui/screens/map/run_map.tscn")
