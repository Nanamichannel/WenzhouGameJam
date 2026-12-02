extends SceneTree

## 模拟 F6：用工程设置跑 res://generated/背景.tscn，然后截一张图
##   godot --path . --resolution 1920x1080 --script res://tools/ae_shot_f6.gd

const SCENE := "res://generated/背景.tscn"
const TIME := 8.0
const OUT := "res://build/shot_mask8s.png"


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	await process_frame
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	var scene := current_scene
	if scene != null:
		var ap := scene.get_node_or_null("AnimationPlayer")
		if ap != null:
			ap.seek(TIME, true)
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	# 关键：把视口尺寸和缩放打出来，确认 F6 时画布到底多大
	print("[F6] window size=", root.size,
		" content_scale_size=", root.content_scale_size,
		" content_scale_mode=", root.content_scale_mode,
		" content_scale_factor=", root.content_scale_factor)
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT))
	print("[F6] 截图 ", OUT, " ", img.get_size())
	quit()
