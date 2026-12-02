extends VBoxContainer

const TuningParameters = preload("res://domain/run/tuning_parameters.gd")

var _selector: OptionButton
var _rows: VBoxContainer
var _empty: Label
var _groups := {}
var _drafts := {}


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_selector = OptionButton.new()
	_selector.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_selector.custom_minimum_size.x = 250
	_selector.item_selected.connect(_show_group)
	add_child(_selector)

	_empty = Label.new()
	_empty.text = "当前没有可修改的数值。"
	add_child(_empty)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 6)
	scroll.add_child(_rows)


func load_groups(groups: Dictionary) -> void:
	_groups.clear()
	_drafts.clear()
	_selector.clear()
	for id in groups:
		add_group(str(id), groups[id].title, groups[id].values)
	_show_group(0)


func add_group(id: String, title: String, values: Dictionary) -> void:
	if _groups.has(id) or values.is_empty():
		return
	_groups[id] = {"title": title, "values": values.duplicate()}
	_drafts[id] = {}
	for key in values:
		_drafts[id][key] = String.num(float(values[key]), 12).trim_suffix(".0")
	var index := _selector.item_count
	_selector.add_item(title)
	_selector.set_item_metadata(index, id)
	if index == 0:
		_show_group(0)


func read_changes() -> Dictionary:
	var changes := {}
	for id in _drafts:
		var initial: Dictionary = _groups[id].values
		var group_changes := {}
		for key in _drafts[id]:
			var raw: String = _drafts[id][key].strip_edges()
			var value := raw.to_float()
			if raw.is_valid_float() and is_equal_approx(value, float(initial[key])):
				continue
			if not raw.is_valid_float() or not TuningParameters.valid_number(str(key), value):
				return {"error": "%s 的「%s」数值无效" % [_groups[id].title, TuningParameters.label_for(str(key))]}
			group_changes[key] = value
		if not group_changes.is_empty():
			changes[id] = group_changes
	return {"error": "", "changes": changes}


func _show_group(index: int) -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_empty.visible = _selector.item_count == 0
	_selector.visible = not _empty.visible
	if _empty.visible:
		return
	_selector.select(index)
	var id := str(_selector.get_item_metadata(index))
	for raw_key in _drafts[id]:
		var key := str(raw_key)
		var row := HBoxContainer.new()
		_rows.add_child(row)
		var label := Label.new()
		label.text = TuningParameters.label_for(key)
		label.accessibility_description = key
		label.custom_minimum_size.x = 350
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(label)
		var field := LineEdit.new()
		field.text = _drafts[id][key]
		field.accessibility_description = key
		field.custom_minimum_size.x = 100
		field.select_all_on_focus = true
		field.text_changed.connect(func(value: String): _drafts[id][key] = value)
		row.add_child(field)
