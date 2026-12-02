extends RefCounted

## Local platform footprints in the original 1192x669 map image. Each vertical
## arm is divided evenly on its own; the horizontal foot has its own divisions.
## These polygons deliberately do not share the neighboring road's row seams.
const LEFT_FACING_CELLS := [
	Vector2i(5,2),Vector2i(5,3),Vector2i(5,4),Vector2i(5,5),Vector2i(5,6),
	Vector2i(9,4),Vector2i(9,5),Vector2i(9,6),
]
const REGIONS := [
	{
		"cell": Vector2i(5, 2), "rows": 5, "foot_cells": 2,
		"top_left": Vector2(479, 120), "top_right": Vector2(554, 120),
		"bottom_left": Vector2(482, 386), "bottom_right": Vector2(554, 386),
		"foot_right_top": Vector2(678, 332.8), "foot_right_bottom": Vector2(678, 386),
	},
	{
		"cell": Vector2i(9, 4), "rows": 4, "foot_cells": 2,
		"top_left": Vector2(756, 209), "top_right": Vector2(833, 209),
		"bottom_left": Vector2(767, 448), "bottom_right": Vector2(841, 448),
		"foot_right_top": Vector2(990, 388.25), "foot_right_bottom": Vector2(990, 448),
	},
]
const SOURCE_SCALE := 720.0 / 669.0
const SOURCE_CROP := (1192.0 * SOURCE_SCALE - 1280.0) / 2.0
static var _polygons := {}
static var _centers := {}


static func polygon(cell: Vector2i) -> PackedVector2Array:
	_build()
	return _polygons.get(cell, PackedVector2Array())


static func center(cell: Vector2i, fallback: Vector2) -> Vector2:
	_build()
	return _centers.get(cell, fallback)


static func _art(point: Vector2) -> Vector2:
	return point * SOURCE_SCALE - Vector2(SOURCE_CROP, 0)


static func _add(cell: Vector2i, points: Array) -> void:
	var shape := PackedVector2Array()
	var midpoint := Vector2.ZERO
	for point in points:
		var mapped := _art(point)
		shape.append(mapped)
		midpoint += mapped
	_polygons[cell] = shape
	_centers[cell] = midpoint / points.size()


static func _build() -> void:
	if not _polygons.is_empty(): return
	for region in REGIONS:
		var first: Vector2i = region.cell
		var rows: int = region.rows
		var top_left: Vector2 = region.top_left
		var top_right: Vector2 = region.top_right
		var bottom_left: Vector2 = region.bottom_left
		var bottom_right: Vector2 = region.bottom_right
		for row in rows:
			var begin := float(row) / rows
			var end := float(row + 1) / rows
			_add(first + Vector2i(0, row), [
				top_left.lerp(bottom_left, begin), top_right.lerp(bottom_right, begin),
				top_right.lerp(bottom_right, end), top_left.lerp(bottom_left, end)])
		var foot_top := top_right.lerp(bottom_right, float(rows - 1) / rows)
		for column in int(region.foot_cells):
			var begin := float(column) / int(region.foot_cells)
			var end := float(column + 1) / int(region.foot_cells)
			_add(first + Vector2i(column + 1, rows - 1), [
				foot_top.lerp(region.foot_right_top, begin), foot_top.lerp(region.foot_right_top, end),
				bottom_right.lerp(region.foot_right_bottom, end), bottom_right.lerp(region.foot_right_bottom, begin)])
