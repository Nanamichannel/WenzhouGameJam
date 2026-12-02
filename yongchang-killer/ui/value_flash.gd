extends RefCounted


static func play(owner: Node, controls: Array, tint: Color = Color(1.0, 0.66, 0.63, 0.62), pulses: int = 1) -> Tween:
	for control in controls:
		control.modulate = Color.WHITE
	var apply := func(value: float) -> void:
		for control in controls:
			if is_instance_valid(control):
				control.modulate = Color.WHITE.lerp(tint, value)
	var tween := owner.create_tween()
	for pulse in pulses:
		tween.tween_method(apply, 0.0, 1.0, 0.1)
		tween.tween_method(apply, 1.0, 0.0, 0.24)
	return tween
