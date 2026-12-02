extends SceneTree

## 诊断命中测试：按钮精灵的本地矩形 / 全局变换 / 反算鼠标本地坐标
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var scene: Node = (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in int(2.6 * 60 * 2.6):
		await process_frame
	print("[D] 状态=", scene.debug_state())
	print("[D] 视口 size=", root.size, " 可见区=", root.get_visible_rect().size,
		" content_scale=", root.content_scale_size, " factor=", root.content_scale_factor)
	print("[D] 鼠标(视口)=", root.get_mouse_position())
	print("[D] 按钮字典=", scene.get("_btn_sprite").keys())
	for nm in ["开始游戏", "设置", "图鉴"]:
		var spr = scene.get("_btn_sprite").get(nm)
		if spr == null:
			print("[D] ", nm, " 没找到")
			continue
		var sz := Vector2.ZERO
		var off := Vector2.ZERO
		if spr is Sprite2D:
			sz = spr.texture.get_size() if spr.texture != null else Vector2.ZERO
			off = spr.offset
		elif spr is AnimatedSprite2D:
			sz = spr.sprite_frames.get_frame_texture("default", 0).get_size()
			off = spr.offset
		var xf: Transform2D = spr.get_global_transform_with_canvas()
		print("[D] %s pos=%s scale=%s offset=%s tex=%s" % [nm, str(spr.position), str(spr.scale), str(off), str(sz)])
		print("    本地矩形=%s  全局变换=%s" % [str(Rect2(off, sz)), str(xf)])
		# 按钮中心在视口里的位置
		var center_local := off + sz * 0.5
		print("    中心→视口 = ", xf * center_local)
	# 真实窗口里把鼠标挪到「图鉴」上，看悬浮是否触发
	Input.warp_mouse(Vector2(323, 671))
	for i in 30:
		await process_frame
	print("[D] warp 后 鼠标=", root.get_mouse_position(), " hover_btn=", scene.get("_hover_btn"))
	Input.warp_mouse(Vector2(320, 575))
	for i in 30:
		await process_frame
	print("[D] warp 到设置后 鼠标=", root.get_mouse_position(), " hover_btn=", scene.get("_hover_btn"))
	# 用 Input.parse_input_event 模拟一次真实的左键按下（会更新 Input 的按键状态）
	Input.warp_mouse(Vector2(323, 671))
	for i in 20:
		await process_frame
	print("[D] 点击前状态=", scene.debug_state(), " hover=", scene.get("_hover_btn"))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(323, 671)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	for i in 10:
		await process_frame
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = false
	ev2.position = Vector2(323, 671)
	ev2.global_position = ev2.position
	Input.parse_input_event(ev2)
	for i in 10:
		await process_frame
	print("[D] 点击后状态=", scene.debug_state())
	print("[D] _hit_test(323,671) = ", scene.call("_hit_test", Vector2(323, 671)))
	print("[D] _hit_test(320,575) = ", scene.call("_hit_test", Vector2(320, 575)))
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(323, 671)
	root.push_input(mm)
	for i in 4:
		await process_frame
	print("[D] push 之后 hover_btn=", scene.get("_hover_btn"), " 状态=", scene.debug_state())
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = Vector2(323, 671)
	root.push_input(mb)
	for i in 4:
		await process_frame
	print("[D] 左键之后 状态=", scene.debug_state())
	quit()
