extends RefCounted

## Shared motion for real hand cards and the comparison preview.
enum Style { BREEZE, ARC, FLICK }
const DEFAULT_STYLE := Style.BREEZE
const DEFAULT_SPEED := 1.18
const NAMES := ["顺风发牌", "弧线翻入", "掠过回弹"]
const FLIGHT := [0.68, 0.86, 0.76]
const STAGGER := [0.10, 0.12, 0.105]
const SETTLE := [0.18, 0.20, 0.24]
const DISPLAY := 0.28
const LOWER := 0.34


static func deal_duration(style: int, count: int) -> float:
	if count <= 0:
		return 0.0
	return (count - 1) * STAGGER[style] + FLIGHT[style] + SETTLE[style]


static func duration(style: int, count: int) -> float:
	return deal_duration(style, count) + DISPLAY + LOWER if count > 0 else 0.0


## Positions describe the card's pivot, not its top-left corner.
static func sample(style: int, index: int, count: int, seconds: float,
		start: Vector2, landing: Vector2, extent: Vector2, final_rotation: float) -> Dictionary:
	var local_time: float = seconds - index * STAGGER[style]
	var visible: bool = local_time >= 0.0
	var amount := clampf(local_time / FLIGHT[style], 0.0, 1.0)
	var travel := 1.0 - pow(1.0 - amount, 2.4)
	var finish := landing
	var overshoot := Vector2(extent.x * 0.14, -extent.y * 0.025)
	if style == Style.FLICK:
		overshoot = Vector2(extent.x * 0.36, -extent.y * 0.12)
	finish += overshoot
	var handle_a := start + Vector2((landing.x - start.x) * 0.36, -extent.y * 0.22)
	var handle_b := finish + Vector2(-extent.x * 0.85, -extent.y * 0.14)
	var start_angle := deg_to_rad(-28.0)
	if style == Style.ARC:
		handle_a = start + Vector2((landing.x - start.x) * 0.30, -extent.y * 1.25)
		handle_b = finish + Vector2(-extent.x * 0.55, -extent.y * 0.78)
		start_angle = deg_to_rad(-68.0)
	elif style == Style.FLICK:
		handle_a = start + Vector2((landing.x - start.x) * 0.54, extent.y * 0.12)
		handle_b = finish + Vector2(-extent.x * 0.45, -extent.y * 0.58)
		start_angle = deg_to_rad(-42.0)
	var pivot := _bezier(start, handle_a, handle_b, finish, travel)
	var angle := lerp_angle(start_angle, final_rotation, _smooth(amount))
	if style == Style.ARC:
		angle += deg_to_rad(35.0) * sin(amount * PI)
	elif style == Style.FLICK:
		angle += deg_to_rad(12.0) * sin(amount * PI)
	var zoom := lerpf(0.94, 1.0, _smooth(amount))
	if local_time > FLIGHT[style]:
		var settle := _smooth((local_time - FLIGHT[style]) / SETTLE[style])
		pivot = finish.lerp(landing, settle)
		angle = final_rotation
		zoom = 1.0
	# All cards reach the hover height before the complete fan lowers together.
	var lower_at: float = deal_duration(style, count) + DISPLAY
	var lowering := _smooth((seconds - lower_at) / LOWER)
	return {"pivot": pivot, "rotation": angle, "scale": Vector2.ONE * zoom,
		"alpha": 1.0, "visible": visible, "lowering": lowering}


static func _smooth(amount: float) -> float:
	var value := clampf(amount, 0.0, 1.0)
	return value * value * (3.0 - 2.0 * value)


static func _bezier(a: Vector2, b: Vector2, c: Vector2, d: Vector2, amount: float) -> Vector2:
	var inverse := 1.0 - amount
	return a * inverse * inverse * inverse + b * 3.0 * inverse * inverse * amount \
		+ c * 3.0 * inverse * amount * amount + d * amount * amount * amount
