extends Control

const Art = preload("res://ui/art/game_art.gd")
const MapBackdrop = preload("res://ui/map_backdrop.gd")
const CardInfo = preload("res://ui/card_info.gd")
const PILE := Vector2(1156, 663)
const PAPER := Color("#f3e1bb")
const INK := Color("#422b20")

var aim_card: Control
var aim_board: Control
var can_target: Callable
var _free_aim := false
var _aim_pointer := Vector2.ZERO
var _viewport_pointer := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 10
	_viewport_pointer = get_viewport().get_mouse_position()
	set_process(false)


func _process(delta: float) -> void:
	if _free_aim:
		var pointer := get_global_transform_with_canvas().affine_inverse() * _viewport_pointer
		_aim_pointer = _aim_pointer.lerp(pointer, 1.0 - exp(-delta * 25.0))
	queue_redraw()


func aim(card: Control, board: Control, validate: Callable, free_pointer: bool = false) -> void:
	if card != aim_card or free_pointer != _free_aim:
		_aim_pointer = get_global_transform_with_canvas().affine_inverse() * _viewport_pointer
	aim_card = card
	aim_board = board
	can_target = validate
	_free_aim = free_pointer
	set_process(card != null)
	queue_redraw()


func point_at_viewport(point: Vector2) -> void:
	_viewport_pointer = point


func _draw() -> void:
	if not is_instance_valid(aim_card) or not aim_card.visible or not is_instance_valid(aim_board):
		return
	var pointer := get_local_mouse_position()
	var viewport_mouse := _viewport_pointer if _free_aim else get_viewport().get_mouse_position()
	if not get_viewport_rect().has_point(viewport_mouse):
		return

	var viewport_to_overlay := get_global_transform_with_canvas().affine_inverse()
	var start := viewport_to_overlay * (aim_card.get_global_transform_with_canvas() * Vector2(aim_card.size.x * 0.5, 6.0))
	var board_transform := aim_board.get_global_transform_with_canvas()
	var local := board_transform.affine_inverse() * viewport_mouse
	var cell := Vector2i(aim_board.cell_at_pointer(local))
	var valid := (_free_aim or Rect2(Vector2.ZERO, aim_board.size).has_point(local)) and bool(can_target.call(cell))
	var destination := _aim_pointer if _free_aim else pointer
	var color := Color("#e3f2b4") if valid else Color("#f1c894")
	if valid:
		var target: Vector2 = viewport_to_overlay * (board_transform * aim_board.cell_center(cell))
		if _free_aim:
			draw_arc(target, 13.0, 0, TAU, 40, Color("#292420"), 6.0, true)
			draw_arc(target, 13.0, 0, TAU, 40, Color.WHITE, 3.0, true)
		else:
			destination = target
			draw_arc(target, 11.0, 0, TAU, 28, color, 2.0, true)
	if start.distance_to(destination) < 18.0:
		return
	var bend := (start + destination) * 0.5 + Vector2(0, -clampf(start.distance_to(destination) * 0.28, 32.0, 150.0))
	var points := PackedVector2Array()
	for index in range(25):
		var t := index / 24.0
		points.append(start.lerp(bend, t).lerp(bend.lerp(destination, t), t))
	draw_polyline(points, INK, 6, true)
	draw_polyline(points, color, 3, true)
	var tip := (destination - points[23]).normalized()
	draw_colored_polygon(PackedVector2Array([destination, destination - tip * 17 + tip.orthogonal() * 7,
		destination - tip * 17 - tip.orthogonal() * 7]), color)


static func theme_for_table() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 14
	theme.set_color("font_color", "Label", PAPER)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var shade := Color("#513526")
		if state == "hover":
			shade = Color("#77503a")
		elif state == "pressed":
			shade = Color("#294d44")
		theme.set_stylebox(state, "Button", surface(shade))
	theme.set_stylebox("panel", "PanelContainer", surface(Color("#30231df5")))
	return theme


static func surface(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#b78d55")
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


static func add_map(parent: Control) -> TextureRect:
	var backdrop := MapBackdrop.new()
	backdrop.texture = Art.map_texture()
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return backdrop


static func place_board(board: Control) -> void:
	board.get_parent_control().resized.connect(board.fit_to_map)
	board.fit_to_map()


## Keep floating controls at their design offsets from the viewport edges.
static func pin(control: Control, anchor: Vector2) -> void:
	var offset := control.position - Vector2(1280, 720) * anchor
	var extent := control.size
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.offset_left = offset.x
	control.offset_top = offset.y
	control.offset_right = offset.x + extent.x
	control.offset_bottom = offset.y + extent.y


static func float_label(label: Label) -> void:
	label.add_theme_stylebox_override("normal", surface(Color("#332219ea")))
	label.add_theme_color_override("font_color", PAPER)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


static func pact_text(db, permanent: Dictionary, effective: Callable = Callable()) -> String:
	var labels := PackedStringArray()
	for id in db.pacts:
		var base := int(permanent.get(id, 0))
		var bonus := int(effective.call(id)) - base if effective.is_valid() else 0
		var value := "%d+%d" % [base, bonus] if bonus > 0 else str(base + bonus)
		labels.append("%s %s" % [db.pacts[id].name, value])
	return "盟约   " + "   ·   ".join(labels)


static func card_button(label: String, quality: String) -> Button:
	var button := Button.new()
	button.text = label
	button.clip_text = true
	button.custom_minimum_size = Vector2(88, 91)
	button.add_theme_font_size_override("font_size", 14)
	CardInfo.color_button(button, StringName(quality))
	for state in ["normal", "hover", "pressed"]:
		var fill := Color("#493627")
		var trim := Color("#ad7840")
		match quality:
			"white":
				fill = Color("#403528")
				trim = Color("#8e8070")
			"blue":
				fill = Color("#233b48")
				trim = Color("#587b8a")
			"gold":
				fill = Color("#51391f")
		var style := surface(fill if state == "normal" else fill.lightened(0.23))
		style.border_color = trim
		style.set_border_width_all(2)
		style.border_width_bottom = 5
		button.add_theme_stylebox_override(state, style)
	return button


func fly_card(label: String, quality: String, source: Vector2, destination: Vector2, delay: float, washing := false) -> Tween:
	var ghost := card_button(label, quality)
	ghost.size = Vector2(76, 82)
	ghost.position = source - ghost.size / 2
	ghost.pivot_offset = ghost.size / 2
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.hide()
	add_child(ghost)
	var flight := create_tween()
	flight.tween_interval(delay)
	flight.tween_callback(ghost.show)
	flight.tween_property(ghost, "position", destination - ghost.size / 2, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	flight.parallel().tween_property(ghost, "rotation", 0.26 if washing else 0.0, 0.28).from(-0.25)
	flight.parallel().tween_property(ghost, "scale", Vector2(0.4, 0.4) if washing else Vector2.ONE, 0.28).from(Vector2.ONE if washing else Vector2(0.4, 0.4))
	flight.tween_callback(ghost.queue_free)
	return flight


static func fan(hand: HBoxContainer) -> void:
	var count := hand.get_child_count()
	for index in range(count):
		var card := hand.get_child(index) as Button
		var offset := index - (count - 1) * 0.5
		card.pivot_offset = Vector2(44, 78)
		card.rotation_degrees = clampf(offset * 1.3, -4.0, 4.0)


static func show_deck(owner: Control, rows: PackedStringArray, colors: PackedColorArray, definitions: Array=[], db=null) -> Window:
	var window := AcceptDialog.new()
	window.title = "牌组 · %d 张" % rows.size()
	window.dialog_text = "牌组为空" if rows.is_empty() else ""
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(330, 340)
	for index in range(rows.size()):
		list.add_item(rows[index])
		list.set_item_custom_fg_color(index, colors[index])
	window.add_child(list)
	if db!=null and not definitions.is_empty():
		load("res://ui/card_hover_popup.gd").attach_list(list,definitions,db)
	owner.add_child(window)
	window.confirmed.connect(window.queue_free)
	window.canceled.connect(window.queue_free)
	window.popup_centered()
	return window


static func show_run_deck(owner: Control, service) -> void:
	var rows := PackedStringArray()
	var colors := PackedColorArray()
	var definitions: Array=[]
	if service == null or service.state == null:
		show_deck(owner, rows, colors)
		return
	for uid in service.state.deck:
		var card = service.card(uid)
		if card == null:
			continue
		var def = service.def_of(card)
		definitions.append(def)
		rows.append(service.name_of(card))
		colors.append(CardInfo.name_color(def.quality_id)
			if def != null and card.kind == &"character" else Color.WHITE)
	show_deck(owner, rows, colors,definitions,service.content_db)
