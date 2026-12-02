extends SceneTree

## 7.4 秒时：卷轴1 的 alpha / 材质参数 / 遮罩视口内容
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
	var guard := 0
	while guard < 4000 and float(scene.get("_clip_t")) < 7.4:
		await process_frame
		guard += 1
	print("[P] 片段时间=", scene.get("_clip_t"), " 状态=", scene.debug_state())

	var s1: Sprite2D = null
	var rig: SubViewport = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Sprite2D and String(n.name).begins_with("卷轴1"):
			s1 = n
		if n is SubViewport and n.get_script() != null \
				and String(n.get_script().resource_path).find("mask_rig") >= 0:
			rig = n
		for c in n.get_children():
			stack.append(c)

	if s1 != null:
		print("[P] 卷轴1 alpha=%.2f pos=%s scale=%s visible=%s" % [
			s1.self_modulate.a, str(s1.position), str(s1.scale), str(s1.visible)])
		if s1.material is ShaderMaterial:
			var m := s1.material as ShaderMaterial
			for k in ["comp_size", "sprite_pos", "sprite_offset", "sprite_size", "sprite_scale", "invert"]:
				print("    ", k, " = ", m.get_shader_parameter(k))
	if rig != null:
		var img := rig.get_texture().get_image()
		print("[P] 遮罩视口 = ", img.get_size())
		# 统计遮罩里 alpha>0.5 的像素范围
		var lo := 1e9
		var hi := -1e9
		var cnt := 0
		for y in range(0, img.get_height(), 4):
			for x in range(0, img.get_width(), 4):
				if img.get_pixel(x, y).a > 0.5:
					lo = minf(lo, x)
					hi = maxf(hi, x)
					cnt += 1
		print("[P] 遮罩白像素 x 范围(rig px) = %.0f ~ %.0f  采样数=%d" % [lo, hi, cnt])
	quit()
