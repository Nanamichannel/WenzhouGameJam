@tool
extends RefCounted
##
## ae_builder.gd —— 把 ae-motion/1 JSON 建成场景 + AnimationPlayer。
## 不依赖编辑器，也不依赖任何工程的路径，全部由参数传入。
##
## 图层两种形态：
##   - 普通层：一张 PNG（Sprite2D）
##   - 序列帧层：json 里带 frames 字段（AnimatedSprite2D），像素烘好，
##     位置/层级/时间窗仍然吃 json 的轨道
##

var _by_index := {}
var _nodes := {}
var _layer_list := []
var _root: Node
var _root2d: Node2D
var _root2d_back: Node2D
var _parented2d := {}
var _merge_mode := false
var _autoplay := true
var _world: Node3D
var _cam_node: Camera3D
var _use3d := false
var _white_tex: Texture2D
var _mid_3d_z := 0
var _missing := []
var _missing_frames := []
var _blend_skipped := []
var _mask_skipped := []
var _mask_applied := []
var _mask_drivers := []
var _audio_applied := []
var _missing_audio := []
var _blend_applied := []
var _heavy_frames := []
var _frames_size_mismatch := []
var _tex_fixed := []
var _lines: PackedStringArray = []
var _art_dir := ""
var _frames_root := ""
var _out_scene := ""
var _fps := 60.0
var _frame_ms := 16.666667
var _comp_size := Vector2(1920, 1080)
var _comp_space_layers := {}


func build(json_path: String, art_dir: String, out_scene: String, frames_dir: String = "", segments_spec: String = "", merge_target: Node = null, autoplay: bool = true) -> Dictionary:
	_by_index.clear()
	_nodes.clear()
	_missing.clear()
	_missing_frames.clear()
	_blend_skipped.clear()
	_mask_skipped.clear()
	_mask_applied.clear()
	_mask_drivers.clear()
	_audio_applied.clear()
	_missing_audio.clear()
	_blend_applied.clear()
	_heavy_frames.clear()
	_frames_size_mismatch.clear()
	_tex_fixed.clear()
	_lines = PackedStringArray()
	_art_dir = art_dir
	_out_scene = out_scene
	_frames_root = frames_dir if frames_dir != "" else art_dir.path_join("Frames")

	if json_path == "" or not FileAccess.file_exists(json_path):
		return _fail("找不到 JSON：" + json_path)
	if art_dir == "" or not DirAccess.dir_exists_absolute(art_dir):
		return _fail("找不到素材目录：" + art_dir)
	if out_scene == "":
		return _fail("还没选输出场景")

	var f := FileAccess.open(json_path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()

	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("JSON 解析失败：" + json_path)

	_layer_list = data.get("layers", [])
	for L in _layer_list:
		_by_index[int(L["index"])] = L
	if _layer_list.is_empty():
		return _fail("JSON 里没有 layers")

	_merge_mode = (merge_target != null)
	_autoplay = true   # 一律自动播放，导入后直接能看到效果
	var clip: Dictionary = data["clip"]
	_fps = float(clip.get("sampleFps", clip.get("fps", 60.0)))
	var segments := _parse_segments(segments_spec, float(clip.get("length", 0.0)))
	for seg in segments:
		if bool(seg["loop"]):
			_lines.append("段 %s：第 %d–%d 帧（%.2fs – %.2fs，循环）" % [seg["name"], int(round(float(seg["start"]) * _fps)), int(round(float(seg["end"]) * _fps)), seg["start"], seg["end"]])
		else:
			_lines.append("段 %s：第 %d–%d 帧（%.2fs – %.2fs，一次性）" % [seg["name"], int(round(float(seg["start"]) * _fps)), int(round(float(seg["end"]) * _fps)), seg["start"], seg["end"]])
	var comp: Dictionary = clip.get("comp", {})
	_comp_size = Vector2(float(comp.get("width", 1920)), float(comp.get("height", 1080)))
	_comp_space_layers.clear()

	_use3d = bool(clip.get("hasCamera", false))
	var zs: Array = []
	for L0 in _layer_list:
		if bool(L0.get("threeD", false)) and int(L0["z"]) > 1:
			zs.append(int(L0["z"]))
	if not zs.is_empty():
		zs.sort()
		_mid_3d_z = int(zs[zs.size() / 2])
	if _use3d:
		# 3D 渲进 SubViewport，再当一张图贴回 2D 画布，
		# 否则 2D 画布永远盖在 3D 上面（Godot 的绘制顺序）
		_root = Node2D.new()
		var screen_layer := CanvasLayer.new()
		screen_layer.name = "3D画面"
		screen_layer.layer = 1
		_root.add_child(screen_layer)
		var holder := SubViewportContainer.new()
		holder.name = "3D容器"
		holder.size = Vector2(_comp_size.x, _comp_size.y)
		holder.stretch = true
		screen_layer.add_child(holder)
		var vp := SubViewport.new()
		vp.name = "3D视口"
		# 遮罩视口用半分辨率：边缘略软，开销降到 1/4
		vp.size = Vector2i(int(_comp_size.x * 0.5), int(_comp_size.y * 0.5))
		vp.transparent_bg = true
		# ★ 独立 World3D。默认 own_world_3d=false 会让这个视口去共用根窗口的世界：
		#   同一场景里放两套 3D 合成时，各自 Camera3D 抢 current、还会拍到对方的 Sprite3D。
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		holder.add_child(vp)
		_world = Node3D.new()
		_world.name = "3D世界"
		vp.add_child(_world)

		var back := CanvasLayer.new()
		back.name = "2D后层"
		back.layer = -1
		_root.add_child(back)
		_parented2d.clear()
		_root2d_back = Node2D.new()
		_root2d_back.name = "Sprites2D后"
		back.add_child(_root2d_back)

		var canvas := CanvasLayer.new()
		canvas.name = "2D层"
		canvas.layer = 2
		_root.add_child(canvas)
		_root2d = Node2D.new()
		_root2d.name = "Sprites2D"
		canvas.add_child(_root2d)
		# （ae_fit 先不挂：它按画布尺寸缩放，和 AE 1:1 的合成对不上时会整体缩小/偏移）
	else:
		_root = Node2D.new()
	_root.name = _base_name(String(clip["name"]))

	var sorted: Array = _layer_list.duplicate()
	sorted.sort_custom(func(a, b): return int(a["z"]) > int(b["z"]))
	for L in sorted:
		_node_for(int(L["index"]))

	_build_mask_drivers()
	_build_audio(data)

	var stats: Array
	if _use3d:
		_make_camera3(data)
		stats = _build_animation_3d(data, segments)
	else:
		stats = _build_animation(data, segments)
	var err := OK
	if merge_target != null:
		# 重名就替换掉旧的那份，避免越导越多
		var base_name := String(_root.name)
		var existing := merge_target.get_node_or_null(NodePath(base_name))
		if existing != null:
			merge_target.remove_child(existing)
			existing.queue_free()
			_lines.append("替换了已存在的同名节点：" + base_name)
			_root.name = base_name
		else:
			_root.name = _unique_name(merge_target, _root.name, _root)
		merge_target.add_child(_root)
		var scene_root: Node = merge_target
		while scene_root.owner != null:
			scene_root = scene_root.owner
		_root.owner = scene_root
		_set_owner(_root, scene_root)
	else:
		err = _save()

	_lines.append("========== 完成 ==========")
	_lines.append("合成：%s  %sx%s  %.2fs" % [
		String(clip["name"]),
		str(clip.get("comp", {}).get("width", "?")),
		str(clip.get("comp", {}).get("height", "?")),
		float(clip.get("length", 0.0))
	])
	_lines.append("图层 %d 个｜动画层 %d 个｜轨道 %d 条｜关键帧 %d 个" % [
		_layer_list.size(), stats[0], stats[1], stats[2]
	])
	if merge_target != null:
		_lines.append("已合并进当前场景：" + String(merge_target.get_path()))
	else:
		_lines.append("输出：" + _out_scene)

	if not _blend_skipped.is_empty():
		_lines.append("⚠ 混合模式未实现 %d 层：%s（现在是普通叠加）" % [
			_blend_skipped.size(), ", ".join(PackedStringArray(_blend_skipped))
		])
	if _missing.is_empty():
		_lines.append("贴图：全部找到")
	else:
		_lines.append("缺贴图 %d 张：%s" % [_missing.size(), ", ".join(PackedStringArray(_missing))])
	if not _frames_size_mismatch.is_empty():
		_lines.append("⚠ 序列帧和图层边界不一致，位置会偏：" + ", ".join(PackedStringArray(_frames_size_mismatch)))
	if not _heavy_frames.is_empty():
		_lines.append("⚠ 序列帧太重：%s —— 建议裁切/缩尺寸/降帧率，否则会爆显存" % [
			", ".join(PackedStringArray(_heavy_frames))
		])
	if not _tex_fixed.is_empty():
		_lines.append("贴图导入设置已修正 %d 张：%s" % [
			_tex_fixed.size(), ", ".join(PackedStringArray(_tex_fixed))
		])
	if not _missing_frames.is_empty():
		_lines.append("缺序列帧目录 %d 个：%s（在 %s 下找）" % [
			_missing_frames.size(), ", ".join(PackedStringArray(_missing_frames)), _frames_root
		])
	if not _audio_applied.is_empty():
		_lines.append("音频 %d 个：%s" % [
			_audio_applied.size(), "；".join(PackedStringArray(_audio_applied))
		])
	if not _missing_audio.is_empty():
		_lines.append("⚠ 缺音频 %d 个：%s（把同名文件放进 res://Cailiao/Voice/音效/AE/ 即可）" % [
			_missing_audio.size(), ", ".join(PackedStringArray(_missing_audio))
		])

	if err != OK:
		return _fail("保存场景失败：%d" % err)

	return {
		"ok": true,
		"lines": _lines,
		"scene": _out_scene,
		"missing": _missing,
		"missing_frames": _missing_frames
	}


func _fail(msg: String) -> Dictionary:
	_lines.append("失败：" + msg)
	return {"ok": false, "lines": _lines, "scene": "", "missing": _missing}


func _node_for(idx: int) -> Node:
	# 音频层不建可视节点（它没有画面），统一在 _build_audio() 里做成 AudioStreamPlayer
	if String(_by_index[idx].get("type", "")) == "audio":
		return null
	if _use3d:
		if bool(_by_index[idx].get("threeD", false)):
			return _node_for3(idx)
		return _node_for2d(idx)
	if _nodes.has(idx):
		return _nodes[idx]

	var L: Dictionary = _by_index[idx]
	var frames_name := String(L.get("frames", ""))
	# AE 的图片序列素材：层名形如 "转场_[00000-00025].png"
	if frames_name == "":
		var seq_prefix := _sequence_prefix(String(L["name"]))
		if seq_prefix != "":
			frames_name = seq_prefix
	var n: Node2D

	if String(L.get("type", "image")) == "null":
		n = Node2D.new()
		n.z_index = -int(L["z"])

	elif frames_name != "":
		var asp := AnimatedSprite2D.new()
		asp.sprite_frames = _build_sprite_frames(frames_name, bool(L.get("framesLoop", true)))
		# 图片序列：层名里的 [00000-00025] 是帧范围，超出部分裁掉；
		# 播放速度按图层时长铺满，和 AE 里一致
		var seq_count := _sequence_frame_count(String(L["name"]))
		if seq_count > 0 and asp.sprite_frames.get_frame_count("default") > seq_count:
			while asp.sprite_frames.get_frame_count("default") > seq_count:
				asp.sprite_frames.remove_frame("default", asp.sprite_frames.get_frame_count("default") - 1)
		var layer_dur := float(L.get("outPoint", 0.0)) - float(L.get("inPoint", 0.0))
		var fc := asp.sprite_frames.get_frame_count("default")
		if fc > 0 and layer_dur > 0.01:
			asp.sprite_frames.set_animation_speed("default", float(fc) / layer_dur)
		asp.animation = "default"
		# ★ 不自动播：AE 的图层有 inPoint（入点），autoplay 会从场景 0 秒就开始播，
		#   结果「该出现时已经播了一半」（2026-11-26 现场：爆炸特效时间不对）。
		#   改由动画里的 :frame 轨道从 inPoint 开始推进。
		asp.autoplay = ""
		asp.centered = false
		asp.z_index = -int(L["z"])

		var fa: Dictionary = L["asset"]
		var fanchor: Array = fa["anchor"]
		_check_frames_size(asp.sprite_frames, fa, String(L["name"]))
		if _is_comp_sized(asp.sprite_frames):
			# 整帧序列：像素已经是合成空间的了，位置改成"相对首帧的位移"
			# 整帧序列的像素已经是合成空间的：节点位置 = 合成坐标，
			# 所以要用 offset 把锚点抵掉，否则整张会被推到合成中心右下（2026-11-25 现场）
			asp.offset = -Vector2(float(fanchor[0]), float(fanchor[1]))
			_comp_space_layers[idx] = true
		else:
			# 只含这一层内容的序列：按锚点摆
			asp.offset = -Vector2(float(fanchor[0]), float(fanchor[1]))
		n = asp

	else:
		var asset: Dictionary = L["asset"]
		var anchor: Array = asset["anchor"]
		var wj := float(asset["width"])
		var hj := float(asset["height"])
		var scol2 = _solid_color(L)
		if scol2 != null:
			var sp := Sprite2D.new()
			sp.centered = false
			sp.texture = _white_texture()
			sp.self_modulate = scol2
			sp.offset = Vector2(-float(anchor[0]) / maxf(wj, 1.0), -float(anchor[1]) / maxf(hj, 1.0))
			sp.scale = Vector2(maxf(wj, 1.0), maxf(hj, 1.0))
			n = sp
		else:
			var texture := _texture_for(L)
			var layer_size := Vector2(wj, hj)
			var pivot := Vector2(float(anchor[0]), float(anchor[1]))
			var texture_size := texture.get_size() if texture != null else layer_size
			var double_size_error := (texture_size - 2.0 * layer_size).abs()
			if texture != null and wj > 1.0 and hj > 1.0 and double_size_error.x <= 2.0 \
					and double_size_error.y <= 2.0 and L.get("masks", []).is_empty():
				# 2× PNG 按 AE 图层尺寸绘制，保留动画和子层使用的原始变换。
				var raster := Polygon2D.new()
				var source_offset := Vector2(float(asset.get("left", 0.0)), float(asset.get("top", 0.0)))
				raster.polygon = _rect_points(layer_size)
				raster.uv = _rect_points(texture_size)
				raster.offset = source_offset - pivot
				raster.texture = texture
				n = raster
			else:
				var sp := Sprite2D.new()
				sp.centered = false
				sp.texture = texture
				sp.offset = layer_size - texture_size - pivot
				n = sp
		n.z_index = -int(L["z"])

	# AE 的层序是全局的：必须关掉相对父级累加，否则子层会被父级的 z 拖到底下
	n.z_as_relative = false

	# 静态值（动画层的轨道会覆盖）
	var pid_early = L.get("parent")
	if pid_early != null and int(pid_early) > 0:
		# 提前登记：_local_of 靠它判断「要不要减父级锚点」
		_parented2d[idx] = true
	if bool(_comp_space_layers.get(idx, false)):
		# 整帧序列：像素已经含位置，姿态归零，位移只由轨道给（相对首帧）
		n.position = Vector2.ZERO
		n.rotation = 0.0
		n.scale = Vector2.ONE
	else:
		var p0: Array = L["tracks"]["position"][0]
		n.position = _local_of(L, Vector2(float(p0[1]), float(p0[2])))
		var r0: Array = L["tracks"]["rotation"][0]
		n.rotation = deg_to_rad(float(r0[1]))
		var s0: Array = L["tracks"]["scale"][0]
		var szn := _solid_size(L)
		n.scale = Vector2(float(s0[1]) * szn.x, float(s0[2]) * szn.y)
	var a0: Array = L["tracks"]["alpha"][0]
	var scn = _solid_color(L)
	var basec2 := Color(1.0, 1.0, 1.0) if scn == null else (scn as Color)
	n.self_modulate = Color(basec2.r, basec2.g, basec2.b, float(a0[1]))

	_apply_blend2d(n, L)

	n.name = _base_name(String(L["name"]))

	# 蒙版：用 Polygon2D 包一层，clip_children 裁掉外面的部分
	var wrap := _apply_masks2d(n, L)
	if wrap != null:
		n = wrap

	_nodes[idx] = n

	var pid = L.get("parent")
	if pid != null and int(pid) > 0:
		var p := _node_for(int(pid))
		p.add_child(n)
		# 坐标已在上面用 _local_of 算好（父级锚点已减），这里只挂树 + 改名
		n.name = _unique_name(p, String(n.name), n)
	else:
		_root.add_child(n)
		n.name = _unique_name(_root, String(n.name), n)

	return n


func _apply_masks2d(child: Node, L: Dictionary) -> Node:
	var masks: Array = L.get("masks", [])
	if masks.is_empty() or not (child is CanvasItem):
		return null
	var ci := child as CanvasItem

	# 先筛出能做的蒙版：ADD / SUBTRACT（反转的 ADD 也算，着色器里有 inverted）。
	# 剩下的（INTERSECT / DIFFERENCE）逐条报出来，但不影响其它蒙版生效。
	var usable: Array = []
	for m in masks:
		var mode := String(m.get("mode", "ADD"))
		var inv := bool(m.get("inverted", false))
		if inv and mode != "ADD":
			_mask_skipped.append("%s(%s,%s%s,反转只支持 ADD)" % [String(L["name"]), String(m.get("name", "?")),
				mode, " 反转"])
			continue
		if not inv and mode != "ADD" and mode != "SUBTRACT":
			_mask_skipped.append("%s(%s,%s)" % [String(L["name"]), String(m.get("name", "?")), mode])
			continue
		usable.append(m)
	if usable.is_empty():
		return null

	# 快路径：只有一个静止 ADD 蒙版（反转与否都行）→ discard 着色器，不采样纹理
	var only_static_add := usable.size() == 1 \
		and not bool(usable[0].get("animated", false)) \
		and String(usable[0].get("mode", "ADD")) == "ADD"
	if not only_static_add:
		if ci.material != null:
			# 已经有材质（混合模式）：一个 CanvasItem 只能有一个 material，先跳过并报出来
			_mask_skipped.append("%s(%d 个蒙版/动蒙版与混合模式同时存在)" % [String(L["name"]), usable.size()])
			return null
		_mask_drivers.append({"layer": String(L["name"]), "masks": usable, "node": child})
		_mask_applied.append("%s(%d 个蒙版→MaskDriver)" % [String(L["name"]), usable.size()])
		return null

	var pts: Array = usable[0].get("points", [])
	var inv0 := bool(usable[0].get("inverted", false))
	if pts.size() < 3 and not inv0:
		return null

	var anchor: Array = L["asset"]["anchor"]
	# 用 discard 着色器做裁剪（clip_children 对没有贴图的节点无效）
	var sh: Shader = load("res://addons/ae_motion/mask_poly.gdshader")
	if sh == null:
		_mask_skipped.append("%s(缺 mask_poly.gdshader)" % String(L["name"]))
		return null
	var ci0 := child as CanvasItem
	if ci0.material != null:
		_mask_skipped.append("%s(同时有混合模式,暂不支持组合)" % String(L["name"]))
		return null
	var sm := ShaderMaterial.new()
	sm.shader = sh
	var arr := PackedVector2Array()
	for p2 in pts:
		if arr.size() >= 128:
			break
		arr.append(Vector2(float(p2[0]), float(p2[1])))
	sm.set_shader_parameter("points", arr)
	sm.set_shader_parameter("count", arr.size())
	sm.set_shader_parameter("layer_size", Vector2(float(L["asset"]["width"]), float(L["asset"]["height"])))
	sm.set_shader_parameter("layer_anchor", Vector2(float(anchor[0]), float(anchor[1])))
	sm.set_shader_parameter("inverted", inv0)
	ci0.material = sm
	_mask_applied.append("%s(%d 点%s)" % [String(L["name"]), arr.size(), "，反转" if inv0 else ""])
	return null


func _build_sprite_frames(folder: String, loop_anim: bool = true) -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.set_animation_speed("default", _fps)
	sf.set_animation_loop("default", loop_anim)

	var path := _frames_root.path_join(folder)
	var dir := DirAccess.open(path)
	if dir == null:
		# 不是 Frames/<名字> 这种序列目录，就当作"图片序列素材"按前缀去找
		var seq := _find_sequence(folder)
		if seq.is_empty():
			_missing_frames.append(folder)
			return sf
		var ok := 0
		for sp in seq:
			var tex = load(sp)
			if tex is Texture2D:
				sf.add_frame("default", tex as Texture2D)
				ok += 1
		if ok == 0:
			_missing_frames.append(folder + "（序列 PNG 未导入完成）")
		return sf

	var files: Array = []
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if not dir.current_is_dir() and f.get_extension().to_lower() == "png":
			files.append(f)
		f = dir.get_next()
	dir.list_dir_end()

	files.sort()
	var loaded := 0
	var failed := 0
	var bytes := 0
	for name in files:
		# 序列帧可以按资源规模配置压缩，重建动画时保留其导入选项。
		_normalize_texture_import(path.path_join(String(name)), true)
		var t = load(path.path_join(String(name)))
		if t is Texture2D:
			sf.add_frame("default", t as Texture2D)
			var ts: Vector2 = (t as Texture2D).get_size()
			bytes += int(ts.x * ts.y * 4.0)
			loaded += 1
		else:
			failed += 1
			# PNG 还没被 Godot 导入时，每张 load 都会失败并触发一次导入尝试。
			# 连续失败就立刻收手，别把编辑器卡死。
			if loaded == 0 and failed >= 3:
				_missing_frames.append(folder + "（PNG 未导入完成）")
				return sf

	if files.is_empty():
		_missing_frames.append(folder)
	elif bytes > 268435456:
		_heavy_frames.append("%s（%d 帧，约 %d MB 显存）" % [folder, loaded, bytes / 1048576])
	return sf


func _rect_points(size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)])


func _texture_for(L: Dictionary) -> Texture2D:
	var layer_name := _base_name(String(L["name"]))
	var want := _norm(layer_name)
	var want_src := _norm(_base_name(String(L["asset"].get("source", ""))))
	var duplicate_of := ""
	if layer_name.ends_with(" 拷贝"):
		duplicate_of = _norm(layer_name.trim_suffix(" 拷贝"))
	var duplicate_path := ""

	var dir := DirAccess.open(_art_dir)
	if dir != null:
		dir.list_dir_begin()
		var f := dir.get_next()
		while f != "":
			if not dir.current_is_dir() and f.get_extension().to_lower() == "png":
				var base := f.get_basename()
				var tail := base.get_slice("_", base.get_slice_count("_") - 1)
				var k1 := _norm(tail)
				var k2 := _norm(base)
				if k1 == want or k2 == want or (want_src != "" and (k1 == want_src or k2 == want_src)):
					var path := _art_dir.path_join(f)
					_normalize_texture_import(path)
					var t = load(path)
					if t is Texture2D:
						dir.list_dir_end()
						return t as Texture2D
				elif duplicate_of != "" and k2 == duplicate_of:
					duplicate_path = _art_dir.path_join(f)
			f = dir.get_next()
		dir.list_dir_end()

	if duplicate_path != "":
		_normalize_texture_import(duplicate_path)
		var duplicate_texture := load(duplicate_path) as Texture2D
		if duplicate_texture != null:
			return duplicate_texture

	if bool(L.get("enabled", true)) and _solid_color(L) == null:
		_missing.append(layer_name)
	return null


func _build_animation(data: Dictionary, segments: Array) -> Array:
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	_root.add_child(ap)

	var lib := AnimationLibrary.new()
	var animated := 0
	var tracks := 0
	var keys := 0
	var first_name := ""

	for L in _layer_list:
		if not bool(L.get("enabled", true)):
			continue
		if not bool(L.get("isStatic", true)):
			animated += 1

	for seg in segments:
		var s := float(seg["start"])
		var e := float(seg["end"])
		var loop := bool(seg["loop"])
		var reps := int(seg.get("repeat", 0))
		var copies := reps if reps > 1 else 1

		var anim := Animation.new()
		anim.length = maxf((e - s) * copies, 0.001)
		if loop and copies == 1:
			anim.loop_mode = Animation.LOOP_LINEAR

		var seg_name := String(seg["name"])
		if first_name == "":
			first_name = seg_name

		for L in _layer_list:
			if not bool(L.get("enabled", true)):
				continue
			if bool(L.get("isStatic", true)):
				continue
			if not bool(L.get("threeD", false)):
				continue
			var n = _nodes.get(int(L["index"]))
			if n == null:
				continue
			var rel := String(_root.get_path_to(n))
			var tk: Dictionary = L["tracks"]
			var comp_space := bool(_comp_space_layers.get(int(L["index"]), false))

			var kp := _slice(tk["position"], s, e, loop)
			if copies > 1:
				kp = _repeat_rows(kp, copies, e - s)
			if _varies(kp, 3):
				var t1 := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t1, NodePath(rel + ":position"))
				anim.track_set_interpolation_type(t1, Animation.INTERPOLATION_LINEAR)
				var base_p := Vector2(float(kp[0][1]), float(kp[0][2]))
				var base_local := _local_of(L, base_p)
				for row in kp:
					var v := _local_of(L, Vector2(float(row[1]), float(row[2])))
					if comp_space:
						v -= base_local
					anim.track_insert_key(t1, float(row[0]) / 1000.0, v)
					keys += 1
				tracks += 1

			var kr := _slice(tk["rotation"], s, e, loop)
			if copies > 1:
				kr = _repeat_rows(kr, copies, e - s)
			if _varies(kr, 2):
				var t2 := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t2, NodePath(rel + ":rotation"))
				anim.track_set_interpolation_type(t2, Animation.INTERPOLATION_LINEAR)
				var base_r := float(kr[0][1])
				for row in kr:
					var rv := float(row[1])
					if comp_space:
						rv -= base_r
					anim.track_insert_key(t2, float(row[0]) / 1000.0, deg_to_rad(rv))
					keys += 1
				tracks += 1

			var ks := _slice(tk["scale"], s, e, loop)
			if copies > 1:
				ks = _repeat_rows(ks, copies, e - s)
			# 3D 层在正交投影下（AE 无相机时）表现为各方向压缩：
			# X 轴旋转压 Y，Y 轴旋转压 X。这样不用建 Node3D 也是精确的。
			var k3 := _slice(tk.get("rot3d", []), s, e, false)
			if k3.size() > 1 and _varies(k3, 3):
				if ks.size() == 1:
					var grown: Array = []
					for r3 in k3:
						grown.append([r3[0], ks[0][1], ks[0][2]])
					ks = grown
				for idx in range(ks.size()):
					var r3r := _row_at(k3, float(ks[idx][0]))
					if r3r.is_empty():
						continue
					var rx := deg_to_rad(float(r3r[1]))
					var ry := deg_to_rad(float(r3r[2]))
					ks[idx][1] = float(ks[idx][1]) * cos(ry)
					ks[idx][2] = float(ks[idx][2]) * cos(rx)
			if _varies(ks, 3):
				var t3 := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t3, NodePath(rel + ":scale"))
				anim.track_set_interpolation_type(t3, Animation.INTERPOLATION_LINEAR)
				var base_sx := maxf(float(ks[0][1]), 0.0001)
				var base_sy := maxf(float(ks[0][2]), 0.0001)
				var smul := _solid_size(L)
				for row in ks:
					var sv := Vector2(float(row[1]), float(row[2]))
					if comp_space:
						sv = Vector2(sv.x / base_sx, sv.y / base_sy)
					sv = Vector2(sv.x * smul.x, sv.y * smul.y)
					anim.track_insert_key(t3, float(row[0]) / 1000.0, sv)
					keys += 1
				tracks += 1

			var ka := _slice(tk["alpha"], s, e, loop)
			if copies > 1:
				ka = _repeat_rows(ka, copies, e - s)
			# 分段内恒定也要保留：前一段/合成首帧可能是另一透明度。
			if not ka.is_empty() and _varies(tk["alpha"], 2):
				if not _varies(ka, 2):
					ka = [ka[0]]
				var t4 := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t4, NodePath(rel + ":self_modulate:a"))
				anim.track_set_interpolation_type(t4, Animation.INTERPOLATION_LINEAR)
				for row in ka:
					anim.track_insert_key(t4, float(row[0]) / 1000.0, float(row[1]))
					keys += 1
				tracks += 1

		# 2D 层：屏幕空间坐标 = 自身 + 父级链位置
		for L in _layer_list:
			if bool(L.get("threeD", false)):
				continue
			# ★ 2026-11-26：静态层也可能「是序列要从 inPoint 起播」或「只在 [in,out) 内显示」，
			#   所以不能因为 isStatic 就整层跳过（爆炸特效就是 static 的 111 帧序列）。
			var in_w := float(L.get("inPoint", 0.0))
			var out_w := float(L.get("outPoint", anim.length))
			var win_partial := in_w > 0.0001 or out_w < anim.length - 0.0001
			var n2 = _nodes.get(int(L["index"]))
			# ★ 2026-11-25：以前只认 Sprite2D，序列层（AnimatedSprite2D）会被整段跳过
			#   → 位置/旋转/缩放/透明度轨道全都没有，序列永远停在首帧的 alpha。
			if n2 == null or not (n2 is Node2D):
				continue
			if bool(L.get("isStatic", true)) and not win_partial and not (n2 is AnimatedSprite2D):
				continue
			var rel2 := String(_root.get_path_to(n2))
			var t2k: Dictionary = L["tracks"]

			var kp2 := _slice(t2k["position"], s, e, false)
			if _varies(kp2, 3):
				var tp := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(tp, NodePath(rel2 + ":position"))
				anim.track_set_interpolation_type(tp, Animation.INTERPOLATION_LINEAR)
				for row in kp2:
					anim.track_insert_key(tp, float(row[0]) / 1000.0,
						_local_of(L, Vector2(float(row[1]), float(row[2]))))
					keys += 1
				tracks += 1

			var kr2 := _slice(t2k["rotation"], s, e, false)
			if _varies(kr2, 2):
				var tr := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(tr, NodePath(rel2 + ":rotation"))
				anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR)
				for row in kr2:
					anim.track_insert_key(tr, float(row[0]) / 1000.0, deg_to_rad(float(row[1])))
					keys += 1
				tracks += 1

			# ★ 2D 层的缩放轨道以前完全没建（相机合成走这一支）：
			#   「标题」在 AE 里是 27.2 倍 → 1 倍的缩小动画，丢了就永远停在首帧的 27 倍，
			#   看起来就是「标题大得离谱」（2026-11-25 现场）。
			var ks2 := _slice(t2k["scale"], s, e, false)
			if _varies(t2k["scale"], 3):
				if not _varies(ks2, 3):
					ks2 = [ks2[0]]
				var ts := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(ts, NodePath(rel2 + ":scale"))
				anim.track_set_interpolation_type(ts, Animation.INTERPOLATION_LINEAR)
				var smul2 := _solid_size(L)
				for row in ks2:
					anim.track_insert_key(ts, float(row[0]) / 1000.0,
						Vector2(float(row[1]) * smul2.x, float(row[2]) * smul2.y))
					keys += 1
				tracks += 1

			# ── 序列层：从 inPoint 开始按帧推进（不依赖 autoplay）──
			if n2 is AnimatedSprite2D:
				var asp := n2 as AnimatedSprite2D
				var fc := 0
				if asp.sprite_frames != null:
					fc = asp.sprite_frames.get_frame_count("default")
				if fc > 0:
					var in_s := float(L.get("inPoint", 0.0))
					var spd := 60.0
					if asp.sprite_frames != null:
						spd = asp.sprite_frames.get_animation_speed("default")
					if spd <= 0.01:
						spd = 60.0
					var tfr := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tfr, NodePath(rel2 + ":frame"))
					anim.track_set_interpolation_type(tfr, Animation.INTERPOLATION_NEAREST)
					anim.track_insert_key(tfr, 0.0, 0)
					if in_s > 0.0:
						anim.track_insert_key(tfr, maxf(in_s - 0.001, 0.0), 0)
					var fi := 0
					while fi < fc:
						var tt := in_s + float(fi) / spd
						if tt > anim.length + 0.0001:
							break
						anim.track_insert_key(tfr, tt, fi)
						fi += 1
					keys += fi
					tracks += 1

			# ── 可见性窗口：AE 里图层只在 [inPoint, outPoint) 里存在（in_w/out_w 在循环头算好）──
			var ka2 := _slice(t2k["alpha"], s, e, false)
			# 分段内恒定也要保留：前一段/合成首帧可能是另一透明度。
			if not ka2.is_empty() and _varies(t2k["alpha"], 2):
				if not _varies(ka2, 2):
					ka2 = [ka2[0]]
				var ta := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(ta, NodePath(rel2 + ":self_modulate:a"))
				anim.track_set_interpolation_type(ta, Animation.INTERPOLATION_LINEAR)
				for row in ka2:
					anim.track_insert_key(ta, float(row[0]) / 1000.0, float(row[1]))
					keys += 1
				tracks += 1
			if win_partial:
				# 已经有 alpha 轨就用它，没有就新建一条；窗口外一律 0
				var tw := -1
				for ti in anim.get_track_count():
					if String(anim.track_get_path(ti)) == rel2 + ":self_modulate:a":
						tw = ti
						break
				if tw < 0:
					tw = anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tw, NodePath(rel2 + ":self_modulate:a"))
					anim.track_set_interpolation_type(tw, Animation.INTERPOLATION_LINEAR)
					var nk := anim.track_get_key_count(tw)
					if nk == 0:
						anim.track_insert_key(tw, 0.0, 0.0)
						anim.track_insert_key(tw, maxf(in_w, 0.0), 1.0)
						anim.track_insert_key(tw, out_w, 0.0)
					tracks += 1
				# 在窗口边界补 0，让边界外一定看不见
				if in_w > 0.0001:
					anim.track_insert_key(tw, 0.0, 0.0)
					anim.track_insert_key(tw, maxf(in_w - 0.02, 0.0), 0.0)
				if out_w < anim.length:
					anim.track_insert_key(tw, out_w, 0.0)
					anim.track_insert_key(tw, anim.length, 0.0)

		# 循环段：首末值不一致 = 每圈都会跳，直接报出来
		if bool(seg["loop"]) and copies == 1:
			var worst := ""
			var worst_d := 0.0
			for i in range(anim.get_track_count()):
				var nk := anim.track_get_key_count(i)
				if nk < 2:
					continue
				var v0 = anim.track_get_key_value(i, 0)
				var v1 = anim.track_get_key_value(i, nk - 1)
				var d := 0.0
				if v0 is Vector3:
					d = (v0 as Vector3).distance_to(v1)
				elif v0 is Vector2:
					d = (v0 as Vector2).distance_to(v1)
				else:
					d = absf(float(v0) - float(v1))
				if d > worst_d:
					worst_d = d
					worst = String(anim.track_get_path(i))
			if worst_d > 0.02:
				_lines.append("⚠ 循环段 %s 首末不一致：%s 差 %.2f（每圈都会跳）" % [seg_name, worst, worst_d])

			# 相机关键帧：位置 / 朝向（由目标点算出欧拉角）/ 焦距
		if _cam_node != null:
			var ct: Dictionary = {}
			for L2 in _layer_list:
				if String(L2.get("type", "")) == "camera" and L2.has("cameraTracks"):
					ct = L2["cameraTracks"]
					break
			if not ct.is_empty():
				var ck: Array = _slice(ct.get("position", []), s, e, false)
				if ck.size() > 1:
					var relc := String(_root.get_path_to(_cam_node))
					var tp := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tp, NodePath(relc + ":position"))
					anim.track_set_interpolation_type(tp, Animation.INTERPOLATION_LINEAR)
					var tr := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tr, NodePath(relc + ":rotation"))
					anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR)
					var tf := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tf, NodePath(relc + ":fov"))
					anim.track_set_interpolation_type(tf, Animation.INTERPOLATION_LINEAR)

					for row in ck:
						var ms2 := float(row[0])
						var pos := Vector3(float(row[1]) - _comp_size.x * 0.5,
							-(float(row[2]) - _comp_size.y * 0.5),
							-float(row[3]))
						var ir := _row_at(ct.get("interest", []), ms2)
						var tgt := Vector3(0.0, 0.0, 0.0)
						if ir.size() >= 4:
							tgt = Vector3(float(ir[1]) - _comp_size.x * 0.5,
								-(float(ir[2]) - _comp_size.y * 0.5),
								-float(ir[3]))
						var euler := Vector3(0.0, 0.0, 0.0)
						var dir := tgt - pos
						if dir.length() > 0.0001:
							euler = Basis.looking_at(dir.normalized(), Vector3.UP).get_euler()
						var zr2 := _row_at(ct.get("zoom", []), ms2)
						var zoom := float(zr2[1]) if zr2.size() >= 2 else 0.0
						var fov := 75.0
						if zoom > 0.0:
							fov = rad_to_deg(2.0 * atan((_comp_size.y * 0.5) / zoom))
						anim.track_insert_key(tp, ms2 / 1000.0, pos)
						anim.track_insert_key(tr, ms2 / 1000.0, euler)
						anim.track_insert_key(tf, ms2 / 1000.0, fov)
						keys += 3

		lib.add_animation(seg_name, anim)

	ap.add_animation_library("", lib)
	ap.root_node = NodePath("..")
	# 记下每段在合成里的起点（毫秒）：遮罩点按合成时间存，
	# 分段起点不为 0 时 mask_apply 要靠它补偏移，否则遮罩会滞后一段
	var seg_starts := {}
	for seg3 in segments:
		seg_starts[String(seg3["name"])] = int(round(float(seg3["start"]) * 1000.0))
	ap.set_meta("ae_seg_starts", seg_starts)

	if segments.size() > 1:
		# 多段：自动挂一个串接节点，按段表顺序播，不用手写代码
		var seq := Node.new()
		seq.name = "AutoSequence"
		seq.set_script(load("res://addons/ae_motion/auto_sequence.gd"))
		var names := PackedStringArray()
		for seg2 in segments:
			names.append(String(seg2["name"]))
		seq.set("player_path", NodePath("../AnimationPlayer"))
		seq.set("sequence", names)
		seq.set("autoplay", _autoplay)
		_root.add_child(seq)
		ap.autoplay = ""
	elif first_name != "" and _autoplay:
		ap.autoplay = first_name

	return [animated, tracks, keys]


func _slice(track: Array, s: float, e: float, loop: bool) -> Array:
	var out: Array = []
	if track.is_empty():
		return out
	# 全程用毫秒整数比较：秒级浮点会让"最后一帧"落在区间外 1/3 毫秒处被切掉
	var s_ms := int(round(s * 1000.0))
	var e_ms := int(round(e * 1000.0))
	for row in track:
		var ms := int(round(float(row[0])))
		if ms >= s_ms and ms <= e_ms:
			var nr: Array = row.duplicate()
			nr[0] = ms - s_ms
			out.append(nr)

	if out.is_empty():
		var only: Array = track[0].duplicate()
		only[0] = 0
		out.append(only)

	out[0][0] = 0

	return out


func _parse_segments(spec: String, total: float) -> Array:
	var segs: Array = []
	var txt := spec.strip_edges().replace("；", ";").replace("，", ";").replace(",", ";")
	if txt != "":
		for chunk in txt.split(";", false):
			var part := chunk.strip_edges()
			if part == "":
				continue
			var loop := false
			var repeat := 0
			var star := part.find("*")
			if star >= 0:
				var tail := part.substr(star + 1).strip_edges()
				part = part.substr(0, star).strip_edges()
				if tail == "":
					loop = true
					repeat = 0
				else:
					var n := int(tail)
					if n > 0:
						loop = true
						repeat = n
			var nm := "seg"
			var range_txt := part
			var colon := part.find(":")
			if colon >= 0:
				nm = part.substr(0, colon).strip_edges()
				range_txt = part.substr(colon + 1).strip_edges()
			var dash := range_txt.find("-")
			if dash < 0:
				continue
			# 填的是帧号，换算成秒
			var a := float(range_txt.substr(0, dash).strip_edges()) / _fps
			var b := float(range_txt.substr(dash + 1).strip_edges()) / _fps
			if b <= a:
				continue
			var used := {}
			for s0 in segs:
				used[String(s0["name"])] = true
			var unique := nm
			var idx := 2
			while used.has(unique):
				unique = "%s_%d" % [nm, idx]
				idx += 1
			segs.append({"name": unique, "start": a, "end": b, "loop": loop, "repeat": repeat})

	if segs.is_empty():
		segs.append({"name": "play", "start": 0.0, "end": total, "loop": false})
	return segs

func _node_for3(idx: int) -> Node:
	if _nodes.has(idx):
		return _nodes[idx]

	var L: Dictionary = _by_index[idx]
	var anchor: Array = L["asset"]["anchor"]
	var n: Node

	var t3 := String(L.get("type", "image"))
	if t3 == "null" or t3 == "camera" or t3 == "light":
		n = Node3D.new()
	else:
		var sp := Sprite3D.new()
		var scol = _solid_color(L)
		sp.pixel_size = 1.0
		sp.centered = false
		sp.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		if scol != null:
			# 纯色层：1×1 白图染色，尺寸靠 scale 撑开
			sp.texture = _white_texture()
			sp.modulate = scol
			var sw := maxf(float(L["asset"]["width"]), 1.0)
			var sh := maxf(float(L["asset"]["height"]), 1.0)
			sp.offset = Vector2(-float(anchor[0]) / sw, -float(anchor[1]) / sh)
			sp.scale = Vector3(sw, sh, 1.0)
		else:
			sp.texture = _texture_for(L)
			sp.offset = Vector2(-float(anchor[0]), -float(anchor[1]))
		sp.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		# 同深度的透明精灵按这个排序：AE 里图层号越小越靠前
		sp.render_priority = 100 - int(L["z"])
		var bl3: Dictionary = L.get("blend", {})
		if String(bl3.get("role", "normal")) != "normal":
			_blend_skipped.append("%s(%s,3D)" % [String(L["name"]), String(bl3.get("mode", "?"))])
		n = sp

	var p0: Array = L["tracks"]["position"][0]
	var z0 := 0.0
	var pz: Array = L["tracks"].get("posZ", [])
	if not pz.is_empty():
		z0 = float(pz[0][1])

	var node3 := n as Node3D
	node3.position = _local3_of(L, Vector2(float(p0[1]), float(p0[2])), z0)

	var s0: Array = L["tracks"]["scale"][0]
	var sz0 := _solid_size(L)
	node3.scale = Vector3(float(s0[1]) * sz0.x, float(s0[2]) * sz0.y, 1.0)

	var rx0 := 0.0
	var ry0 := 0.0
	var r3: Array = L["tracks"].get("rot3d", [])
	if not r3.is_empty():
		rx0 = float(r3[0][1])
		ry0 = float(r3[0][2])
	var rz0 := 0.0
	var r2: Array = L["tracks"]["rotation"]
	if not r2.is_empty():
		rz0 = float(r2[0][1])
	node3.rotation = Vector3(deg_to_rad(-rx0), deg_to_rad(-ry0), deg_to_rad(-rz0))

	if n is Sprite3D:
		var a0: Array = L["tracks"]["alpha"][0]
		var sc0 = _solid_color(L)
		var base0 := Color(1.0, 1.0, 1.0) if sc0 == null else (sc0 as Color)
		(n as Sprite3D).modulate = Color(base0.r, base0.g, base0.b, float(a0[1]))

	n.name = _base_name(String(L["name"]))
	_nodes[idx] = n

	var pid = L.get("parent")
	if pid != null and int(pid) > 0:
		var p := _node_for3(int(pid))
		p.add_child(n)
		n.name = _unique_name(p, String(n.name), n)
	else:
		_world.add_child(n)
		n.name = _unique_name(_world, String(n.name), n)

	return n


func _make_camera3(data: Dictionary) -> void:
	var cam_data: Dictionary = {}
	for L in _layer_list:
		if String(L.get("type", "")) == "camera" and L.has("camera"):
			cam_data = L["camera"]
			break
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	var zoom := float(cam_data.get("zoom", 0.0))
	var cp: Array = cam_data.get("position", [0, 0, 0])
	var ip: Array = cam_data.get("interest", [0, 0])

	cam.position = Vector3(
		float(cp[0]) - _comp_size.x * 0.5,
		-(float(cp[1]) - _comp_size.y * 0.5),
		-float(cp[2]))

	if zoom > 0.0:
		cam.fov = rad_to_deg(2.0 * atan((_comp_size.y * 0.5) / zoom))
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.current = true
	_world.add_child(cam)
	cam.make_current()
	_cam_node = cam
	cam.look_at_from_position(cam.position, Vector3(
		float(ip[0]) - _comp_size.x * 0.5,
		-(float(ip[1]) - _comp_size.y * 0.5),
		0.0), Vector3.UP)


func _build_animation_3d(data: Dictionary, segments: Array) -> Array:
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	_root.add_child(ap)

	var lib := AnimationLibrary.new()
	var animated := 0
	var tracks := 0
	var keys := 0
	var first_name := ""

	for L in _layer_list:
		if not bool(L.get("enabled", true)):
			continue
		if not bool(L.get("isStatic", true)):
			animated += 1

	for seg in segments:
		var s := float(seg["start"])
		var e := float(seg["end"])
		var reps := int(seg.get("repeat", 0))
		var copies := reps if reps > 1 else 1
		var anim := Animation.new()
		anim.length = maxf(e - s, 0.001) * copies
		if bool(seg["loop"]) and copies == 1:
			anim.loop_mode = Animation.LOOP_LINEAR
		var seg_name := String(seg["name"])
		if first_name == "":
			first_name = seg_name

		for L in _layer_list:
			if not bool(L.get("enabled", true)):
				continue
			if bool(L.get("isStatic", true)):
				continue
			if not bool(L.get("threeD", false)):
				continue
			var n = _nodes.get(int(L["index"]))
			if n == null:
				continue
			var rel := String(_root.get_path_to(n))
			var tk: Dictionary = L["tracks"]
			var kp := _slice(tk["position"], s, e, false)
			var kz := _slice(tk.get("posZ", []), s, e, false)
			var kr := _slice(tk["rotation"], s, e, false)
			var k3 := _slice(tk.get("rot3d", []), s, e, false)
			var ks := _slice(tk["scale"], s, e, false)

			# 判断"这一段里有没有变化"要用整条轨道：整条动过、但这段时间是常量时，
			# 也必须建一条单帧轨道，否则播放别的段以后这里会停在旧姿态
			var has_pos := _varies(tk["position"], 3) or _varies(tk.get("posZ", []), 2)
			var has_rot := _varies(tk["rotation"], 2) or _varies(tk.get("rot3d", []), 3)
			var has_scl := _varies(tk["scale"], 3)
			if not (has_pos or has_rot or has_scl):
				continue

			# 关键帧时间网格取这一层最密的通道，不能跟着 position 走
			var grid: Array = kp
			for cand in [kz, k3, kr, ks]:
				if (cand as Array).size() > grid.size():
					grid = cand

			var t_pos := -1
			if has_pos:
				t_pos = anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t_pos, NodePath(rel + ":position"))
				anim.track_set_interpolation_type(t_pos, Animation.INTERPOLATION_LINEAR)
				tracks += 1
			var t_rot := -1
			if has_rot:
				t_rot = anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t_rot, NodePath(rel + ":rotation"))
				anim.track_set_interpolation_type(t_rot, Animation.INTERPOLATION_LINEAR)
				tracks += 1
			var t_scl := -1
			if has_scl:
				t_scl = anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(t_scl, NodePath(rel + ":scale"))
				anim.track_set_interpolation_type(t_scl, Animation.INTERPOLATION_LINEAR)
				tracks += 1

			for row in grid:
				var ms := float(row[0])
				var pr := _row_at(kp, ms)
				var x := float(pr[1]) if not pr.is_empty() else 0.0
				var y := float(pr[2]) if not pr.is_empty() else 0.0
				var z := 0.0
				var zr := _row_at(kz, ms)
				if not zr.is_empty():
					z = float(zr[1])

				if t_pos >= 0:
					var v3 := _local3_of(L, Vector2(x, y), z)
					anim.track_insert_key(t_pos, ms / 1000.0, v3)
					keys += 1

				if t_rot >= 0:
					var rx := 0.0
					var ry := 0.0
					var r3r := _row_at(k3, ms)
					if not r3r.is_empty():
						rx = float(r3r[1])
						ry = float(r3r[2])
					var rz := 0.0
					var rrr := _row_at(kr, ms)
					if not rrr.is_empty():
						rz = float(rrr[1])
					anim.track_insert_key(t_rot, ms / 1000.0, Vector3(
						deg_to_rad(-rx), deg_to_rad(-ry), deg_to_rad(-rz)))
					keys += 1

				if t_scl >= 0:
					var sr := _row_at(ks, ms)
					if not sr.is_empty():
						var m3 := _solid_size(L)
						anim.track_insert_key(t_scl, ms / 1000.0, Vector3(
							float(sr[1]) * m3.x, float(sr[2]) * m3.y, 1.0))
						keys += 1

			# 透明度：Sprite3D 走 modulate:a（之前 3D 路径完全没建这条轨道）
			if _varies(tk["alpha"], 2):
				var ka3 := _slice(tk["alpha"], s, e, false)
				var ta := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(ta, NodePath(rel + ":modulate:a"))
				anim.track_set_interpolation_type(ta, Animation.INTERPOLATION_LINEAR)
				for row in ka3:
					anim.track_insert_key(ta, float(row[0]) / 1000.0, float(row[1]))
					keys += 1
				tracks += 1

		# 2D 层：屏幕空间坐标 = 自身 + 父级链位置
		for L in _layer_list:
			if bool(L.get("threeD", false)):
				continue
			# ★ 2026-11-26：静态层也可能「是序列要从 inPoint 起播」或「只在 [in,out) 内显示」，
			#   所以不能因为 isStatic 就整层跳过（爆炸特效就是 static 的 111 帧序列）。
			var in_w := float(L.get("inPoint", 0.0))
			var out_w := float(L.get("outPoint", anim.length))
			var win_partial := in_w > 0.0001 or out_w < anim.length - 0.0001
			var n2 = _nodes.get(int(L["index"]))
			# ★ 2026-11-25：以前只认 Sprite2D，序列层（AnimatedSprite2D）会被整段跳过
			#   → 位置/旋转/缩放/透明度轨道全都没有，序列永远停在首帧的 alpha。
			if n2 == null or not (n2 is Node2D):
				continue
			if bool(L.get("isStatic", true)) and not win_partial and not (n2 is AnimatedSprite2D):
				continue
			var rel2 := String(_root.get_path_to(n2))
			var t2k: Dictionary = L["tracks"]

			var kp2 := _slice(t2k["position"], s, e, false)
			if _varies(kp2, 3):
				var tp := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(tp, NodePath(rel2 + ":position"))
				anim.track_set_interpolation_type(tp, Animation.INTERPOLATION_LINEAR)
				for row in kp2:
					anim.track_insert_key(tp, float(row[0]) / 1000.0,
						_local_of(L, Vector2(float(row[1]), float(row[2]))))
					keys += 1
				tracks += 1

			var kr2 := _slice(t2k["rotation"], s, e, false)
			if _varies(kr2, 2):
				var tr := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(tr, NodePath(rel2 + ":rotation"))
				anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR)
				for row in kr2:
					anim.track_insert_key(tr, float(row[0]) / 1000.0, deg_to_rad(float(row[1])))
					keys += 1
				tracks += 1

			# ★ 2D 层的缩放轨道以前完全没建（相机合成走这一支）：
			#   「标题」在 AE 里是 27.2 倍 → 1 倍的缩小动画，丢了就永远停在首帧的 27 倍，
			#   看起来就是「标题大得离谱」（2026-11-25 现场）。
			var ks2 := _slice(t2k["scale"], s, e, false)
			if _varies(t2k["scale"], 3):
				if not _varies(ks2, 3):
					ks2 = [ks2[0]]
				var ts := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(ts, NodePath(rel2 + ":scale"))
				anim.track_set_interpolation_type(ts, Animation.INTERPOLATION_LINEAR)
				var smul2 := _solid_size(L)
				for row in ks2:
					anim.track_insert_key(ts, float(row[0]) / 1000.0,
						Vector2(float(row[1]) * smul2.x, float(row[2]) * smul2.y))
					keys += 1
				tracks += 1

			# ── 序列层：从 inPoint 开始按帧推进（不依赖 autoplay）──
			if n2 is AnimatedSprite2D:
				var asp := n2 as AnimatedSprite2D
				var fc := 0
				if asp.sprite_frames != null:
					fc = asp.sprite_frames.get_frame_count("default")
				if fc > 0:
					var in_s := float(L.get("inPoint", 0.0))
					var spd := 60.0
					if asp.sprite_frames != null:
						spd = asp.sprite_frames.get_animation_speed("default")
					if spd <= 0.01:
						spd = 60.0
					var tfr := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tfr, NodePath(rel2 + ":frame"))
					anim.track_set_interpolation_type(tfr, Animation.INTERPOLATION_NEAREST)
					anim.track_insert_key(tfr, 0.0, 0)
					if in_s > 0.0:
						anim.track_insert_key(tfr, maxf(in_s - 0.001, 0.0), 0)
					var fi := 0
					while fi < fc:
						var tt := in_s + float(fi) / spd
						if tt > anim.length + 0.0001:
							break
						anim.track_insert_key(tfr, tt, fi)
						fi += 1
					keys += fi
					tracks += 1

			# ── 可见性窗口：AE 里图层只在 [inPoint, outPoint) 里存在（in_w/out_w 在循环头算好）──
			var ka2 := _slice(t2k["alpha"], s, e, false)
			# 分段内恒定也要保留：前一段/合成首帧可能是另一透明度。
			if not ka2.is_empty() and _varies(t2k["alpha"], 2):
				if not _varies(ka2, 2):
					ka2 = [ka2[0]]
				var ta := anim.add_track(Animation.TYPE_VALUE)
				anim.track_set_path(ta, NodePath(rel2 + ":self_modulate:a"))
				anim.track_set_interpolation_type(ta, Animation.INTERPOLATION_LINEAR)
				for row in ka2:
					anim.track_insert_key(ta, float(row[0]) / 1000.0, float(row[1]))
					keys += 1
				tracks += 1
			if win_partial:
				# 已经有 alpha 轨就用它，没有就新建一条；窗口外一律 0
				var tw := -1
				for ti in anim.get_track_count():
					if String(anim.track_get_path(ti)) == rel2 + ":self_modulate:a":
						tw = ti
						break
				if tw < 0:
					tw = anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tw, NodePath(rel2 + ":self_modulate:a"))
					anim.track_set_interpolation_type(tw, Animation.INTERPOLATION_LINEAR)
					var nk := anim.track_get_key_count(tw)
					if nk == 0:
						anim.track_insert_key(tw, 0.0, 0.0)
						anim.track_insert_key(tw, maxf(in_w, 0.0), 1.0)
						anim.track_insert_key(tw, out_w, 0.0)
					tracks += 1
				# 在窗口边界补 0，让边界外一定看不见
				if in_w > 0.0001:
					anim.track_insert_key(tw, 0.0, 0.0)
					anim.track_insert_key(tw, maxf(in_w - 0.02, 0.0), 0.0)
				if out_w < anim.length:
					anim.track_insert_key(tw, out_w, 0.0)
					anim.track_insert_key(tw, anim.length, 0.0)

		# 循环段：首末值不一致 = 每圈都会跳，直接报出来
		if bool(seg["loop"]) and copies == 1:
			var worst := ""
			var worst_d := 0.0
			for i in range(anim.get_track_count()):
				var nk := anim.track_get_key_count(i)
				if nk < 2:
					continue
				var v0 = anim.track_get_key_value(i, 0)
				var v1 = anim.track_get_key_value(i, nk - 1)
				var d := 0.0
				if v0 is Vector3:
					d = (v0 as Vector3).distance_to(v1)
				elif v0 is Vector2:
					d = (v0 as Vector2).distance_to(v1)
				else:
					d = absf(float(v0) - float(v1))
				if d > worst_d:
					worst_d = d
					worst = String(anim.track_get_path(i))
			if worst_d > 0.02:
				_lines.append("⚠ 循环段 %s 首末不一致：%s 差 %.2f（每圈都会跳）" % [seg_name, worst, worst_d])


		# 相机关键帧：位置 / 朝向（由目标点算出欧拉角）/ 焦距
		if _cam_node != null:
			var ct: Dictionary = {}
			for L2 in _layer_list:
				if String(L2.get("type", "")) == "camera" and L2.has("cameraTracks"):
					ct = L2["cameraTracks"]
					break
			if not ct.is_empty():
				var ck: Array = _slice(ct.get("position", []), s, e, false)
				if ck.size() > 1:
					var relc := String(_root.get_path_to(_cam_node))
					var tp := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tp, NodePath(relc + ":position"))
					anim.track_set_interpolation_type(tp, Animation.INTERPOLATION_LINEAR)
					var tr := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tr, NodePath(relc + ":rotation"))
					anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR)
					var tf := anim.add_track(Animation.TYPE_VALUE)
					anim.track_set_path(tf, NodePath(relc + ":fov"))
					anim.track_set_interpolation_type(tf, Animation.INTERPOLATION_LINEAR)

					for row in ck:
						var ms2 := float(row[0])
						var pos := Vector3(float(row[1]) - _comp_size.x * 0.5,
							-(float(row[2]) - _comp_size.y * 0.5),
							-float(row[3]))
						var ir := _row_at(ct.get("interest", []), ms2)
						var tgt := Vector3(0.0, 0.0, 0.0)
						if ir.size() >= 4:
							tgt = Vector3(float(ir[1]) - _comp_size.x * 0.5,
								-(float(ir[2]) - _comp_size.y * 0.5),
								-float(ir[3]))
						var euler := Vector3(0.0, 0.0, 0.0)
						var dir := tgt - pos
						if dir.length() > 0.0001:
							euler = Basis.looking_at(dir.normalized(), Vector3.UP).get_euler()
						var zr2 := _row_at(ct.get("zoom", []), ms2)
						var zoom := float(zr2[1]) if zr2.size() >= 2 else 0.0
						var fov := 75.0
						if zoom > 0.0:
							fov = rad_to_deg(2.0 * atan((_comp_size.y * 0.5) / zoom))
						anim.track_insert_key(tp, ms2 / 1000.0, pos)
						anim.track_insert_key(tr, ms2 / 1000.0, euler)
						anim.track_insert_key(tf, ms2 / 1000.0, fov)
						keys += 3

		lib.add_animation(seg_name, anim)

	ap.add_animation_library("", lib)
	ap.root_node = NodePath("..")
	# 记下每段在合成里的起点（毫秒）：遮罩点按合成时间存，
	# 分段起点不为 0 时 mask_apply 要靠它补偏移，否则遮罩会滞后一段
	var seg_starts := {}
	for seg3 in segments:
		seg_starts[String(seg3["name"])] = int(round(float(seg3["start"]) * 1000.0))
	ap.set_meta("ae_seg_starts", seg_starts)

	if segments.size() > 1:
		var seq := Node.new()
		seq.name = "AutoSequence"
		seq.set_script(load("res://addons/ae_motion/auto_sequence.gd"))
		var names := PackedStringArray()
		for seg2 in segments:
			names.append(String(seg2["name"]))
		seq.set("player_path", NodePath("../AnimationPlayer"))
		seq.set("sequence", names)
		seq.set("autoplay", _autoplay)
		_root.add_child(seq)
		ap.autoplay = ""
	elif first_name != "" and _autoplay:
		ap.autoplay = first_name

	return [animated, tracks, keys]


func _save() -> int:
	_set_owner(_root, _root)
	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err != OK:
		return err

	var dir := _out_scene.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

	var err2 := ResourceSaver.save(ps, _out_scene)
	_root.free()
	return err2


func _set_owner(n: Node, owner_root: Node) -> void:
	for c in n.get_children():
		c.owner = owner_root
		_set_owner(c, owner_root)


func _varies(track: Array, dims: int) -> bool:
	if track.size() <= 1:
		return false
	var first: Array = track[0]
	for i in range(1, track.size()):
		var row: Array = track[i]
		for d in range(1, dims):
			if absf(float(row[d]) - float(first[d])) > 0.0005:
				return true
	return false


func _base_name(raw: String) -> String:
	var nm := raw.get_slice("/", 0)
	nm = nm.get_basename()
	for ch in [".", ":", "@", "#", "\"", "%", "\n", "\r", "\t"]:
		nm = nm.replace(ch, "_")
	nm = nm.strip_edges()
	if nm == "":
		nm = "layer"
	return nm


func _norm(s: String) -> String:
	var out := s.to_lower()
	for ch in [" ", "-", "_", ".", "(", ")", "（", "）"]:
		out = out.replace(ch, "")
	return out


func _unique_name(parent: Node, base: String, self_node: Node) -> String:
	var nm := base
	var i := 2
	while true:
		var existing := parent.get_node_or_null(NodePath(nm))
		if existing == null or existing == self_node:
			return nm
		nm = "%s_%d" % [base, i]
		i += 1
	return nm


func _is_comp_sized(sf: SpriteFrames) -> bool:
	if sf.get_frame_count("default") == 0:
		return false
	var tex := sf.get_frame_texture("default", 0)
	if tex == null:
		return false
	var ts := tex.get_size()
	return absf(ts.x - _comp_size.x) <= 2.0 and absf(ts.y - _comp_size.y) <= 2.0


func _check_frames_size(sf: SpriteFrames, asset: Dictionary, layer_name: String) -> void:
	if sf.get_frame_count("default") == 0:
		return
	var tex := sf.get_frame_texture("default", 0)
	if tex == null:
		return
	var ts := tex.get_size()
	var w := float(asset.get("width", 0))
	var h := float(asset.get("height", 0))
	if w <= 0.0 or h <= 0.0:
		return
	if _is_comp_sized(sf):
		return
	if absf(ts.x - w) > 2.0 or absf(ts.y - h) > 2.0:
		_frames_size_mismatch.append("%s：序列帧 %dx%d，图层边界 %dx%d" % [
			layer_name, int(ts.x), int(ts.y), int(w), int(h)
		])


func _apply_loop(data: Dictionary, s: float, e: float) -> void:
	var dur := e - s
	var end_ms := int(round(dur * 1000.0))
	for L in data.get("layers", []):
		var tracks: Dictionary = L.get("tracks", {})
		for ch in ["position", "rotation", "scale", "alpha"]:
			var arr: Array = tracks.get(ch, [])
			if arr.is_empty():
				continue

			var out: Array = []
			for row in arr:
				var t := float(row[0]) / 1000.0
				if t + 0.0001 >= s and t - 0.0001 <= e:
					var nr: Array = row.duplicate()
					nr[0] = int(round((t - s) * 1000.0))
					out.append(nr)

			if out.is_empty():
				var only: Array = arr[0].duplicate()
				only[0] = 0
				out.append(only)

			var first: Array = out[0]
			first[0] = 0

			var last: Array = out[out.size() - 1]
			if int(last[0]) >= end_ms - 1:
				# 区间正好有末帧：把它的值换成首帧的值
				last[0] = end_ms
				for i in range(1, last.size()):
					last[i] = first[i]
			else:
				# 区间里没有末帧：补一个和首帧一样的
				var extra: Array = first.duplicate()
				extra[0] = end_ms
				out.append(extra)

			tracks[ch] = out

	data["clip"]["length"] = dur


func _repeat_rows(rows: Array, reps: int, dur: float) -> Array:
	if reps <= 1:
		return rows
	var out: Array = []
	for r in range(reps):
		var off := int(round(r * dur * 1000.0))
		for row in rows:
			var nr: Array = row.duplicate()
			nr[0] = int(nr[0]) + off
			out.append(nr)
	return out


func _row_at(rows: Array, ms: float) -> Array:
	if rows.is_empty():
		return []
	var best: Array = rows[0]
	var bd := absf(float(rows[0][0]) - ms)
	for row in rows:
		var d := absf(float(row[0]) - ms)
		if d < bd:
			bd = d
			best = row
	return best

## 父级链的 2D 复合变换（自上而下）：T(pos − anchor) 再叠加 scale / rotation。
## 只累加 position 会漏掉父级 scale —— 父级 scale=1.03 时 y 会偏 40px。
func _ancestor_xform(L: Dictionary) -> Transform2D:
	var chain: Array = []
	var pid = L.get("parent")
	var guard := 0
	while pid != null and int(pid) > 0 and guard < 32:
		chain.push_front(int(pid))
		var P: Dictionary = _by_index[int(pid)]
		pid = P.get("parent")
		guard += 1

	var xf := Transform2D.IDENTITY
	for id in chain:
		var P: Dictionary = _by_index[id]
		var pp: Array = P["tracks"]["position"][0]
		var ps: Array = P["tracks"]["scale"][0]
		var pr: Array = P["tracks"]["rotation"][0]
		var pa: Array = P.get("asset", {}).get("anchor", [0, 0])
		# 先建“旋转+缩放”的线性部分（origin 为 0，scaled 不会挪动原点），再设平移
		var t := Transform2D(deg_to_rad(float(pr[1])), Vector2.ZERO)
		t = t.scaled(Vector2(float(ps[1]), float(ps[2])))
		t.origin = Vector2(float(pp[1]) - float(pa[0]), float(pp[2]) - float(pa[1]))
		xf = xf * t
	return xf


func _ancestor_offset(L: Dictionary) -> Vector2:
	return _ancestor_xform(L).origin


# ── 坐标换算的唯一入口 ───────────────────────────────────────────────
# 全项目只有这里决定「一个图层的合成坐标该写成什么」。
# 这套判断以前抄了 6 份（_node_for、_node_for2d、_node_for3、
# _build_animation 的 2D/3D 两段、_build_animation_3d 的 2D/3D 两段），
# 改一处漏五处，所以「父级变换叠两遍」这个 bug 反复复发。
# 新增任何建节点/写轨道的路径，都必须调这两个函数，不要再自己算。

func _is_3d_root(L: Dictionary) -> bool:
	var p = L.get("parent")
	return p == null or int(p) <= 0


func _local_of(L: Dictionary, comp_pos: Vector2) -> Vector2:
	var i := int(L["index"])
	if _parented2d.has(i):
		# 挂着 2D 父级：父级变换由场景树自动施加，这里只减父级锚点
		if bool(_comp_space_layers.get(i, false)):
			return comp_pos
		return comp_pos - _parent_anchor(L)
	# 没挂上（父级是 3D 节点或根本没有父级）：把祖先链变换烘进坐标
	return _ancestor_xform(L) * comp_pos


func _local3_of(L: Dictionary, comp_pos: Vector2, z: float) -> Vector3:
	# 3D 顶层按合成中心归零，子层已经是父级局部空间，只做 Y/Z 翻转
	if _is_3d_root(L):
		return Vector3(comp_pos.x - _comp_size.x * 0.5,
			-(comp_pos.y - _comp_size.y * 0.5), -z)
	return Vector3(comp_pos.x, -comp_pos.y, -z)


func _node_for2d(idx: int) -> Node:
	if _nodes.has(idx):
		return _nodes[idx]

	var L: Dictionary = _by_index[idx]
	var t2 := String(L.get("type", "image"))
	if t2 == "camera" or t2 == "light":
		var stub := Node2D.new()
		stub.name = _base_name(String(L["name"]))
		_nodes[idx] = stub
		_root2d.add_child(stub)
		return stub

	# ★ 图片序列层：带相机的合成（_use3d）以前只建静态 Sprite2D，序列整段丢失
	#   （2026-11-25 现场：三段帧序列导入后只剩一段 / 背景整段没进来）。
	#   这里和 2D 合成那条路保持一致：按层名的 [起始-结束] 取序列前缀 → AnimatedSprite2D。
	var frames_name := String(L.get("frames", ""))
	if frames_name == "":
		var seq_prefix := _sequence_prefix(String(L["name"]))
		if seq_prefix != "":
			frames_name = seq_prefix

	var sc2 = _solid_color(L)
	var n: Node2D
	if t2 == "null":
		# 空对象（null 层）：只当变换/父级用，不建贴图（它自带的蒙版对画面没意义）
		n = Node2D.new()
	elif frames_name != "":
		var asp := AnimatedSprite2D.new()
		asp.sprite_frames = _build_sprite_frames(frames_name, bool(L.get("framesLoop", true)))
		var seq_count := _sequence_frame_count(String(L["name"]))
		if seq_count > 0 and asp.sprite_frames.get_frame_count("default") > seq_count:
			while asp.sprite_frames.get_frame_count("default") > seq_count:
				asp.sprite_frames.remove_frame("default", asp.sprite_frames.get_frame_count("default") - 1)
		var layer_dur := float(L.get("outPoint", 0.0)) - float(L.get("inPoint", 0.0))
		var fc := asp.sprite_frames.get_frame_count("default")
		if fc > 0 and layer_dur > 0.01:
			asp.sprite_frames.set_animation_speed("default", float(fc) / layer_dur)
		asp.animation = "default"
		# ★ 不自动播：AE 的图层有 inPoint（入点），autoplay 会从场景 0 秒就开始播，
		#   结果「该出现时已经播了一半」（2026-11-26 现场：爆炸特效时间不对）。
		#   改由动画里的 :frame 轨道从 inPoint 开始推进。
		asp.autoplay = ""
		asp.centered = false
		var fa: Dictionary = L["asset"]
		var fanchor: Array = fa["anchor"]
		_check_frames_size(asp.sprite_frames, fa, String(L["name"]))
		if _is_comp_sized(asp.sprite_frames):
			# 整帧序列的像素已经是合成空间的：节点位置 = 合成坐标，
			# 所以要用 offset 把锚点抵掉，否则整张会被推到合成中心右下（2026-11-25 现场）
			asp.offset = -Vector2(float(fanchor[0]), float(fanchor[1]))
			_comp_space_layers[idx] = true
		else:
			asp.offset = -Vector2(float(fanchor[0]), float(fanchor[1]))
		n = asp
	else:
		var sp := Sprite2D.new()
		sp.centered = false

		var a: Array = L["asset"]["anchor"]
		var wj := float(L["asset"]["width"])
		var hj := float(L["asset"]["height"])
		if sc2 != null:
			sp.texture = _white_texture()
			sp.self_modulate = sc2
			sp.offset = Vector2(-float(a[0]) / maxf(wj, 1.0), -float(a[1]) / maxf(hj, 1.0))
			sp.scale = Vector2(maxf(wj, 1.0), maxf(hj, 1.0))
		else:
			sp.texture = _texture_for(L)
			var ts := Vector2(wj, hj)
			if sp.texture != null:
				ts = sp.texture.get_size()
			sp.offset = -(Vector2(float(a[0]), float(a[1])) - (Vector2(wj, hj) - ts))
		n = sp

	var host: Node2D = _root2d
	if int(L["z"]) > int(_mid_3d_z):
		host = _root2d_back

	# 父级也是 2D 层时，保留层级（父级动，子层跟着动）；否则按合成坐标摆放
	var p0: Array = L["tracks"]["position"][0]
	var pid2 = L.get("parent")
	var parent2d: Node = null
	if pid2 != null and int(pid2) > 0:
		_node_for(int(pid2))   # 先确保父级节点已创建
		var pn = _nodes.get(int(pid2))
		if pn != null and pn is CanvasItem and not (pn is Node3D):
			parent2d = pn
	if parent2d != null:
		_parented2d[idx] = true
	n.position = _local_of(L, Vector2(float(p0[1]), float(p0[2])))
	n.z_index = 100 - int(L["z"])

	var s0: Array = L["tracks"]["scale"][0]
	var sz2 := _solid_size(L)
	n.scale = Vector2(float(s0[1]) * sz2.x, float(s0[2]) * sz2.y)
	var r0: Array = L["tracks"]["rotation"][0]
	n.rotation = deg_to_rad(float(r0[1]))
	var al: Array = L["tracks"]["alpha"][0]
	var basec := Color(1.0, 1.0, 1.0) if sc2 == null else (sc2 as Color)
	n.self_modulate = Color(basec.r, basec.g, basec.b, float(al[1]))

	_apply_blend2d(n, L)
	# ★ 蒙版：相机合成这条路以前完全不处理 masks（2026-11-25 现场：卷轴1 的蒙版丢了）
	var wrap2 = null
	if t2 != "null":
		wrap2 = _apply_masks2d(n, L)
	if wrap2 != null:
		n = wrap2
	n.name = _base_name(String(L["name"]))
	_nodes[idx] = n
	if parent2d != null:
		parent2d.add_child(n)
		n.name = _unique_name(parent2d, String(n.name), n)
	else:
		host.add_child(n)
		n.name = _unique_name(host, String(n.name), n)
	return n

func _solid_color(L: Dictionary) -> Variant:
	# 只有 type=solid 的图层才是"色块"；null 也可能是纯色源，但它是空物体
	if String(L.get("type", "")) != "solid":
		return null
	var a: Dictionary = L.get("asset", {})
	if a.has("color"):
		var c: Array = a["color"]
		return Color(float(c[0]), float(c[1]), float(c[2]), 1.0)
	return null


func _white_texture() -> Texture2D:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex

func _solid_size(L: Dictionary) -> Vector2:
	if _solid_color(L) == null:
		return Vector2.ONE
	return Vector2(maxf(float(L["asset"]["width"]), 1.0), maxf(float(L["asset"]["height"]), 1.0))

func _blend_mode_for(mode: String) -> int:
	match mode.to_upper():
		"ADD", "LINEAR_DODGE", "LINEAR_LIGHT", "COLOR_DODGE":
			return CanvasItemMaterial.BLEND_MODE_ADD
		"MULTIPLY", "COLOR_BURN", "CLASSIC_COLOR_BURN":
			return CanvasItemMaterial.BLEND_MODE_MUL
		"SUBTRACT", "DIFFERENCE":
			return CanvasItemMaterial.BLEND_MODE_SUB
		_:
			return -1


const BLEND_SHADER_PATH := "res://addons/ae_motion/blend_screen.gdshader"

# 需要屏幕纹理的模式 → 着色器里的常量
const BLEND_SHADER_MODES := {
	"SCREEN": 1, "CLASSIC_SCREEN": 1, "OVERLAY": 2, "SOFT_LIGHT": 3, "HARD_LIGHT": 4,
	"COLOR_DODGE": 5, "COLOR_BURN": 6, "DIFFERENCE": 7, "EXCLUSION": 8,
	"DARKEN": 9, "DARKER_COLOR": 9, "LIGHTEN": 10, "LIGHTER_COLOR": 10, "VIVID_LIGHT": 11, "LINEAR_LIGHT": 12,
	"PIN_LIGHT": 13, "HARD_MIX": 14, "DIVIDE": 15, "LINEAR_BURN": 16,
}


func _apply_blend2d(n: Node, L: Dictionary) -> void:
	var blend: Dictionary = L.get("blend", {})
	var mode := String(blend.get("mode", "NORMAL")).to_upper()
	var role := String(blend.get("role", "normal"))

	# 第一档：Godot 内置混合，零开销
	var bm := _blend_mode_for(mode)
	if bm >= 0 and n is CanvasItem:
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = bm
		(n as CanvasItem).material = mat
		_blend_applied.append("%s(%s)" % [String(L["name"]), mode])
		return

	# 第二档：需要底图的模式，走屏幕纹理着色器
	if BLEND_SHADER_MODES.has(mode) and n is CanvasItem:
		var sh: Shader = load(BLEND_SHADER_PATH)
		if sh == null:
			_blend_skipped.append("%s(%s,缺着色器)" % [String(L["name"]), mode])
			return
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("mode", int(BLEND_SHADER_MODES[mode]))
		(n as CanvasItem).material = sm

		# 该层之前必须有一次 BackBufferCopy，否则拿不到底图
		var parent := n.get_parent()
		if parent != null:
			var bb := BackBufferCopy.new()
			bb.name = "BBCopy_" + String(n.name)
			bb.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
			parent.add_child(bb)
			parent.move_child(bb, n.get_index())
		_blend_applied.append("%s(%s,着色器)" % [String(L["name"]), mode])
		return

	if role != "normal":
		_blend_skipped.append("%s(%s)" % [String(L["name"]), mode])


func _blend_mode_for3(mode: String) -> int:
	match mode.to_upper():
		"ADD", "LINEAR_DODGE", "LINEAR_LIGHT", "COLOR_DODGE":
			return BaseMaterial3D.BLEND_MODE_ADD
		"MULTIPLY", "COLOR_BURN", "CLASSIC_COLOR_BURN":
			return BaseMaterial3D.BLEND_MODE_MUL
		"SUBTRACT", "DIFFERENCE":
			return BaseMaterial3D.BLEND_MODE_SUB
		_:
			return -1


func _apply_blend3(sp: Sprite3D, L: Dictionary) -> void:
	var blend: Dictionary = L.get("blend", {})
	var mode := String(blend.get("mode", "NORMAL"))
	var bm := _blend_mode_for3(mode)
	if bm < 0:
		if String(blend.get("role", "normal")) != "normal":
			_blend_skipped.append("%s(%s)" % [String(L["name"]), mode])
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = sp.texture
	mat.albedo_color = sp.modulate
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.blend_mode = bm
	sp.material_override = mat
	_blend_applied.append("%s(%s)" % [String(L["name"]), mode])

func _parent_anchor(L: Dictionary) -> Vector2:
	var pid = L.get("parent")
	if pid == null or int(pid) <= 0:
		return Vector2.ZERO
	var P: Dictionary = _by_index.get(int(pid), {})
	if P.is_empty():
		return Vector2.ZERO
	var pa: Array = P.get("asset", {}).get("anchor", [0, 0])
	return Vector2(float(pa[0]), float(pa[1]))

func _build_mask_drivers() -> void:
	if _mask_drivers.is_empty():
		return
	# 用 SubViewport + Polygon2D 把蒙版画成纹理：着色器只采一次，成本与点数无关
	var holder := Node2D.new()
	holder.name = "Masks"
	_root.add_child(holder)
	for d in _mask_drivers:
		# 一个图层可以挂多个蒙版：全部收进 mask_list，按 AE 里的顺序叠起来
		var src_masks: Array = d.get("masks", [])
		if src_masks.is_empty() and d.has("mask"):
			src_masks = [d["mask"]]
		var mask_list: Array = []
		var feather_max := 0.0
		for mm in src_masks:
			var frames: Array = mm.get("compFrames", [])
			if frames.is_empty():
				# 静止蒙版没有逐帧数据，用单帧撑起来
				var cp: Array = mm.get("compPoints", mm.get("points", []))
				if cp.size() >= 3:
					frames = [[0.0, cp]]
			if frames.is_empty():
				_mask_skipped.append("%s(%s,缺蒙版点)" % [String(d["layer"]), String(mm.get("name", "?"))])
				continue
			var op_keys: Array = mm.get("opacityKeys", [])
			mask_list.append({"frames": frames, "mode": String(mm.get("mode", "ADD")),
				"opacity": float(mm.get("opacity", 100.0)) / 100.0,
				"inverted": bool(mm.get("inverted", false)),
				"opacityKeys": op_keys})
			# 羽化按像素给，取各蒙版里最大的那个
			var fv = mm.get("feather", 0.0)
			if fv is Array and fv.size() >= 1:
				feather_max = maxf(feather_max, maxf(float(fv[0]), float(fv[1]) if fv.size() > 1 else 0.0))
			elif fv is float or fv is int:
				feather_max = maxf(feather_max, float(fv))
		if mask_list.is_empty():
			continue
		var vp := SubViewport.new()
		vp.name = _unique_name(holder, _base_name(String(d["layer"])), null)
		# 遮罩视口用半分辨率：边缘略软，开销降到 1/4
		vp.size = Vector2i(int(_comp_size.x * 0.5), int(_comp_size.y * 0.5))
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.set_script(load("res://addons/ae_motion/mask_rig.gd"))
		vp.set("mask_list", mask_list)
		vp.set("comp_size", _comp_size)
		vp.set("feather", feather_max)
		holder.add_child(vp)
		# 自动把遮罩接到被裁的图层上：挂 mask_apply.gd，由它在 _ready 里
		# 建材质并绑定 vp.get_texture()。不在编辑期直接塞 ViewportTexture，
		# 因为那种纹理存盘后路径容易失效。
		var target = d.get("node")
		if target != null and target is CanvasItem:
			var ci := target as CanvasItem
			ci.set_script(load("res://addons/ae_motion/mask_apply.gd"))
			ci.set("mask_viewport", ci.get_path_to(vp))
			ci.set("invert", false)
			_mask_applied.append("%s → %s（自动绑定，%d 个蒙版）" % [String(d["layer"]), vp.name, mask_list.size()])
			continue
		_mask_applied.append("%s → %s（%d 个蒙版）" % [String(d["layer"]), vp.name, mask_list.size()])

## 音频层 → AudioStreamPlayer（挂 ae_audio.gd，由它跟着 AnimationPlayer 的播放头播）。
## 素材必须已经在 res:// 下：导出器会把 AE 里的 wav/mp3 拷到 json 的 audio.dir。
func _build_audio(data: Dictionary) -> void:
	var audio_layers: Array = []
	for L in _layer_list:
		if String(L.get("type", "")) == "audio":
			audio_layers.append(L)
	if audio_layers.is_empty():
		return
	var base_res := "res://Cailiao/Voice/音效/AE/"
	var ad = data.get("audio", {})
	if ad is Dictionary and String(ad.get("dir", "")) != "":
		base_res = String(ad["dir"])
	if not base_res.ends_with("/"):
		base_res += "/"
	for L in audio_layers:
		if bool(L.get("audioSkip", false)):
			continue
		var fname := String(L.get("audioFile", ""))
		if fname == "":
			fname = String(L.get("asset", {}).get("source", ""))
		var label := String(L.get("name", "audio"))
		# 导出器支持两种写法：audioResFile = 完整 res:// 路径（用户填的，不拷贝），
		# 否则 audioFile = 文件名，拼在 data.audio.dir 后面。
		var direct := String(L.get("audioResFile", ""))
		var path := ""
		if direct != "":
			path = direct
			if fname == "":
				fname = direct.get_file()
		else:
			if fname == "":
				_missing_audio.append("%s（AE 里没有源文件）" % label)
				continue
			path = base_res + fname
		if not ResourceLoader.exists(path):
			_missing_audio.append("%s（缺 %s）" % [label, path])
			continue
		var st := ResourceLoader.load(path) as AudioStream
		if st == null:
			_missing_audio.append("%s（%s 不是音频）" % [label, path])
			continue
		var p := AudioStreamPlayer.new()
		p.name = _unique_name(_root, _base_name(label), null)
		p.set_script(load("res://addons/ae_motion/ae_audio.gd"))
		p.stream = st
		# 时间窗：AE 里音频"看得见"的部分是 [inPoint, outPoint)；
		# startTime 早于 inPoint 的那一段是被裁掉的素材开头（trim）。
		var in_s := float(L.get("inPoint", 0.0))
		var start_s := float(L.get("startTime", in_s))
		var out_s := float(L.get("outPoint", in_s + st.get_length()))
		var at_ms := maxf(0.0, in_s * 1000.0)
		# srcAtIn = 这一层入点处对应的素材时间。导出器会算好（含开了时间重映射的情况）；
		# 老 JSON 没有这个字段时退回 inPoint - startTime。
		var src_in := float(L.get("srcAtIn", -1.0))
		if src_in < 0.0:
			src_in = maxf(0.0, in_s - start_s)
		var trim_ms := maxf(0.0, src_in * 1000.0)
		var dur_ms := maxf(0.0, (out_s - in_s) * 1000.0)
		# 跳过开头静音：用户在对齐时发现素材前面有几秒静音，填了秒数后
		# 从「静音之后」开始播，图层起点不变（at_ms 不动，只加 trim）。
		var skip_ms := maxf(0.0, float(L.get("audioSkipMs", 0.0)))
		if skip_ms > 0.0:
			trim_ms += skip_ms
			if trim_ms >= st.get_length() * 1000.0:
				_missing_audio.append("%s（跳过静音 %.2fs 超过素材长度 %.2fs）" % [
					label, skip_ms / 1000.0, st.get_length()])
				continue
			if dur_ms > 0.0:
				dur_ms = maxf(0.0, dur_ms - skip_ms)
		p.set("at_ms", at_ms)
		p.set("trim_ms", trim_ms)
		p.set("dur_ms", dur_ms)
		p.set("level_db", float(L.get("level", 0.0)))
		p.set("level_keys", L.get("levelKeys", []))
		p.set("audio_on", bool(L.get("audioEnabled", true)))
		_root.add_child(p)
		_audio_applied.append("%s ← %s（%.2fs 起，%.2fs 长）" % [
			String(p.name), fname, at_ms / 1000.0, dur_ms / 1000.0
		])
		if p.get("audio_on") == false:
			_lines.append("音频 %s 在 AE 里是关着的，导入后不会响" % String(p.name))

## 从 "转场_[00000-00025].png" 里取出 "转场_"，不是序列就返回空串
func _sequence_prefix(layer_name: String) -> String:
	var bracket := layer_name.find("[")
	if bracket <= 0:
		return ""
	var close := layer_name.find("]", bracket)
	if close < 0:
		return ""
	var inner := layer_name.substr(bracket + 1, close - bracket - 1)
	if inner.find("-") < 0:
		return ""
	var prefix := layer_name.substr(0, bracket)
	if prefix.strip_edges() == "":
		return ""
	return prefix


## 在素材目录里递归找 <prefix><数字>.png，按数字排序后返回路径数组
func _find_sequence(prefix: String) -> Array:
	var found: Array = []
	_scan_sequence_dir(_art_dir, prefix, found)
	found.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	return found


func _scan_sequence_dir(dir_path: String, prefix: String, out: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if dir.current_is_dir():
			if not f.begins_with("."):
				_scan_sequence_dir(dir_path.path_join(f), prefix, out)
		else:
			var lower := f.to_lower()
			if lower.ends_with(".png") and f.begins_with(prefix):
				out.append(dir_path.path_join(f))
		f = dir.get_next()
	dir.list_dir_end()

## "转场_[00000-00025].png" → 26；解析不出来返回 0
func _sequence_frame_count(layer_name: String) -> int:
	var bracket := layer_name.find("[")
	if bracket < 0:
		return 0
	var close := layer_name.find("]", bracket)
	if close < 0:
		return 0
	var inner := layer_name.substr(bracket + 1, close - bracket - 1)
	var dash := inner.find("-")
	if dash < 0:
		return 0
	var a := int(inner.substr(0, dash))
	var b := int(inner.substr(dash + 1))
	if b < a:
		return 0
	return b - a + 1

## 静态 UI 贴图使用无损来保留边缘，序列沿用素材的压缩设置。
## 两者都关闭自动 3D 压缩和 mipmap，以保持重导前后的显示方式。
func _normalize_texture_import(tex_path: String, preserve_compression: bool = false) -> void:
	var imp := tex_path + ".import"
	if not FileAccess.file_exists(imp):
		return
	var rf := FileAccess.open(imp, FileAccess.READ)
	if rf == null:
		return
	var txt := rf.get_as_text()
	rf.close()
	var out := txt
	if not preserve_compression:
		out = out.replace("compress/mode=2", "compress/mode=0")
		out = out.replace("compress/mode=4", "compress/mode=0")
	out = out.replace("mipmaps/generate=true", "mipmaps/generate=false")
	out = out.replace("detect_3d/compress_to=1", "detect_3d/compress_to=0")
	if out == txt:
		return
	var wf := FileAccess.open(imp, FileAccess.WRITE)
	if wf == null:
		return
	wf.store_string(out)
	wf.close()
	_tex_fixed.append(tex_path.get_file())
	if Engine.is_editor_hint():
		var efs := EditorInterface.get_resource_filesystem()
		if efs != null:
			efs.update_file(tex_path)
