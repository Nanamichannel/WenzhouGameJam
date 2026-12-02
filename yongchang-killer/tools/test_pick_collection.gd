extends SceneTree

const Run = preload("res://domain/run/run_service.gd")
const OUTPUT := "res://build/pick_collection_review/"
var _failed := false
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", message)


func _bundles(owner: Node) -> Array:
	return owner.get_children().filter(func(node): return String(node.name).contains("CardBundle"))


func _snapshot(owner: Control, buttons: Dictionary) -> Dictionary:
	var snapshots := {}
	for id in buttons:
		var button: Control = buttons[id]
		var transform := owner.get_global_transform_with_canvas().affine_inverse()*button.get_global_transform_with_canvas()
		snapshots[id] = {"center":transform*(button.size*0.5), "transform":button.get_global_transform_with_canvas()}
	return snapshots


func _check_unselected(buttons: Dictionary, snapshots: Dictionary, selected: Array, label: String) -> void:
	for id in buttons:
		if id not in selected:
			var button: Control = buttons[id]
			check(button.is_visible_in_tree() and button.modulate.a>0.99
				and button.get_global_transform_with_canvas().is_equal_approx(snapshots[id].transform),
				label+"：未选中的卡保持原位 "+str(id))


func _check_copies(owner: Control, bundles: Array, snapshots: Dictionary, selected: Array) -> void:
	check(bundles.size()==selected.size(),"选中的每种牌各创建一组收牌")
	for index in bundles.size():
		var layer: Control = bundles[index]
		check(layer.get_child_count()==3,"每组恰好三张副本")
		var center: Vector2 = snapshots[selected[index]].center
		for card in layer.get_children():
			var point: Vector2 = owner.get_global_transform_with_canvas().affine_inverse() \
				*(card.get_global_transform_with_canvas()*(card.size*0.5))
			check(point.distance_to(center)<0.01,"三张副本从被选卡原位出现")


func _shot(file: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUTPUT+file+".png")


func _run() -> void:
	create_timer(65).timeout.connect(func(): push_error("Pick collection timed out"); quit(1))
	root.size = Vector2i(1920,1080)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var app := root.get_node("App")
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	var main = current_scene
	var menu = await main.wait_for_animated_menu()
	await create_timer(2.6).timeout
	menu._start_pick_transition()
	for frame in 600:
		if menu.debug_state().begins_with("PICK"):
			break
		await process_frame
	await create_timer(2.7).timeout
	var pick = menu.get_node("InitialPick")
	var ids: Array = pick._buttons.keys()
	var selected: Array = [ids[0],ids[2],ids[4]]
	for id in selected:
		pick._toggle_card(true,id)
	var snapshots := _snapshot(pick,pick._buttons)
	await _shot("initial_before")
	pick._confirm_selection()
	var acquired_count: int = app.current_run.state.cards.size()
	var bundles := _bundles(pick)
	_check_copies(pick,bundles,snapshots,selected)
	check(pick._collecting and pick._ae_stage.visible,"AE初选确认后锁定输入并保留候选层")
	for id in selected:
		check(not pick._slots[id].visible and pick._buttons[id].modulate.a==0.0,
			"AE初选只隐藏被选原卡及其选中特效")
	_check_unselected(pick._buttons,snapshots,selected,"AE初选确认当帧")
	pick._confirm_selection()
	check(_bundles(pick).size()==3,"初选重复确认不多发卡")
	await create_timer(0.28).timeout
	_check_unselected(pick._buttons,snapshots,selected,"三组同时展开期间")
	await _shot("initial_spread")
	# A slow first group catches waiting only for the last-started group.
	bundles[0].process_mode = Node.PROCESS_MODE_DISABLED
	await create_timer(1.0).timeout
	check(current_scene==main and is_instance_valid(pick) and _bundles(pick).size()==1,
		"其他组已收完，仍等待尚未完成的第一组，不提前切场景")
	_check_unselected(pick._buttons,snapshots,selected,"等待最后一组完成期间")
	await _shot("initial_waiting")
	bundles[0].process_mode = Node.PROCESS_MODE_INHERIT
	await scene_changed
	check(current_scene.scene_file_path.ends_with("run_map.tscn") and acquired_count>=9
		and app.current_run.state.cards.size()==acquired_count,
		"九张全部收回后才切到地图，收牌过程不重复发牌（含已抽入手牌）")

	# The standalone grid also keeps unused candidates in their original layout slots.
	app.current_run = null
	change_scene_to_file("res://ui/screens/initial_pick/initial_pick.tscn")
	await scene_changed
	pick = current_scene
	await process_frame
	await process_frame
	selected = pick._buttons.keys().slice(0,3)
	for id in selected:
		pick._toggle_card(true,id)
	snapshots = _snapshot(pick,pick._buttons)
	pick._confirm_selection()
	_check_copies(pick,_bundles(pick),snapshots,selected)
	await create_timer(0.25).timeout
	_check_unselected(pick._buttons,snapshots,selected,"独立初选网格不因隐藏选中牌而重新排版")
	await _shot("standalone_spread")
	await scene_changed
	check(current_scene.scene_file_path.ends_with("run_map.tscn"),"独立初选收牌结束后进入地图")

	var run := Run.new()
	check(run.setup_demo(app.content),"建立普通选卡测试")
	app.current_run = run
	run.state.pending_reward = true
	run.state.reward_rounds_remaining = 2
	run.state.reward_source_battle = 1
	run.state.reward_candidates = ["B03","B14","B24"]
	change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")
	await scene_changed
	var reward = current_scene
	await create_timer(0.85).timeout
	selected = ["B14"]
	reward._select_card(selected[0])
	snapshots = _snapshot(reward,reward._card_buttons)
	var cards_before: int = run.state.cards.size()
	await _shot("reward_before")
	reward._confirm_selection()
	_check_copies(reward,_bundles(reward),snapshots,selected)
	check(reward._card_buttons["B14"].modulate.a==0.0
		and not reward._selection_targets["B14"].has_node("SelectionEffect"),
		"普通选卡先隐藏原卡和高亮，由三张副本接管")
	_check_unselected(reward._card_buttons,snapshots,selected,"普通选卡确认当帧")
	reward._confirm_selection()
	reward._on_skip()
	reward._on_menu()
	check(current_scene==reward and run.state.cards.size()==cards_before+3 and run.state.reward_rounds_remaining==1,
		"收牌期间确认、跳过和返回均不打断流程或重复领取")
	await create_timer(0.28).timeout
	_check_unselected(reward._card_buttons,snapshots,selected,"普通选卡展开期间")
	await _shot("reward_spread")
	await create_timer(1.0).timeout
	check(current_scene==reward and not reward._leaving and _bundles(reward).is_empty()
		and reward._card_buttons.values().all(func(button): return button.modulate.a>0.99),
		"有下一轮时，收牌全部完成后才更新候选")
	await create_timer(0.7).timeout
	selected = [reward._card_buttons.keys()[0]]
	reward._select_card(selected[0])
	snapshots = _snapshot(reward,reward._card_buttons)
	reward._confirm_selection()
	await create_timer(0.28).timeout
	check(current_scene==reward and reward._leaving,"最后一轮收牌尚未完成时保留当前场景")
	_check_unselected(reward._card_buttons,snapshots,selected,"最后一轮收牌期间")
	await _shot("reward_final_spread")
	await scene_changed
	check(current_scene.scene_file_path.ends_with("run_map.tscn"),"最后一轮收牌及洗牌完成后才切到地图")
	current_scene.queue_free()
	app.current_run = null
	await process_frame
	print("Pick collection: %d checks, failed=%s" % [_checks,_failed])
	quit(1 if _failed else 0)
