extends SceneTree

## 蒙版没生效的真相：真的进树跑一遍 _ready，再看材质/遮罩视口/多边形
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://generated/背景.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	var ap := scene.get_node_or_null("AnimationPlayer")
	if ap != null:
		ap.play("play")
		ap.seek(8.0, true)
	for i in 4:
		await process_frame

	var stack: Array[Node] = [scene]
	var target: Node = null
	var rig: Node = null
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.name == "卷轴1" and n is Sprite2D:
			target = n
		if n.get_script() != null and String(n.get_script().resource_path).find("mask_rig") >= 0:
			rig = n
		for c in n.get_children():
			stack.append(c)

	print("---- 卷轴1")
	if target == null:
		print("找不到")
	else:
		print("  script=", target.get_script().resource_path if target.get_script() else "无")
		var mat = target.material
		print("  material=", mat, " class=", mat.get_class() if mat else "-")
		if mat is ShaderMaterial:
			var m := mat as ShaderMaterial
			print("  shader=", m.shader.resource_path if m.shader else "无")
			for p in ["mask_tex", "invert", "parity", "feather", "viewport_size", "comp_size", "fit_scale", "fit_offset"]:
				print("    ", p, " = ", m.get_shader_parameter(p))
	print("---- rig")
	if rig == null:
		print("找不到 rig")
	else:
		print("  ", rig.name, " 子节点=", rig.get_child_count(), " size=", rig.size)
		for c in rig.get_children():
			if c is Polygon2D:
				var poly: PackedVector2Array = (c as Polygon2D).polygon
				print("   poly 点数=", poly.size(), " 前3=", poly.slice(0, 3), " color=", (c as Polygon2D).color)
	quit()
