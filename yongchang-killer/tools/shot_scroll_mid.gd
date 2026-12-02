extends SceneTree

## 在「卷轴进场中途」截一张（主界面包装场景），看蒙版是否在裁
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	vp.add_child(scene)
	for i in int(2.6 * 60 * 2.6):
		await process_frame
	scene.debug_click_guide()
	# 等到片段时间走到 7.4 秒
	var waited := 0
	while waited < 4000:
		var t := float(scene.get("_clip_t"))
		if t >= 7.4:
			break
		await process_frame
		waited += 1
	print("[SC] 片段时间 = ", scene.get("_clip_t"), " 状态=", scene.debug_state())
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://build/menu_scroll_mid.png"))
	print("[SC] 已保存")
	quit()
