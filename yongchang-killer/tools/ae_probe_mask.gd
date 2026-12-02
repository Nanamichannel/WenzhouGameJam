extends SceneTree

## 检查遮罩在不同时刻的多边形（验证插值 + 位置）
func _init() -> void:
	var root: Node = (load("res://generated/背景.tscn") as PackedScene).instantiate()
	root.process_mode = Node.PROCESS_MODE_DISABLED
	var stack: Array[Node] = [root]
	var rig: Node = null
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.get_script() != null and String(n.get_script().resource_path).find("mask_rig") >= 0:
			rig = n
			break
		for c in n.get_children():
			stack.append(c)
	if rig == null:
		print("找不到 mask_rig")
		quit()
		return
	print("mask_rig =", rig.name, " size=", rig.size, " comp_size=", rig.get("comp_size"),
		" mask_list 数=", (rig.get("mask_list") as Array).size() if rig.get("mask_list") else 0)
	var ml = rig.get("mask_list")
	if ml is Array and ml.size() > 0:
		var fr: Array = (ml[0] as Dictionary).get("frames", [])
		print("第一张蒙版的关键帧数 =", fr.size())
		for f in fr:
			print("   t=", f[0], "ms 点数=", (f[1] as Array).size())
	for t in [0.0, 2500.0, 6000.0, 8000.0, 12000.0, 20000.0, 30000.0]:
		rig.set_time(t)
		# 读回子节点 Polygon2D 的边界
		var box := Rect2()
		var got := false
		for c in rig.get_children():
			if c is Polygon2D:
				var poly: PackedVector2Array = (c as Polygon2D).polygon
				for p in poly:
					if not got:
						box = Rect2(p, Vector2.ZERO)
						got = true
					else:
						box = box.expand(p)
		print("t=%.0fms 多边形包围盒=%s" % [t, box])
	quit()
