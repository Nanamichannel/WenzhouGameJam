extends SceneTree
## Real mouse input through the F5 entry scene, with rendered review captures.

const OUTPUT := "res://build/menu_art_review/"
const Appearance = preload("res://ui/map_appearance.gd")

var _checks := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size = Vector2i(1920, 1080)
	var main := (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	var menu: Node = await main.wait_for_animated_menu()
	await _shot("01_entrance")
	await _wait_state(menu, "IDLE")
	_check_removed_layers(menu)
	_record_geometry(menu)
	await _shot("02_idle")
	for name in ["开始游戏", "设置", "图鉴"]:
		var sprite: Sprite2D = menu._btn_sprite[name]
		await _move(_center(sprite))
		_check(menu._hover_btn == name, "Real mouse enters %s: point=%s tracked=%s hit=%s state=%s" %
			[name, _center(sprite), menu._mouse_vp, menu._hit_test(_center(sprite)), menu.debug_state()])
		await create_timer(1.1).timeout
		var hover: AnimatedSprite2D = menu._hover_for[name]
		_check(hover.visible and hover.self_modulate.a > 0.99, "Authored hover is visible: " + name)
		await _shot("03_hover_" + name)
	await _move(Vector2(1800, 40))
	await create_timer(0.2).timeout
	_check(menu._hover_btn == "", "Mouse exit clears hover")

	for attempt in range(2):
		await _click(_center(menu._btn_sprite["图鉴"]))
		_check(menu.debug_state().begins_with("SCROLL_IN"), "Guide click starts authored entrance")
		await create_timer(0.95).timeout
		_check(menu._scroll_stack._slots[0].material == menu._scroll_stack._opening_mask,
			"Opening retains the AE mask")
		await _shot("04_guide_opening_%d" % attempt)
		await _wait_state(menu, "SCROLLED")
		_check_towers_exited(menu)
		_check_removed_layers(menu)
		_check_lights(menu, 1.0, 0.0)
		await _shot("05_guide_%d" % attempt)
		var stack = menu._scroll_stack
		for index in [2, 1]:
			var expected: StringName = stack._order[index]
			await _click_scroll_edge(stack._slots[index])
			_check(stack.is_switching(), "Exposed guide edge starts page pull")
			await create_timer(0.18).timeout
			_check(stack._blend_rect.visible, "Page switch retains blend shader")
			await _shot("06_guide_switch_%d_%d" % [attempt, index])
			await create_timer(0.24).timeout
			_check(stack._order[0] == expected and not stack._blend_rect.visible,
				"Selected guide becomes front page")
			await _shot("06_guide_front_%d_%s" % [attempt, expected])
		await _click(Vector2(1800, 40), MOUSE_BUTTON_RIGHT)
		_check(menu.debug_state().begins_with("SCROLL_OUT"), "Right click starts authored close")
		await _wait_state(menu, "IDLE")
		_check_lights(menu, 0.0, 0.0)
		_check_removed_layers(menu)

	await _click(_center(menu._btn_sprite["设置"]))
	await _wait_state(menu, "SCROLLED")
	_check_towers_exited(menu)
	_check_removed_layers(menu)
	_check_lights(menu, 1.0, 0.0)
	var settings = menu._scroll_stack
	_check(settings._order == [&"settings", &"effects"] and settings._panel._options.visible,
		"Settings paper retains its controls")
	var appearance = Appearance.shared()
	var original_light: bool = appearance.light_mode
	appearance.storage_path = "user://map_menu_switch_test.cfg"
	var map_switch: CheckButton = settings._panel._map_style
	_check(root.get_visible_rect().encloses(map_switch.get_global_rect()), "Settings map switch fits the viewport")
	await _click(map_switch.get_global_rect().get_center())
	_check(appearance.light_mode != original_light, "Real mouse toggles map palette on settings page")
	await _shot("07_settings")
	await _click_scroll_edge(settings._slots[1])
	await create_timer(0.45).timeout
	_check(settings._order[0] == &"effects" and settings._panel._effects.visible,
		"Effects page retains editable content")
	var effects_switch: CheckButton = settings._panel._motion._map_style
	_check(effects_switch.button_pressed == appearance.light_mode, "Effects map switch syncs settings choice")
	await _click(effects_switch.get_global_rect().get_center())
	_check(appearance.light_mode == original_light and map_switch.button_pressed == original_light,
		"Real mouse toggles palette back from effects page")
	await _shot("08_effects")
	appearance.storage_path = Appearance.FILE
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://map_menu_switch_test.cfg"))
	await _click_scroll_edge(settings._slots[1])
	await create_timer(0.45).timeout
	_check(settings._order[0] == &"settings" and settings._panel._options.visible,
		"Settings can be pulled back to front")
	await _click(Vector2(1800, 40), MOUSE_BUTTON_RIGHT)
	await _wait_state(menu, "IDLE")
	await _click(_center(menu._btn_sprite["开始游戏"]))
	_check(menu.debug_state().begins_with("PICK") and menu._clip_name=="start_exit", "Start click deals immediately while retaining tower exit")
	await _wait_state(menu, "PICK")
	await create_timer(1.0).timeout
	_check_towers_exited(menu)
	_check_removed_layers(menu)
	_check_lights(menu, 0.0, 1.0)
	await _shot("09_initial_pick")
	var pick := menu.get_node("InitialPick")
	var back: Button = null
	for button in pick.find_children("*", "Button", true, false):
		if button.text == "返回主菜单":
			back = button
	_check(back != null, "Initial pick retains return button")
	await _click(back.get_global_transform_with_canvas() * (back.size * 0.5))
	await _wait_state(menu, "IDLE")
	_check_lights(menu, 0.0, 0.0)
	_check_removed_layers(menu)
	await _shot("10_returned")
	print("[Menu art] PASS: %d checks; real mouse hover, guide, settings, pick and return; captures in %s" % [_checks, OUTPUT])
	main.queue_free()
	await process_frame
	quit()


func _center(sprite: Sprite2D) -> Vector2:
	return sprite.get_global_transform_with_canvas() * sprite.get_rect().get_center()


func _move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	root.push_input(event, true)
	await process_frame
	await process_frame


func _click(point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	await _move(point)
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = true
	root.push_input(event, true)
	await process_frame
	event = event.duplicate() as InputEventMouseButton
	event.pressed = false
	root.push_input(event, true)
	await process_frame


func _click_scroll_edge(sprite: Sprite2D) -> void:
	await _click(sprite.get_global_transform_with_canvas() * (sprite.offset + Vector2(164, 349)))


func _wait_state(menu: Node, expected: String) -> void:
	for attempt in range(360):
		if menu.debug_state().begins_with(expected):
			return
		await create_timer(1.0 / 60.0).timeout
	_check(false, "Timed out waiting for %s: %s" % [expected, menu.debug_state()])


func _check_removed_layers(menu: Node) -> void:
	_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "Pattern background is absent")
	_check(menu.find_child("星空闪烁", true, false) == null, "Star sequence is absent")
	_check(menu.find_child("月光", true, false) == null, "Moonlight is absent")
	_check(menu.find_child("全界面柔光", true, false) == null, "Moonlight wash is absent")


func _check_towers_exited(menu: Node) -> void:
	for name in ["T1", "T2", "T3"]:
		var tower: Sprite2D = menu.get_node("背景/2D后层/Sprites2D后/" + name)
		var rect := tower.get_rect()
		var transform := tower.get_global_transform_with_canvas()
		var bounds := Rect2(transform * rect.position, Vector2.ZERO)
		for corner in [rect.end, rect.position + Vector2(rect.size.x, 0), rect.position + Vector2(0, rect.size.y)]:
			bounds = bounds.expand(transform * corner)
		_check(not bounds.intersects(root.get_visible_rect()) or tower.self_modulate.a < 0.01,
			"Authored tower exits viewport: " + name)


func _check_lights(menu: Node, lantern: float, red: float) -> void:
	var lights := menu.get_node("开始页面氛围/页面灯光")
	_check(is_equal_approx(float(lights.get_node("顶灯").material.get_shader_parameter("entrance")), lantern),
		"Scroll lantern follows page")
	_check(is_equal_approx(float(lights.get_node("选卡红光").material.get_shader_parameter("entrance")), red),
		"Pick red fill follows page")


func _record_geometry(menu: Node) -> void:
	var items := {}
	for name in ["T1", "T2", "T3", "标题", "开始游戏", "设置", "图鉴", "背景填充"]:
		var sprite: Sprite2D = menu.get_node("背景/2D后层/Sprites2D后/" + name)
		items[name] = {"texture": sprite.texture.resource_path, "size": str(sprite.texture.get_size()),
			"position": str(sprite.position), "scale": str(sprite.scale), "offset": str(sprite.offset),
			"centered": sprite.centered, "z_index": sprite.z_index}
	var file := FileAccess.open(OUTPUT + "component_geometry.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(items, "\t", false))


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUTPUT + name + ".png")


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error("[Menu art] FAIL: " + message)
		quit(1)
		assert(condition, message)
	_checks += 1
