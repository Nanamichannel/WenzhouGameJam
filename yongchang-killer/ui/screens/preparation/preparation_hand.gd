extends Control

signal card_activated(uid: int)
signal card_pressed(uid: int, viewport_point: Vector2)
signal entrance_finished

const CardFace = preload("res://ui/card_face.gd")
const CardInfo = preload("res://ui/card_info.gd")
const SNOW_ICON = preload("res://Cailiao/UI/数字与符号/ic_snow.png")
const CARD_SIZE := CardFace.CARD_SIZE
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MotionPanel = preload("res://ui/screens/preparation/motion_panel.gd")
const DRAW_STAGGER := 0.05
const DRAW_SETTLE := 0.30
const EntranceMotion = preload("res://ui/effects/hand_entrance_motion.gd")

var draw_source: Control
## 为 true 时按钮响应左键，点击会经 Button.pressed 发出 card_activated。
## 准备界面自己在 _input 里处理点击，保持 false 避免同一次点击被处理两遍。
var press_signal := false
var _cards: Dictionary[int, Button] = {}
var _order: Array[int] = []
var _arrivals: Dictionary[int, float] = {}
var _selected_uid := 0
var _hovered_uid := 0
var _pose := MotionPanel.Preview.FOLLOW
var _values := Motion.defaults()
var _battle_idle := false
var _battle_exposure := 88.0
var _battle_settle: Tween
var _entrance_style := -1
var _entrance_time := 0.0
var _entrance_speed := EntranceMotion.DEFAULT_SPEED


func is_entering() -> bool:
	return _entrance_style >= 0


## The chosen A motion also powers the comparison preview.
func play_left_entrance(style: int = EntranceMotion.DEFAULT_STYLE,
		playback_speed: float = EntranceMotion.DEFAULT_SPEED) -> void:
	if _order.is_empty():
		return
	if _battle_settle != null and _battle_settle.is_valid():
		_battle_settle.kill()
	_entrance_style = clampi(style, 0, 2)
	_entrance_time = 0.0
	_entrance_speed = maxf(0.1, playback_speed)
	_arrivals.clear()
	_selected_uid = 0
	_set_hover(0)
	for button in _cards.values():
		button.hide()
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_update_left_entrance(0.0)


func _update_left_entrance(delta: float) -> void:
	_entrance_time += delta * _entrance_speed
	var center_index := (_order.size() - 1) * 0.5
	var available_width := maxf(360.0, minf(1130.0, get_viewport_rect().size.x - 535.0))
	var spacing := minf(159.0, (available_width - CARD_SIZE.x) / maxf(1.0, float(_order.size() - 1)))
	var left := get_global_transform_with_canvas().affine_inverse() * Vector2(0, get_viewport_rect().size.y)
	var hover_exposure := float(_values[&"hover_exposure"])
	for index in _order.size():
		var button := _cards[_order[index]]
		var offset := index - center_index
		var fan_depth := 14.0 * pow(absf(offset) / maxf(1.0, center_index), 2.0)
		var angle := clampf(offset * 2.4, -7.0, 7.0)
		var landing := Vector2(offset * spacing - CARD_SIZE.x * 0.5,
			_fan_top(-hover_exposure + fan_depth, angle, hover_exposure, button.pivot_offset))
		var start := Vector2(left.x - CARD_SIZE.x * 1.25 - index * 12.0, landing.y + button.pivot_offset.y)
		var pose := EntranceMotion.sample(_entrance_style, index, _order.size(), _entrance_time,
			start, landing + button.pivot_offset, CARD_SIZE, deg_to_rad(angle))
		var exposure: float = _battle_exposure if _battle_idle else float(_values[&"idle_exposure"])
		var target_y := _fan_top(-exposure + fan_depth, angle, exposure, button.pivot_offset)
		var target := Vector2(landing.x, target_y)
		var entering_position: Vector2 = pose.pivot - button.pivot_offset
		# Keep the flight and tilted corners at the same height as a hovered card.
		entering_position.y = _fan_top(entering_position.y, rad_to_deg(pose.rotation),
			hover_exposure, button.pivot_offset)
		button.position = entering_position.lerp(target, pose.lowering)
		button.rotation = pose.rotation
		button.scale = pose.scale
		button.modulate.a = pose.alpha
		button.visible = pose.visible
	if _entrance_time >= EntranceMotion.duration(_entrance_style, _order.size()):
		_entrance_style = -1
		_sync_input_and_order()
		entrance_finished.emit()


func play_battle_settle(animated: bool = true) -> void:
	_battle_idle = true
	_set_hover(0)
	if _battle_settle != null and _battle_settle.is_valid():
		_battle_settle.kill()
	# Lift from the preparation pose, then tuck down to the battle idle height.
	_battle_exposure = float(_values[&"idle_exposure"])
	var low := float(_values[&"aim_others_exposure"])
	if not animated:
		_battle_exposure = low
		return
	_battle_settle = create_tween()
	_battle_settle.tween_property(self, "_battle_exposure", _battle_exposure + 18.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_battle_settle.tween_property(self, "_battle_exposure", low, 0.54).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_IN_OUT)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func sync(service, selected_uid: int) -> void:
	## 准备阶段：把手牌（角色 + 道具）整理成通用行数据交给 sync_rows。
	var rows: Array = []
	for card in service.hand_cards():
		var definition = service.def_of(card)
		if definition == null:
			continue
		var status := "道具" if card.kind == &"item" else (
			"一星" if card.star < 2 else ("二星 +%d" % card.upgrades if card.upgrades > 0 else "二星"))
		if card.is_frozen():
			status += " · 冻结"
		if card.has_flag("cannot_merge"):
			status += " · 禁止合成"
		rows.append({
			"uid": card.uid,
			"def_id": card.def_id,
			"quality": definition.quality_id,
			"name": service.name_of(card),
			"status": status,
			"details": str(definition.effect) if card.kind == &"item"
				else CardInfo.preview_text(definition, service.content_db, service.is_wang_pei_summon(card)),
			"tint": Color(1.0, 0.97, 0.9) if card.kind == &"item" else Color.WHITE,
			"frozen": card.is_frozen(),
		})
	sync_rows(rows, selected_uid)


func sync_rows(rows: Array, selected_uid: int) -> void:
	## 战斗界面也走这里：只要给出 uid / 卡面 / 名字 / 状态就能复用整套手牌动效。
	if rows.is_empty():
		_entrance_style = -1
	var next_order: Array[int] = []
	var draw_delay := 0.0
	for row in rows:
		var uid: int = int(row.get("uid", 0))
		if uid == 0:
			continue
		next_order.append(uid)
		if not _cards.has(uid):
			var button := CardFace.make_button(StringName(row.get("def_id", "")),
				StringName(row.get("quality", &"white")), CARD_SIZE, true)
			button.pivot_offset = CARD_SIZE * Vector2(0.5, 0.9)
			# button_mask = 0 时 Button 不响应鼠标，pressed -> card_activated 不会发出。
			# 准备界面在 _input 里自己处理点击并吃掉事件，所以保持 0；战斗界面没有那套
			# 兜底，必须打开左键，否则点卡牌毫无反应（只有拖拽能用）。
			button.button_mask = MOUSE_BUTTON_MASK_LEFT if press_signal else 0
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.set_meta("hand_uid", uid)
			button.gui_input.connect(_on_card_input.bind(uid))
			button.pressed.connect(func(): card_activated.emit(uid))
			var snow := TextureRect.new()
			snow.name = "FrozenSnowflake"
			snow.texture = SNOW_ICON
			snow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			snow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			snow.size = Vector2(36, 36)
			snow.position = Vector2((CARD_SIZE.x - snow.size.x) * 0.5, -12)
			snow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			snow.set_meta("responsive_ui_scaled", true)
			button.add_child(snow)
			button.hide()
			add_child(button)
			_cards[uid] = button
			_arrivals[uid] = DRAW_SETTLE + draw_delay
			draw_delay += DRAW_STAGGER
		var card_button: Button = _cards[uid]
		# A live hand can change from preparation input to combat input.
		card_button.button_mask = MOUSE_BUTTON_MASK_LEFT if press_signal else 0
		card_button.get_node("FrozenSnowflake").visible = bool(row.get("frozen", false))
		var tint: Color = row.get("tint", Color.WHITE)
		card_button.modulate = Color(tint.r, tint.g, tint.b, card_button.modulate.a)
		CardFace.set_text(card_button, str(row.get("name", "")), str(row.get("status", "")),
			str(row.get("details", "")))
		card_button.tooltip_text = ""

	for uid in _cards.keys():
		if uid not in next_order:
			var old := _cards[uid]
			remove_child(old)
			old.queue_free()
			_cards.erase(uid)
			_arrivals.erase(uid)
	_order = next_order
	_selected_uid = selected_uid if _cards.has(selected_uid) else 0
	if _selected_uid != 0 or not _cards.has(_hovered_uid):
		_set_hover(0)
	_sync_input_and_order()
	set_process(not _order.is_empty())


func set_motion(values: Dictionary, pose: int) -> void:
	_values = values
	if _battle_idle and (_battle_settle==null or not _battle_settle.is_running()):
		_battle_exposure=float(_values[&"aim_others_exposure"])
	if _pose != pose:
		_pose = pose
		_sync_input_and_order()


func button_for(uid: int) -> Button:
	return _cards.get(uid)


func capture_poses() -> Dictionary:
	var poses := {}
	for uid in _order:
		var button := _cards[uid]
		poses[uid] = {"position": button.position, "rotation": button.rotation,
			"scale": button.scale, "alpha": button.modulate.a}
	return poses


func restore_poses(poses: Dictionary) -> void:
	_entrance_style = -1
	for uid in poses:
		if not _cards.has(uid):
			continue
		var button := _cards[uid]
		var pose: Dictionary = poses[uid]
		button.position = pose.position
		button.rotation = pose.rotation
		button.scale = pose.scale
		button.modulate.a = pose.alpha
		button.show()
		_arrivals.erase(uid)
	_sync_input_and_order()


func contains_pointer(uid: int, viewport_point: Vector2, margin: float = 0.0) -> bool:
	if is_entering():
		return false
	var button := button_for(uid)
	if button == null or not button.visible:
		return false
	var local := button.get_global_transform_with_canvas().affine_inverse() * viewport_point
	return Rect2(Vector2.ZERO, button.size).grow(margin).has_point(local)


func _on_card_input(event: InputEvent, uid: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		card_pressed.emit(uid, _cards[uid].get_global_transform_with_canvas() * event.position)


func _process(delta: float) -> void:
	if is_entering():
		_update_left_entrance(delta)
		return
	_update_hover()
	var active_uid := _visual_focus()
	var aiming := _pose == MotionPanel.Preview.AIM or (_pose == MotionPanel.Preview.FOLLOW and _selected_uid != 0)
	var active_index := _order.find(active_uid)
	var center_index := (_order.size() - 1) * 0.5
	var available_width := maxf(360.0, minf(1130.0, get_viewport_rect().size.x - 535.0))
	var spacing := minf(159.0, (available_width - CARD_SIZE.x) / maxf(1.0, float(_order.size() - 1)))
	var weight := 1.0 - exp(-delta * 4.6 / float(_values[&"hand_time"]))
	var settling := _battle_settle != null and _battle_settle.is_running()
	for index in _order.size():
		var uid := _order[index]
		var button := _cards[uid]
		if _arrivals.has(uid):
			if not _advance_draw(uid, button, delta):
				continue
		var offset: float = index - center_index
		var x := offset * spacing
		var fan_depth := 14.0 * pow(absf(offset) / maxf(1.0, center_index), 2.0)
		var exposure: float = _battle_exposure if _battle_idle else float(_values[&"idle_exposure"])
		var y := -exposure + fan_depth
		var angle := clampf(offset * 2.4, -7.0, 7.0)
		var zoom := 1.0
		var opacity := 1.0
		var distance := index - active_index
		if aiming and active_uid == uid:
			y = -float(_values[&"aim_exposure"])
			angle = 0.0
			opacity = float(_values[&"aim_opacity"]) / 100.0
		elif aiming:
			exposure = float(_values[&"aim_others_exposure"])
			y = _fan_top(-exposure + fan_depth, angle, exposure, button.pivot_offset)
		elif active_uid == uid:
			y = -float(_values[&"hover_exposure"])
			angle = 0.0
			zoom = 1.035
		else:
			y = _fan_top(y, angle, exposure, button.pivot_offset)
			if active_index >= 0:
				x += signf(distance) * 26.0 / pow(absf(distance), 1.25)
		var target := Vector2(x - CARD_SIZE.x / 2.0, y)
		button.position = button.position.lerp(target, weight)
		if settling:
			# The exposure already has easing; a second lerp hides the upward lift.
			button.position.y = target.y
		button.rotation_degrees = lerpf(button.rotation_degrees, angle, weight)
		button.scale = button.scale.lerp(Vector2.ONE * zoom, weight)
		button.modulate.a = lerpf(button.modulate.a, opacity, weight)


func _fan_top(target: float, degrees: float, exposure: float, pivot: Vector2) -> float:
	# 保护限制线时也计入扇形倾斜后抬得最高的一角。
	var radians := deg_to_rad(degrees)
	var corner_y := pivot.y * (1.0 - cos(radians)) - pivot.x * absf(sin(radians))
	return maxf(target, -exposure - corner_y)


func _visual_focus() -> int:
	if is_entering():
		return 0
	if _battle_settle != null and _battle_settle.is_running():
		return 0
	if _pose == MotionPanel.Preview.FOLLOW:
		return _selected_uid if _selected_uid != 0 else _hovered_uid
	if _pose == MotionPanel.Preview.IDLE or _order.is_empty():
		return 0
	return _order[floori((_order.size() - 1) * 0.5)]


func _advance_draw(uid: int, button: Button, delta: float) -> bool:
	var remaining: float = _arrivals[uid] - delta
	_arrivals[uid] = remaining
	if remaining > DRAW_SETTLE:
		return false
	if not button.visible:
		var origin := get_viewport_rect().size * Vector2(0.86, 0.92)
		if is_instance_valid(draw_source):
			origin = draw_source.get_global_transform_with_canvas() * (draw_source.size / 2.0)
		var local := get_global_transform_with_canvas().affine_inverse() * origin
		button.position = local - button.pivot_offset
		button.rotation_degrees = -22.0
		button.scale = Vector2.ONE * 0.31
		button.modulate.a = 0.5
		button.show()
	if remaining <= 0.0:
		_arrivals.erase(uid)
		_sync_input_and_order()
	return true


func _update_hover() -> void:
	if _battle_settle != null and _battle_settle.is_running():
		_set_hover(0)
		return
	if _selected_uid != 0 or _pose != MotionPanel.Preview.FOLLOW:
		return
	var control := get_viewport().gui_get_hovered_control()
	var uid := 0
	if control != null and control.get_parent() == self:
		uid = int(control.get_meta("hand_uid", 0))
	if uid != 0 and _hovered_uid != 0 and uid != _hovered_uid:
		if contains_pointer(_hovered_uid, get_viewport().get_mouse_position(), 6.0):
			uid = _hovered_uid
	_set_hover(uid)


func _set_hover(uid: int) -> void:
	if uid != _hovered_uid:
		_hovered_uid = uid
		_sync_input_and_order()


func _sync_input_and_order() -> void:
	for index in _order.size():
		var uid := _order[index]
		var button := _cards[uid]
		move_child(button, index)
		button.mouse_filter = Control.MOUSE_FILTER_STOP if not is_entering() and _selected_uid == 0 and _pose == MotionPanel.Preview.FOLLOW and not _arrivals.has(uid) \
			else Control.MOUSE_FILTER_IGNORE
	var raised := button_for(_visual_focus())
	if raised != null:
		move_child(raised, -1)
