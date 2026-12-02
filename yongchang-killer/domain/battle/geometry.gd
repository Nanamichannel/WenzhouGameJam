class_name BattleGeometry
extends RefCounted

## 格子与坐标的唯一换算入口。格子边长是演示值，M1 不依赖最终美术尺寸。

const CELL_SIZE := 56.0
const MapCoordinates=preload("res://domain/battle/map_coordinates.gd")
## 阻挡接触半径（格）。敌人与友方中心距离小于它即认为接触。
const CONTACT_CELLS := 0.62
const CROSS_OFFSETS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const RING_OFFSETS := [
	Vector2i(-1, -1), Vector2i.UP, Vector2i(1, -1), Vector2i.LEFT,
	Vector2i.RIGHT, Vector2i(-1, 1), Vector2i.DOWN, Vector2i(1, 1),
]
const ENEMY_TERRAIN := ["D", "R", "B"]


static func range_offsets(pattern: StringName) -> Array:
	match pattern:
		&"cross":
			return CROSS_OFFSETS
		&"ring":
			return RING_OFFSETS
		_:
			return []


static func cell_mark(map: Dictionary, cell: Vector2i) -> String:
	var rows = map.get("cells", [])
	if not rows is Array or cell.y < 0 or cell.y >= rows.size():
		return ""
	var row := str(rows[cell.y])
	return row.substr(cell.x, 1) if cell.x >= 0 and cell.x < row.length() else ""


static func valid_deployment_override(value) -> bool:
	if not value is Dictionary:
		return false
	var block = value.get("block", 0)
	return value.get("terrain", "any") in ["any", "ground", "high"] and (
		(block is int or block is float) and block >= 0 and block == floorf(block)
	) and value.get("blockAdjacentFromHigh", false) is bool


static func deployment_block(block: int, overrides: Dictionary) -> int:
	return int(overrides.get("block", block))


static func deployment_terrain(declared: StringName, block: int, skill: Dictionary, overrides: Dictionary = {}) -> StringName:
	if overrides.has("terrain"):
		return StringName(overrides.terrain)
	if deployment_block(block, overrides) > 0 or int(skill.get("blockBonus", 0)) > 0:
		return &"ground"
	return declared


static func can_deploy(map: Dictionary, cell: Vector2i, terrain: StringName) -> bool:
	var mark := cell_mark(map, cell)
	match terrain:
		&"ground": return mark == "D"
		&"high": return mark == "G"
		&"any": return mark == "D" or mark == "G"
		_: return false


static func route_cells(route: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var path = route.get("pathXY", [])
	if path is Array:
		for point in path:
			if point is Dictionary:
				cells.append(Vector2i(int(point.get("x", 0)), int(point.get("y", 0))))
	return cells


static func route_terrain_errors(map: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var routes = map.get("routes", [])
	if not routes is Array:
		return errors
	for route in routes:
		if not route is Dictionary:
			continue
		var points := route_cells(route)
		var outside := points.filter(func(point): return cell_mark(map, point).is_empty())
		if not outside.is_empty():
			errors.append("路线 %s 经过棋盘外的格子 %s" % [str(route.get("id", "")), str(outside[0])])
			continue
		for index in range(points.size()):
			var start := points[maxi(0, index - 1)]
			for cell in _segment_cells(start, points[index]):
				var mark := cell_mark(map, cell)
				if mark in ENEMY_TERRAIN:
					continue
				var terrain := "高台 G" if mark == "G" else "不可通行格"
				errors.append("路线 %s 经过%s (%d,%d)" % [str(route.get("id", "")), terrain, cell.x, cell.y])
				break
	return errors


static func _segment_cells(start: Vector2i, finish: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [start]
	var delta := finish - start
	var span := delta.abs()
	var direction := Vector2i(signi(delta.x), signi(delta.y))
	var crossed := Vector2i.ZERO
	var cell := start
	while cell != finish:
		# 两侧比较的是路线到达下一条格线的距离，去掉共同分母后可用整数比较。
		var x_crossing := (2 * crossed.x + 1) * span.y
		var y_crossing := (2 * crossed.y + 1) * span.x
		if x_crossing == y_crossing:
			cells.append(cell + Vector2i(direction.x, 0))
			cells.append(cell + Vector2i(0, direction.y))
			cell += direction
			crossed += Vector2i.ONE
		elif x_crossing < y_crossing:
			cell.x += direction.x
			crossed.x += 1
		else:
			cell.y += direction.y
			crossed.y += 1
		cells.append(cell)
	return cells


static func behind_offset(cell: Vector2i, rows: Array) -> Vector2i:
	var area := [0, 0, 0, 0]
	for y in range(rows.size()):
		var row := str(rows[y])
		for x in range(row.length()):
			if row[x] != "B":
				continue
			var delta := Vector2i(x, y) - cell
			if delta == Vector2i.ZERO:
				continue
			# A diagonal through a base tile center divides that tile into two equal areas.
			var horizontal := 1 if delta.x > 0 else 3
			var vertical := 2 if delta.y > 0 else 0
			if absi(delta.x) >= absi(delta.y):
				area[horizontal] += 1 if absi(delta.x) == absi(delta.y) else 2
			if absi(delta.y) >= absi(delta.x):
				area[vertical] += 1 if absi(delta.x) == absi(delta.y) else 2
	var largest: int = area.max()
	if largest == 0 or area.count(largest) != 1:
		return Vector2i.ZERO
	return CROSS_OFFSETS[area.find(largest)]


static func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2((float(cell.x) + 0.5) * CELL_SIZE, (float(cell.y) + 0.5) * CELL_SIZE)


static func world_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL_SIZE)), int(floor(pos.y / CELL_SIZE)))


static func map_distance(a: Vector2,b: Vector2,map: Dictionary={}) -> float:
	if map.get("layout","")!="fort":return a.distance_to(b)
	return MapCoordinates.world_to_art(a,map).distance_to(MapCoordinates.world_to_art(b,map))


static func cells_between(a: Vector2, b: Vector2,map: Dictionary={}) -> float:
	return map_distance(a,b,map) / CELL_SIZE


static func in_cells(a: Vector2, b: Vector2, cells: float,map: Dictionary={}) -> bool:
	return map_distance(a,b,map) <= cells * CELL_SIZE
