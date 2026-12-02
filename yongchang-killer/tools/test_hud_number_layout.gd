extends SceneTree

const Hud = preload("res://ui/map_hud.gd")
var _checks := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/hud_numbers"))
	var hud := Hud.new()
	root.add_child(hud)
	hud.set_breath(0, 3.4)
	var homes := {}
	for key in Hud.FRACTION_NUMBERS:
		homes[key] = hud._holder(key).get_rect()
	for value in [0, 1, 4, 8, 9, 10, 11, 44, 88, 99, 100, 999, 1000]:
		for key in Hud.FRACTION_NUMBERS:
			hud._write_number(key, value)
			var holder: Control = hud._holder(key)
			assert(holder.get_rect().is_equal_approx(homes[key]), "数字更新不移动整个HUD")
			var bounds := Rect2()
			var previous_end := -1.0
			for index in holder.get_child_count():
				var digit: TextureRect = holder.get_child(index)
				assert(digit.position.x >= previous_end, "相邻数字不重叠")
				assert(digit.position.x >= 0 and digit.get_rect().end.x <= holder.size.x + 0.01,
					"多位数字在固定区域内，不越界碰到分隔线")
				assert(is_equal_approx(digit.size.x / digit.size.y, digit.texture.get_width() / float(digit.texture.get_height())),
					"保留手写数字宽高比例")
				bounds = digit.get_rect() if index == 0 else bounds.merge(digit.get_rect())
				previous_end = digit.get_rect().end.x
			assert(bounds.get_center().distance_to(holder.size * 0.5) < 0.01, "实际笔画居中")
			_checks += 1
	for values in [[4,4], [44,44], [4,44], [44,4], [1,10], [10,10], [8,99], [999,1000]]:
		for pair in [[&"hp_now", &"hp_max"], [&"deploy_now", &"deploy_max"], [&"ap_now", &"ap_max"]]:
			hud._write_number(pair[0], values[0])
			hud._write_number(pair[1], values[1])
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://build/hud_numbers/%d_%d.png" % values)
	hud.play_entrance()
	await create_timer(2.2).timeout
	for key in homes:
		assert(hud._holder(key).get_rect().is_equal_approx(homes[key]), "进场收尾保持数字落点")
	print("PASS %d number layouts: 0–4 digits, centered ink, proportional glyphs, no overlap, stable HUD anchors and entrance" % _checks)
	hud.queue_free()
	await process_frame
	quit()
