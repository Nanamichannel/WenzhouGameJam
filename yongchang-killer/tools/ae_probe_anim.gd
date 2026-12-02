extends SceneTree

## 检查生成场景里 AnimationPlayer 对「标题」的轨道：有没有 scale、关键帧几个、首末值
func _init() -> void:
	for path in ["res://generated/背景.tscn", "res://generated/背景.tscn"]:
		print("\n=========== ", path)
		var ps: PackedScene = load(path)
		if ps == null:
			print("  加载失败")
			continue
		var root: Node = ps.instantiate()
		var ap: AnimationPlayer = null
		var stack: Array[Node] = [root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is AnimationPlayer:
				ap = n
			for c in n.get_children():
				stack.append(c)
		if ap == null:
			print("  没有 AnimationPlayer")
			continue
		print("  动画: ", ap.get_animation_list(), "  自动播放=", ap.autoplay)
		for an in ap.get_animation_list():
			var a: Animation = ap.get_animation(an)
			print("   -- ", an, " 长度=", a.length, "s 轨道=", a.get_track_count())
			for t in a.get_track_count():
				var np := String(a.track_get_path(t))
				if np.find("标题") < 0:
					continue
				var prop := String(a.track_get_path(t))
				var kc := a.track_get_key_count(t)
				var first = a.track_get_key_value(t, 0) if kc > 0 else null
				var last = a.track_get_key_value(t, kc - 1) if kc > 0 else null
				var t0 = a.track_get_key_time(t, 0) if kc > 0 else -1
				var t1 = a.track_get_key_time(t, kc - 1) if kc > 0 else -1
				print("      [", np, "] 键=", kc, " 首=", first, "@", t0, " 末=", last, "@", t1)
		root.free()
	quit()
