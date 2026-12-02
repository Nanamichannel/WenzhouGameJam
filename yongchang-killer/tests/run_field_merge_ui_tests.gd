extends SceneTree

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var db := ContentDB.new()
	db.load_all()
	db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	var service := RunService.new()
	service.setup_demo(db)
	var materials: Array = []
	for index in 3:
		var uid: int = service.add_card_to_hand(&"B09")
		while service.has_pending_choice():
			var choice := service.pending_choice()
			service.resolve_choice(choice.id, choice.options[0].value)
		service.state.hand.erase(uid)
		var card = service.card(uid)
		card.zone = &"field"
		card.cell = Vector2i(5 + index, 8)
		service.state.field[card.cell] = uid
		materials.append(uid)
	service.state.action_points = 20
	root.get_node("App").current_run = service
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	# A different field selection must be cancellable before automatic merging.
	var other_uid: int = service.add_card_to_hand(&"B25")
	service.state.hand.erase(other_uid)
	var other = service.card(other_uid)
	other.zone = &"field"
	other.cell = Vector2i(4, 8)
	service.state.field[other.cell] = other_uid
	prep._on_cell_clicked(other.cell)
	var cancel := InputEventMouseButton.new()
	cancel.button_index = MOUSE_BUTTON_RIGHT
	cancel.pressed = true
	root.push_input(cancel, true)
	assert(prep._selected_field_uid == 0, "右键必须取消其他场上人物的合成目标")
	print("PASS 右键取消场上人物选择")
	prep._on_cell_clicked(service.card(materials[0]).cell)
	service.card(materials[1]).flags["cannot_merge"] = true
	service.card(materials[1]).flags["protection_summon"] = true
	var blocked: Dictionary = service.auto_merge(materials[0])
	assert(not blocked.ok and str(blocked.reason).contains("禁止合成"))
	assert(service.card(materials[0]) != null and service.state.action_points == 20)
	var forbidden: Dictionary = service.auto_merge(materials[1])
	assert(not forbidden.ok and str(forbidden.reason).contains("禁止合成"))
	print("PASS 祭契保护复制品阻止合成并准确提示，不扣费不吞材料")
	await create_timer(2.1).timeout
	var before_feedback: String = prep.info.text
	prep._on_merge()
	assert(not prep._merging and service.state.action_points == 20)
	assert(prep.info.text == before_feedback, "非法合成不显示文字提示")
	await create_timer(0.11).timeout
	var reject_button: TextureButton = prep._map_hud.button(&"draw")
	assert(reject_button.modulate.g < 0.8 and absf(float(prep._map_hud._shortage_rotation[reject_button])) > 0.001,
		"非法合成让右下角按钮红闪并震动")
	await _shot("merge_rejected")
	await create_timer(0.6).timeout
	service.card(materials[1]).flags.erase("cannot_merge")
	service.card(materials[1]).flags.erase("protection_summon")
	var freeze: TextureButton = prep._map_hud.button(&"freeze")
	assert(is_equal_approx(freeze.self_modulate.a, 0.5))
	freeze.pressed.emit()
	assert(prep._freeze_mode and is_equal_approx(freeze.self_modulate.a, 1.0))
	assert(freeze.modulate == Color.WHITE and freeze.self_modulate == Color.WHITE)
	prep._map_hud._hover_amount[freeze] = 1.0
	prep._map_hud._apply_tint(freeze)
	assert(freeze.modulate == Color.WHITE, "冻结按钮悬停和点亮均保持原色")
	var freeze_uid: int = service.state.hand[0]
	prep._on_hand_clicked(freeze_uid)
	var snow: TextureRect = prep.hand_bar.button_for(freeze_uid).get_node("FrozenSnowflake")
	assert(service.card(freeze_uid).is_frozen() and snow.visible)
	assert(snow.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	prep._on_hand_clicked(freeze_uid)
	assert(not service.card(freeze_uid).is_frozen() and not snow.visible)
	freeze.pressed.emit()
	assert(not prep._freeze_mode and is_equal_approx(freeze.self_modulate.a, 0.5))
	assert(freeze.modulate == Color.WHITE and freeze.self_modulate == Color(1, 1, 1, 0.5))
	print("PASS 冻结按钮半透明切换、卡牌雪花标志、再次点击解冻与退出冻结模式")
	prep._on_cell_clicked(service.card(materials[0]).cell)
	var button: TextureButton = prep._map_hud.button(&"draw")
	assert(button.size.is_equal_approx(freeze.size), "合成按钮与冻结按钮等大")
	assert(prep.find_children("*", "Button", true, false).all(func(control: Button):
		return not control.text.contains("合成同名一星")), "移除旧的文字合成按钮")
	var point: Vector2 = button.get_global_transform_with_canvas() * (button.size * 0.5)
	await _shot("merge_button_size")
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	await process_frame
	print("MERGE BUTTON ", button.get_global_rect(), " HOVER ", root.gui_get_hovered_control())
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
	await process_frame
	assert(prep._merging, "点击右下角合成按钮后播放动画")
	await create_timer(0.60).timeout
	await _shot("merge_gold")
	await create_timer(0.14).timeout
	await _shot("merge_white")
	await create_timer(0.76).timeout
	assert(not prep._merging, "合成动画完成后解除锁定")
	var combined := service.hand_cards().filter(func(card): return card.def_id == &"B09" and card.star == 2)
	var merged = combined[0] if not combined.is_empty() else null
	assert(merged != null and prep.hand_bar.button_for(merged.uid).visible, "合成卡归位后恢复真实手牌显示")
	var ok: bool = service.state.field.size() == 1 and service.state.field.get(other.cell) == other_uid and merged != null and merged.star == 2
	print("PASS" if ok else "FAIL", " 三张场上一星通过实际鼠标点击合成，1.5秒内完成")
	quit(0 if ok else 1)


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/interaction_review"))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/interaction_review/" + name + ".png")
