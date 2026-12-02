extends SceneTree

## 8.33 秒这一刻：卷柄的实际屏幕位置 vs 蒙版多边形的边界（都换算到合成坐标 1920x1080）
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://generated/背景.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	var ap := scene.get_node_or_null("AnimationPlayer")
	if ap != null:
		ap.play("play")
		ap.seek(8.3333, true)
	for i in 6:
		await process_frame

	var stack: Array[Node] = [scene]
	var handle: Sprite2D = null
	var rig: Node = null
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Sprite2D and String(n.name).begins_with("卷柄"):
			handle = n
		if n.get_script() != null and String(n.get_script().resource_path).find("mask_rig") >= 0:
			rig = n
		for c in n.get_children():
			stack.append(c)

	print("动画位置 =", ap.current_animation_position if ap else -1, "s")
	if handle != null:
		var tex_size := handle.texture.get_size() if handle.texture != null else Vector2.ZERO
		var sc := handle.scale
		var drawn_left := handle.position.x + handle.offset.x * sc.x
		var drawn_right := drawn_left + tex_size.x * sc.x
		print("[卷柄] pos=", handle.position, " offset=", handle.offset, " scale=", sc)
		print("       绘制范围 x: %.1f ~ %.1f（合成坐标）" % [drawn_left, drawn_right])
	if rig != null:
		for c in rig.get_children():
			if c is Polygon2D:
				var poly: PackedVector2Array = (c as Polygon2D).polygon
				var lo := 1e9
				var hi := -1e9
				for p in poly:
					lo = minf(lo, p.x)
					hi = maxf(hi, p.x)
				# rig 是半分辨率（960x540）→ 乘 2 回到合成坐标
				print("[蒙版] 多边形 x 范围: %.1f ~ %.1f（合成坐标）" % [lo * 2.0, hi * 2.0])
				break
	quit()
