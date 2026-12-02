extends SceneTree

## 卷轴画面序列到底有没有内容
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
	for i in 6:
		await process_frame
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimatedSprite2D:
			var a := n as AnimatedSprite2D
			var fc := a.sprite_frames.get_frame_count("default") if a.sprite_frames != null else -1
			print("[序列] ", a.name, " 帧=", fc, " 当前帧=", a.frame,
				" 播放中=", a.is_playing(), " 速度=",
				a.sprite_frames.get_animation_speed("default") if a.sprite_frames != null else -1,
				" 可见=", a.visible, " alpha=", a.self_modulate.a, " pos=", a.position, " z=", a.z_index)
			if fc > 0:
				var t = a.sprite_frames.get_frame_texture("default", 0)
				print("    首帧贴图=", t, " 尺寸=", t.get_size() if t else "无")
		for c in n.get_children():
			stack.append(c)
	quit()
