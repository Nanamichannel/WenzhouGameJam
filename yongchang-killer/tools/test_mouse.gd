extends SceneTree

## 真实鼠标事件能否命中热区
func _wait(sec: float) -> void:
	for i in int(sec * 60.0 * 2.6):
		await process_frame


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	# 先进到 IDLE（进场 117 帧）
	await _wait(2.6)

	# 列出所有 Control 以及它们的全局矩形
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c := n as Control
			print("[GUI] Control %s pos=%s size=%s visible=%s filter=%d global_rect=%s" % [
				c.name, str(c.position), str(c.size), str(c.visible), c.mouse_filter,
				str(c.get_global_rect())])
		for ch in n.get_children():
			stack.append(ch)

	# 推一个鼠标移动到「图鉴」热区中心
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(323, 671)
	mm.global_position = mm.position
	root.push_input(mm)
	for i in 6:
		await process_frame
	print("[GUI] hovered_control = ", root.gui_get_hovered_control())
	print("[GUI] controller hover_btn = ", scene.get("_hover_btn"), " state=", scene.debug_state())

	# 再推一个左键点击
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = mm.position
	mb.global_position = mm.position
	root.push_input(mb)
	var mb2 := InputEventMouseButton.new()
	mb2.button_index = MOUSE_BUTTON_LEFT
	mb2.pressed = false
	mb2.position = mm.position
	mb2.global_position = mm.position
	root.push_input(mb2)
	for i in 10:
		await process_frame
	print("[GUI] 点击后 state = ", scene.debug_state())
	quit()
