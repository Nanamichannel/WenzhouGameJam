extends SceneTree
## F5入口：提前悬停和点击不打断标题，也不影响卷轴和初选。

var _menu: Node
var _checks := 0
var _failed := false
var _scroll_seconds:=0.0

func _record_scroll_time()->void:
	if is_instance_valid(_menu) and _menu._state==_menu.State.SCROLL_IN:
		_scroll_seconds+=root.get_process_delta_time()


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	process_frame.connect(_record_scroll_time)
	root.size = Vector2i(1920, 1080)
	var main := (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	_menu = await main.wait_for_animated_menu()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/interaction_review"))
	var cold_start := true
	for name in ["设置", "图鉴", "开始游戏"]:
		await _move(Vector2(1800, 40))
		if not cold_start:
			_menu._start_intro()
		cold_start = false
		var sprite: Sprite2D = _menu._btn_sprite[name]
		while sprite.self_modulate.a <= 0.1:
			await process_frame
		_check(_menu._state == _menu.State.INTRO, "按钮显示早于标题结束：" + name)
		var intro_time: float = _menu._clip_t
		await _move(sprite.get_global_transform_with_canvas() * sprite.get_rect().get_center())
		_check(_menu._hover_btn == name, "进场期间真实鼠标可悬停：" + name)
		var hover: AnimatedSprite2D = _menu._hover_for[name]
		_check(_menu._btn_sprite.values().all(func(button): return hover.z_index < button.z_index),
			"悬停动画位于全部三个按钮下方：" + name)
		await create_timer(0.10).timeout
		_check(_menu._clip_t > intro_time and _menu._ap.assigned_animation == "intro",
			"悬停不占用菜单进场播放头")
		_check(_menu._title_time < _menu.INTRO_END / _menu.FPS, "点击发生在标题播放完成前")
		await _shot("hover_" + name)
		var title_time: float = _menu._title_time
		var title_scale: Vector2 = _menu._title.scale
		var effect := _menu._find_by_prefix("爆炸") as AnimatedSprite2D
		var effect_frame := effect.frame
		_scroll_seconds=0.0
		await _click(sprite.get_global_transform_with_canvas() * sprite.get_rect().get_center())
		_check(_menu._state == (_menu.State.PICK if name == "开始游戏" else _menu.State.SCROLL_IN),
			"提前点击立即进入对应流程：" + name)
		_check(_menu._title.scale.distance_to(title_scale) < 3.0, "标题不跳到进场末帧")
		await create_timer(0.10).timeout
		_check(_menu._title_time > title_time and _menu._title.modulate.a > 0.0 and _menu._title.modulate.a < 1.0,
			"标题继续进场，同时直接淡出")
		_check(effect.frame > effect_frame and effect.modulate.a > 0.0 and effect.modulate.a < 1.0,
			"标题配套爆炸序列继续播放并一起淡出，不能冻结在点击帧")
		var title_animation: Animation = _menu._title_player.get_animation("title_intro")
		var scale_track := title_animation.find_track(NodePath("2D后层/Sprites2D后/标题:scale"), Animation.TYPE_VALUE)
		var expected_scale: Vector2 = title_animation.value_track_interpolate(scale_track, _menu._title_time)
		_check(_menu._title.scale.is_equal_approx(expected_scale), "标题实际形态继续采样原动画，不只推进计时变量")
		await _shot("early_" + name)
		await create_timer(0.30).timeout
		_check(_menu._title.modulate.a == 0.0 and effect.modulate.a == 0.0,
			"提前点击后文字与配套序列全部淡出，无残留")
		await _shot("title_faded_" + name)
		if name == "开始游戏":
			await _wait_state("PICK")
			await create_timer(1.15).timeout
			_check(_menu.get_node("InitialPick")._entrance_finished,"初选发牌两组三张约一秒完整落位并解锁")
			await _test_parallel_collection()
		else:
			await _wait_state("SCROLLED")
			_check(_scroll_seconds>0.7 and _scroll_seconds<1.15,"卷轴在约0.83秒动画时间内展开完毕："+name)
			_check(_menu._title.modulate.a == 0.0, "卷轴展开后标题完全退出")
			_menu.debug_right_click()
			await _wait_state("IDLE")
			var effect_frame_at_idle := effect.frame
			await create_timer(0.8).timeout
			_check(effect.frame > effect_frame_at_idle and effect.self_modulate.a <= 0.001,
				"正常进场结束后配套序列继续播完并自然消失")
	print("%s menu timing and parallel collection: %d checks" % ["FAIL" if _failed else "PASS", _checks])
	quit(1 if _failed else 0)


func _test_parallel_collection() -> void:
	var pick: Node = _menu.get_node("InitialPick")
	var origins := {}
	for id in pick._buttons.keys().slice(0, 3):
		var button: Button = pick._buttons[id]
		await _click(button.get_global_transform_with_canvas() * (button.size * 0.5))
		origins[id] = button.get_global_transform_with_canvas() * (button.size * 0.5)
	_check(pick._selected.size() == 3, "真实鼠标选择三种人物")
	await _click(pick._confirm.get_global_transform_with_canvas() * (pick._confirm.size * 0.5))
	_check(pick._collecting, "确认后锁定重复点击")
	var bundles := pick.get_children().filter(func(node): return String(node.name).contains("CardBundle"))
	_check(bundles.size() == 3 and bundles.all(func(layer): return layer.get_child_count() == 3),
		"同一时间存在三组三张，共九张收牌动画")
	pick._confirm_selection()
	_check(pick.get_children().filter(func(node): return String(node.name).contains("CardBundle")).size() == 3,
		"重复确认不产生额外收牌")
	await create_timer(0.32).timeout
	for index in bundles.size():
		_check(Vector2(bundles[index].get_meta("source_center")).distance_to(origins[pick._selected[index]])<0.1,
			"三张副本从各自被选中卡的原位展开")
	for id in pick._buttons:
		if id not in pick._selected:
			_check(pick._buttons[id].is_visible_in_tree(),"未选中的候选卡继续留在原位")
	await _shot("parallel_nine_cards")
	await create_timer(0.90).timeout
	_check(not is_instance_valid(pick), "并行收牌在约一秒后结束并进入地图")
	_check(root.get_node("App").current_run != null, "收牌后保留确认的本局")


func _move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	root.push_input(event, true)
	await process_frame
	await process_frame


func _click(point: Vector2) -> void:
	await _move(point)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _wait_state(state: String) -> void:
	var elapsed:=0.0
	while elapsed<8.0:
		if _menu.debug_state().begins_with(state):
			return
		await process_frame
		elapsed+=root.get_process_delta_time()
	_check(false, "等待菜单状态超时：" + state+" actual="+_menu.debug_state())


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/interaction_review/" + name + ".png")


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed = true
		push_error(label)
		quit(1)
		assert(ok, label)
	_checks += 1
