class_name BattleRoute
extends RefCounted

## 折线路径：按累计距离取点，供敌人按移速推进。

var id: StringName
var points: PackedVector2Array = PackedVector2Array()
var length: float = 0.0

var _cumulative: PackedFloat32Array = PackedFloat32Array()


func _init(route_id: StringName = &"", route_points: PackedVector2Array = PackedVector2Array()) -> void:
	id = route_id
	points = route_points
	_rebuild()


func _rebuild() -> void:
	_cumulative = PackedFloat32Array()
	length = 0.0
	if points.is_empty():
		return
	_cumulative.append(0.0)
	for index in range(1, points.size()):
		length += points[index - 1].distance_to(points[index])
		_cumulative.append(length)


func position_at(distance: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1:
		return points[0]
	var clamped := clampf(distance, 0.0, length)
	for index in range(1, points.size()):
		if clamped <= _cumulative[index]:
			var segment := _cumulative[index] - _cumulative[index - 1]
			if segment <= 0.0001:
				return points[index]
			var t := (clamped - _cumulative[index - 1]) / segment
			return points[index - 1].lerp(points[index], t)
	return points[points.size() - 1]


func is_finished(distance: float) -> bool:
	return distance >= length
