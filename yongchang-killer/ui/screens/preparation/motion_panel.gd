extends PanelContainer

signal values_changed(values: Dictionary)
signal preview_changed(pose: int)
signal replay_entrance

const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MapStyleSwitch = preload("res://ui/map_style_switch.gd")
const CharacterMotionPanel = preload("res://ui/actors/character_motion_panel.gd")
var _character_panel: CharacterMotionPanel
var _character_blocker: ColorRect
enum Preview { FOLLOW, IDLE, HOVER, AIM }

var embedded := false
var battle_effects_only := false

var _values := {}
var _controls: Dictionary[StringName, SpinBox] = {}
var _preview: OptionButton
var _status: Label
var _map_style: CheckButton


func _ready() -> void:
	z_index = 0 if embedded else 85
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visibility_changed.connect(_on_visibility_changed)


func _build() -> void:
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 9)
	add_child(body)
	var header := Label.new()
	header.text = "动效设置" if embedded else ("F4  战斗特效调整" if battle_effects_only else "F4  动效调整")
	header.add_theme_font_size_override("font_size", 24)
	body.add_child(header)
	_map_style = MapStyleSwitch.new()
	body.add_child(_map_style)

	if not embedded and not battle_effects_only:
		_preview = OptionButton.new()
		for title in ["跟随操作", "默认手牌预览", "悬停预览", "瞄准预览"]:
			_preview.add_item(title)
		_preview.item_selected.connect(func(pose: int): preview_changed.emit(pose))
		body.add_child(_preview)

	var grid := GridContainer.new()
	grid.columns = 4 if embedded else 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 5)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if embedded:
		scroll.free()
		body.add_child(grid)
	else:
		body.add_child(scroll)
		scroll.add_child(grid)
	for row in Motion.ROWS:
		if battle_effects_only and row[0] not in Motion.SKILL_EFFECT_KEYS:
			continue
		var caption := Label.new()
		caption.text = row[1]
		caption.custom_minimum_size.x = 183
		grid.add_child(caption)
		var input := SpinBox.new()
		input.custom_minimum_size.x = 137
		input.min_value = row[3]
		input.max_value = row[4]
		input.step = row[5]
		input.suffix = row[6]
		var key: StringName = row[0]
		input.value_changed.connect(_on_value_changed.bind(key))
		grid.add_child(input)
		_controls[key] = input
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_add_action(actions, "保存数值", _save)
	_add_action(actions, "复制数值", _copy)
	_add_action(actions, "人物动作", open_character_editor)
	if not embedded and not battle_effects_only:
		_add_action(actions, "重播瞄准", _replay_aim)
		_add_action(actions, "重播进场", _replay_entrance)
	_add_action(actions, "恢复默认", _restore_defaults)
	if not embedded:
		_add_action(actions, "关闭", hide)
	_status = Label.new()
	body.add_child(_status)
	if not embedded:
		var fit_scroll := func() -> void:
			if not is_inside_tree():
				return
			# 按最终字体与控件尺寸预留标题、按钮和状态区；参数区独立滚动。
			var chrome := float(body.get_theme_constant("separation") * (body.get_child_count() - 1))
			chrome += get_theme_stylebox("panel").get_minimum_size().y
			for child in body.get_children():
				if child != scroll:
					chrome += child.get_combined_minimum_size().y
			var available := get_viewport_rect().size.y - global_position.y - chrome - 20.0
			scroll.custom_minimum_size.y = minf(grid.get_combined_minimum_size().y, maxf(100.0, available))
			reset_size()
		get_viewport().size_changed.connect(fit_scroll)
		for control in [grid, header, actions, _status]:
			control.minimum_size_changed.connect(fit_scroll, CONNECT_DEFERRED)
		if _preview != null:
			_preview.minimum_size_changed.connect(fit_scroll, CONNECT_DEFERRED)
		visibility_changed.connect(fit_scroll, CONNECT_DEFERRED)
		fit_scroll.call_deferred()


func open_character_editor() -> void:
	if not is_instance_valid(_character_panel):
		_character_blocker = ColorRect.new()
		_character_blocker.color = Color(0,0,0,0.18)
		_character_blocker.z_index = 299
		get_tree().current_scene.add_child(_character_blocker)
		_character_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_character_panel = CharacterMotionPanel.new()
		get_tree().current_scene.add_child(_character_panel)
		_character_panel.visibility_changed.connect(func(): _character_blocker.visible = _character_panel.visible)
	_character_panel.show()
	_character_blocker.show()


func handle_character_input(event: InputEvent) -> bool:
	if not is_instance_valid(_character_panel) or not _character_panel.visible: return false
	if event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or event.keycode == KEY_F4):
		_character_panel.hide()
		get_viewport().set_input_as_handled()
	return true


func set_values(values: Dictionary) -> void:
	_values = Motion.defaults()
	_values.merge(values, true)
	for key in _controls:
		_controls[key].set_value_no_signal(_values[key])
	_status.text = ""


func is_preview_only() -> bool:
	return not embedded and not battle_effects_only and visible and _preview.selected != Preview.FOLLOW


func _add_action(parent: Control, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)


func _on_visibility_changed() -> void:
	if not visible and _preview != null:
		_preview.select(Preview.FOLLOW)
		preview_changed.emit(Preview.FOLLOW)


func _on_value_changed(value: float, key: StringName) -> void:
	_values[key] = value
	_status.text = "数值已修改，尚未保存。" if embedded else "已预览，尚未保存。"
	values_changed.emit(_values.duplicate())


func _replay_aim() -> void:
	_preview.select(Preview.AIM)
	preview_changed.emit(Preview.AIM)


func _replay_entrance() -> void:
	replay_entrance.emit()


func _restore_defaults() -> void:
	var defaults := Motion.defaults()
	if battle_effects_only:
		for key in Motion.SKILL_EFFECT_KEYS:
			_values[key] = defaults[key]
		set_values(_values)
	else:
		set_values(defaults)
	_status.text = "已预览默认数值，尚未保存。"
	values_changed.emit(_values.duplicate())


func _save() -> void:
	var result := Motion.save(_values)
	_status.text = "已记录到 preparation_motion.cfg。" if result == OK else "保存失败（%d）。" % result


func _copy() -> void:
	DisplayServer.clipboard_set(JSON.stringify(_values, "\t"))
	_status.text = "已复制当前数值。"
