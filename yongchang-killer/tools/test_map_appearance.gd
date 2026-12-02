extends SceneTree

const Appearance = preload("res://ui/map_appearance.gd")
const Settings = preload("res://ui/menu_settings_panel.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const RunService = preload("res://domain/run/run_service.gd")
const TEST_FILE := "user://map_appearance_test.cfg"
const OUTPUT := "res://build/map_appearance_review/"
var _checks := 0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	create_timer(55).timeout.connect(func(): quit(1))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size = Vector2i(1920, 1080)
	var state = Appearance.shared()
	var original: bool = state.light_mode
	state.storage_path = TEST_FILE
	state.set_light_mode(true, false)
	var settings := Settings.new()
	root.add_child(settings)
	settings.open()
	check(settings._map_style.button_pressed and settings._motion._map_style.button_pressed,
		"设置与特效页面初始同步为浅色，金卡没有切换开关")
	settings._map_style.button_pressed = false
	check(not settings._motion._map_style.button_pressed and not Appearance.load_saved(TEST_FILE),
		"设置切换深色，特效页同步，磁盘读取保持深色")
	settings._motion._map_style.button_pressed = true
	check(settings._map_style.button_pressed and Appearance.load_saved(TEST_FILE),
		"特效页切换浅色，设置页同步，磁盘读取保持浅色")
	check(Appearance.save(true, TEST_FILE) == OK, "独立配置保存成功")
	var config := ConfigFile.new()
	config.set_value("map", "light_mode", "invalid")
	config.save(TEST_FILE)
	check(Appearance.load_saved(TEST_FILE), "非法设置回退浅色")
	state.set_light_mode(true)
	settings.queue_free()
	await process_frame
	var app := root.get_node("App")
	var run := RunService.new()
	check(run.setup_demo(app.content), "建立有效准备阶段")
	run.add_card_to_hand(&"B04")
	app.current_run = run
	for scene_path in ["res://ui/screens/preparation/preparation_sandbox.tscn",
		"res://ui/screens/battle/battle_sandbox.tscn"]:
		change_scene_to_file(scene_path)
		await scene_changed
		var screen = current_scene
		screen.set_process(false)
		if screen.get("clock") != null:
			screen.clock.paused = true
		await process_frame
		var backdrop: TextureRect = screen._map_backdrop
		var material := backdrop.material
		var bounds := backdrop.get_rect()
		var board_transform: Transform2D = screen.board.get_global_transform_with_canvas()
		var panel = screen._motion_panel
		panel.show()
		check(panel._map_style.button_pressed, scene_path + " 进入时读取浅色")
		panel._map_style.button_pressed = false
		check(backdrop.texture.resource_path.ends_with("battle_layout_straight.png") and backdrop.self_modulate.r<0.8, "F4 即时将新地图切为深色")
		check(backdrop.material == material and backdrop.get_rect() == bounds
			and screen.board.get_global_transform_with_canvas() == board_transform,
			"切换保持透视材质、地图大小和战场格子位置")
		panel.hide()
		await create_timer(1.4).timeout
		await _shot("preparation_dark" if "preparation" in scene_path else "battle_dark")
		panel._map_style.button_pressed = true
		check(backdrop.texture.resource_path.ends_with("battle_layout_straight.png")
			and backdrop.texture.get_size() == Vector2(1192,669) and backdrop.self_modulate==Color.WHITE, "F4 即时切回用户提供的浅色新图")
		await _shot("preparation_light" if "preparation" in scene_path else "battle_light")
	state.set_light_mode(original, false)
	state.storage_path = Appearance.FILE
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_FILE))
	current_scene.queue_free()
	app.current_run = null
	await process_frame
	print("Map appearance: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUTPUT + file + ".png") == OK, "截图 " + file)
