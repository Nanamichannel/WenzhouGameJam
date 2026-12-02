extends SceneTree
## Render the same entry scene as F5, including its asynchronous menu load.

func _init() -> void:
	_capture.call_deferred()


func _capture() -> void:
	root.size = Vector2i(1920, 1080)
	var main := (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	var menu: Node = await main.wait_for_animated_menu()
	await create_timer(2.5).timeout
	var atmosphere := menu.get_node("开始页面氛围")
	assert(not atmosphere.has_node("月光"), "Menu moonlight must be removed")
	assert(not menu.has_node("背景/2D后层/Sprites2D后/星空闪烁"), "Star sequence must be removed")
	assert(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "Pattern must never be instantiated")
	var lantern := atmosphere.get_node("页面灯光/顶灯") as ColorRect
	var red := atmosphere.get_node("页面灯光/选卡红光") as ColorRect
	assert(lantern.size == root.get_visible_rect().size and red.size == lantern.size)
	assert(_strength(lantern) == 0.0 and _strength(red) == 0.0, "Menu has no page lights")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/menu_f5_idle.png")
	print("[F5] Menu has no stars, pattern, or moonlight; screenshot saved")
	menu.debug_click_guide()
	await create_timer(2.1).timeout
	assert(_strength(lantern) == 1.0 and _strength(red) == 0.0)
	await _shot("res://build/menu_f5_orange.png")
	menu.debug_right_click()
	await create_timer(3.2).timeout
	assert(_strength(lantern) == 0.0 and _strength(red) == 0.0)
	menu._start_pick_transition()
	await create_timer(2.0).timeout
	assert(_strength(lantern) == 0.0 and _strength(red) == 1.0)
	await _shot("res://build/menu_f5_pick_red.png")
	print("[F5] Preserved scroll lantern and pick red fill; page lighting transitions passed")
	quit()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _strength(light: ColorRect) -> float:
	return float(light.material.get_shader_parameter("entrance"))
