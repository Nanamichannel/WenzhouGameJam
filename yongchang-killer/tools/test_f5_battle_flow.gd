extends SceneTree
const MapHud = preload("res://ui/map_hud.gd")


func _initialize() -> void:
	_go.call_deferred()


func _resolve_choices() -> void:
	var app := root.get_node("App")
	while app.current_run.has_pending_choice():
		var overlay = app._choice_overlay
		assert(overlay._options.get_child_count() > 0)
		overlay._options.get_child(0).pressed.emit()
		overlay._confirm.pressed.emit()
		await process_frame


func _shot(file: String) -> void:
	print("F5 checkpoint: ",file)
	var args := OS.get_cmdline_user_args()
	var output_dir := "res://build"
	if "--capture-dir" in args:
		var index := args.find("--capture-dir")
		assert(index + 1 < args.size())
		output_dir = args[index + 1]
	elif not "--capture" in args:
		return
	DirAccess.make_dir_recursive_absolute(output_dir)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output_dir.path_join(file))


func _go() -> void:
	create_timer(60.0).timeout.connect(func(): push_error("F5 flow timed out"); quit(1))
	root.size = Vector2i(1920, 1080)
	assert(change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene")) == OK)
	await scene_changed
	var menu: Node = await current_scene.wait_for_animated_menu()
	await create_timer(2.5).timeout
	menu._start_pick_transition()
	await create_timer(3.5).timeout
	var pick = menu.get_node("InitialPick")
	await _shot("f5_initial_cards.png")
	for id in pick._buttons.keys().slice(0, 3):
		pick._buttons[id].toggled.emit(true)
	pick._confirm.pressed.emit()
	await scene_changed
	current_scene._enter_button.pressed.emit()
	await scene_changed
	while is_instance_valid(root.get_node("App").map_entry) and root.get_node("App").map_entry.blocks_choices:
		await process_frame
	await _resolve_choices()
	var prep = current_scene
	while is_instance_valid(root.get_node("App").map_entry):await process_frame
	assert(prep.scene_file_path.ends_with("preparation_sandbox.tscn"))
	assert(prep._map_material.get_shader_parameter("erase_baked_header"),"Map background must not duplicate the animated top HUD")
	if prep.hand_bar.is_entering():
		assert(prep.hand_bar._entrance_style == 0 and is_equal_approx(prep.hand_bar._entrance_speed, 1.18),
			"Battle-node entrance uses A at the slightly faster speed")
		await prep.hand_bar.entrance_finished
	var service = root.get_node("App").current_run
	for uid in service.state.hand.duplicate():
		var card = service.state.cards[uid]
		if card.kind == &"character":
			var cells: Array = service.available_deploy_cells(card)
			if not cells.is_empty():
				prep._selected_hand_uid = uid
				prep._refresh()
				var start_button = prep._map_hud.button(&"start")
				assert(start_button.disabled and is_equal_approx(start_button.self_modulate.a, 0.5))
				assert(start_button.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Deployment must pass through the start button")
				if prep._try_deploy_selected(cells[0]):
					assert(not start_button.disabled and is_equal_approx(start_button.self_modulate.a, 1.0))
					assert(prep._deployment_cards._playing.size() == 1)
					assert(prep._target_effects._playing.size() == 1, "Landing effect starts with the AE card exit")
					await create_timer(0.5).timeout
					await _shot("f5_deployment_effect.png")
					break
	var retained_hud = prep._map_hud
	var retained_pact_box = retained_hud.pact_box()
	prep._map_hud.button(&"start").pressed.emit()
	await _resolve_choices()
	# The retained hand anticipates in preparation; battle must not replay that lift.
	while prep._start_after_deployment:
		await process_frame
	await process_frame
	await create_timer(0.18).timeout
	assert(prep.hand_bar._battle_exposure > float(prep.hand_bar._values[&"idle_exposure"]), "Hand must anticipate upward before lowering")
	await _shot("f5_hand_anticipation.png")
	await scene_changed
	var battle = current_scene
	assert(battle._run_mode and battle.sim.errors.is_empty())
	assert(battle._map_material.get_shader_parameter("erase_baked_header"))
	var hud_count := 0
	for child in battle.get_children():
		if child is MapHud: hud_count += 1
	assert(hud_count == 1,"Preparation transfers exactly one live HUD into battle")
	assert(battle._battle_hand._battle_idle)
	assert(is_equal_approx(battle._battle_hand._battle_exposure, float(battle._battle_hand._values[&"aim_others_exposure"])), "Retained hand stays tucked after the preparation transition")
	await create_timer(0.85).timeout
	assert(is_equal_approx(battle._battle_hand._battle_exposure, float(battle._battle_hand._values[&"aim_others_exposure"])))
	# F4 deliberately permits lower exposure. Respect saved user values; the name
	# ribbon guarantee applies at the shipped height, not every slider position.
	if float(battle._battle_hand._battle_exposure) >= 236.0:
		for button in battle._battle_hand._cards.values():
			var name_bottom: Vector2=button.get_global_transform_with_canvas()*Vector2(button.size.x*0.5,button.size.y*0.77)
			assert(name_bottom.y<1076.0,"Battle idle cards keep their name ribbons above the screen edge")
	else:
		print("F5 hand: honoring custom idle exposure ",battle._battle_hand._values[&"idle_exposure"])
	await _shot("f5_hand_lowered.png")
	var natural_time: float = battle.sim.state.time
	await create_timer(2.0).timeout
	assert(battle.sim.state.time > natural_time + 1.0,
		"Natural battle processing must advance without manual test steps: paused=%s speed=%s result=%s errors=%s" % [battle.clock.paused, battle.clock.speed, battle.sim.state.result, battle.sim.errors])
	assert(battle._map_hud == retained_hud and battle._map_hud.pact_box() == retained_pact_box,
		"Unchanged HUD components must retain their nodes across the battle transition")
	battle._toggle_pause()
	battle._update_battle_notice()
	assert(battle._battle_notice.visible)
	battle._battle_notice.pressed.emit()
	assert(not battle.clock.paused)
	assert(battle._battle_hand._arrivals.is_empty(), "Existing preparation cards must not replay draw flights")
	assert(not battle.hud.visible and not battle.status.visible and not battle._slots.visible)
	assert(battle._map_hud.is_visible_in_tree())
	assert(battle._map_hud._pictures[&"hp"].is_visible_in_tree())
	assert(not battle._map_hud._pictures[&"deploy"].visible)
	var pact_id = service.content_db.pacts.keys()[0]
	var pact_before := int(battle.sim.pacts.get(pact_id, 0))
	battle.sim.pacts[pact_id] = pact_before + 1
	battle._update_hud()
	var gold_flash: Tween = battle._map_hud._flash_tweens[&"pact_0"]
	gold_flash.pause()
	gold_flash.custom_step(0.1)
	var digit_material: ShaderMaterial = battle._map_hud._holder(&"pact_0").get_child(0).material
	assert(float(digit_material.get_shader_parameter("flash_amount")) > 0.99)
	await _shot("f5_pact_gold_flash.png")
	battle._update_hud()
	assert(battle._map_hud._flash_tweens[&"pact_0"] == gold_flash, "Unchanged values must not restart the flash")
	gold_flash.custom_step(1.02)
	assert(float(digit_material.get_shader_parameter("flash_amount")) < 0.001)
	battle.set_process(false)
	for i in 900:
		battle._process(1.0 / 30.0)
	assert(battle.sim.state.director.spawned_count() > 0)
	await _shot("f5_battle_clean.png")
	var uid: int = battle.sim.state.ally_uids()[0]
	var point: Vector2 = battle.board.project_world(battle.board.display_position(battle.sim.state.get_unit(uid)))
	var click := InputEventMouseButton.new()
	click.position = point
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	battle.board._gui_input(click)
	assert(not battle.clock.paused and is_equal_approx(battle.clock.speed, 0.2) and battle._unit_detail_panel.visible)
	for i in 30:
		battle._process(1.0 / 30.0)
	assert(battle._map_aim > 0.99 and battle._speed_lines.is_playing())
	await create_timer(0.2).timeout
	await _shot("f5_battle_selected.png")
	battle._hide_unit_details()
	for i in 30:
		battle._process(1.0 / 30.0)
	assert(not battle.clock.paused and not battle._speed_lines.visible and battle._map_aim < 0.001)
	assert(is_equal_approx(battle.clock.speed, 1.0))
	var item_id = battle.sim.loadout.item_defs.keys()[0]
	var item_uid := 999999
	battle.sim.hand.append({"uid": item_uid, "card_id": str(item_id)})
	battle._update_combat_hand()
	battle._set_speed(2.0)
	battle._begin_item_aim(item_uid)
	assert(is_equal_approx(battle.clock.speed, 0.2) and not battle.clock.paused)
	for i in 30:
		battle._process(1.0 / 30.0)
	assert(battle._map_aim > 0.99 and battle._speed_lines.is_playing())
	battle._cancel_item()
	assert(is_equal_approx(battle.clock.speed, 2.0))
	print("PASS F5: project main -> menu -> starter pick -> map -> preparation -> start animation -> battle; art HUD only; spawns; actual unit click -> perspective and speed lines -> close and resume")
	quit()
