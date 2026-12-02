extends SceneTree

## 主界面交互自动化测试（无头）
##   godot --headless --path . --script res://tools/test_mainmenu.gd

var _scene: Node
var _ctl: Node


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	_scene = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(_scene)
	_ctl = _scene
	for i in 4:
		await process_frame
	print("[T] 初始状态: ", _ctl.debug_state())
	_dump_ui("初始")

	# 进场动画 117 帧 ≈ 1.95s，等它播完
	await _wait(2.2)
	print("[T] 进场后: ", _ctl.debug_state())
	_dump_ui("进场后")

	# 悬浮 开始游戏
	_ctl.set("_mouse_vp", Vector2(322, 476))   # 开始游戏 中心
	await process_frame
	await _wait(0.3)
	_dump_hover("悬浮 开始游戏 0.3s")
	await _wait(1.2)
	_dump_hover("悬浮 开始游戏 1.5s(应在循环段)")

	# 换成 设置（前一个应消失）
	_ctl.set("_mouse_vp", Vector2(320, 575))   # 设置 中心
	await process_frame
	await _wait(0.2)
	_dump_hover("悬浮 设置")

	# 点图鉴 → 卷轴进场
	_ctl.set("_mouse_vp", Vector2(324, 672))   # 图鉴 中心
	await process_frame
	_ctl.debug_click_guide()
	await _wait(0.2)
	print("[T] 点击图鉴 0.2s 后: ", _ctl.debug_state())
	await _wait(2.2)
	print("[T] 卷轴进场结束: ", _ctl.debug_state())
	_dump_scroll("卷轴进场后")
	_dump_ui("卷轴进场后(塔和UI应已退场)")

	# 右键退出
	_ctl.debug_right_click()
	await _wait(0.2)
	print("[T] 右键 0.2s 后: ", _ctl.debug_state())
	await _wait(1.4)
	print("[T] 退场结束: ", _ctl.debug_state())
	_dump_scroll("退场后")
	_dump_ui("退场后")
	_dump_ui("退场后(应重新进场)")

	# 背景是否还在独立循环
	var bg := _find("背景")
	if bg is AnimatedSprite2D:
		var a := bg as AnimatedSprite2D
		print("[T] 背景 frame=%d 播放中=%s" % [a.frame, a.is_playing()])
	print("[T] 完成")
	quit()


func _wait(sec: float) -> void:
	# 无头下每个 process_frame 的 delta 比 1/60 大，所以按帧数等会偏短，这里乘 2.6 补偿
	var n := int(sec * 60.0 * 2.6)
	for i in n:
		await process_frame


func _find(prefix: String) -> Node:
	var stack: Array[Node] = [_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name).begins_with(prefix) and (n is Node2D):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


func _dump_ui(tag: String) -> void:
	for nm in ["标题", "开始游戏", "设置", "图鉴", "T1"]:
		var n := _find(nm)
		if n is CanvasItem:
			var ci := n as CanvasItem
			print("   [%s] %s alpha=%.2f visible=%s" % [tag, nm, ci.self_modulate.a, ci.visible])


func _dump_hover(tag: String) -> void:
	print("--- %s" % tag)
	var stack: Array[Node] = [_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimatedSprite2D:
			var a := n as AnimatedSprite2D
			if a.sprite_frames != null and a.sprite_frames.get_frame_count("default") > 0:
				var t := a.sprite_frames.get_frame_texture("default", 0)
				if t != null and String(t.resource_path).find("鼠标悬浮") >= 0:
					print("   悬浮层 %s: visible=%s alpha=%.2f" % [a.name, a.visible, a.self_modulate.a])
		for c in n.get_children():
			stack.append(c)


func _dump_scroll(tag: String) -> void:
	print("--- %s" % tag)
	for nm in ["卷柄", "卷轴1", "卷轴2", "卷轴3"]:
		var n := _find(nm)
		if n is CanvasItem:
			var ci := n as CanvasItem
			print("   %s alpha=%.2f visible=%s pos=%s" % [nm, ci.self_modulate.a, ci.visible,
				str((ci as Node2D).position) if ci is Node2D else "-"])
