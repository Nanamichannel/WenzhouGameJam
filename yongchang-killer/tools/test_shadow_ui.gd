extends SceneTree

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var hud := preload("res://ui/map_hud.gd").new()
	root.add_child(hud)
	var controls: Array = hud._pictures.values() + hud._buttons.values()
	controls.append(hud.pact_box().get_child(0))
	var count := 0
	for control in controls:
		var texture: Texture2D = control.texture_normal if control is TextureButton else control.texture
		if not texture.resource_path.ends_with(" 拷贝.png"):
			continue
		var original := load(texture.resource_path.replace(" 拷贝.png", ".png")) as Texture2D
		var expected := texture.get_size() if texture.resource_path.contains("顶部_血量") else original.get_size()
		assert(control.size.is_equal_approx(expected * hud.SCALE), "Component size changed")
		count += 1
	assert(count == 10)
	assert(hud._pictures[&"hp"].position.is_equal_approx((Vector2(82,39.5) - Vector2(118,61) * 0.5) * hud.SCALE))
	assert(hud._buttons[&"deck"].position.is_equal_approx((Vector2(1143,40) - Vector2(114,60) * 0.5) * hud.SCALE))
	assert(hud.pact_box().position.is_equal_approx((Vector2(662.5,38.5) - Vector2(827,63) * 0.5) * hud.SCALE))
	hud.queue_free()
	await process_frame
	print("PASS: 10 shadow texture replacements, original component sizes and positions retained")
	quit()