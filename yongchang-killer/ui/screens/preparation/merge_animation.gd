extends Control

const CardFace = preload("res://ui/card_face.gd")

func play(materials: Array, definition, hand: Control, uid: int) -> void:
	set_meta("responsive_ui_scaled", true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 50
	var center := Vector2(size.x * 0.5, size.y - 320)
	var extent := CardFace.CARD_SIZE
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var cards: Array[Control] = []
	var gather := create_tween().set_parallel(true)
	for index in materials.size():
		var material: Dictionary = materials[index]
		var card := CardFace.make_button(material.definition.id, material.definition.quality_id, extent, true)
		CardFace.set_text(card, material.definition.name, "一星" if material.star == 1 else "二星", "")
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.position = inverse * material.point - extent * 0.5
		card.pivot_offset = extent * 0.5
		add_child(card)
		cards.append(card)
		var offset := (index - (materials.size() - 1) * 0.5) * 52.0
		gather.tween_property(card, "position", center - extent * 0.5 + Vector2(offset, 0), 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await gather.finished
	var converge := create_tween().set_parallel(true)
	for card in cards:
		converge.tween_property(card, "position", center - extent * 0.5, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await converge.finished
	var flash_material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; uniform vec4 flash_color : source_color = vec4(1.0); uniform float amount = 0.0; void fragment(){ vec4 c = texture(TEXTURE, UV) * COLOR; COLOR = vec4(mix(c.rgb, flash_color.rgb, amount), c.a); }"
	flash_material.shader = shader
	for card in cards:
		card.get_child(0).material = flash_material
	var flash := create_tween()
	flash.tween_callback(func(): flash_material.set_shader_parameter("flash_color", Color("#ffc84a")))
	# 金光直接推入白光，保持连续亮度，不在两次闪光之间停顿。
	flash.tween_method(func(value: float): flash_material.set_shader_parameter("amount", value), 0.0, 1.0, 0.14)
	flash.tween_method(func(value: Color): flash_material.set_shader_parameter("flash_color", value), Color("#ffc84a"), Color.WHITE, 0.12)
	await flash.finished
	for card in cards:
		card.queue_free()
	var result := CardFace.make_button(definition.id, definition.quality_id, extent, true)
	CardFace.set_text(result, definition.name, "二星", "")
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.position = center - extent * 0.5
	result.get_child(0).material = flash_material
	add_child(result)
	var target: Control = hand.button_for(uid)
	var destination := Vector2(size.x * 0.5, size.y + 40) - extent * 0.5
	if target != null:
		destination = inverse * (target.get_global_transform_with_canvas() * (extent * 0.5)) - extent * 0.5
	var tuck := create_tween()
	tuck.tween_property(result, "position", destination, 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# 成品恢复颜色与飞回手牌重叠进行。
	tuck.parallel().tween_method(func(value: float): flash_material.set_shader_parameter("amount", value), 1.0, 0.0, 0.20)
	if target != null:
		result.pivot_offset = target.pivot_offset
		tuck.parallel().tween_property(result, "rotation", target.rotation, 0.38).set_trans(Tween.TRANS_SINE)
	await tuck.finished
