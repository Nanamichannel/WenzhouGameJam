extends PanelContainer

const Player = preload("res://ui/effects/target_effect_player.gd")
var player: Control
var _kind: OptionButton
var _x: SpinBox
var _y: SpinBox
var _aiming := false


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	z_index = 50
	position = Vector2(24, 140)
	custom_minimum_size = Vector2(330, 0)
	var box := VBoxContainer.new()
	add_child(box)
	var title := Label.new()
	title.text = "落点特效预览 · F6"
	box.add_child(title)
	_kind = OptionButton.new()
	_kind.add_item("部署：速度线＋烟雾")
	_kind.add_item("塔魔：落火")
	box.add_child(_kind)
	_x = _coordinate(box, "落点 X", 960)
	_y = _coordinate(box, "落点 Y", 630)
	var aim := Button.new()
	aim.text = "瞄准"
	aim.pressed.connect(func(): _aiming = true)
	box.add_child(aim)
	var play_button := Button.new()
	play_button.text = "播放"
	play_button.pressed.connect(_play)
	box.add_child(play_button)
	var close := Button.new()
	close.text = "关闭"
	close.pressed.connect(hide)
	box.add_child(close)
	if player == null:
		player = Player.new()
		get_parent().add_child.call_deferred(player)
	hide()


func _coordinate(box: Control, title: String, value: float) -> SpinBox:
	var row := HBoxContainer.new()
	box.add_child(row)
	var label := Label.new()
	label.text = title
	row.add_child(label)
	var input := SpinBox.new()
	input.min_value = -1920
	input.max_value = 3840
	input.value = value
	row.add_child(input)
	return input


func _play() -> void:
	player.play_at(&"deploy" if _kind.selected == 0 else &"tower", Vector2(_x.value, _y.value))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		visible = not visible
		get_viewport().set_input_as_handled()
	if visible and _aiming and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not get_global_rect().has_point(event.position):
			_x.value = event.position.x
			_y.value = event.position.y
			_aiming = false
			_play()
			get_viewport().set_input_as_handled()
