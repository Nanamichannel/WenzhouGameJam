extends SceneTree

const Run = preload("res://domain/run/run_service.gd")
var passed := 0
var failed := 0
var before := {}
const OUTPUT := "N:/apps/GamejamWenzhou/build/battle_start_review"

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: passed += 1; print("PASS ", label)
	else: failed += 1; printerr("FAIL ", label)

func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	root.get_texture().get_image().save_png(OUTPUT.path_join(label+".png"))

func capture(prep) -> void:
	before = {"hand": prep.hand_bar, "cards": prep.hand_bar._cards.duplicate(),
		"poses": prep.hand_bar.capture_poses(), "hud": prep._map_hud,
		"breath": prep._map_hud._breath_age, "map": prep._map_backdrop,
		"actors": prep.board.characters.actors.duplicate(), "clocks": {}, "centers": {},
		"sim": prep._warmed_battle.sim, "finished": Time.get_ticks_usec()}
	for uid in before.actors:
		var actor = before.actors[uid]
		before.clocks[uid] = actor._idle_age
		before.centers[uid] = prep.board.get_global_transform_with_canvas() * actor.visual_center()
	check(prep._warmed_battle.sim.state.time == 0.0 and prep._warmed_battle.sim.state.tick == 0,
		"演出结束前不偷跑战斗 tick")
	check(float(prep.service.state.metrics.get("battleStartedAt", 0.0)) == 0.0, "演出不计入战斗统计用时")

func _run() -> void:
	create_timer(50).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920,1080)
	var app := root.get_node("App")
	for round_index in 2:
		var run := Run.new()
		check(run.setup_demo(app.content), "建立真实本局 %d" % round_index)
		run.state.action_points = 100
		run.state.deploy_slots = 100
		var card = run.card(run.state.hand[0])
		var cells: Array = run.available_deploy_cells(card)
		check(not cells.is_empty() and run.deploy(card.uid, cells[0]).ok, "部署真实角色")
		app.current_run = run
		change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
		await scene_changed
		var prep = current_scene
		if prep.hand_bar.is_entering(): await prep.hand_bar.entrance_finished
		# Tweak after warmup, without writing the user's saved configuration.
		var live_motion: Dictionary = prep._motion.duplicate()
		live_motion[&"projectile_speed"] = 215.0
		prep._set_motion_values(live_motion)
		prep._set_motion_preview(prep.MotionPanel.Preview.IDLE)
		prep._on_start_battle()
		prep._on_start_battle()
		var sequence = prep._battle_start_sequence
		sequence.finished.disconnect(prep._enter_battle)
		sequence.finished.connect(capture.bind(prep))
		sequence.finished.connect(prep._enter_battle)
		await create_timer(0.2).timeout
		while prep._warmed_battle == null or prep._warmed_battle.sim == null: await process_frame
		check(prep._warmed_battle.sim.state.time == 0.0
			and not prep._warmed_battle.can_process(), "提前初始化完成且战斗处理关闭")
		if round_index == 0: await shot("01_start_animation")
		await scene_changed
		var battle = current_scene
		var handoff_ms := (Time.get_ticks_usec()-int(before.finished))/1000.0
		check(handoff_ms < 150.0, "动画结束交接 <150ms（实测 %.2fms）" % handoff_ms)
		check(battle.sim == before.sim and battle._run_mode and battle.sim.errors.is_empty(),
			"接管已初始化的唯一战斗实例")
		check(float(run.state.metrics.get("battleStartedAt", 0.0)) > 0.0, "正式交接时才记录战斗开始时间")
		check(is_equal_approx(battle._motion[&"projectile_speed"], 215.0), "后台预建后仍使用最新 F4 参数")
		check(battle._battle_hand._pose == battle.MotionPanel.Preview.FOLLOW, "调参预览模式不带入正式战斗")
		check(battle._battle_hand == before.hand and not battle._battle_hand.is_entering(), "原手牌实例继续运动")
		for uid in before.cards:
			var button = battle._battle_hand.button_for(uid)
			check(button == before.cards[uid] and button.button_mask == MOUSE_BUTTON_MASK_LEFT,
				"卡牌节点保留且战斗点击已启用 %d" % uid)
			check(button.position.is_equal_approx(before.poses[uid].position)
				and is_equal_approx(button.rotation, before.poses[uid].rotation), "手牌交接不跳位 %d" % uid)
		check(battle._battle_hand._arrivals.is_empty(), "不重新排队发牌")
		check(battle._map_hud == before.hud and is_equal_approx(battle._map_hud._breath_age, before.breath),
			"HUD 原实例与呼吸相位保留")
		check(battle._map_backdrop == before.map, "地图原实例保留")
		for uid in battle.sim.state.ally_uids():
			var unit = battle.sim.state.get_unit(uid)
			if not before.actors.has(unit.run_uid): continue
			var actor = battle.board.characters.actors[uid]
			check(actor == before.actors[unit.run_uid]
				and is_equal_approx(actor._idle_age, before.clocks[unit.run_uid]), "角色与待机相位保留")
			var center: Vector2 = battle.board.get_global_transform_with_canvas() * actor.visual_center()
			check(center.distance_to(before.centers[unit.run_uid]) < 1.0, "角色交接位置误差 <1px")
		check(battle._map_hud.deck_pressed.get_connections().size() == 1
			and battle._battle_hand.card_pressed.get_connections().size() == 1,
			"不残留准备页输入连接或重复响应")
		await create_timer(0.15).timeout
		check(battle.sim.state.time > 0.0, "交接后立即正常推进战斗")
		if round_index == 0: await shot("02_combat_started")
		battle._restart()
		check(battle._battle_hand.is_entering(), "正常重开仍完整播放手牌入场")
	# Leaving preparation while the warm scene is being built must release it.
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var abandoned = weakref(current_scene)
	await process_frame
	var empty := Control.new()
	var destination := PackedScene.new()
	destination.pack(empty)
	empty.free()
	change_scene_to_packed(destination)
	await scene_changed
	await process_frame
	check(abandoned.get_ref() == null, "中途离开准备页释放后台场景")
	print("Battle start handoff: %d passed, %d failed" % [passed,failed])
	quit(1 if failed else 0)
