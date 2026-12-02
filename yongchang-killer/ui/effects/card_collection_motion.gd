extends RefCounted

## Shared poses for the playable comparison and the real card-collection effect.
enum Style { FLOW, FLUTTER, STACK }

const NAMES := ["弧线接力", "轻弹翻飞", "合拢甩收"]
const TEMPO_NAMES := ["原版", "轻舒", "从容", "留白"]
const DEFAULT_TEMPO := 1
# Spread, display, per-card stagger, flight. Tempo zero preserves the current game.
const FLUTTER_TIMINGS := [
	Vector4(0.28, 0.0, 0.075, 0.69),
	Vector4(0.34, 0.22, 0.085, 0.34),
	Vector4(0.38, 0.40, 0.095, 0.78),
	Vector4(0.42, 0.60, 0.11, 0.82),
]


static func duration(style: int, tempo: int = 0) -> float:
	if style == Style.FLUTTER:
		var timing: Vector4 = FLUTTER_TIMINGS[clampi(tempo, 0, FLUTTER_TIMINGS.size() - 1)]
		return timing.x + timing.y + 2.0 * timing.z + timing.w
	return [0.98, 1.12, 1.06][clampi(style, 0, 2)]


static func sample(style: int, index: int, seconds: float, origin: Vector2,
		extent: Vector2, original_scale: Vector2, original_rotation: float,
		destination: Vector2, tempo: int = 0) -> Dictionary:
	var side := float(index - 1)
	var local_size := extent * original_scale.abs()
	var timing: Vector4 = FLUTTER_TIMINGS[clampi(tempo, 0, FLUTTER_TIMINGS.size() - 1)]
	var spread_time := timing.x if style == Style.FLUTTER else 0.24
	var fan := Vector2(side * local_size.x * (0.58 if style == Style.FLUTTER else 0.48),
		-local_size.y * (0.10 + absf(side) * 0.035)).rotated(original_rotation)
	var fan_angle := original_rotation + deg_to_rad(side * (17.0 if style == Style.FLUTTER else 11.0))
	var center := origin
	var rotation := original_rotation
	var scale := original_scale
	var alpha := 1.0
	if seconds <= spread_time:
		var amount := clampf(seconds / spread_time, 0.0, 1.0)
		var spread := _back_out(amount, 0.85 if style == Style.FLUTTER else 0.5)
		center += fan * spread
		rotation = lerpf(original_rotation, fan_angle, spread)
		# A small breath in the card, rather than a rigid three-way translation.
		var pop := sin(amount * PI) * (0.055 if style == Style.FLUTTER else 0.025)
		scale *= Vector2(1.0 - pop * 0.4, 1.0 + pop)
	elif style == Style.STACK:
		var gather_time := 0.23
		var stack_center := origin + Vector2(-local_size.x * 0.11, local_size.y * 0.065)
		var stack_offset := Vector2(side * local_size.x * 0.045, -side * local_size.y * 0.035)
		var stack_angle := original_rotation + deg_to_rad(-13.0 + side * 2.0)
		if seconds < spread_time + gather_time:
			var amount := _smooth((seconds - spread_time) / gather_time)
			center = (origin + fan).lerp(stack_center + stack_offset, amount)
			rotation = lerp_angle(fan_angle, stack_angle, amount)
		else:
			var launch := spread_time + gather_time + float(2 - index) * 0.018
			var amount := clampf((seconds - launch) / 0.53, 0.0, 1.0)
			var travel := amount * amount
			var start := stack_center + stack_offset
			var handle_a := start + Vector2(local_size.x * 0.18, -local_size.y * 0.82)
			var handle_b := destination + Vector2(-local_size.x * 0.6, local_size.y * 0.16)
			center = _bezier(start, handle_a, handle_b, destination, travel)
			rotation = stack_angle + deg_to_rad(48.0) * _smooth(amount)
			scale *= 1.0 - 0.79 * _smooth_range(0.2, 1.0, amount)
			alpha = 1.0 - _smooth_range(0.84, 1.0, amount)
	else:
		var stagger := float(2 - index) * (timing.z if style == Style.FLUTTER else 0.055)
		var flight_time := timing.w if style == Style.FLUTTER else 0.62
		var hold_time := timing.y if style == Style.FLUTTER else 0.0
		var amount := clampf((seconds - spread_time - hold_time - stagger) / flight_time, 0.0, 1.0)
		var travel := amount * amount * (2.0 - amount)
		var start := origin + fan
		var handle_a := start + Vector2(-local_size.x * (0.38 if style == Style.FLUTTER else 0.18),
			-local_size.y * (1.15 if style == Style.FLUTTER else 0.72))
		var handle_b := destination + Vector2(-local_size.x * (1.45 if style == Style.FLUTTER else 1.0),
			local_size.y * side * 0.12)
		center = _bezier(start, handle_a, handle_b, destination, travel)
		var tangent := _bezier_tangent(start, handle_a, handle_b, destination, travel)
		var bank := clampf(tangent.angle() + PI * 0.5, -0.85, 0.85)
		rotation = lerp_angle(fan_angle, bank, _smooth_range(0.0, 0.65, amount))
		if style == Style.FLUTTER:
			# A single wrist-like flourish; no periodic wobble or position oscillation.
			rotation += deg_to_rad(26.0) * sin(amount * PI) * (0.7 + absf(side) * 0.3)
			scale.x *= 1.0 - 0.30 * sin(amount * PI)
		scale *= 1.0 - 0.79 * _smooth_range(0.22, 1.0, amount)
		alpha = 1.0 - _smooth_range(0.84, 1.0, amount)
	return {"center": center, "scale": scale, "rotation": rotation, "alpha": alpha}


static func apply(cards: Array[Control], style: int, seconds: float, origin: Vector2,
		extent: Vector2, original_scale: Vector2, original_rotation: float,
		destination: Vector2, tempo: int = 0) -> void:
	for index in cards.size():
		var pose := sample(style, index, seconds, origin, extent, original_scale, original_rotation, destination, tempo)
		cards[index].position = pose.center - extent * 0.5
		cards[index].scale = pose.scale
		cards[index].rotation = pose.rotation
		cards[index].modulate.a = pose.alpha


static func _smooth(amount: float) -> float:
	var value := clampf(amount, 0.0, 1.0)
	return value * value * (3.0 - 2.0 * value)


static func _smooth_range(from: float, to: float, value: float) -> float:
	return _smooth((value - from) / (to - from))


static func _back_out(amount: float, strength: float) -> float:
	var value := amount - 1.0
	return 1.0 + (strength + 1.0) * value * value * value + strength * value * value


static func _bezier(a: Vector2, b: Vector2, c: Vector2, d: Vector2, amount: float) -> Vector2:
	var inverse := 1.0 - amount
	return inverse * inverse * inverse * a + 3.0 * inverse * inverse * amount * b \
		+ 3.0 * inverse * amount * amount * c + amount * amount * amount * d


static func _bezier_tangent(a: Vector2, b: Vector2, c: Vector2, d: Vector2, amount: float) -> Vector2:
	var inverse := 1.0 - amount
	return 3.0 * inverse * inverse * (b - a) + 6.0 * inverse * amount * (c - b) \
		+ 3.0 * amount * amount * (d - c)
