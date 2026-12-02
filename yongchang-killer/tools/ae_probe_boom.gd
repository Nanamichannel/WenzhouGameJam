extends SceneTree

## 爆炸特效时序验证：在几个时间点看它的 frame 和 alpha
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://generated/背景.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	var ap := scene.get_node_or_null("AnimationPlayer")
	var boom: AnimatedSprite2D = null
	var bg: AnimatedSprite2D = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimatedSprite2D:
			if String(n.name).begins_with("爆炸"):
				boom = n
			elif String(n.name).begins_with("背景"):
				bg = n
		for c in n.get_children():
			stack.append(c)
	if ap == null or boom == null:
		print("找不到 AnimationPlayer 或 爆炸特效")
		quit()
		return
	ap.play("play")
	for t in [0.0, 0.5, 0.84, 0.9, 1.5, 2.5, 2.7, 3.0]:
		ap.seek(t, true)
		ap.pause()
		await process_frame
		var f := boom.frame
		var a := boom.self_modulate.a
		var bgf := bg.frame if bg != null else -1
		var bga := bg.self_modulate.a if bg != null else -1.0
		print("t=%.2fs  爆炸: frame=%d alpha=%.2f   | 背景: frame=%d alpha=%.2f" % [t, f, a, bgf, bga])
		ap.play()
	quit()
