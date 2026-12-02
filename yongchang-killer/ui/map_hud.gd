extends Control

## 地图界面 HUD：AE《地图组件》导出的手绘部件。
##
## 设计稿是 1280×720，所有坐标直接抄 AE 图层的中心点，这里统一乘 SCALE
## 铺到 1920×1080 画布。数字用原手绘 num_0..9，按实际笔画边界等高排版，
## 生命值、部署位和行动点分别在分隔符两侧的固定区域内光学居中。
##
## 每个部件都注册到 controls()，准备界面把它们交给 _floating_controls，
## 这样选中卡牌、地图倾斜时 HUD 会跟着做小幅位移。

const SCALE := 1.5
const ValueFlash = preload("res://ui/value_flash.gd")
const PACT_NUMBER_FLASH = preload("res://ui/pact_number_flash.gdshader")
const SHORTAGE_RED := Color(1.0, 0.12, 0.08, 0.82)
const ART := "res://Cailiao/UI/游戏内/"

const GLYPHS := [
	preload("res://Cailiao/UI/数字与符号/num_0.png"),
	preload("res://Cailiao/UI/数字与符号/num_1.png"),
	preload("res://Cailiao/UI/数字与符号/num_2.png"),
	preload("res://Cailiao/UI/数字与符号/num_3.png"),
	preload("res://Cailiao/UI/数字与符号/num_4.png"),
	preload("res://Cailiao/UI/数字与符号/num_5.png"),
	preload("res://Cailiao/UI/数字与符号/num_6.png"),
	preload("res://Cailiao/UI/数字与符号/num_7.png"),
	preload("res://Cailiao/UI/数字与符号/num_8.png"),
	preload("res://Cailiao/UI/数字与符号/num_9.png"),
]

## 三档数字大小，取自 AE 里 num_4 占位层的尺寸。
const GLYPH_SMALL := Vector2(10, 12)
const GLYPH_MEDIUM := Vector2(14, 18)
const GLYPH_LARGE := Vector2(27, 35)
const FRACTION_NUMBERS := {
	&"hp_now": Rect2(77, 32, 24, 15),
	&"hp_max": Rect2(110, 32, 24, 15),
	&"deploy_now": Rect2(213, 465, 31, 20),
	&"deploy_max": Rect2(262, 465, 31, 20),
	&"ap_now": Rect2(38, 618, 40, 27),
	&"ap_max": Rect2(82, 590, 42, 27),
}
const FRACTION_HEIGHTS := {&"hp_now": 12.0, &"hp_max": 12.0,
	&"deploy_now": 18.0, &"deploy_max": 18.0, &"ap_now": 25.0, &"ap_max": 25.0}

## 盟约条上 8 组数字的右端位置（AE 里每组最后一个 num_4 的中心 x）。
const PACT_LAST_X := [338.0, 440.0, 542.0, 655.0, 749.0, 858.0, 962.0, 1037.0]
const PACT_ROW_Y := 39.5
const PACT_STEP := 15.0

signal start_pressed
signal freeze_pressed
signal deck_pressed
signal merge_pressed
signal settings_pressed

var _follow: Array[Control] = []
var _numbers := {}
var _buttons := {}
var _pictures := {}
var _pact_box: Control
var _flash_tweens := {}
var _shortage_groups := {}
var _shortage_strength := {}
var _shortage_rotation := {}
var _shortage_alpha := {}
var _last_deploy := Vector2i(-1, -1)
var _last_action := Vector2i(-1, -1)
var _last_hp := -1
var _digit_art: Array[AtlasTexture] = []


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1920, 1080)
	_prepare_digit_art()
	_build()


func controls() -> Array[Control]:
	return _follow


func button(key: StringName) -> Control:
	return _buttons.get(key)


func set_deployment_aiming(aiming: bool) -> void:
	var start: TextureButton = _buttons.get(&"start")
	if start == null:
		return
	start.disabled = aiming
	start.mouse_filter = Control.MOUSE_FILTER_IGNORE if aiming else Control.MOUSE_FILTER_STOP
	start.self_modulate.a = 0.5 if aiming else 1.0
	if aiming:
		_set_hover(start, false)


func set_hp(value: int, maximum: int) -> void:
	var damaged := _last_hp >= 0 and value < _last_hp
	_last_hp = value
	_write_number(&"hp_now", value)
	_write_number(&"hp_max", maximum)
	if damaged:
		_flash(&"hp", [_pictures.get(&"hp"), _pictures.get(&"hp_slash"),
			_holder(&"hp_now"), _holder(&"hp_max")], Color(1.0, 0.12, 0.08, 0.82), 2)


func set_gold(value: int) -> void:
	_write_number(&"gold", value)


func set_deck_count(value: int) -> void:
	_write_number(&"deck", value)
	_write_number(&"draw", value)


func set_deploy(used: int, total: int) -> void:
	var next := Vector2i(used, total)
	var changed := _last_deploy.x >= 0 and next != _last_deploy
	_last_deploy = next
	_write_number(&"deploy_now", used)
	_write_number(&"deploy_max", total)
	if changed:
		_flash(&"deploy", [_pictures.get(&"deploy"), _holder(&"deploy_now"), _holder(&"deploy_max")])


func set_action_points(value: int, maximum: int) -> void:
	var next := Vector2i(value, maximum)
	var changed := _last_action.x >= 0 and next != _last_action
	_last_action = next
	_write_number(&"ap_now", value)
	_write_number(&"ap_max", maximum)
	if changed:
		_flash(&"action", [_pictures.get(&"ap"), _holder(&"ap_now"), _holder(&"ap_max")])


func set_pacts(values: Array) -> void:
	for index in mini(values.size(), PACT_LAST_X.size()):
		var key := StringName("pact_%d" % index)
		var value := int(values[index])
		var previous := int(_numbers[key]["value"])
		_write_number(key, value)
		if previous != -9999 and previous != value:
			_flash_pact_number(key)


func _flash_pact_number(key: StringName) -> void:
	var previous: Tween = _flash_tweens.get(key)
	if previous != null and previous.is_valid():
		previous.kill()
	var ink := ShaderMaterial.new()
	ink.shader = PACT_NUMBER_FLASH
	for digit in _holder(key).get_children():
		digit.material = ink
		ink.set_shader_parameter("digit_size", digit.size)
	var tween := create_tween()
	_flash_tweens[key] = tween
	tween.tween_method(func(value: float): ink.set_shader_parameter("flash_amount", value), 0.0, 1.0, 0.07)
	tween.tween_interval(0.06)
	tween.tween_method(func(value: float): ink.set_shader_parameter("flash_amount", value), 1.0, 0.0, 0.22)


func set_frozen(on: bool) -> void:
	_frozen = on
	var freeze: TextureButton = _buttons.get(&"freeze")
	if freeze != null:
		freeze.self_modulate = Color(1.0, 1.0, 1.0, 1.0 if on else 0.5)
		_apply_tint(freeze)


func flash_resource_shortage(reason: String) -> void:
	if reason.contains("行动点不足"):
		_flash_shortage(&"action", [_pictures.get(&"ap"), _holder(&"ap_now"), _holder(&"ap_max")])
	if reason.contains("部署位不足"):
		_flash_shortage(&"deploy", [_pictures.get(&"deploy"), _holder(&"deploy_now"), _holder(&"deploy_max")])


func flash_merge_rejected() -> void:
	_flash_shortage(&"merge", [_buttons[&"draw"]])


func _flash_shortage(group: StringName, nodes: Array) -> void:
	_stop_flash(group)
	for node in nodes:
		if not is_instance_valid(node):
			continue
		_shortage_alpha[node] = node.modulate.a
		if not node.visible:
			node.set_meta("shortage_temporary", true)
			node.show()
	_shortage_groups[group] = nodes
	var tween := create_tween()
	_flash_tweens[group] = tween
	# 同一进度驱动两次红闪与小幅震动，叠加到原有呼吸和悬停之上。
	tween.tween_method(func(progress: float) -> void:
		var pulse := absf(sin(progress * TAU))
		var shake := deg_to_rad(2.0) * sin(progress * TAU * 7.0) * (1.0 - progress)
		for node in nodes:
			if not is_instance_valid(node):
				continue
			_shortage_strength[node] = pulse
			_shortage_rotation[node] = shake
			_apply_pose(node)
	, 0.0, 1.0, 0.56)
	tween.finished.connect(_finish_shortage.bind(group))


func _finish_shortage(group: StringName) -> void:
	for node in _shortage_groups.get(group, []):
		if not is_instance_valid(node):
			continue
		_shortage_strength.erase(node)
		_shortage_rotation.erase(node)
		node.modulate = Color(1, 1, 1, _shortage_alpha.get(node, 1.0))
		_shortage_alpha.erase(node)
		_apply_pose(node)
		if node.has_meta("shortage_temporary"):
			node.hide()
			node.remove_meta("shortage_temporary")
	_shortage_groups.erase(group)


func _stop_flash(group: StringName) -> void:
	var previous: Tween = _flash_tweens.get(group)
	if previous != null and previous.is_valid():
		previous.kill()
	_finish_shortage(group)


func _build() -> void:
	_picture(&"hp", "顶部_血量", Vector2(82, 39.5))
	_picture(&"gold", "顶部_金币", Vector2(197, 40))
	_picture(&"deploy", "部署位", Vector2(158.5, 475))
	_picture(&"ap", "行动点", Vector2(82, 615.5))
	_picture(&"hp_slash", "sym_slash-2", Vector2(106, 39))
	_picture(&"deploy_slash", "sym_slash-1", Vector2(252.5, 475))
	_picture(&"ap_slash", "sym_slash", Vector2(83, 615.5))

	_number(&"hp_now", Vector2(95, 41), GLYPH_MEDIUM, 14.0, 2)
	_number(&"hp_max", Vector2(131, 41), GLYPH_MEDIUM, 14.0, 2)
	_number(&"gold", Vector2(220, 41), GLYPH_MEDIUM, 15.0, 3)
	_number(&"deck", Vector2(1174, 41), GLYPH_MEDIUM, 15.0, 2)
	_number(&"deploy_now", Vector2(235, 475), GLYPH_MEDIUM, 15.0, 1)
	_number(&"deploy_max", Vector2(274, 475), GLYPH_MEDIUM, 15.0, 1)
	_build_pact_box()
	_number_action_points()

	_button(&"settings", "设置钮", Vector2(1236, 40.5), &"settings_pressed")
	_button(&"start", "开始战斗", Vector2(1133, 360), &"start_pressed")
	_button(&"freeze", "冻结", Vector2(1118.5, 663.5), &"freeze_pressed")
	var merge := _button(&"draw", "合成", Vector2(1220, 664), &"merge_pressed")
	merge.size = _buttons[&"freeze"].size
	merge.position = Vector2(1220, 664) * SCALE - merge.size * 0.5
	merge.pivot_offset = merge.size * 0.5
	_button(&"deck", "顶部_卡组", Vector2(1143, 40), &"deck_pressed")
	_use_shadow_textures()
	set_frozen(false)
	# The updated HP artwork has a longer writing area; keep its exported proportions.
	_pictures[&"hp"].size = _pictures[&"hp"].texture.get_size() * SCALE


func _use_shadow_textures() -> void:
	# Swap only the texture, after the original artwork has established all geometry.
	var components: Array = _pictures.values() + _buttons.values()
	components.append(_pact_box.get_child(0))
	for component in components:
		var original: Texture2D = component.texture_normal if component is TextureButton else component.texture
		var path := original.resource_path.trim_suffix(".png") + " 拷贝.png"
		if not ResourceLoader.exists(path):
			continue
		if component is TextureButton:
			component.texture_normal = load(path)
		else:
			component.texture = load(path)


func pact_box() -> Control:
	return _pact_box


func _build_pact_box() -> void:
	var texture := load(ART + "顶部_盟约条.png") as Texture2D
	var bounds := texture.get_size()
	_pact_box = Control.new()
	_pact_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pact_box.set_meta("responsive_ui_scaled", true)
	_pact_box.custom_minimum_size = bounds * SCALE
	_pact_box.size = bounds * SCALE
	_pact_box.position = (Vector2(662.5, 38.5) - bounds * 0.5) * SCALE
	add_child(_pact_box)
	_follow.append(_pact_box)
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.size = bounds * SCALE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_meta("responsive_ui_scaled", true)
	_pact_box.add_child(picture)
	var origin := Vector2(662.5, 38.5) - bounds * 0.5
	for index in PACT_LAST_X.size():
		_number(&"pact_%d" % index, Vector2(PACT_LAST_X[index], PACT_ROW_Y) - origin,
			GLYPH_MEDIUM, PACT_STEP, 3, _pact_box)


func _picture(key: StringName, file: String, center: Vector2) -> TextureRect:
	var texture := load(ART + file + ".png") as Texture2D
	var node := TextureRect.new()
	node.texture = texture
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_SCALE
	node.size = texture.get_size() * SCALE
	node.position = (center - texture.get_size() * 0.5) * SCALE
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.set_meta("responsive_ui_scaled", true)
	add_child(node)
	_follow.append(node)
	if key != &"":
		_pictures[key] = node
	return node


func _button(key: StringName, file: String, center: Vector2, signal_name: StringName) -> TextureButton:
	var texture := load(ART + file + ".png") as Texture2D
	var node := TextureButton.new()
	node.texture_normal = texture
	node.ignore_texture_size = true
	node.stretch_mode = TextureButton.STRETCH_SCALE
	node.size = texture.get_size() * SCALE
	node.position = (center - texture.get_size() * 0.5) * SCALE
	node.pivot_offset = node.size * 0.5
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	node.set_meta("responsive_ui_scaled", true)
	node.pressed.connect(func(): emit_signal(signal_name))
	_hover_amount[node] = 0.0
	node.mouse_entered.connect(func(): _set_hover(node, true))
	node.mouse_exited.connect(func(): _set_hover(node, false))
	add_child(node)
	_follow.append(node)
	_buttons[key] = node
	return node


func _holder(key: StringName) -> Control:
	if _numbers.has(key):
		return _numbers[key]["holder"]
	return null


func _flash(group: StringName, nodes: Array, tint: Color = Color(1.0, 0.66, 0.63, 0.62), pulses: int = 1) -> void:
	var controls: Array[Control] = []
	for node in nodes:
		if node is Control and is_instance_valid(node):
			controls.append(node)
	if controls.is_empty():
		return
	_stop_flash(group)
	_flash_tweens[group] = ValueFlash.play(self, controls, tint, pulses)


func _number(key: StringName, last: Vector2, glyph: Vector2, step: float, slots: int, parent: Control = null) -> void:
	var width := (maxi(slots, 1) - 1) * step + glyph.x
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.set_meta("responsive_ui_scaled", true)
	holder.position = Vector2(last.x - width + glyph.x * 0.5, last.y - glyph.y * 0.5) * SCALE
	holder.size = Vector2(width, glyph.y) * SCALE
	if FRACTION_NUMBERS.has(key):
		var bounds: Rect2 = FRACTION_NUMBERS[key]
		holder.position = bounds.position * SCALE
		holder.size = bounds.size * SCALE
	holder.z_index = 2
	if parent == null:
		add_child(holder)
		_follow.append(holder)
	else:
		parent.add_child(holder)
	_numbers[key] = {
		"holder": holder,
		"last": last,
		"glyph": glyph,
		"step": step,
		"drop": 0.0,
		"slots": slots,
		"value": -9999,
	}


func _number_action_points() -> void:
	# 斜分隔线两侧分别使用左下、右上的固定书写区域。
	var glyph := Vector2(22, 29)
	_number(&"ap_now", Vector2(66, 628.5), glyph, 22.0, 2)
	_number(&"ap_max", Vector2(116, 602.5), glyph, 22.0, 2)


func _write_number(key: StringName, value: int) -> void:
	if not _numbers.has(key):
		return
	var slot: Dictionary = _numbers[key]
	if int(slot["value"]) == value:
		return
	slot["value"] = value
	var holder: Control = slot["holder"]
	for child in holder.get_children():
		holder.remove_child(child)
		child.queue_free()
	var glyph: Vector2 = slot["glyph"]
	var step: float = slot["step"]
	var last: Vector2 = slot["last"]
	var drop: float = slot["drop"]
	var origin := holder.position / SCALE
	var text := str(maxi(value, 0))
	if FRACTION_NUMBERS.has(key):
		_write_fitted_digits(holder, text, float(FRACTION_HEIGHTS[key]) * SCALE)
		return
	var slots := int(slot.get("slots", text.length()))
	var shift := -maxf(0.0, float(slots - text.length())) * step * 0.5
	for index in text.length():
		var digit := clampi(int(text[text.length() - 1 - index]), 0, 9)
		var center := last + Vector2(-step * index + shift, drop * index)
		var node := TextureRect.new()
		node.texture = GLYPHS[digit]
		node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		node.stretch_mode = TextureRect.STRETCH_SCALE
		node.size = glyph * SCALE
		node.position = (center - glyph * 0.5 - origin) * SCALE
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.set_meta("responsive_ui_scaled", true)
		holder.add_child(node)


func _prepare_digit_art() -> void:
	for texture in GLYPHS:
		var digit := AtlasTexture.new()
		digit.atlas = texture
		digit.region = texture.get_image().get_used_rect()
		digit.filter_clip = true
		_digit_art.append(digit)


func _write_fitted_digits(holder: Control, text: String, height: float) -> void:
	# 原图只裁透明留白，保留每个手写数字的宽窄与笔画，不逐字拉伸。
	var widths: Array[float] = []
	var gap := height * 0.10
	var width := gap * maxf(text.length() - 1, 0)
	for character in text:
		var digit := _digit_art[int(character)]
		var extent := digit.get_size()
		var advance := height * extent.x / extent.y
		widths.append(advance)
		width += advance
	# 三位及以上按可用空间等比收缩；位数变化不移动分隔符和整组HUD。
	var fit := minf(1.0, (holder.size.x - 2.0 * SCALE) / maxf(width, 1.0))
	height *= fit
	gap *= fit
	var x := (holder.size.x - width * fit) * 0.5
	var y := (holder.size.y - height) * 0.5
	for index in text.length():
		var node := TextureRect.new()
		node.texture = _digit_art[int(text[index])]
		node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		node.stretch_mode = TextureRect.STRETCH_SCALE
		node.size = Vector2(widths[index] * fit, height)
		node.position = Vector2(x, y)
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.set_meta("responsive_ui_scaled", true)
		holder.add_child(node)
		x += node.size.x + gap


## ==== 进场动效 ====
## 顶栏按顺序从上方落下（带侧向弧线与旋转），部署位与开始战斗绕上方锚点钟摆
## 荡入，底部三个错峰弹射。全部落位后转为极小幅度的呼吸摆动。

const ENTRANCE_TOP := [&"hp", &"gold", &"pact", &"deck", &"settings"]
const ENTRANCE_BOTTOM := [&"ap", &"freeze", &"draw"]

## 进场节奏：整体约 1.8 秒，比旧版（约 1.2 秒）更慢、更有层次的留白。
const TOP_DELAY := 0.04
const TOP_STAGGER := 0.085
const TOP_TIME := 0.95
const SWING_TIME := 1.32
const BOTTOM_DELAY := 0.62
const BOTTOM_STAGGER := 0.12
const BOTTOM_TIME := 0.88

## 呼吸摆动：只动 rotation / scale，不动 position，避免和准备界面按帧写入的
## 跟随位移互相覆盖。幅度以像素为单位，默认 3 px 时约为 0.4° 与 0.5%。
const BREATH_ROTATE_DEG_PER_PX := 0.12
const BREATH_SCALE_PER_PX := 0.0018
const BREATH_PHASE_STEP := 0.62

## 悬停：放大 + 轻微提亮，用一小段补间做出来，和呼吸的缩放相乘。
const HOVER_SCALE := 0.045
const HOVER_GLOW := 0.10
const HOVER_TIME := 0.16

var _entrance_tweens: Array[Tween] = []
var _entrance_homes: Dictionary = {}
var _entrance_pending := 0

var _breath_nodes: Array[Control] = []
var _breath_phase: Dictionary[Control, float] = {}
var _hover_amount: Dictionary[Control, float] = {}
var _hover_tweens: Dictionary[Control, Tween] = {}
var _breath_amount := 3.0
var _breath_period := 3.4
var _breath_age := 0.0
var _breathing := false
var _frozen := false

const GROUP_NUMBERS := {
	&"hp": [&"hp_now", &"hp_max"],
	&"gold": [&"gold"],
	&"deck": [&"deck"],
	&"draw": [&"draw"],
	&"deploy": [&"deploy_now", &"deploy_max"],
	&"ap": [&"ap_now", &"ap_max"],
}

## 各组附带的装饰符号（斜杠），跟着同一个部件一起进场与呼吸。
const GROUP_EXTRAS := {
	&"hp": [&"hp_slash"],
	&"deploy": [&"deploy_slash"],
	&"ap": [&"ap_slash"],
}


func play_entrance() -> void:
	_exiting_nodes.clear()
	_reset_entrance()
	_breath_nodes.clear()
	_breath_phase.clear()
	var index := 0
	for key in ENTRANCE_TOP:
		var nodes := _group_nodes(key)
		if nodes.is_empty():
			continue
		_drop_in(nodes, TOP_DELAY + index * TOP_STAGGER, -10.0 if index % 2 == 0 else 10.0)
		index += 1
	_swing(_group_nodes(&"deploy"), 26.0, 0.22)
	_swing(_group_nodes(&"start"), -26.0, 0.34)
	index = 0
	for key in ENTRANCE_BOTTOM:
		_pop_in(_group_nodes(key), BOTTOM_DELAY + index * BOTTOM_STAGGER,
			9.0 if index % 2 == 0 else -9.0)
		index += 1


func set_breath(amount: float, period: float) -> void:
	## 呼吸幅度（px）与周期（s），由 F4 动效面板实时调用。
	_breath_amount = maxf(amount, 0.0)
	_breath_period = maxf(period, 0.1)
	if _breathing and _breath_amount <= 0.0:
		_stop_breathing()


var _exiting_nodes: Array[Control] = []


func play_battle_exit() -> void:
	# Finish any still-running entrance without restarting the retained groups' breath.
	for tween in _entrance_tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_entrance_tweens.clear()
	for node in _entrance_homes:
		node.position = _entrance_homes[node]
		node.modulate.a = 1.0
	_entrance_pending = 0
	if not _breathing:
		_begin_breathing()
	_exit_group(&"gold", Vector2(35, -320), -10.0, 0.0)
	_exit_group(&"deploy", Vector2.ZERO, 26.0, 0.06, true)
	_exit_group(&"start", Vector2.ZERO, -26.0, 0.12, true)
	_exit_group(&"ap", Vector2(0, 240), 9.0, 0.12)
	_exit_group(&"freeze", Vector2(0, 240), -9.0, 0.18)
	_exit_group(&"draw", Vector2(0, 240), 9.0, 0.24)


func show_battle_hud() -> void:
	for key in [&"hp", &"pact", &"settings", &"deck"]:
		_track(_group_nodes(key))
	if not _breathing:
		_begin_breathing()
	for key in [&"gold", &"deploy", &"start", &"ap", &"freeze", &"draw"]:
		for node in _group_nodes(key):
			_exiting_nodes.append(node)
			node.hide()


func _exit_group(key: StringName, travel: Vector2, angle: float, delay: float, swing: bool = false) -> void:
	var nodes := _group_nodes(key)
	if nodes.is_empty():
		return
	var homes := {}
	var rotations := {}
	var scales := {}
	var pivot := _group_center(nodes) + Vector2(0, -340)
	for node in nodes:
		_exiting_nodes.append(node)
		homes[node] = node.position
		rotations[node] = node.rotation
		scales[node] = node.scale
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hover: Tween = _hover_tweens.get(node)
		if hover != null and hover.is_valid():
			hover.kill()
	var tween := create_tween()
	_entrance_tweens.append(tween)
	tween.tween_interval(delay)
	tween.tween_method(func(t: float) -> void:
		for node in nodes:
			var home: Vector2 = homes[node]
			if swing:
				var center := home + node.size * 0.5
				node.position = pivot + (center - pivot).rotated(deg_to_rad(angle) * t) - node.size * 0.5
			else:
				node.position = home + travel * t
			node.rotation = float(rotations[node]) + deg_to_rad(angle) * t
			node.scale = Vector2(scales[node]) * lerpf(1.0, 0.86, t)
			node.modulate.a = 1.0 - smoothstep(0.15, 1.0, t)
	, 0.0, 1.0, 0.78).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.finished.connect(func() -> void:
		for node in nodes:
			node.hide())


func is_breathing() -> bool:
	return _breathing


func _group_nodes(key: StringName) -> Array[Control]:
	var nodes: Array[Control] = []
	if key == &"pact":
		if _pact_box != null:
			nodes.append(_pact_box)
		return nodes
	var main: Control = _pictures.get(key, _buttons.get(key))
	if main != null:
		nodes.append(main)
	for number_key in GROUP_NUMBERS.get(key, []):
		var holder: Control = _holder(number_key)
		if holder != null:
			nodes.append(holder)
	for extra_key in GROUP_EXTRAS.get(key, []):
		var extra: Control = _pictures.get(extra_key)
		if extra != null:
			nodes.append(extra)
	return nodes


func _group_center(nodes: Array[Control]) -> Vector2:
	var union := Rect2(nodes[0].position, nodes[0].size)
	for index in range(1, nodes.size()):
		union = union.merge(Rect2(nodes[index].position, nodes[index].size))
	return union.get_center()


func _fade_in(tween: Tween, nodes: Array[Control], duration: float) -> void:
	tween.parallel().tween_method(
		func(value: float):
			for node in nodes:
				node.modulate.a = value,
		0.0, 1.0, duration)


func _reset_entrance() -> void:
	## 进场动效可能被重复触发（重开本局、切场景回来）：先杀掉旧 Tween 并把
	## 节点复位到落位状态，避免 HUD 停在半透明或半空中的样子。
	_stop_breathing()
	_entrance_pending = 0
	for tween in _entrance_tweens:
		if tween != null and tween.is_valid():
			tween.kill()
	_entrance_tweens.clear()
	for node in _entrance_homes.keys():
		if not is_instance_valid(node):
			continue
		node.position = _entrance_homes[node]
		node.modulate.a = 1.0
		_apply_pose(node)
	_entrance_homes.clear()


func _settle(nodes: Array[Control], homes: Dictionary) -> void:
	for node in nodes:
		node.position = homes[node]
		node.modulate.a = 1.0
		_apply_pose(node)


func _begin_part() -> void:
	_entrance_pending += 1


func _finish_part() -> void:
	_entrance_pending = maxi(_entrance_pending - 1, 0)
	if _entrance_pending == 0:
		_begin_breathing()


func _track(nodes: Array[Control]) -> void:
	## 登记参与呼吸的部件，并给每个部件一个固定相位，避免整齐划一。
	for node in nodes:
		if _breath_phase.has(node):
			continue
		_breath_phase[node] = _breath_nodes.size() * BREATH_PHASE_STEP
		_breath_nodes.append(node)


func _begin_breathing() -> void:
	if _breath_amount <= 0.0:
		return
	_breathing = true
	_breath_age = 0.0
	set_process(true)


func _stop_breathing() -> void:
	_breathing = false
	set_process(false)
	for node in _breath_nodes:
		if not is_instance_valid(node):
			continue
		_apply_pose(node)


func _process(delta: float) -> void:
	if not _breathing:
		return
	_breath_age += delta
	for node in _breath_nodes:
		if not is_instance_valid(node):
			continue
		_apply_pose(node)


func _set_hover(node: Control, on: bool) -> void:
	## 悬停量 0→1 用一小段补间过渡：先稍微过冲再收回，缩放与提亮都乘在呼吸之上。
	var previous: Tween = _hover_tweens.get(node)
	if previous != null and previous.is_valid():
		previous.kill()
	var from: float = _hover_amount.get(node, 0.0)
	var target := 1.0 if on else 0.0
	var tween := create_tween()
	_hover_tweens[node] = tween
	tween.tween_method(
		func(t: float):
			_hover_amount[node] = lerpf(from, target, t)
			_apply_pose(node),
		0.0, 1.0, HOVER_TIME).set_trans(
			Tween.TRANS_BACK if on else Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _apply_pose(node: Control) -> void:
	if node in _exiting_nodes:
		return
	## 呼吸与悬停的统一出口：旋转只来自呼吸，缩放是呼吸 × 悬停。
	var hover: float = _hover_amount.get(node, 0.0)
	var factor := 1.0 + HOVER_SCALE * hover
	var rotation := 0.0
	if _breathing:
		var phase := _breath_age / _breath_period * TAU
		var offset: float = _breath_phase.get(node, 0.0)
		rotation = deg_to_rad(_breath_amount * BREATH_ROTATE_DEG_PER_PX) * sin(phase + offset)
		factor *= 1.0 + _breath_amount * BREATH_SCALE_PER_PX * sin(phase + offset + 1.0)
	node.rotation = rotation + float(_shortage_rotation.get(node, 0.0))
	node.scale = Vector2.ONE * factor
	if _hover_amount.has(node) or _shortage_strength.has(node):
		_apply_tint(node)


func _apply_tint(node: Control) -> void:
	## 悬停提亮保留当前 alpha，冻结状态仅改变 self_modulate 的不透明度。
	var hover: float = _hover_amount.get(node, 0.0)
	var tint := Color.WHITE
	var boost := 1.0 + HOVER_GLOW * hover
	if node == _buttons.get(&"freeze"):
		boost = 1.0
	var alpha: float = _shortage_alpha.get(node, node.modulate.a)
	node.modulate = Color(tint.r * boost, tint.g * boost, tint.b * boost, alpha)
	if _shortage_strength.has(node):
		node.modulate = node.modulate.lerp(SHORTAGE_RED, float(_shortage_strength[node]))


func _drop_in(nodes: Array[Control], delay: float, angle_deg: float) -> void:
	if nodes.is_empty():
		return
	var homes := {}
	for node in nodes:
		homes[node] = node.position
		_entrance_homes[node] = node.position
		node.modulate.a = 0.0
		node.pivot_offset = node.size * 0.5
	_track(nodes)
	var tween := create_tween()
	_entrance_tweens.append(tween)
	_begin_part()
	tween.tween_interval(delay)
	tween.tween_method(
		func(t: float):
			var side := 38.0 if angle_deg < 0.0 else -38.0
			for node in nodes:
				var home: Vector2 = homes[node]
				var center := home + node.size * 0.5
				var start := center + Vector2(side, -320.0)
				node.position = start.lerp(center, t) - node.size * 0.5
				node.rotation = deg_to_rad(angle_deg) * (1.0 - t)
				node.scale = Vector2.ONE * lerpf(0.86, 1.0, t),
		0.0, 1.0, TOP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fade_in(tween, nodes, 0.3)
	tween.finished.connect(_settle.bind(nodes, homes))
	tween.finished.connect(_finish_part)


func _swing(nodes: Array[Control], from_deg: float, delay: float) -> void:
	if nodes.is_empty():
		return
	var homes := {}
	for node in nodes:
		homes[node] = node.position
		_entrance_homes[node] = node.position
		node.modulate.a = 0.0
		node.pivot_offset = node.size * 0.5
	_track(nodes)
	var pivot := _group_center(nodes) + Vector2(0.0, -340.0)
	var tween := create_tween()
	_entrance_tweens.append(tween)
	_begin_part()
	tween.tween_interval(delay)
	tween.tween_method(
		func(t: float):
			var angle := deg_to_rad(from_deg) * (1.0 - t)
			for node in nodes:
				var home: Vector2 = homes[node]
				var center := home + node.size * 0.5
				node.position = pivot + (center - pivot).rotated(angle) - node.size * 0.5
				node.rotation = angle
				node.scale = Vector2.ONE * lerpf(0.9, 1.0, t),
		0.0, 1.0, SWING_TIME).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_fade_in(tween, nodes, 0.26)
	tween.finished.connect(_settle.bind(nodes, homes))
	tween.finished.connect(_finish_part)


func _pop_in(nodes: Array[Control], delay: float, angle_deg: float) -> void:
	if nodes.is_empty():
		return
	var homes := {}
	for node in nodes:
		homes[node] = node.position
		_entrance_homes[node] = node.position
		node.modulate.a = 0.0
		node.pivot_offset = node.size * 0.5
	_track(nodes)
	var tween := create_tween()
	_entrance_tweens.append(tween)
	_begin_part()
	tween.tween_interval(delay)
	tween.tween_method(
		func(t: float):
			for node in nodes:
				var home: Vector2 = homes[node]
				var center := home + node.size * 0.5
				var start := center + Vector2(0.0, 180.0)
				node.position = start.lerp(center, t) - node.size * 0.5
				node.scale = Vector2.ONE * maxf(lerpf(0.42, 1.0, t), 0.02)
				node.rotation = deg_to_rad(angle_deg) * (1.0 - t),
		0.0, 1.0, BOTTOM_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fade_in(tween, nodes, 0.3)
	tween.finished.connect(_settle.bind(nodes, homes))
	tween.finished.connect(_finish_part)

