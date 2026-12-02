extends SceneTree

## 背景是否独立循环（不受交互影响）
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var bg: AnimatedSprite2D = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimatedSprite2D and String(n.name).begins_with("背景"):
			bg = n
		for c in n.get_children():
			stack.append(c)
	if bg == null:
		print("[BG] 找不到背景")
		quit()
		return
	for i in 3:
		await process_frame
	var samples := []
	for i in 6:
		samples.append(bg.frame)
		for j in 90:
			await process_frame
	# 交互期间背景是否继续
	scene.debug_click_guide()
	for j in 120:
		await process_frame
	var during := bg.frame
	print("[BG] 帧序列采样=", samples, " 交互中=", during, " 播放中=", bg.is_playing(),
		" 帧数=", bg.sprite_frames.get_frame_count("default"))
	quit()
