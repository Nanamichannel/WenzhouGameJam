extends SceneTree

const Hand = preload("res://ui/screens/preparation/preparation_hand.gd")
const Motion = preload("res://ui/effects/hand_entrance_motion.gd")
var _failed := false
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var dock := Control.new()
	dock.set_meta("responsive_ui_scaled", true)
	dock.position = Vector2(960, 1080)
	root.add_child(dock)
	var hand := Hand.new()
	hand.set_meta("responsive_ui_scaled", true)
	dock.add_child(hand)
	var rows: Array = []
	for index in 6:
		rows.append({"uid": index + 1, "def_id": &"B03", "quality": &"gold", "name": "史际"})
	hand.sync_rows(rows, 0)
	var completed := [0]
	hand.entrance_finished.connect(func(): completed[0] += 1)
	for style in 3:
		hand.play_left_entrance(style, 1.0)
		hand.set_process(false)
		var starts_outside := true
		for button in hand._cards.values():
			var right := -INF
			for point in [Vector2.ZERO, Vector2(button.size.x, 0), button.size, Vector2(0, button.size.y)]:
				right = maxf(right, (button.get_global_transform_with_canvas() * point).x)
			starts_outside = starts_outside and right < 0.0
		_check(starts_outside, Motion.NAMES[style] + "：每张初始位置完全在屏幕左侧外")
		_check(hand._cards.values().filter(func(button): return button.visible).size() == 1,
			Motion.NAMES[style] + "：首张先发，其余按错拍等待")
		_check(hand._cards.values().all(func(button): return button.mouse_filter == Control.MOUSE_FILTER_IGNORE),
			Motion.NAMES[style] + "：整段入场期间不被悬停或点击打断")
		hand._entrance_time = Motion.STAGGER[style] * 2.5
		hand._update_left_entrance(0.0)
		_check(hand._cards.values().filter(func(button): return button.visible).size() == 3,
			Motion.NAMES[style] + "：逐张飞入，发第三张时后三张仍等待")
		hand._entrance_time = Motion.deal_duration(style, 6) + 0.1
		hand._update_left_entrance(0.0)
		var at_hover_height := true
		for button in hand._cards.values():
			var highest := INF
			for point in [Vector2.ZERO, Vector2(button.size.x, 0), button.size, Vector2(0, button.size.y)]:
				var screen: Vector2 = button.get_global_transform_with_canvas() * point
				highest = minf(highest, screen.y)
				at_hover_height = at_hover_height and screen.x > 0.0 and screen.x < 1920.0
			at_hover_height = at_hover_height and button.visible and button.modulate.a == 1.0 \
				and highest >= 1080.0 - float(hand._values[&"hover_exposure"]) - 0.01 \
				and highest < 1080.0 - float(hand._values[&"hover_exposure"]) + 20.0
		_check(at_hover_height, Motion.NAMES[style] + "：到齐后展示高度与鼠标悬浮手牌一致")
		hand._entrance_time = Motion.duration(style, 6) - 0.01
		hand._update_left_entrance(0.0)
		_check(hand.is_entering() and completed[0] == style, Motion.NAMES[style] + "：最后落稳之前不提前结束")
		hand._update_left_entrance(0.02)
		_check(not hand.is_entering() and completed[0] == style + 1, Motion.NAMES[style] + "：完成整段后恢复输入，只发一次完成信号")
		var before := hand.capture_poses()
		hand._process(1.0 / 60.0)
		var no_jump := true
		for uid in hand._cards:
			no_jump = no_jump and hand._cards[uid].position.distance_to(before[uid].position) < 0.01
		_check(no_jump, Motion.NAMES[style] + "：动画结束衔接常规手牌不跳位")
		for index in 6:
			var launch: float = index * Motion.STAGGER[style]
			for boundary in [launch, launch + Motion.FLIGHT[style], launch + Motion.FLIGHT[style] + Motion.SETTLE[style]]:
				var left := Motion.sample(style, index, 6, boundary - 0.00001, Vector2(-300, 700),
					Vector2(500, 900), Hand.CARD_SIZE, 0.0)
				var right := Motion.sample(style, index, 6, boundary + 0.00001, Vector2(-300, 700),
					Vector2(500, 900), Hand.CARD_SIZE, 0.0)
				_check(left.pivot.distance_to(right.pivot) < 0.1 and absf(left.rotation - right.rotation) < 0.001,
					Motion.NAMES[style] + "：飞行与落稳连续 %d" % index)
	hand.queue_free()
	dock.queue_free()
	await process_frame
	print("Hand entrance: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)
