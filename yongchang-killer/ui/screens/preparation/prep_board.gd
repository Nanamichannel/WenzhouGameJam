extends "res://ui/map_board.gd"

## 准备阶段棋盘：场上卡与部署选择范围。

signal cell_clicked(cell: Vector2i)

const CELL := 48.0
const CardInfo = preload("res://ui/card_info.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const CharacterLayer = preload("res://ui/actors/character_layer.gd")
var characters: CharacterLayer

var service
var highlight: Array = []
var _active_routes: Array[StringName] = []
var focused_route: StringName
var _preview_card
var _hovered_cell := Vector2i(-1, -1)
var _viewport_pointer := Vector2.ZERO
var _name_font: FontVariation
var _foreground: Node2D
var _perspective := Motion.MapPerspective.new()
var _projection_origin := Vector2.ZERO
var _projection_half_extent := Vector2.ONE


func _ready() -> void:
	_name_font = FontVariation.new()
	_name_font.base_font = ThemeDB.fallback_font
	_name_font.variation_embolden = 0.7
	configure_map({}, CELL)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	_foreground = Node2D.new()
	_foreground.z_index = 2
	_foreground.draw.connect(_draw_foreground)
	add_child(_foreground)
	_viewport_pointer = get_viewport().get_mouse_position()
	characters = CharacterLayer.new()
	characters.board = self
	characters.z_index = 2
	add_child(characters)


func _process(delta: float) -> void:
	if service == null or service.state == null: return
	var rows: Array = []
	for cell in service.state.field:
		var card = service.state.cards[service.state.field[cell]]
		var definition = service.def_of(card)
		if definition != null:
			rows.append({"uid":card.uid,"id":str(definition.id),"melee":str(definition.id) not in preload("res://domain/battle/skill_projectiles.gd").HIGH_ACTORS,
				"position":_art_point(Vector2(cell)),"face_target":definition.range_cells>0.5,
				"idle_facing":default_ally_facing(cell)})
	characters.sync(rows,delta)


func configure_map(data: Dictionary, step: float) -> void:
	# 命中缓存始终存原图坐标。绘制进行正投影，光标命中时再反投影。
	var pose := _perspective
	_perspective = Motion.MapPerspective.new()
	super.configure_map(data, step)
	set_perspective(pose)


func fit_to_map() -> void:
	super.fit_to_map()
	if is_inside_tree():
		set_perspective(_perspective)


func set_perspective(pose: Motion.MapPerspective) -> void:
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var view_size := get_viewport_rect().size
	_projection_origin = inverse * (view_size / 2.0)
	_projection_half_extent = (view_size / (2.0 * scale)).max(Vector2.ONE)
	_perspective = pose
	if is_instance_valid(_foreground):
		if not highlight.is_empty():
			_hovered_cell = cell_at_viewport_point(_viewport_pointer)
		queue_redraw()
		_foreground.queue_redraw()


func _present_point(point: Vector2) -> Vector2:
	return _perspective.project(point, _projection_origin, _projection_half_extent)


func cell_at_pointer(local: Vector2) -> Vector2i:
	var source := _perspective.unproject(local, _projection_origin, _projection_half_extent)
	if not Rect2(Vector2.ZERO, size).has_point(source):
		return Vector2i(-1, -1)
	return super.cell_at_pointer(source)


func set_selection(cells: Array, card) -> void:
	highlight = cells
	_preview_card = card
	_hovered_cell = cell_at_viewport_point(_viewport_pointer) if not highlight.is_empty() else Vector2i(-1, -1)
	queue_redraw()
	_foreground.queue_redraw()


func set_wave_routes(routes: Array[StringName], focus: StringName = &"") -> void:
	_active_routes = routes.duplicate()
	focused_route = focus
	queue_redraw()


func _draw() -> void:
	if service == null or service.state == null:
		return
	var state = service.state
	var rows: Array = state.map.get("cells", []) if state.map.get("cells", []) is Array else []
	if rows.is_empty():
		return
	_draw_range_preview(rows)


func _draw_foreground() -> void:
	if service == null or service.state == null:
		return
	for cell in highlight:
		var polygon := cell_polygon(cell)
		polygon.append(polygon[0])
		_foreground.draw_polyline(polygon, Color("#d9e7cb55"), 1.0, true)
	_draw_field(service.state)


func _draw_range_preview(rows: Array) -> void:
	if _preview_card == null or _preview_card.kind != &"character":
		return
	var cell: Vector2i = _preview_card.cell if _preview_card.zone == &"field" else _hovered_cell
	if _preview_card.zone == &"hand" and not highlight.has(cell):
		return
	var definition = service.def_of(_preview_card)
	var offsets := Geometry.range_offsets(StringName(definition.skill.get("baseRangePattern", "")))
	if not offsets.is_empty():
		for offset in offsets:
			var target: Vector2i = cell + offset
			if target.y >= 0 and target.y < rows.size() and target.x >= 0 and target.x < str(rows[target.y]).length():
				draw_colored_polygon(cell_polygon(target), Color("#94e0ff30"))
		return
	var radius: float = definition.range_cells if definition.range_cells > 0.0 else float(definition.skill.get("blockRange", Geometry.CONTACT_CELLS))
	if radius <= 0.0:
		return
	var outline := _range_outline(Vector2(cell), radius)
	var tint := Color("#94e0ff")
	draw_colored_polygon(outline, Color(tint, 0.13))
	outline.append(outline[0])
	draw_polyline(outline, Color(tint, 0.83), 2.0, true)


func _range_outline(grid: Vector2, radius: float) -> PackedVector2Array:
	return range_outline(grid,radius)


func _draw_field(state) -> void:
	for cell in state.field.keys():
		var card = state.cards[state.field[cell]]
		var def = service.def_of(card)
		if def == null:
			continue

		var center := cell_center(cell)
		var color := Color("#8a8f98")
		if str(def.quality_id) == "blue":
			color = Color("#4a8fd4")
		elif str(def.quality_id) == "gold":
			color = Color("#d4a63f")
		if service.is_wang_pei_summon(card):
			color = Color("#85885b")

		if card == _preview_card:
			_foreground.draw_arc(center,22.0,0,TAU,32,Color("#fff0a9"),2.0)



func cell_at_viewport_point(point: Vector2) -> Vector2i:
	var local := get_global_transform_with_canvas().affine_inverse() * point
	return cell_at_pointer(local)


func point_at_viewport(point: Vector2) -> void:
	_viewport_pointer = point
	if highlight.is_empty():
		return
	var cell := cell_at_viewport_point(point)
	if cell != _hovered_cell:
		_hovered_cell = cell
		queue_redraw()


func _has_point(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(point) or cell_at_pointer(point) != Vector2i(-1, -1)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# A portrait can extend over another cell; deployment follows the pointer's cell.
		if _preview_card != null and _preview_card.zone == &"hand" and _preview_card.kind == &"character":
			cell_clicked.emit(cell_at_pointer(event.position))
			return
		var uid := characters.unit_at(event.position)
		if uid > 0 and service != null and service.state.cards.has(uid):
			cell_clicked.emit(service.state.cards[uid].cell)
			return
		cell_clicked.emit(cell_at_pointer(event.position))
