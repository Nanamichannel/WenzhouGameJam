extends SceneTree

## 主界面三种状态截图（1920x1080 SubViewport，DPI 无关）
##   godot --path . --script res://tools/shot_mainmenu.gd

const SIZE := Vector2i(1920, 1080)


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	vp.add_child(scene)
	await _frames(30)
	await _shot(vp, "res://build/menu_01_intro.png")

	# 进到场（IDLE）
	await _wait(2.6)
	await _shot(vp, "res://build/menu_02_idle.png")

	# 悬浮「图鉴」并把悬浮动画推到循环段
	scene.call("_on_btn_hover", "图鉴")
	await _wait(0.5)
	await _shot(vp, "res://build/menu_03_hover.png")

	# 点图鉴 → 卷轴进场
	scene.debug_click_guide()
	await _wait(2.6)
	print("[shot] 状态: ", scene.debug_state())
	await _shot(vp, "res://build/menu_04_scrolled.png")

	# 右键退场
	scene.debug_right_click()
	await _wait(1.4)
	print("[shot] 退场中: ", scene.debug_state())
	await _shot(vp, "res://build/menu_05_exit.png")
	await _wait(1.6)
	print("[shot] 退场后: ", scene.debug_state())
	await _shot(vp, "res://build/menu_06_back.png")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(sec: float) -> void:
	await _frames(int(sec * 60.0 * 2.6))


func _shot(vp: SubViewport, path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))
	print("[shot] ", path, " ", img.get_size())
