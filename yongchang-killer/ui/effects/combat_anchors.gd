extends RefCounted

static var _data: Dictionary = {}

static func center(group: String, frame := 0, texture: Texture2D = null) -> Vector2:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/combat/anchors.json"))
	var point: Array = [0.5, 0.5]
	if group == "portraits" and texture != null:
		point = _data.portraits.get(texture.resource_path.get_file().get_basename(), point)
	elif _data.has(group) and frame < _data[group].size():
		point = _data[group][frame]
	return Vector2(point[0], point[1])
