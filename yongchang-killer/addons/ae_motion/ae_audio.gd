extends AudioStreamPlayer
##
## ae_audio.gd —— AE 音频层的播放驱动（导入器自动挂上，正常不用手改）
##
## AE 的音频层其实只有三件事：在合成里的起点、时长、音量。Godot 没有"把一段音频
## 按时间轴摆在场景里"的节点，所以这里跟着 AnimationPlayer 的播放头走：
##
##     合成时间(ms) = 这一段的起点 + 播放头 × 1000
##
## 播放头落进 [at_ms, at_ms + dur_ms) 就播（从中间 seek 也接得上），离开就停。
## 段的起点来自 AnimationPlayer 的 meta "ae_seg_starts"（ae_builder 写的），
## 和 mask_apply.gd 用的是同一套换算 —— 分段从第 77 帧开始两边也不会错位。
##
## 素材要求：音频文件必须在 res:// 下。导出器会把 AE 里的 wav/mp3 拷到
##   res://Cailiao/Voice/音效/AE/
## 拷不进去时导入器会记一条"缺音频"，网络里其它东西照常。

@export var at_ms := 0.0          ## 音频在合成时间轴上的起点（ms，AE 的 inPoint）
@export var trim_ms := 0.0        ## 素材被裁掉的开头（ms，inPoint - startTime）
@export var dur_ms := 0.0         ## 时长（ms）；<=0 表示不知道，播到流结束
@export var level_db := 0.0       ## AE 里这个音频层的音量（dB，0 = 原样）
@export var level_keys: Array = []  ## [[ms, db], ...]，非空时按播放头插值
@export var audio_on := true      ## AE 里把音频"启用"关掉的话这里是 false

var _ap: AnimationPlayer = null
var _last_local := -1.0
var _from_ms := -1.0


func _ready() -> void:
	set_process(false)
	volume_db = level_db
	_find_animation_player()
	if _ap != null:
		set_process(true)
	elif audio_on:
		push_warning("ae_audio: %s 找不到 AnimationPlayer，音频不会自动播" % name)


## 往上找 AnimationPlayer（导入器把播放器放在场景根下），和 mask_apply 一致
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
	var any := get_tree().root.find_child("AnimationPlayer", true, false)
	if any is AnimationPlayer:
		_ap = any as AnimationPlayer


## 播放头对应的 AE 合成时间（ms）；拿不到返回 -1
func _comp_ms() -> float:
	if _ap == null or _ap.current_animation == "":
		return -1.0
	var base := 0.0
	if _ap.has_meta("ae_seg_starts"):
		var starts: Dictionary = _ap.get_meta("ae_seg_starts")
		base = float(starts.get(String(_ap.current_animation), 0.0))
	return base + _ap.current_animation_position * 1000.0


func _level_at(ms: float) -> float:
	if level_keys.is_empty():
		return level_db
	var prev: Array = level_keys[0]
	for i in range(1, level_keys.size()):
		var k: Array = level_keys[i]
		var t1 := float(k[0])
		if t1 >= ms:
			var t0 := float(prev[0])
			var v0 := float(prev[1])
			var v1 := float(k[1])
			if t1 <= t0:
				return v1
			return lerpf(v0, v1, (ms - t0) / (t1 - t0))
		prev = k
	return float(level_keys[level_keys.size() - 1][1])


func _stop_now() -> void:
	if playing:
		stop()
	_last_local = -1.0
	_from_ms = -1.0


func _process(_delta: float) -> void:
	if not audio_on:
		_stop_now()
		return
	var ms := _comp_ms()
	if ms < 0.0:
		_stop_now()
		return
	var local := ms - at_ms
	if local < 0.0 or (dur_ms > 0.0 and local >= dur_ms):
		_stop_now()
		return

	volume_db = _level_at(ms)
	# 暂停/停止时把音频一起按住，不然动画停住声音还在响
	if playing:
		stream_paused = not _ap.is_playing()

	# 播放头跳变（seek / 循环回原点）才重新定位；正常前进不打断播放
	var jumped := (_last_local < 0.0) or (local < _last_local - 30.0) or (local > _last_local + 400.0)
	_last_local = local
	if jumped:
		_from_ms = local
		stream_paused = false
		# 素材开头被裁掉一段时（AE 里拖了 in 点），要从 trim 处起放
		play((local + trim_ms) / 1000.0)
