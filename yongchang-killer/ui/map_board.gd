extends Control

const Fort = preload("res://ui/art/fort_layout.gd")
const Platforms = preload("res://ui/art/fort_platforms.gd")
const MapCoordinates=preload("res://domain/battle/map_coordinates.gd")
const Geometry=preload("res://domain/battle/geometry.gd")
const ART_SIZE := Vector2(1280, 720)
const HALF_CELL := Vector2(0.5, 0.5)
const LEGACY_BOARD := Rect2(104, 82, 1072, 518)

var _fort := false
var _logical_step := 56.0
var _board_map: Dictionary
var _hit_shapes: Array = []


func configure_map(data: Dictionary, step: float) -> void:
	_board_map = data
	_logical_step = step
	_fort = data.get("layout", "") == "fort"
	custom_minimum_size = ART_SIZE if _fort else Vector2(data.get("width", 13), data.get("height", 11)) * step
	_hit_shapes.clear()
	if _fort:
		for y in range(data.height):
			for x in range(data.width):
				if data.cells[y][x] == "X":
					continue
				var cell := Vector2i(x, y)
				var polygon := cell_polygon(cell)
				_hit_shapes.append([cell, _bounds(polygon), polygon])
	fit_to_map()


func _bounds(points: PackedVector2Array) -> Rect2:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	return bounds


func fit_to_map() -> void:
	var parent := get_parent_control()
	if parent == null or custom_minimum_size.x <= 0:
		return
	size = custom_minimum_size
	var fit := parent.size / ART_SIZE if _fort else LEGACY_BOARD.size / size
	scale = Vector2.ONE * (maxf(fit.x, fit.y) if _fort else minf(fit.x, fit.y))
	position = (parent.size / 2 if _fort else LEGACY_BOARD.get_center()) - size * scale / 2


## Position in cell-center coordinates, where (0,0) is the center of D2.
func project(grid: Vector2) -> Vector2:
	return project_art(_art_point(grid))


## Keep free flight in continuous map-art space, outside the warped cell mesh.
func world_to_art(world: Vector2) -> Vector2:
	return _art_point(world / _logical_step - HALF_CELL)


func project_art(point: Vector2) -> Vector2:
	return _present_point(point)


func _present_point(point: Vector2) -> Vector2:
	return point


func _art_point(grid: Vector2) -> Vector2:
	return MapCoordinates.grid_to_art(grid,_fort,_logical_step)


func cell_center(cell: Vector2i) -> Vector2:
	return project(Vector2(cell))


func default_ally_facing(cell: Vector2i) -> float:
	return -1.0 if _fort and Geometry.cell_mark(_board_map,cell)=="G" \
		and cell in Platforms.LEFT_FACING_CELLS else 1.0


func cell_polygon(cell: Vector2i) -> PackedVector2Array:
	var result := PackedVector2Array()
	if _fort and Geometry.cell_mark(_board_map, cell) == "G":
		var local_shape := Platforms.polygon(cell)
		if not local_shape.is_empty():
			for point in local_shape:
				result.append(_present_point(point))
			return result
	for offset in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]:
		var corner: Vector2i = cell + offset
		# Keep the road/other regions' own mesh independent of platform centers.
		var point := MapCoordinates.grid_to_art(Vector2(corner) - HALF_CELL, _fort, _logical_step, false)
		if _fort:
			point = Fort.CORNERS.get(corner, point)
			point.y += float(Fort.CORNER_Y_OFFSETS.get(corner, 0.0))
		result.append(_present_point(point))
	return result


func cell_at_pointer(local: Vector2) -> Vector2i:
	if not _fort:
		return Vector2i((local / _logical_step).floor())
	for shape in _hit_shapes:
		if shape[1].has_point(local) and Geometry2D.is_point_in_polygon(local, shape[2]):
			return shape[0]
	return Vector2i(-1, -1)


func project_world(world: Vector2) -> Vector2:
	return project_art(world_to_art(world))


func range_outline(grid: Vector2,radius: float) -> PackedVector2Array:
	# A true circle in map pixels, projected only after its geometry is built.
	# Never derive its axes from a neighboring tile or a bent grid seam.
	var center:=_art_point(grid)
	var pixel_radius:=radius*(Geometry.CELL_SIZE if _fort else _logical_step)
	var points := PackedVector2Array()
	for i in range(64):
		points.append(project_art(center+Vector2.from_angle(TAU*i/64.0)*pixel_radius))
	return points


func draw_reach(grid: Vector2, radius: float, color: Color) -> void:
	if radius<=0:return
	var points:=range_outline(grid,radius)
	draw_colored_polygon(points, Color(color, 0.13))
	points.append(points[0])
	draw_polyline(points, Color(color, 0.83), 2, true)


