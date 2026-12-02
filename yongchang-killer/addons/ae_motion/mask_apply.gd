extends CanvasItem
##
## mask_apply.gd —— 把 mask_rig 的遮罩纹理接到自己身上
##
## 导入器的「动蒙版」会自动挂这个脚本并填好 mask_viewport 与 invert，
## 正常情况不用手动做。它做两件事：
##   1. 建 mask_tex.gdshader 的材质，绑上遮罩视口的纹理
##   2. 每帧把场景里 AnimationPlayer 的播放头喂给遮罩视口，
##      所以蒙版会跟动画一起走（暂停/拖动/循环都跟得上）
##
## 注意：一个 CanvasItem 只能有一个 material，本层如果已经在用混合模式
## 着色器，就不能再挂遮罩（导入器会跳过并记日志）。

@export var mask_viewport: NodePath
@export var invert := false

var _vp: SubViewport
var _ap: AnimationPlayer


func _ready() -> void:
	if mask_viewport.is_empty():
		return
	_vp = get_node_or_null(mask_viewport) as SubViewport
	if _vp == null:
		push_warning("mask_apply: 找不到 SubViewport " + String(mask_viewport))
		return
	_find_animation_player()
	_bind()
	# 动画一开始就把 _process 打开（没播的时候它在 _process 里会自己关掉）
	if _ap != null and not _ap.animation_started.is_connected(_on_anim_started):
		_ap.animation_started.connect(_on_anim_started)


func _on_anim_started(_name: String) -> void:
	set_process(true)


## 往上找 AnimationPlayer（导入器把播放器放在场景根下）
func _find_animation_player() -> void:
	var n: Node = get_parent()
	while n != null:
		var c := n.get_node_or_null("AnimationPlayer")
		if c is AnimationPlayer:
			_ap = c as AnimationPlayer
			return
		n = n.get_parent()
	if not is_inside_tree():
		return
	var sc := get_tree().current_scene
	if sc != null:
		var c2 := sc.get_node_or_null("AnimationPlayer")
		if c2 is AnimationPlayer:
			_ap = c2 as AnimationPlayer
			return
	# 最后兜底：整棵树里找第一个 AnimationPlayer
	var any := get_tree().root.find_child("AnimationPlayer", true, false)
	if any is AnimationPlayer:
		_ap = any as AnimationPlayer


func _bind() -> void:
	var mat := material as ShaderMaterial
	if mat == null:
		var sh := load("res://addons/ae_motion/mask_tex.gdshader")
		if sh == null:
			push_warning("mask_apply: 缺 mask_tex.gdshader")
			return
		mat = ShaderMaterial.new()
		mat.shader = sh
		material = mat
	mat.set_shader_parameter("mask_tex", _vp.get_texture())
	mat.set_shader_parameter("invert", invert)
	# Difference（异或）蒙版要按覆盖次数算奇偶，标志放在 rig 上
	var _par := false
	if _vp.get("parity") != null:
		_par = _vp.get("parity") == true
	mat.set_shader_parameter("parity", _par)
	_update_fit(mat)
	# 羽化：rig 上存的是合成像素，着色器要的是 UV 半径
	var _feather := 0.0
	var _fv = _vp.get("feather")
	if _fv != null:
		_feather = float(_fv)
	if _feather > 0.0:
		var _cw := 1920.0
		var _cs = _vp.get("comp_size")
		if _cs is Vector2 and _cs.x > 0.0:
			_cw = _cs.x
		mat.set_shader_parameter("feather", _feather / _cw)
	else:
		mat.set_shader_parameter("feather", 0.0)


func _process(_delta: float) -> void:
	if _vp == null or _ap == null:
		return
	if not _vp.has_method("set_time"):
		return
	# ★ 2026-11-26：这里原来有个「没在播就 set_process(false)」的省电优化，
	#   但交互控制器是「play + pause + seek」驱动播放头的，会被误判成「没在播」，
	#   于是遮罩永远停在最后一次时间（现场：卷轴蒙版不跟着动 / 看起来丢了）。
	#   现在无条件每帧喂时间，开销可忽略（只是设置一个数）。
	var t_ms := _ap.current_animation_position * 1000.0
	# 多段动画时播放头从 0 开始，要加上这一段的起点（AE 合成时间）
	if _ap.has_meta("ae_seg_starts"):
		var starts: Dictionary = _ap.get_meta("ae_seg_starts")
		t_ms += float(starts.get(String(_ap.current_animation), 0.0))
	_vp.set_time(t_ms)

func _update_fit(mat: ShaderMaterial) -> void:
	var cs := Vector2(1920.0, 1080.0)
	if _vp != null:
		var c = _vp.get("comp_size")
		if c is Vector2:
			cs = c
	var p := Vector2.ZERO
	var off := Vector2.ZERO
	var sz := cs
	var sc := Vector2.ONE
	var ci: CanvasItem = self
	if ci is Node2D:
		var n2 := ci as Node2D
		p = n2.position
		sc = n2.scale
		if n2 is Sprite2D:
			var s2 := n2 as Sprite2D
			off = s2.offset
			if s2.texture != null:
				sz = s2.texture.get_size()
		elif n2 is AnimatedSprite2D:
			var a2 := n2 as AnimatedSprite2D
			off = a2.offset
			if a2.sprite_frames != null and a2.sprite_frames.get_frame_count("default") > 0:
				var tx := a2.sprite_frames.get_frame_texture("default", 0)
				if tx != null:
					sz = tx.get_size()
	mat.set_shader_parameter("comp_size", cs)
	mat.set_shader_parameter("sprite_pos", p)
	mat.set_shader_parameter("sprite_offset", off)
	mat.set_shader_parameter("sprite_size", sz)
	mat.set_shader_parameter("sprite_scale", sc)
