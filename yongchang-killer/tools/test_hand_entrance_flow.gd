extends SceneTree

const Run = preload("res://domain/run/run_service.gd")
const Motion = preload("res://ui/effects/hand_entrance_motion.gd")
const OUTPUT := "res://build/hand_entrance_applied/"
var _failed := false
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _shot(file: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUTPUT + file + ".png")


func _all_outside(hand) -> bool:
	for button in hand._cards.values():
		for point in [Vector2.ZERO, Vector2(button.size.x, 0), button.size, Vector2(0, button.size.y)]:
			if (button.get_global_transform_with_canvas() * point).x >= 0.0:
				return false
	return true


func _run() -> void:
	create_timer(45).timeout.connect(func(): push_error("Hand entrance flow timed out"); quit(1))
	root.size = Vector2i(1920, 1080)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	FileAccess.open(OUTPUT + ".gdignore", FileAccess.WRITE).close()
	var app := root.get_node("App")
	var run := Run.new()
	check(run.setup_demo(app.content), "建立准备阶段场景")
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	var hand = prep.hand_bar
	check(hand.is_entering() and hand._entrance_style == Motion.Style.BREEZE
		and is_equal_approx(hand._entrance_speed, 1.18), "进入战斗节点自动播放 A，速度为预览的 1.18 倍")
	check(_all_outside(hand) and hand._arrivals.is_empty(), "首帧卡牌都在左侧屏幕外，不先闪到手上")
	var first_uid: int = run.state.hand[0]
	var cards_before: int = run.state.cards.size()
	prep._on_hand_clicked(first_uid)
	prep._on_merge()
	check(prep._selected_hand_uid == 0 and run.state.cards.size() == cards_before,
		"飞行期间点击和合成不打断入场")
	await create_timer(0.32).timeout
	var age: float = hand._entrance_time
	prep._refresh()
	check(is_equal_approx(hand._entrance_time, age), "刷新界面不重播或跳过入场")
	await _shot("preparation_flying")
	prep._on_start_battle()
	prep._on_start_battle()
	check(prep._start_after_hand_entrance and not prep._battle_presentation_started and hand.is_entering(),
		"提前重复点开战只排队，保留完整手牌动画")
	await hand.entrance_finished
	check(not hand.is_entering() and hand._cards.values().all(func(button): return button.visible),
		"全部卡牌落稳才结束入场")
	await process_frame
	await process_frame
	check(prep._battle_presentation_started and not prep._start_after_hand_entrance,
		"入场完成后自动开始已排队的开战")
	await scene_changed
	var battle = current_scene
	check(battle._run_mode and not battle._battle_hand.is_entering() and battle._battle_hand._arrivals.is_empty(),
		"准备到正式战斗连续承接已发好的手牌，避免重复发牌")
	await create_timer(0.3).timeout
	check(battle.sim.state.time > 0.0, "承接手牌后的战斗正常推进")
	await _shot("battle_retained")

	# A pre-battle choice must not hide any of the hand entrance behind its modal.
	run = Run.new()
	check(run.setup_demo(app.content), "建立带前置选择的准备场景")
	run._action_request_choice({"prompt": "入场测试选择", "layers": {"white": 1, "blue": 1, "gold": 1},
		"pact": "A03"}, {"card_id": "B01"}, {})
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	prep = current_scene
	hand = prep.hand_bar
	await create_timer(0.25).timeout
	check(prep._hand_entrance_pending and not hand.is_processing()
		and hand._cards.values().all(func(button): return not button.visible),
		"前置选牌弹窗期间不偷偷播放发牌")
	var request: Dictionary = run.pending_choice()
	var resolved: Dictionary = run.resolve_choice(request.id, request.options[0].value)
	check(resolved.ok and hand.is_entering() and hand._entrance_time < 0.05,
		"选择结束后从第一张完整播放 A")
	await create_timer(0.8).timeout
	await _shot("preparation_full_fan")
	if hand.is_entering():
		await hand.entrance_finished
	first_uid = run.state.hand[0]
	prep._on_hand_clicked(first_uid)
	check(prep._selected_hand_uid == first_uid, "入场结束恢复正常选牌")

	# Direct battle/restart lacks retained preparation poses, so it also gets A.
	app.pending_battle = run.build_battle_loadout()
	change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")
	await scene_changed
	battle = current_scene
	hand = battle._battle_hand
	check(hand.is_entering() and hand._entrance_style == Motion.Style.BREEZE and _all_outside(hand),
		"直接进入战斗时同样从左侧逐张发牌")
	await create_timer(0.25).timeout
	check(battle.sim.state.time == 0.0 and not battle.clock.paused,
		"发牌展示完之前不推进战斗，也不改手动暂停状态")
	await _shot("direct_battle_flying")
	if hand.is_entering():
		await hand.entrance_finished
	await create_timer(0.15).timeout
	check(battle.sim.state.time > 0.0 and not battle.clock.paused, "发牌结束后自然开始战斗")
	await _shot("direct_battle_settled")
	battle._restart()
	check(battle._battle_hand.is_entering() and _all_outside(battle._battle_hand), "重开战斗重新从左侧入场")
	current_scene.queue_free()
	await process_frame
	print("Hand entrance flow: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)
