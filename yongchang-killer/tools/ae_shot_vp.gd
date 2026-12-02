extends SceneTree

## DPI 无关截图：场景渲进 1920x1080 的 SubViewport
##   $env:AE_SCENE=...  AE_TIME=8.0  AE_OUT=res://build/ref.png
##   godot --path . --script res://tools/ae_shot_vp.gd

const SIZE := Vector2i(1920, 1080)


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene_path := OS.get_environment("AE_SCENE")
	if scene_path == "":
		scene_path = "res://generated/背景.tscn"
	var t := float(OS.get_environment("AE_TIME")) if OS.get_environment("AE_TIME") != "" else 8.0
	var out := OS.get_environment("AE_OUT")
	if out == "":
		out = "res://build/ref_8s.png"

	var vp := SubViewport.new()
	vp.size = SIZE
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var scene: Node = (load(scene_path) as PackedScene).instantiate()
	vp.add_child(scene)
	await process_frame
	var ap := scene.get_node_or_null("AnimationPlayer")
	if ap != null:
		ap.play("play")
		ap.seek(t, true)
		ap.pause()
	for i in 40:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	print("[VP] t=%.2fs 视口=%s → %s" % [t, str(img.get_size()), out])
	img.save_png(ProjectSettings.globalize_path(out))
	quit()
