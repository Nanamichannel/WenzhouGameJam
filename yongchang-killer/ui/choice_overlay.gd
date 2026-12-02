extends Window

const CardInfo = preload("res://ui/card_info.gd")

var _run
var _request_id := 0
var _selected := 0
var _prompt: Label
var _options: VBoxContainer
var _confirm: Button
var _message: Label
var _card_details: Label


func _ready() -> void:
	title = "选牌"
	transient = true
	exclusive = true
	unresizable = true
	hide()

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	_prompt = Label.new()
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt.add_theme_font_size_override("font_size", 19)
	layout.add_child(_prompt)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	_options = VBoxContainer.new()
	_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_options)

	_card_details = CardInfo.add_label(layout, "", 16, Color("#e1e5ee"))
	_card_details.hide()
	_message = Label.new()
	layout.add_child(_message)
	_confirm = Button.new()
	_confirm.text = "确认剔除"
	_confirm.custom_minimum_size.y = 42
	_confirm.pressed.connect(_submit)
	layout.add_child(_confirm)


func sync(run) -> void:
	var request: Dictionary = run.pending_choice() if run != null else {}
	if request.is_empty():
		_run = run
		_request_id = 0
		hide()
		return
	if _run == run and _request_id == int(request.id) and visible:
		return
	_run = run
	_request_id = int(request.id)
	_selected = 0
	_prompt.text = str(request.prompt)
	_card_details.hide()
	_message.text = ""
	_confirm.disabled = true
	for child in _options.get_children():
		_options.remove_child(child)
		child.queue_free()
	var group := ButtonGroup.new()
	for option in request.options:
		var button := Button.new()
		button.text = str(option.text)
		var card = run.card(int(option.value))
		var def = run.def_of(card)
		if def != null and card.kind == &"character":
			CardInfo.color_button(button, def.quality_id)
		button.custom_minimum_size.y = 38
		button.toggle_mode = true
		button.button_group = group
		button.accessibility_description = _preview(int(option.value))
		if def!=null:
			CardInfo.attach_hover(button,def,run.content_db,card.is_retinue)
		button.pressed.connect(_select.bind(int(option.value)))
		_options.add_child(button)
	if not visible:
		popup_centered(Vector2i(590, 465))


func _select(uid: int) -> void:
	_selected = uid
	_card_details.text = _preview(uid)
	_card_details.visible = not _card_details.text.is_empty()
	_confirm.disabled = false


func _preview(uid: int) -> String:
	var card = _run.card(uid)
	var def = _run.def_of(card)
	if def == null or card.kind != &"character":
		return ""
	return CardInfo.preview_text(def, _run.content_db, card.is_retinue)


func _submit() -> void:
	if _selected == 0 or _run == null:
		return
	var result: Dictionary = _run.resolve_choice(_request_id, _selected)
	if not result.ok:
		_message.text = str(result.reason)
