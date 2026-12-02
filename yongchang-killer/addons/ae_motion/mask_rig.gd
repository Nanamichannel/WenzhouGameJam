extends SubViewport
##
## mask_rig.gd —— 把 AE 的蒙版画成一张遮罩纹理
##
## 由导入器按「被裁图层」创建，放在 `Masks/<图层名>` 下，一个图层一个视口，
## 视口里每个蒙版是一个 Polygon2D：
##   ADD        → 加白（并集：蒙版里显示、蒙版外隐藏）
##   SUBTRACT   → 减白（挖洞）
##   DIFFERENCE → 奇偶（盖一次隐藏、盖两次又显示，就是 AE 的异或）
## 多个蒙版按 AE 里的顺序叠，所以「一个图层挂多个蒙版」不会再只吃第一个。
##
## 时间：mask_apply.gd 每帧把 AnimationPlayer 的播放头喂进 set_time(ms)，
## 所以蒙版跟着动画走；默认不自己走（autoplay=false）。
##

@export var mask_list: Array = []        # [{ "frames": [[ms, [[x,y],...]], ...], "mode": "ADD" }]
@export var frames: Array = []           # 兼容：单个蒙版的老用法
@export var comp_size := Vector2(1920.0, 1080.0)
@export var autoplay := false
@export var loop := false

## AE 的 Difference（异或）蒙版：盖一次隐藏、盖两次又显示。
## 这时不能用「并集/差集」，要按每个像素被几个蒙版盖住来算奇偶，
## 所以每个蒙版只贡献 1/8 的 alpha，累加后在 mask_tex 里还原成次数。
@export var parity := false

## 蒙版羽化（合成像素）。AE 里羽化过的蒙版边缘是慢慢过渡的，
## 不羽化就会变成一条硬边，看着就像「本来不该有的东西冒出来了」。
@export var feather := 0.0

const PARITY_STEP := 1.0 / 8.0

var _layers: Array = []
var _t := 0.0


func _ready() -> void:
	# ★ 2026-11-18 性能：以前是 UPDATE_ALWAYS —— 4 个 1920x1080 蒙版视口**每帧重渲染**，
	#   哪怕牌桌阶段根本没在播播报（用户反馈卡顿）。改成 ONCE：只有 set_time() 时才画一次。
	render_target_update_mode = SubViewport.UPDATE_ONCE
	transparent_bg = true
	_build()
	set_time(0.0)


## 按 mask_list 建出每个蒙版对应的 Polygon2D
func _build() -> void:
	for c in get_children():
		c.queue_free()
	_layers.clear()

	var src: Array = mask_list
	if src.is_empty() and not frames.is_empty():
		src = [{"frames": frames, "mode": "ADD"}]

	# 只要有一个 Difference 蒙版，整层就按奇偶算
	for m0 in src:
		if String(m0.get("mode", "ADD")) == "DIFFERENCE":
			parity = true
			break

	for m in src:
		# 蒙版不透明度：0 表示这个蒙版等于不存在（AE 里就是什么都不显示）
		var op := clampf(float(m.get("opacity", 1.0)), 0.0, 1.0)
		var inv := bool(m.get("inverted", false)) and not parity
		if inv:
			# 反转蒙版 = 「整层留下、多边形里挖掉」：先铺满整个合成，再减掉多边形。
			# 以前直接把反转蒙版丢掉，图层就整张露出来（2026-11-20 用户反馈的鸭子.png）。
			var full := Polygon2D.new()
			full.polygon = PackedVector2Array([
				Vector2.ZERO, Vector2(size.x, 0.0),
				Vector2(size.x, size.y), Vector2(0.0, size.y)
			])
			full.color = Color(1, 1, 1, op)
			var fm := CanvasItemMaterial.new()
			fm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			full.material = fm
			add_child(full)
			_layers.append({"poly": full, "frames": [], "static_poly": full.polygon,
				"opacity": op, "opacity_keys": []})
		var poly := Polygon2D.new()
		var cm := CanvasItemMaterial.new()
		if parity:
			# 每个蒙版只加一点 alpha，叠加后 alpha 正比于「被盖住的次数」
			poly.color = Color(1, 1, 1, PARITY_STEP * op)
			cm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		else:
			poly.color = Color(1, 1, 1, op)
			# 减白用 SUB：目标里已经把 a 减到 0，mask_tex 采样的是 alpha，正好是挖洞
			cm.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB \
				if inv or String(m.get("mode", "ADD")) == "SUBTRACT" \
				else CanvasItemMaterial.BLEND_MODE_ADD
		poly.material = cm
		add_child(poly)
		_layers.append({"poly": poly, "frames": m.get("frames", []),
			"opacity": op, "opacity_keys": m.get("opacityKeys", [])})


## 把蒙版定位到指定毫秒（多个蒙版一起更新）
func set_time(ms: float) -> void:
	if _layers.is_empty():
		_build()
	for e in _layers:
		var poly: Polygon2D = e["poly"]
		if poly == null or not is_instance_valid(poly):
			continue
		var pts := _polygon_at(e["frames"], ms)
		if pts.is_empty() and e.has("static_poly"):
			# 反转蒙版前面铺的那张「整屏」多边形：位置固定，不随时间变
			pts = e["static_poly"]
		poly.polygon = pts
		# 蒙版不透明度也可以是关键帧动画，所以每帧重算一次
		var op := _opacity_at(e, ms)
		var c := poly.color
		if parity:
			c.a = PARITY_STEP * op
		else:
			c.a = op
		poly.color = c
	# 内容更新了才重渲染一次（配合 _ready 里的 UPDATE_ONCE，静态时零渲染开销）
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _polygon_at(fr: Array, ms: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if fr.is_empty():
		return out
	# 找到「前一帧 a」和「后一帧 b」，在两者之间按时间线性插值。
	# ★ 2026-11-25：以前是直接取前一帧（阶梯），而导出的动蒙版是**关键帧稀疏**的
	#   （比如 6 个关键帧铺 30 秒），不插值就会一跳一跳。
	var a: Array = fr[0]
	var b: Array = fr[0]
	for i in range(fr.size()):
		if float(fr[i][0]) <= ms:
			a = fr[i]
			b = fr[mini(i + 1, fr.size() - 1)]
		else:
			b = fr[i]
			break
	var k := Vector2(float(size.x), float(size.y)) / comp_size
	var pa := _pts_of(a[1], k)
	var w := 0.0
	var ta := float(a[0])
	var tb := float(b[0])
	if tb > ta:
		w = clampf((ms - ta) / (tb - ta), 0.0, 1.0)
	if w > 0.0 and b != a:
		var pb := _pts_of(b[1], k)
		# 顶点数一致才插值（拓扑变了就保持前一帧）
		if pb.size() == pa.size():
			for i in range(pa.size()):
				out.append(pa[i].lerp(pb[i], w))
		else:
			out = pa
	else:
		out = pa
	# AE 里蒙版缩放做到 0 时是「什么都没有」，而 Polygon2D 会把退化多边形
	# 光栅化成一条 1px 的线，看起来就像蒙版还在。面积几乎为 0 就当空处理。
	if _area_of(out) < 1.0:
		return PackedVector2Array()
	return out


## 一帧蒙版的点列表 → 视口坐标（k = 视口尺寸 / 合成尺寸）
func _pts_of(src: Array, k: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(src.size()):
		var p = src[i]
		if p is String:
			var parts := String(p).split(" ", false)
			if parts.size() >= 2:
				out.append(Vector2(float(parts[0]), float(parts[1])) * k)
		elif p is Array or p is PackedFloat32Array:
			out.append(Vector2(float(p[0]), float(p[1])) * k)
	return out


## 取某个时刻的蒙版不透明度（0~1）
func _opacity_at(e: Dictionary, ms: float) -> float:
	var keys: Array = e.get("opacity_keys", [])
	if keys.is_empty():
		return clampf(float(e.get("opacity", 1.0)), 0.0, 1.0)
	var v := float(keys[0][1])
	for k in keys:
		if float(k[0]) <= ms:
			v = float(k[1])
		else:
			break
	return clampf(v / 100.0, 0.0, 1.0)


## 鞋带公式求面积（绝对值）
func _area_of(pts: PackedVector2Array) -> float:
	var n := pts.size()
	if n < 3:
		return 0.0
	var s := 0.0
	for i in range(n):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5


## 拿到遮罩纹理（ViewportTexture），直接喂给 mask_tex 着色器
func get_mask_texture() -> Texture2D:
	return get_texture()


## 蒙版总时长（毫秒）：取所有蒙版里最晚的那一帧
func duration_ms() -> float:
	var best := 0.0
	for e in _layers:
		var fr: Array = e["frames"]
		if not fr.is_empty():
			best = maxf(best, float(fr[fr.size() - 1][0]))
	return best


func _process(delta: float) -> void:
	if not autoplay or _layers.is_empty():
		# ★ 2026-11-18 性能：autoplay=false 的 rig 只由 mask_apply 调 set_time 驱动，
		#   自己不需要每帧跑 → 直接停掉（否则 4 个蒙版视口每帧白进一次 _process）
		set_process(false)
		return
	_t += delta * 1000.0
	var total := duration_ms()
	if total > 0.0 and _t > total:
		_t = fmod(_t, total) if loop else total
	set_time(_t)
