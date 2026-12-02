extends RefCounted

const FILE := "user://preparation_motion.cfg"
const PACKAGED_DEFAULTS := "res://content/tuning/preparation_motion.cfg"
const SKILL_EFFECT_KEYS := [&"projectile_scale", &"projectile_speed", &"melee_scale", &"melee_speed"]
const ROWS := [
	[&"projectile_scale", "飞行物 · 特效大小", 180.0, 50.0, 400.0, 5.0, " %"],
	[&"projectile_speed", "飞行物 · 飞行速度", 180.0, 25.0, 400.0, 5.0, " %"],
	[&"melee_scale", "近战技能 · 特效大小", 160.0, 50.0, 400.0, 5.0, " %"],
	[&"melee_speed", "近战技能 · 播放速度", 100.0, 25.0, 400.0, 5.0, " %"],
	[&"idle_exposure", "默认 · 露牌高度", 236.0, 55.0, 282.0, 1.0, " px"],
	[&"hover_exposure", "悬停 · 露牌高度", 264.0, 190.0, 282.0, 1.0, " px"],
	[&"aim_exposure", "瞄准 · 选中牌高度", 212.0, 140.0, 282.0, 1.0, " px"],
	[&"aim_others_exposure", "瞄准 · 其余牌高度", 40.0, 18.0, 100.0, 1.0, " px"],
	[&"aim_opacity", "瞄准 · 卡面不透明度", 20.0, 5.0, 65.0, 1.0, " %"],
	[&"hand_time", "手牌 · 缓动时间", 0.32, 0.12, 0.85, 0.01, " s"],
	[&"map_tilt", "地图 · 上倾透视角", 7.0, 0.0, 16.0, 0.25, "°"],
	[&"map_yaw", "地图 · 向右透视角", 5.0, -16.0, 16.0, 0.25, "°"],
	[&"map_zoom", "地图 · 瞄准缩放", 100.0, 70.0, 140.0, 1.0, " %"],
	[&"map_lift", "地图 · 上移距离", 116.0, 0.0, 220.0, 1.0, " px"],
	[&"ui_follow", "界面 · 跟随地图", 12.0, 0.0, 35.0, 1.0, " %"],
	[&"map_time", "地图与界面 · 缓动时间", 0.42, 0.12, 1.0, 0.01, " s"],
	[&"ui_breathe", "界面 · 呼吸幅度", 3.0, 0.0, 14.0, 0.5, " px"],
	[&"ui_breathe_time", "界面 · 呼吸周期", 3.4, 1.2, 8.0, 0.1, " s"],
	[&"aim_shake", "选牌 · 视角抖动", 0.0, 0.0, 18.0, 0.5, " px"],
	[&"line_opacity", "选牌 · 速度线强度", 0.0, 0.0, 100.0, 1.0, " %"],
	[&"accent_time", "选牌 · 抖动周期", 0.34, 0.12, 0.60, 0.01, " s"],
]


static func defaults() -> Dictionary:
	var values := {}
	for row in ROWS:
		values[row[0]] = row[2]
	return values


static func load_saved(path: String = FILE) -> Dictionary:
	var values := defaults()
	if path == FILE:
		_overlay_config(values, PACKAGED_DEFAULTS)
	_overlay_config(values, path)
	return values


static func _overlay_config(values: Dictionary, path: String) -> void:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for row in ROWS:
		var value = config.get_value("motion", row[0], values[row[0]])
		if (value is float or value is int) and is_finite(float(value)):
			values[row[0]] = clampf(float(value), row[3], row[4])


static func save(values: Dictionary, path: String = FILE) -> Error:
	var config := ConfigFile.new()
	for row in ROWS:
		config.set_value("motion", row[0], values[row[0]])
	return config.save(path)


static func projection(pitch: float, yaw: float, zoom: float, lift: float, half_height: float) -> MapPerspective:
	var angles := Vector2(deg_to_rad(yaw), deg_to_rad(pitch))
	var pose := MapPerspective.new()
	pose.depth = Vector2(sin(angles.x), sin(angles.y)) * 0.57
	pose.stretch = Vector2(cos(angles.x), cos(angles.y)) * zoom
	pose.lift = lift / maxf(half_height, 1.0)
	return pose


class MapPerspective:
	var depth := Vector2.ZERO
	var stretch := Vector2.ONE
	var lift := 0.0
	var shake := Vector2.ZERO

	func project(point: Vector2, center: Vector2, half_extent: Vector2) -> Vector2:
		var offset := (point - center) / half_extent
		var distance := 1.0 - depth.dot(offset)
		return center + (offset * stretch / distance - Vector2(0.0, lift) + shake) * half_extent

	func unproject(point: Vector2, center: Vector2, half_extent: Vector2) -> Vector2:
		var offset := ((point - center) / half_extent + Vector2(0.0, lift) - shake) / stretch
		return center + offset / (1.0 + depth.dot(offset)) * half_extent
