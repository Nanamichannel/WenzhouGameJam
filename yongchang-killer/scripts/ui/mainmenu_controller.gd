extends Node2D
##
## 主界面交互控制器
##
## 挂在 scenes/主界面.tscn 的根上，子节点 $背景 是 AE 导入生成的
## res://generated/背景.tscn（自带一个 AnimationPlayer、动画名 "play"，60fps、30 秒时间轴）。
##
## 设计要点：
##   1. 导入出来的动画是「一条 30 秒时间轴，所有图层挤在一起」，而这里需要的是
##      多个互不干扰的片段（背景循环 / 进场 / 三个悬浮 / 卷轴进出）。
##      所以运行期按轨道路径把 "play" 拆成若干 Animation，各自只动自己那几个图层。
##   2. 所有片段都保持 AE 的**原始时间轴**（不做裁剪），这样遮罩（mask_apply 跟着
##      AnimationPlayer 的播放头走）自动和卷轴对齐。
##   3. 背景用**独立的第二个 AnimationPlayer** 循环播放，任何交互都不影响它。
##
## 帧号（AE 60fps）：
##   进场动画        0   ~ 117
##   悬浮进场保留 AE 原轨道，停留时循环末尾完整的 51 帧周期。
##   卷轴进场        411 ~ 521   （点「图鉴」后）
##   卷轴退场        551 ~ 614   （右键退出后）

const INITIAL_PICK := preload("res://ui/screens/initial_pick/initial_pick.tscn")
const ScrollStack = preload("res://scripts/ui/menu_scroll_stack.gd")
const MenuAtmosphere = preload("res://scripts/ui/menu_atmosphere.gd")
const START_EXIT_END := 446.0
const MENU_EXIT_NAMES := ["T1", "T2", "T3", "标题", "开始游戏", "图鉴", "设置"]
const FPS := 60.0

const INTRO_END := 117.0
const HOVER_LOOP_FRAMES := 51.0
const SCROLL_IN_A := 411.0
const SCROLL_IN_B := 521.0
const SCROLL_OUT_A := 551.0
const SCROLL_OUT_B := 616.0
const SCROLL_SPEED := 2.2

enum State { INTRO, IDLE, SCROLL_IN, SCROLLED, SCROLL_OUT, START_EXIT, PICK }

var _ap: AnimationPlayer            # 主播放器（拆出来的片段都挂它）
var _bgp: AnimationPlayer           # 背景专用（独立循环）
var _hover_player: AnimationPlayer
var _title_player: AnimationPlayer
var _title: Sprite2D
var _title_layers: Array[CanvasItem] = []
var _title_time := 0.0
var _title_intro_end := INTRO_END / FPS
var _title_fade: Tween
var _hover_fades := {}
var _gen: Node                      # 导入生成的场景根

var _bg_node: Node = null
var _scroll_nodes: Array[CanvasItem] = []
var _intro_nodes: Array[Node] = []
var _hover_nodes: Array[Node] = []   # [开始游戏, 设置, 图鉴] 三个悬浮层
var _hover_for := {}                 # 按钮名 → 悬浮层节点
var _btn_sprite := {}                # 按钮名 → 精灵节点（手动命中测试用）

var _state := State.INTRO
var _clip_t := 0.0                   # 当前片段在时间轴上的秒数
var _clip_to := 0.0
var _clip_name := ""
var _clip_loop: Vector2 = Vector2(-1, -1)
var _clip_done := Callable()

var _hover_btn := ""
var _hover_t := 0.0
var _hover_seen := {}
var _src_anim := ""
var _hover_win := {}                  # 按钮名 → Vector2(该层在时间轴上的起止秒)
var _mouse_vp := Vector2(-1, -1)
var _prev_left := false
var _prev_right := false
var _starting := false
var _pick_stage: Node2D
var _scroll_stack: ScrollStack
var _scroll_exit_queued := false
var _scroll_camera_filter: Control.MouseFilter
var _atmosphere: MenuAtmosphere


func _ready() -> void:
	_gen = get_node_or_null("背景")
	if _gen == null:
		push_error("主界面：找不到子场景 背景")
		return
	var atmosphere := MenuAtmosphere.new()
	atmosphere.name = "开始页面氛围"
	add_child(atmosphere)
	atmosphere.configure()
	_atmosphere = atmosphere
	_pick_stage = _gen.get_node_or_null("总页面") as Node2D
	if _pick_stage != null:
		_pick_stage.hide()
		var pick_player := _pick_stage.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if pick_player != null:
			pick_player.stop()
	_ap = _gen.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _ap == null:
		push_error("主界面：生成场景里没有 AnimationPlayer")
		return
	if _ap.has_animation_library(""):
		# 拆出的运行时片段属于当前菜单实例，返回主菜单时仍从源轨道重新拆分。
		var library := _ap.get_animation_library("").duplicate() as AnimationLibrary
		_ap.remove_animation_library("")
		_ap.add_animation_library("", library)
	_collect_nodes()
	_scroll_stack = ScrollStack.new()
	add_child(_scroll_stack)
	var paper := _gen.get_node_or_null("2D后层/Sprites2D后")
	if paper != null:
		_scroll_stack.configure(paper)
	_build_clips()
	_build_hotspots()
	_start_intro()


# ---------------------------------------------------------------- 节点收集
func _collect_nodes() -> void:
	_hover_nodes.clear()
	_scroll_nodes.clear()
	_intro_nodes.clear()
	_title_layers.clear()
	var stack: Array[Node] = [_gen]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm := String(n.name)
		if n is AnimatedSprite2D or n is Sprite2D:
			if nm.begins_with("背景"):
				_bg_node = n
			elif nm.begins_with("卷轴") or nm.begins_with("卷柄"):
				_scroll_nodes.append(n as CanvasItem)
			elif n is AnimatedSprite2D and _is_hover_layer(n):
				_hover_nodes.append(n)
			elif nm.begins_with("标题") or nm.begins_with("T1") or nm.begins_with("T2") \
					or nm.begins_with("T3") or nm.begins_with("爆炸") \
					or nm.begins_with("开始游戏") or nm.begins_with("设置") or nm.begins_with("图鉴"):
				_intro_nodes.append(n)
			if nm.begins_with("标题") or nm.begins_with("爆炸"):
				_title_layers.append(n as CanvasItem)
		for c in n.get_children():
			stack.append(c)
	# 三个悬浮层按 y 坐标对到三个按钮
	var btn_y := {}
	for nm in ["开始游戏", "设置", "图鉴"]:
		var b := _find_by_prefix(nm)
		if b is Node2D:
			btn_y[nm] = (b as Node2D).position.y
	for h in _hover_nodes:
		var hy := (h as Node2D).position.y
		var best := ""
		var bestd := 1e9
		for nm in btn_y.keys():
			var d: float = absf(float(btn_y[nm]) - hy)
			if d < bestd:
				bestd = d
				best = nm
		_hover_for[best] = h
	# 光带放回全部按钮下方，进场轨道和悬浮循环保持原样。
	var button_bottom := 4096
	for name in btn_y:
		button_bottom = mini(button_bottom, (_find_by_prefix(name) as CanvasItem).z_index)
	for hover in _hover_nodes:
		hover.z_index = button_bottom - 2
	_title = _find_by_prefix("标题") as Sprite2D
	print("[主界面] 背景=%s 卷轴层=%d 进图层=%d 悬浮层=%d 映射=%s" % [
		_bg_node.name if _bg_node else "无", _scroll_nodes.size(), _intro_nodes.size(),
		_hover_nodes.size(), str(_hover_for.keys())])


func _is_hover_layer(n: Node) -> bool:
	if not (n is AnimatedSprite2D):
		return false
	var asp := n as AnimatedSprite2D
	if asp.sprite_frames == null:
		return false
	if asp.sprite_frames.get_frame_count("default") <= 0:
		return false
	var t := asp.sprite_frames.get_frame_texture("default", 0)
	return t != null and String(t.resource_path).find("鼠标悬浮") >= 0


func _find_by_prefix(prefix: String) -> Node:
	var stack: Array[Node] = [_gen]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name).begins_with(prefix) and (n is Sprite2D or n is AnimatedSprite2D):
			return n
		for c in n.get_children():
			stack.append(c)
	return null


# ---------------------------------------------------------------- 拆片段
func _build_clips() -> void:
	# 动画名不是固定的：导入面板的「分段」决定名字（单段叫 "seg"，分段模式叫 idle/play…）
	var names := _ap.get_animation_list()
	if names.is_empty():
		push_error("主界面：生成场景里没有任何动画")
		return
	_src_anim = String(names[0])
	var src := _ap.get_animation(_src_anim)
	if src == null:
		push_error("主界面：动画 '%s' 不存在" % _src_anim)
		return
	print("[主界面] 源动画名 = ", _src_anim, "  长度=", src.length, "s 轨道=", src.get_track_count())

	_add_clip(src, "bg", func(p: String) -> bool: return p.begins_with("2D后层/Sprites2D后/背景"))
	_add_clip(src, "intro", func(p: String) -> bool:
		return p.contains("/T1") or p.contains("/T2") or p.contains("/T3") \
			or p.contains("开始游戏") or p.contains("设置") or p.contains("图鉴"))
	# 塔和按钮使用原卷轴退场轨道；标题与配套特效独立播放并共同淡出。
	_add_clip(src, "scroll", func(p: String) -> bool:
		return p.contains("卷柄") or p.contains("/卷轴1") or p.contains("/卷轴2") or p.contains("/卷轴3") \
			or p.contains("/T1") or p.contains("/T2") or p.contains("/T3") \
			or p.contains("开始游戏") or p.contains("设置") or p.contains("图鉴"))
	var exit_paths: Array[String] = []
	_match_second_scroll_fade()
	for node_name in MENU_EXIT_NAMES:
		if node_name == "标题":
			continue
		var node := _find_by_prefix(node_name)
		if node != null:
			exit_paths.append(String(_gen.get_path_to(node)))
	_add_clip(src, "start_exit", func(path: String) -> bool:
		return path.get_slice(":", 0) in exit_paths)

	_title_player = _independent_player("TitlePlayer")
	_add_clip(src, "title_intro", func(p: String) -> bool:
		return p.contains("/标题:") or p.contains("爆炸"), _title_player)
	# 爆炸序列比按钮进场长，必须保留至其最后一帧，不能停在第117帧。
	var title_animation := _title_player.get_animation("title_intro")
	for track in title_animation.get_track_count():
		if String(title_animation.track_get_path(track)).ends_with(":frame"):
			var count := title_animation.track_get_key_count(track)
			if count > 0:
				_title_intro_end = maxf(_title_intro_end,
					title_animation.track_get_key_time(track, count - 1) + 1.0 / FPS)
	_hover_player = _independent_player("HoverPlayer")
	for nm in ["开始游戏", "设置", "图鉴"]:
		var h: Node = _hover_for.get(nm)
		if h == null:
			continue
		var hname := String(h.name)
		_add_clip(src, "hover_" + nm, func(p: String) -> bool: return p.begins_with("2D后层/Sprites2D后/" + hname), _hover_player)

	# 悬停层在 30 秒时间轴上各自只占一小段（in/out 裁过），
	# 读 :frame 轨道的首末关键帧时间得到自己的窗口
	for nm in _hover_for.keys():
		var clip: String = "hover_" + String(nm)
		var anim: Animation = _hover_player.get_animation(clip)
		if anim == null:
			continue
		for i in anim.get_track_count():
			if String(anim.track_get_path(i)).ends_with(":frame"):
				var nk := anim.track_get_key_count(i)
				if nk > 1:
					# 第 0 个关键帧是「时间轴 0 秒先停在第一帧」的占位键，
					# 真正的起点是第一个 frame>=1 的关键帧（= AE 的 inPoint）
					var t0 := anim.track_get_key_time(i, nk - 1)
					for k in nk:
						if int(anim.track_get_key_value(i, k)) >= 1:
							t0 = anim.track_get_key_time(i, k)
							break
					_hover_win[nm] = Vector2(t0, anim.track_get_key_time(i, nk - 1))
		if _hover_win.has(nm):
			print("[主界面] 悬停 %s 时间窗 = %.2f~%.2fs" % [nm, _hover_win[nm].x, _hover_win[nm].y])

	# 背景：独立播放器，整段循环
	_bgp = AnimationPlayer.new()
	_bgp.name = "BgPlayer"
	_gen.add_child(_bgp)
	_bgp.root_node = NodePath("..")
	var bg: Animation = _ap.get_animation("bg")
	if bg != null:
		bg.loop_mode = Animation.LOOP_LINEAR
		_add_anim(_bgp, "bg", bg)
		_bgp.play("bg")


func _match_second_scroll_fade() -> void:
	var anim := _ap.get_animation("scroll")
	var second := -1
	var third := -1
	for track in anim.get_track_count():
		var path := String(anim.track_get_path(track))
		if path.ends_with("/卷轴2:self_modulate:a"):
			second = track
		elif path.ends_with("/卷轴3:self_modulate:a"):
			third = track
	if second < 0 or third < 0:
		return
	# Preserve the second sheet's start and opacity; use the third sheet's fade curve.
	var start := 483.0 / FPS
	var reference_start := 488.0 / FPS
	var reference_end := 514.0 / FPS
	var end := start + reference_end - reference_start
	var target := float(anim.value_track_interpolate(second, reference_end))
	var reference_target := float(anim.value_track_interpolate(third, reference_end))
	for key in anim.track_get_key_count(second):
		var time := anim.track_get_key_time(second, key)
		if time < start - 0.001 or time > end + 0.001:
			continue
		var sample := clampf(reference_start + time - start, reference_start, reference_end)
		var alpha := float(anim.value_track_interpolate(third, sample))
		anim.track_set_key_value(second, key, alpha * target / reference_target)


func _add_anim(player: AnimationPlayer, name: String, a: Animation) -> void:
	if player.has_animation_library(""):
		player.get_animation_library("").add_animation(name, a)
	else:
		var lib := AnimationLibrary.new()
		lib.add_animation(name, a)
		player.add_animation_library("", lib)


func _independent_player(name: String) -> AnimationPlayer:
	var player := AnimationPlayer.new()
	player.name = name
	_gen.add_child(player)
	player.root_node = NodePath("..")
	return player


func _add_clip(src: Animation, name: String, pred: Callable, player: AnimationPlayer = null) -> void:
	var a := Animation.new()
	a.length = src.length
	a.loop_mode = Animation.LOOP_NONE
	var n := src.get_track_count()
	for i in n:
		var path := String(src.track_get_path(i))
		if not pred.call(path):
			continue
		var t := a.add_track(src.track_get_type(i))
		a.track_set_path(t, src.track_get_path(i))
		a.track_set_interpolation_type(t, src.track_get_interpolation_type(i))
		a.track_set_interpolation_loop_wrap(t, src.track_get_interpolation_loop_wrap(i))
		var kc := src.track_get_key_count(i)
		for k in kc:
			a.track_insert_key(t, src.track_get_key_time(i, k),
				src.track_get_key_value(i, k), src.track_get_key_transition(i, k))
	_add_anim(_ap if player == null else player, name, a)


# ---------------------------------------------------------------- 热区
func _build_hotspots() -> void:
	# 不用 Control 热区：这台机器的 DPI 缩放会把 Control 的矩形放大 1.5 倍，
	# 和精灵对不上，鼠标永远点不到。改成每帧自己算「鼠标在不在按钮的绘制矩形里」，
	# 两边都用 viewport 像素坐标，缩放/拉伸都不影响。
	for nm in ["开始游戏", "设置", "图鉴"]:
		var spr := _find_by_prefix(nm)
		if spr != null:
			_btn_sprite[nm] = spr
	print("[主界面] 按钮命中测试节点: ", _btn_sprite.keys())


## 视口像素坐标 → 落在哪个按钮上（""=没有）
func _hit_test(vp_pos: Vector2) -> String:
	for nm in _btn_sprite.keys():
		var spr: Node2D = _btn_sprite[nm]
		if not is_instance_valid(spr) or not spr.is_visible_in_tree():
			continue
		if spr.self_modulate.a <= 0.05 or spr.modulate.a <= 0.05:
			continue
		var xf := spr.get_global_transform_with_canvas()
		var local := xf.affine_inverse() * vp_pos
		var sz := Vector2(275, 76)
		var off := Vector2.ZERO
		if spr is Sprite2D:
			var s2 := spr as Sprite2D
			if s2.texture != null:
				sz = s2.texture.get_size()
			off = s2.offset
		elif spr is AnimatedSprite2D:
			var a2 := spr as AnimatedSprite2D
			if a2.sprite_frames != null and a2.sprite_frames.get_frame_count("default") > 0:
				var tx := a2.sprite_frames.get_frame_texture("default", 0)
				if tx != null:
					sz = tx.get_size()
			off = a2.offset
		var r := Rect2(off, sz)        # centered=false，所以本地矩形就是 offset 起、纹理大小
		if r.has_point(local):
			return nm
	return ""


# ---------------------------------------------------------------- 状态机
func _start_intro() -> void:
	if _title_fade != null and _title_fade.is_valid():
		_title_fade.kill()
	for layer in _title_layers:
		layer.modulate.a = 1.0
	_title_time = 0.0
	_title_player.play("title_intro")
	_title_player.pause()
	_title_player.seek(0.0, true)
	_atmosphere.show_page(&"menu", 0.45)
	_set_state(State.INTRO)
	_play_clip("intro", 0.0, INTRO_END, Vector2(-1, -1), func() -> void:
		_set_state(State.IDLE)
		_hold("intro", INTRO_END))


func _set_state(s: State) -> void:
	_state = s
	var show_scroll := s == State.SCROLL_IN or s == State.SCROLLED or s == State.SCROLL_OUT
	for layer in _scroll_nodes:
		# 状态使用 modulate，卷轴原有的 self_modulate 淡入淡出轨道独立播放。
		layer.modulate.a = 1.0 if show_scroll else 0.0
		layer.visible = show_scroll
	_scroll_stack.update_visibility(show_scroll)


func _play_clip(name: String, from_frame: float, to_frame: float,
		loop_frames: Vector2, done: Callable) -> void:
	_clip_name = name
	_clip_t = from_frame / FPS
	_clip_to = to_frame / FPS
	_clip_loop = loop_frames
	_clip_done = done
	if _ap.current_animation != name:
		_ap.play(name)
	_ap.pause()
	_apply_clip_t()


func _hold(name: String, frame: float) -> void:
	_clip_name = name
	_clip_t = frame / FPS
	_clip_to = _clip_t
	_clip_loop = Vector2(-1, -1)
	_clip_done = Callable()
	if _ap.current_animation != name:
		_ap.play(name)
	_ap.pause()
	_apply_clip_t()


func _apply_clip_t() -> void:
	if _clip_name == "":
		return
	_ap.seek(_clip_t, true)


# ---------------------------------------------------------------- 每帧推进
func _process(delta: float) -> void:
	_advance_clip(delta)
	if _title_player != null:
		_title_time = minf(_title_time + delta, _title_intro_end)
		_title_player.seek(_title_time, true)
	_poll_hover()
	_poll_clicks()
	_advance_hover(delta)


## 直接查鼠标按键状态做边沿检测：不依赖输入事件路由（Control 抢事件、
## 编辑器内嵌窗口、DPI 缩放都不会影响，实测最稳）
func _poll_clicks() -> void:
	var l := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var r := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if l and not _prev_left:
		var mp := get_viewport().get_mouse_position() if get_viewport() != null else Vector2.ZERO
		if _mouse_vp.x >= 0.0:
			mp = _mouse_vp
		_activate_button(_hit_test(mp))
	if r and not _prev_right:
		if _state == State.SCROLLED:
			_exit_scroll()
	_prev_left = l
	_prev_right = r


## 每帧看鼠标压着哪个按钮（用 viewport 像素坐标，和 DPI/拉伸无关）
func _poll_hover() -> void:
	if get_viewport() == null:
		return
	var mp := _mouse_vp
	if mp.x < 0.0:
		mp = get_viewport().get_mouse_position()
	var hit := _hit_test(mp)
	if _state not in [State.INTRO, State.IDLE]:
		hit = ""
	if hit == _hover_btn:
		return
	if _hover_btn != "":
		_hide_hover()
	if hit != "":
		_on_btn_hover(hit)


func _advance_clip(delta: float) -> void:
	if _clip_name == "" or _clip_done.is_null():
		return
	_clip_t += delta * (SCROLL_SPEED if _clip_name=="scroll" else 1.0)
	if _clip_loop.x >= 0.0 and _clip_t >= _clip_loop.y / FPS:
		var span := (_clip_loop.y - _clip_loop.x) / FPS
		_clip_t = _clip_loop.x / FPS + fmod(_clip_t - _clip_loop.x / FPS, span)
		_apply_clip_t()
		return
	if _clip_t >= _clip_to:
		_clip_t = _clip_to
		_apply_clip_t()
		var cb := _clip_done
		_clip_done = Callable()
		_clip_loop = Vector2(-1, -1)
		cb.call()
		return
	_apply_clip_t()


# ---------------------------------------------------------------- 悬浮
func _on_btn_hover(btn: String) -> void:
	if _state not in [State.INTRO, State.IDLE]:
		return
	if _hover_btn == btn:
		return
	if _hover_btn != "":
		_hide_hover()
	_hover_btn = btn
	var node: Node2D = _hover_for.get(btn)
	if node == null:
		return
	var fading: Tween = _hover_fades.get(node)
	if fading != null and fading.is_valid():
		fading.kill()
	# 同一时刻只允许一个悬浮层在场上
	for k in _hover_for.keys():
		var h: Node2D = _hover_for[k]
		if h != node:
			h.self_modulate.a = 0.0
			h.visible = false
	node.visible = true
	node.self_modulate.a = 1.0
	# 首次进入保留原始进场；再次悬浮保持原来的直接进入循环行为。
	var w: Vector2 = _hover_win.get(btn, Vector2.ZERO)
	var end := w.y + 1.0 / FPS
	_hover_t = end - HOVER_LOOP_FRAMES / FPS if _hover_seen.has(btn) else w.x


func _on_btn_unhover(btn: String) -> void:
	if _hover_btn != btn:
		return
	_hide_hover()


func _hide_hover() -> void:
	var node: Node2D = _hover_for.get(_hover_btn)
	_hover_btn = ""
	if node == null:
		return
	var tw := create_tween()
	_hover_fades[node] = tw
	tw.tween_property(node, "self_modulate:a", 0.0, 0.12)
	tw.tween_callback(func() -> void:
		node.visible = false)


func _advance_hover(delta: float) -> void:
	if _hover_btn == "":
		return
	var node: Node2D = _hover_for.get(_hover_btn)
	if node == null:
		return
	var clip := "hover_" + _hover_btn
	if _hover_player.get_animation(clip) == null:
		return
	if _hover_player.current_animation != clip:
		_hover_player.play(clip)
	var w: Vector2 = _hover_win.get(_hover_btn, Vector2.ZERO)
	# 最后一帧也应完整显示一帧；循环使用实际纹理的完整周期，不能按旧合成比例截取。
	var he := w.y + 1.0 / FPS
	var hi := he - HOVER_LOOP_FRAMES / FPS
	_hover_t += delta
	if _hover_t >= he:
		_hover_t = hi + fmod(_hover_t - he, he - hi)
	if _hover_t >= hi:
		_hover_seen[_hover_btn] = true
	_hover_player.seek(_hover_t + 0.00001, true)
	_hover_player.pause()
	# 导出轨道在循环边界会舍入掉首帧；只在循环段按整数帧取纹理。
	if _hover_t >= hi and node is AnimatedSprite2D:
		var sprite := node as AnimatedSprite2D
		var count := sprite.sprite_frames.get_frame_count(sprite.animation)
		var phase := int(floor((_hover_t - hi) * FPS + 0.00001)) % int(HOVER_LOOP_FRAMES)
		sprite.frame = maxi(0, count - int(HOVER_LOOP_FRAMES)) + phase
	node.self_modulate.a = 1.0

# ---------------------------------------------------------------- 点击
func _on_btn_input(event: InputEvent, btn: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_activate_button(btn)


func _activate_button(btn: String) -> bool:
	if _state not in [State.INTRO, State.IDLE] or _starting:
		return false
	var button: Sprite2D = _btn_sprite.get(btn)
	if button == null or not button.is_visible_in_tree() or button.self_modulate.a <= 0.05:
		return false
	match btn:
		"开始游戏":
			var app := get_node_or_null("/root/App")
			if app == null:
				return false
			_starting = true
			_start_pick_transition()
			return true
		"图鉴":
			return _enter_scroll(ScrollStack.GUIDES)
		"设置":
			return _enter_scroll(ScrollStack.SETTINGS)
	return false

func _start_pick_transition() -> void:
	_fade_title_for_exit()
	_atmosphere.show_page(&"none", (START_EXIT_END - SCROLL_IN_A) / FPS)
	_hide_hover()
	_set_state(State.START_EXIT)
	# 菜单图层到第 446 帧已退场，卷轴时间轴剩余部分不用播。
	_play_clip("start_exit", SCROLL_IN_A, START_EXIT_END, Vector2(-1, -1), func():_hold("start_exit",START_EXIT_END))
	_open_pick(true)


func _open_pick(continue_menu_exit:=false) -> void:
	_atmosphere.show_page(&"pick", 0.85)
	if not continue_menu_exit:_hold("start_exit", START_EXIT_END)
	var pick := INITIAL_PICK.instantiate()
	if not pick.use_ae_stage(_pick_stage):
		pick.free()
		get_node("/root/App").open_initial_pick()
		return
	var camera_display := _gen.get_node_or_null("3D画面/3D容器") as Control
	if camera_display != null:
		var menu_filter := camera_display.mouse_filter
		# 覆盖整屏的显示容器会先接收鼠标事件，选卡阶段只需保留渲染。
		camera_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pick.back_requested.connect(func(): camera_display.mouse_filter = menu_filter)
	pick.back_requested.connect(_return_from_pick.bind(pick))
	_set_state(State.PICK)
	add_child(pick)


func _return_from_pick(pick: Node) -> void:
	if _state != State.PICK:
		return
	pick.close_ae_stage()
	pick.queue_free()
	_hover_seen.clear()
	_starting = false
	_start_intro()


func _enter_scroll(pages: Array[StringName]) -> bool:
	if not _scroll_stack.open(pages):
		return false
	_fade_title_for_exit()
	var camera_display := _gen.get_node_or_null("3D画面/3D容器") as Control
	if camera_display != null:
		_scroll_camera_filter = camera_display.mouse_filter
		camera_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hide_hover()
	_set_state(State.SCROLL_IN)
	_atmosphere.show_page(&"scroll", 0.34)
	_play_clip("scroll", SCROLL_IN_A, SCROLL_IN_B, Vector2(-1, -1), func() -> void:
		_set_state(State.SCROLLED)
		_hold("scroll", SCROLL_IN_B)
		_scroll_stack.settle())
	return true


func _fade_title_for_exit() -> void:
	# 标题文字和配套序列都继续原始进场，同时淡出，不留下冻结的特效。
	if _title_fade != null and _title_fade.is_valid():
		_title_fade.kill()
	_title_fade = create_tween().set_parallel(true)
	for layer in _title_layers:
		_title_fade.tween_property(layer, "modulate:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE)


func _exit_scroll() -> void:
	if _scroll_exit_queued:
		return
	if _scroll_stack.is_switching():
		_scroll_exit_queued = true
		await _scroll_stack.switched
		_scroll_exit_queued = false
	_scroll_stack.close()
	_atmosphere.show_page(&"none", (SCROLL_OUT_B - SCROLL_OUT_A) / FPS / SCROLL_SPEED)
	_set_state(State.SCROLL_OUT)
	_play_clip("scroll", SCROLL_OUT_A, SCROLL_OUT_B, Vector2(-1, -1), func() -> void:
		var camera_display := _gen.get_node_or_null("3D画面/3D容器") as Control
		if camera_display != null:
			camera_display.mouse_filter = _scroll_camera_filter
		_start_intro())


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_mouse_vp = event.position
	if _state == State.SCROLLED:
		var right_click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT
		if right_click or event.is_action_pressed("ui_cancel"):
			_exit_scroll()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var handled := false
		if _state in [State.INTRO, State.IDLE]:
			handled = _activate_button(_hit_test(event.position))
		elif _state == State.SCROLLED:
			handled = _scroll_stack.has_page_at(event.position)
		if handled:
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 调试接口（自动化测试用）
func debug_click_guide() -> void:
	if _state != State.IDLE:
		return
	_hover_btn = "图鉴"
	var node: Node2D = _hover_for.get("图鉴")
	if node != null:
		node.visible = true
		node.self_modulate.a = 1.0
	_enter_scroll(ScrollStack.GUIDES)


func debug_right_click() -> void:
	if _state == State.SCROLLED:
		_exit_scroll()


func debug_state() -> String:
	return "%s clip=%s t=%.3f" % [State.keys()[_state], _clip_name, _clip_t]
