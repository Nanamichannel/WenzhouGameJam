extends SceneTree

## 1) 悬停动画是否在推进（不是卡第一帧）  2) 卷轴遮罩中途是否在裁
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in int(2.6 * 60 * 2.6):
		await process_frame
	print("[M] 状态=", scene.debug_state())

	# ---- 悬停「开始游戏」，看帧号是否推进
	scene.set("_mouse_vp", Vector2(322, 476))
	var node = scene.get("_hover_for").get("开始游戏")
	for i in 8:
		for j in 12:
			await process_frame
		if node != null:
			print("[M] 悬停 t=%.2fs frame=%d visible=%s alpha=%.2f" % [
				scene.get("_hover_t"), (node as AnimatedSprite2D).frame,
				(node as CanvasItem).visible, (node as CanvasItem).self_modulate.a])

	# ---- 卷轴遮罩：不手动 set_time，靠 mask_apply 自己喂时间
	scene.set("_mouse_vp", Vector2(324, 672))
	await process_frame
	scene.debug_click_guide()
	for i in 30:
		await process_frame
	var rig: Node = null
	var scroll1: Node = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.get_script() != null and String(n.get_script().resource_path).find("mask_rig") >= 0:
			rig = n
		if n is Sprite2D and String(n.name).begins_with("卷轴1"):
			scroll1 = n
		for c in n.get_children():
			stack.append(c)
	print("[M] 状态=", scene.debug_state())
	if scroll1 != null:
		print("[M] 卷轴1 material=", scroll1.material, " script=",
			scroll1.get_script().resource_path if scroll1.get_script() else "无")
		if scroll1.material is ShaderMaterial:
			print("[M] mask_tex=", (scroll1.material as ShaderMaterial).get_shader_parameter("mask_tex"))
	if rig != null:
		var lo := 1e9
		var hi := -1e9
		for c in rig.get_children():
			if c is Polygon2D:
				for p in (c as Polygon2D).polygon:
					lo = minf(lo, p.x)
					hi = maxf(hi, p.x)
		print("[M] 遮罩当前 x 范围(合成坐标) = %.0f ~ %.0f" % [lo * 2.0, hi * 2.0])
	quit()
