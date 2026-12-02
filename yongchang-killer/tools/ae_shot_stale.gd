extends SceneTree

## 复现「编辑器还在用旧分辨率(1280x720)」时的画面：画布基准 1280x720，窗口 1920x1080
##   godot --path . --resolution 1920x1080 --script res://tools/ae_shot_stale.gd

const SCENE := "res://generated/背景.tscn"
const TIME := 2.5
const OUT := "res://build/shot_stale1280.png"


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	root.content_scale_size = Vector2i(1280, 720)   # 旧的画布基准
	await process_frame
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	if current_scene != null:
		var ap := current_scene.get_node_or_null("AnimationPlayer")
		if ap != null:
			ap.seek(TIME, true)
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	print("[STALE] window=", root.size, " content_scale_size=", root.content_scale_size)
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT))
	print("[STALE] 截图 ", OUT, " ", img.get_size())
	quit()
