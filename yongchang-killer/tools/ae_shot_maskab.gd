extends SceneTree

## A/B：卷轴层的蒙版材质「有 / 无」各截一张，看蒙版到底有没有在裁
##   godot --path . --resolution 1920x1080 --script res://tools/ae_shot_maskab.gd

const SCENE := "res://generated/背景.tscn"
const TIME := 8.0


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	await process_frame
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	var ap := current_scene.get_node_or_null("AnimationPlayer") if current_scene else null
	if ap != null:
		ap.seek(TIME, true)
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	_save("mask_ab_with.png")

	# 去掉所有蒙版材质
	var cleared := 0
	var stack: Array[Node] = [current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and (n as CanvasItem).material != null:
			if String((n as CanvasItem).material.resource_path).find("mask_poly") >= 0 \
					or (n as CanvasItem).material is ShaderMaterial:
				(n as CanvasItem).material = null
				cleared += 1
				print("[AB] 去掉蒙版: ", n.name)
		for c in n.get_children():
			stack.append(c)
	print("[AB] 去掉材质数 =", cleared)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	_save("mask_ab_without.png")
	quit()


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://build/" + name))
	print("[AB] ", name, " ", img.get_size())
