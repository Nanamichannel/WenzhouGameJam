extends SceneTree

## M10 headless UI 冒烟：结算页能构建、能读指标；战场板能实例化。

const ContentDB = preload("res://content/content_db.gd")
const RunService = preload("res://domain/run/run_service.gd")
const CardInfo = preload("res://ui/card_info.gd")
const RuntimePaths = preload("res://infrastructure/runtime_paths.gd")
const XlsxWorkbook = preload("res://infrastructure/xlsx_workbook.gd")

var _passed := 0
var _failed := 0
var _demo_fixture := ContentDB.new()


func _initialize() -> void:
	_demo_fixture.load_all()
	print("== M10 UI smoke tests ==")
	var summary_scene = load("res://ui/screens/summary/run_summary.tscn")
	_check(summary_scene != null, "结算场景可加载", "")
	if summary_scene != null:
		var summary = summary_scene.instantiate()
		root.add_child(summary)
		_check(summary._summary_text().find("没有") >= 0, "无本局时显示提示", summary._summary_text())

		var db = ContentDB.new()
		db.load_all()
		var service = RunService.new()
		service.setup_demo(db)
		summary._service = service
		var text: String = summary._summary_text()
		_check(text.find("结果：进行中") >= 0, "结算页显示结果", text)
		_check(text.find("战斗：完成 0 场") >= 0, "结算页显示战斗数", text)
		_check(summary._format_time(75.0) == "01:15", "时长格式 mm:ss", summary._format_time(75.0))

		service.apply_battle_report({
			"result": "lose",
			"base_hp": 0,
			"damage_to_base": 10,
			"damage_taken_by_ally": {},
			"allies": [],
		})
		summary._ensure_report()
		var path := str(service.state.metrics.get("reportPath", ""))
		_check(path != "" and FileAccess.file_exists(path), "结算页写入报告", path)
		if path != "" and FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		summary.queue_free()

	var board_script = load("res://ui/screens/battle/battle_board.gd")
	_check(board_script != null, "战场板脚本可加载", "")
	if board_script != null:
		var board = board_script.new()
		root.add_child(board)
		_check(board != null and board.has_method("push_fx"), "战场板可实例化", "")
		board.queue_free()

	await _test_initial_pick_flow()
	await _test_campaign_menu_and_layout()
	await _test_card_info_layout()
	await _test_mixed_merge_flow()
	await _test_preparation_hand_gestures()
	await _test_event_flow()
	await _test_purge_event_selection()
	await _test_battle_item_flow()
	await _test_spawn_tuning()
	await _test_preparation_tuning()
	await _test_deck_entry_points()
	await _test_choice_trial()
	await _test_final_card_trials()
	await _test_enemy_skill_trial_entry()
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_initial_pick_flow() -> void:
	if change_scene_to_file("res://app/main.tscn") != OK:
		_check(false, "主菜单可加载", "")
		return
	await scene_changed
	var menu: Node = await current_scene.wait_for_animated_menu()
	if menu == null:
		_check(false, "主菜单可加载", "")
		return
	var fill := menu.get_node_or_null("背景/2D后层/Sprites2D后/背景填充") as Sprite2D
	_check(fill != null and not menu.has_node("背景/2D后层/Sprites2D后/图案背景"),
		"主菜单保留完整底图并移除图案背景入口", "")
	await _test_guide_scroll_opacity(menu)
	await _test_main_menu_settings_scrolls(menu)
	if not await _click_animated_start():
		return
	var background := menu.get_node("背景/BgPlayer") as AnimationPlayer
	var stage := menu.get_node("背景/总页面") as Node2D
	_check(not stage.visible and menu.debug_state().begins_with("START_EXIT clip=start_exit"),
		"开始按钮先播放菜单退场", menu.debug_state())
	await create_timer(0.2).timeout
	_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "开始游戏时不显示图案背景", "")
	await create_timer(0.25).timeout
	_check(not stage.visible and background.is_playing(), "菜单退场时背景独立播放", "")
	await create_timer(0.20).timeout
	var pick := menu.get_node_or_null("InitialPick")
	_check(pick != null and stage.visible and not pick._entrance_finished,
		"菜单退场后立即进场，进场期间锁定点选", "")
	var incoming := stage.get_node("金汤和 拷贝") as Polygon2D
	_check(stage.visible and incoming.modulate.a > 0.99 and incoming.position.y + incoming.offset.y < 1080.0,
		"略过首张卡尚未进入画布的前奏", "")
	_check(_scroll_layers_hidden(menu._scroll_nodes), "初选期间卷轴保持透明", "")
	_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "初选期间不显示图案背景", "")
	if pick == null:
		return
	var menu_scene := current_scene
	if not _press("返回主菜单"):
		return
	await process_frame
	_check(is_instance_valid(menu) and current_scene == menu_scene and background.is_playing() and not stage.visible,
		"初选返回复用主菜单和背景播放器", "")
	if not await _click_animated_start():
		return
	await create_timer(0.7).timeout
	pick = menu.get_node_or_null("InitialPick")
	_check(pick != null and stage.visible, "返回后仍可重新进入初选", "")
	if pick == null:
		return
	var buttons: Array = pick._buttons.values()
	_check(buttons.size() == 6 and pick._confirm.disabled, "正常开局显示六个候选", str(buttons.size()))
	if buttons.size() != 6:
		return
	_check(_visible_button("查看卡组") != null, "开局选卡页提供查看卡组入口", "")
	_check(buttons[0].disabled and buttons[5].disabled, "离落点还远的卡牌保持锁定", "")
	await create_timer(0.75).timeout
	_check(not pick._entrance_finished and not buttons[0].disabled and buttons[5].disabled,
		"先接近落点的卡牌提前解锁", "")
	_click_pick_button(buttons[0])
	await process_frame
	_check(buttons[0].button_pressed, "还在收尾的卡牌接受真实点击", "")
	await create_timer(0.22).timeout
	for index in range(1, 3):
		_click_pick_button(buttons[index])
		await process_frame
	_check(not pick._entrance_finished and not pick._confirm.disabled,
		"其余卡牌仍在入场时选满三张即可确认", "")
	for index in range(3):
		buttons[index].button_pressed = false
	await create_timer(1.5).timeout
	_check(pick._entrance_finished and background.is_playing(), "卡牌到位后可点，背景继续播放", "")
	var slot := buttons[0].get_parent() as Node2D
	var placeholder_textures := {}
	var lowest_card_z := slot.z_index
	for button in buttons:
		var surface := button.get_parent() as Polygon2D
		lowest_card_z = mini(lowest_card_z, (button.get_parent() as CanvasItem).z_index)
		if surface != null and surface.texture != null and surface.self_modulate.a > 0.99 and surface.modulate.a > 0.99:
			placeholder_textures[surface.texture.resource_path] = true
	_check(placeholder_textures.size() == 3, "原有三张占位图全部可见", str(placeholder_textures.keys()))
	_check(slot.position.is_equal_approx(Vector2(583, 320)), "首卡停靠原 AE 槽位", str(slot.position))
	var first_id: String = pick._buttons.keys()[0]
	_check((buttons[0] as Button).accessibility_name == pick._draft.content_db.cards[StringName(first_id)].name,
		"占位卡显示实际随机候选", str(first_id))
	_click_pick_button(buttons[0])
	await process_frame
	var effect := slot.get_node_or_null("SelectionEffect") as Node2D
	_check(buttons[0].button_pressed and effect != null and effect.style==2, "鼠标单击选卡并播放C敕印开阵", "")
	_check(effect != null and effect.z_as_relative and effect.z_index < 0,
		"选中特效主体位于当前卡面下方", "")
	_check(effect != null and effect.age < 0.5, "选中特效从开阵开始", "")
	await create_timer(2.22).timeout
	_check(is_instance_valid(effect) and effect.age>2.0 and is_equal_approx(effect.modulate.a,1.0),
		"敕印持续保持，金卡粒子继续运动", "")
	_click_pick_button(buttons[0])
	await process_frame
	_check(not buttons[0].button_pressed and not slot.has_node("SelectionEffect"), "再次点击取消选择与特效", "")
	for index in range(3):
		_click_pick_button(buttons[index])
		await process_frame
	var app := root.get_node("App")
	_check(app.current_run == null and buttons[3].disabled and not pick._confirm.disabled,
		"选满三张才开放右下确认，不能选第四张", "")
	set_meta("trial_menu", true)
	if pick._confirm.disabled:
		return
	_click_pick_button(pick._confirm)
	await scene_changed
	var run_service = app.current_run
	_check(run_service != null, "确认后建立本局", "")
	while run_service != null and run_service.has_pending_choice():
		var request: Dictionary = run_service.pending_choice()
		if request.options.is_empty() or not run_service.resolve_choice(request.id, request.options[0].value).ok:
			_check(false, "开局的入手选择能正常完成", str(request))
			return
	if run_service == null or not _press("进入当前节点"):
		return
	await scene_changed
	_check(current_scene.name == &"PreparationSandbox" and run_service.state.hand.size() == 4, "地图进入首战准备", str(current_scene.name))
	if current_scene.hand_bar.is_entering():
		await current_scene.hand_bar.entrance_finished
	var withdraw: Button = null
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text == "撤下":
			withdraw = button
			break
	_check(withdraw != null and withdraw.is_visible_in_tree() and withdraw.global_position.y < current_scene._ap.global_position.y,
		"撤下按钮常驻在行动点上方", str(withdraw.global_position if withdraw != null else Vector2.ZERO))
	var selected_uid: int = run_service.state.hand[0]
	current_scene._on_hand_clicked(selected_uid)
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	current_scene._input(right_click)
	_check(current_scene._selected_hand_uid == 0 and current_scene._table.aim_card == null,
		"瞄准状态下右键取消人物选择", str(current_scene._selected_hand_uid))
	var item_uid: int = run_service.add_card_to_hand(&"ITEM_CHERRY")
	current_scene._refresh()
	_check(item_uid != 0 and current_scene.hand_bar.button_for(item_uid) != null,
		"道具以整张卡面出现在手牌里", str(item_uid))
	current_scene._on_hand_clicked(item_uid)
	await process_frame
	_check(current_scene._table.aim_card == null and current_scene._selected_hand_uid == item_uid,
		"准备阶段选中道具只出详情、不进入部署瞄准", str(current_scene._selected_hand_uid))
	current_scene._freeze_mode = true
	current_scene._on_hand_clicked(item_uid)
	current_scene._freeze_mode = false
	_check(run_service.card(item_uid).is_frozen(), "冻结模式下手牌里的道具可以冻结", "")
	run_service.toggle_freeze(item_uid)
	current_scene._cancel_hand_selection()
	var freeze_button: Control = current_scene._map_hud.button(&"freeze")
	_check(freeze_button != null and freeze_button.is_visible_in_tree(), "准备页使用手绘冻结按钮", "")
	if freeze_button != null:
		freeze_button.pressed.emit()
		current_scene._on_hand_clicked(selected_uid)
		_check(current_scene._freeze_mode and run_service.card(selected_uid).is_frozen()
			and current_scene._freeze_button.text == "退出冻结",
			"冻结模式下点击牌可冻结", "")
		freeze_button.pressed.emit()
		_check(not current_scene._freeze_mode, "再次点击冻结按钮退出冻结模式", "")
	var hud_start: Control = current_scene._map_hud.button(&"start")
	var hud_home: Vector2 = hud_start.position
	current_scene._map_hud.play_entrance()
	await create_timer(2.4).timeout
	_check(hud_start.position.is_equal_approx(hud_home) and is_equal_approx(hud_start.modulate.a, 1.0),
		"HUD 进场动效结束后落回原位", str(hud_start.position))
	_check(current_scene._map_hud.is_breathing()
		and absf(hud_start.rotation) > 0.0005,
		"HUD 进场结束后进入呼吸摆动", str(hud_start.rotation))
	current_scene._map_hud.set_breath(0.0, 3.4)
	_check(not current_scene._map_hud.is_breathing()
		and is_zero_approx(hud_start.rotation) and hud_start.scale.is_equal_approx(Vector2.ONE),
		"呼吸幅度归零后停止摆动并复位", str(hud_start.rotation))
	current_scene._map_hud.set_breath(3.0, 3.4)
	current_scene._map_hud.play_entrance()
	await create_timer(2.4).timeout
	_check(hud_start.position.is_equal_approx(hud_home) and is_equal_approx(hud_start.modulate.a, 1.0),
		"HUD 进场动效可重复触发且不卡在隐藏状态", str(hud_start.position))
	hud_start.mouse_entered.emit()
	await create_timer(0.3).timeout
	_check(hud_start.scale.x > 1.02, "HUD 按钮悬停放大", str(hud_start.scale.x))
	hud_start.mouse_exited.emit()
	await create_timer(0.3).timeout
	_check(absf(hud_start.scale.x - 1.0) < 0.02, "HUD 按钮移出后回落", str(hud_start.scale.x))
	var hud_freeze: Control = current_scene._map_hud.button(&"freeze")
	current_scene._map_hud.set_frozen(true)
	hud_freeze.mouse_entered.emit()
	await create_timer(0.3).timeout
	_check(hud_freeze.modulate == Color.WHITE,
		"冻结按钮悬停时保留原色", str(hud_freeze.modulate))
	hud_freeze.mouse_exited.emit()
	current_scene._map_hud.set_frozen(false)
	await create_timer(0.3).timeout
	var merge_button: Control = current_scene._map_hud.button(&"draw")
	merge_button.mouse_entered.emit()
	await create_timer(0.3).timeout
	_check(merge_button.scale.x > 1.02, "合成按钮悬停放大", str(merge_button.scale.x))
	merge_button.mouse_exited.emit()
	await create_timer(0.3).timeout
	_check(absf(merge_button.scale.x - 1.0) < 0.01, "合成按钮移出后回落", str(merge_button.scale.x))
	current_scene._toggle_action_panel()
	await process_frame
	if not _press("重开本局"):
		return
	await scene_changed
	if not _press("返回主菜单"):
		return
	await scene_changed
	_check(app.current_run == run_service, "取消重开保留当前本局", "")
	app.current_run = null


func _test_guide_scroll_opacity(menu: Node) -> void:
	_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "普通主菜单不加载图案背景", "")
	var scroll_layers: Array[CanvasItem] = menu._scroll_nodes
	_check(_scroll_layers_hidden(scroll_layers), "主菜单进场时卷轴不透明度为零", "")
	await create_timer(2.1).timeout
	for attempt in range(2):
		menu.debug_click_guide()
		_check(menu._scroll_stack._opening_roller.texture.resource_path.ends_with("卷柄将领.png"),
			"图鉴展开用将领卷柄扫蒙版", "")
		await create_timer(0.2).timeout
		_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "打开图鉴时不显示图案背景", "")
		await create_timer(1.75).timeout
		_check(menu.debug_state().begins_with("SCROLLED") and scroll_layers.any(func(layer: CanvasItem) -> bool:
			return layer.visible and layer.modulate.a * layer.self_modulate.a > 0.01),
			"第 %d 次打开图鉴时卷轴仍可见" % (attempt + 1), menu.debug_state())
		var stack = menu._scroll_stack
		_check(stack._order == [&"generals", &"enemies", &"map"]
			and stack._slots[0].texture.resource_path.ends_with("卷轴将士.png")
			and stack._slots[1].texture.resource_path.ends_with("卷轴敌军.png")
			and stack._slots[2].texture.resource_path.ends_with("卷轴地图.png"), "图鉴按将士、敌军、地图绑定新卷轴", "")
		var initial: Vector2 = stack._slots[2].position
		var middle: Vector2 = stack._slots[1].position
		_click_scroll_edge(stack._slots[2])
		await create_timer(0.09).timeout
		_check(stack._slots[2].position.x < initial.x - 12.0, "点露出的地图卷轴时先向左抽出", str(stack._slots[2].position))
		var progress: float = stack._blend.get_shader_parameter("transition")
		var expected_alpha := lerpf(stack._alphas[2], stack._alphas[0], progress)
		_check(stack._blend_rect.visible and not stack._slots[0].visible and not stack._slots[2].visible
			and progress > 0.0 and progress < 1.0 and is_equal_approx(stack._slots[2].self_modulate.a, expected_alpha),
			"换卷期间用线性透明度过渡连续合成两种覆盖顺序", str(progress))
		await create_timer(0.30).timeout
		_check(stack._order == [&"map", &"enemies", &"generals"] and stack._slots[1].position == middle
			and stack._slots[0].self_modulate.a > stack._slots[1].self_modulate.a
			and stack._slots[1].self_modulate.a > stack._slots[2].self_modulate.a,
			"地图与正面卷轴交换位置和透明度，中间卷轴留在原位", "")
		menu.debug_right_click()
		_check(menu.debug_state().begins_with("SCROLL_OUT") and not _scroll_layers_hidden(scroll_layers),
			"卷轴退场时仍保留动画", "")
		await create_timer(1.6).timeout
		_check(_scroll_layers_hidden(scroll_layers), "退出图鉴后卷轴不透明度恢复为零", "")
		_check(not menu.has_node("背景/2D后层/Sprites2D后/图案背景"), "退出图鉴后不显示图案背景", "")
		if attempt == 0:
			await create_timer(1.6).timeout


func _test_main_menu_settings_scrolls(menu: Node) -> void:
	await create_timer(1.55).timeout
	var settings_sprite: Sprite2D = menu._btn_sprite["设置"]
	var point := settings_sprite.get_global_transform_with_canvas() * (settings_sprite.offset + settings_sprite.texture.get_size() / 2.0)
	_push_hand_button(point, true)
	_push_hand_button(point, false)
	var stack = menu._scroll_stack
	_check(stack._opening_roller.texture.resource_path.ends_with("卷柄设置.png"),
		"设置展开用设置卷柄扫蒙版", "")
	await create_timer(0.9).timeout
	var mask: ShaderMaterial = stack._slots[0].material
	var knob_rect: Rect2 = stack._panel.volume_knob_rect()
	var masked_bounds := Vector4(knob_rect.position.x, knob_rect.position.y, knob_rect.size.x, knob_rect.size.y)
	_check(menu.debug_state().begins_with("SCROLL_IN") and mask != null
		and mask.get_shader_parameter("overlay_visible") and mask.get_shader_parameter("overlay_bounds") == masked_bounds
		and not stack._panel._options.visible, "红色旋钮在设置打开时按同一蒙版和音量坐标绘制", "")
	await create_timer(1.06).timeout
	_check(menu.debug_state().begins_with("SCROLLED") and stack._order == [&"settings", &"effects"]
		and stack._slots[0].texture.resource_path.ends_with("卷轴设置.png")
		and stack._slots[1].texture.resource_path.ends_with("卷轴特效.png")
		and not stack._slots[2].visible, "主菜单设置入口使用两个指定卷轴", menu.debug_state())
	if stack._panel == null:
		menu.debug_right_click()
		return
	var panel = stack._panel
	_check(panel._options.visible and panel._resolution_buttons.size() == 3 and panel._volume.visible
		and panel._resolution_buttons.all(func(button: Button): return button.self_modulate.a == 0.0)
		and panel._knob.texture.atlas.resource_path.ends_with("旋钮.png") and not panel._effects.visible
		and stack._slots[0].material == null and panel.volume_knob_rect() == knob_rect,
		"卷轴展开后把同一位置的旋钮交给手绘设置控件", "")
	_click_scroll_edge(stack._slots[1])
	await create_timer(0.42).timeout
	_check(stack._order == [&"effects", &"settings"] and panel._effects.visible and not panel._options.visible
		and panel._motion.embedded and panel._motion._controls.has(&"line_opacity")
		and panel._motion._controls.has(&"aim_shake"), "把特效卷轴抽到最上层后可编辑原 F4 参数", "")
	_click_scroll_edge(stack._slots[1])
	await create_timer(0.42).timeout
	_check(stack._order == [&"settings", &"effects"] and panel._options.visible, "两张卷轴可以反复切换", "")
	menu.debug_right_click()
	await create_timer(1.1).timeout
	_check(not panel._options.visible and not panel._effects.visible, "退出设置后隐藏两张卷轴的控件", "")


func _click_scroll_edge(sprite: Sprite2D) -> void:
	var point := sprite.get_global_transform_with_canvas() * (sprite.offset + Vector2(164, 349))
	_push_hand_button(point, true)
	_push_hand_button(point, false)


func _scroll_layers_hidden(layers: Array[CanvasItem]) -> bool:
	return not layers.is_empty() and layers.all(func(layer: CanvasItem) -> bool:
		return not layer.visible and is_zero_approx(layer.modulate.a))


func _click_pick_button(button: Button) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = button.get_global_transform_with_canvas() * (button.size / 2.0)
	event.pressed = true
	root.push_input(event, true)
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)


func _click_animated_start() -> bool:
	var menu: Node = await current_scene.wait_for_animated_menu()
	_check(menu != null, "普通入口加载主界面场景", "")
	if menu == null:
		return false
	await create_timer(2.1).timeout
	var sprite := menu.get("_btn_sprite").get("开始游戏") as Sprite2D
	if sprite == null or sprite.texture == null:
		_check(false, "主界面包含开始游戏热区", menu.debug_state())
		return false
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = sprite.get_global_transform_with_canvas() * (sprite.offset + sprite.texture.get_size() / 2.0)
	var hit: bool = menu._hit_test(event.position) == "开始游戏" and menu.debug_state().begins_with("IDLE")
	_check(hit, "主界面进场完成后开始按钮可点击", menu.debug_state())
	if hit:
		root.push_input(event, true)
		var released := event.duplicate() as InputEventMouseButton
		released.pressed = false
		root.push_input(released, true)
		_check(bool(menu.get("_starting")), "开始按钮接受真实鼠标输入", "")
	return hit and bool(menu.get("_starting"))


func _test_campaign_menu_and_layout() -> void:
	if not _press("永昌堡守城"):
		return
	await scene_changed
	var app := root.get_node("App")
	var draft = current_scene._draft
	_check(draft.state.run_nodes.size() == 12, "主菜单从配置进入 12 节点初选", "")
	var selected := 0
	for button in current_scene.find_children("*", "Button", true, false):
		if button.toggle_mode and selected < 3:
			button.button_pressed = true
			selected += 1
	if not _press("确认并进入地图"):
		return
	await scene_changed
	_check(current_scene._nodes_box.get_child_count() == 12 and current_scene._nodes_box.columns == 6, "12 节点地图使用两行布局", "")
	if not _press("重开本局"):
		return
	await scene_changed
	_check(current_scene._draft.content_db.campaign_path == draft.content_db.campaign_path, "重开使用同一个关卡配置", "")

	var extended := ContentDB.new()
	extended.load_campaign("res://tests/fixtures/campaign_24.json")
	var run := RunService.new()
	var offers := run.setup_initial_pick(extended, 7)
	run.confirm_initial_pick(offers.slice(0, 3))
	run.state.node_index = 23
	run.state.battle_index = 20
	app.current_run = run
	change_scene_to_file("res://ui/screens/map/run_map.tscn")
	await scene_changed
	await process_frame
	await process_frame
	var scroll: ScrollContainer = current_scene._node_scroll
	var grid: GridContainer = current_scene._nodes_box
	_check(grid.get_child_count() == 24 and scroll.scroll_vertical > 0, "24 节点同一地图可滚动到最后节点", str(scroll.scroll_vertical))
	app.current_run = null


func _test_card_info_layout() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	var cards := Control.new()
	root.add_child(cards)
	for card in db.cards.values():
		for box_size in [Vector2(370, 180), Vector2(365, 225), Vector2(392, 204), Vector2(560, 154)]:
			var button := Button.new()
			button.size = box_size
			cards.add_child(button)
			var price := "15 金 · 三张 · 已售出" if box_size.x == 392 else ""
			CardInfo.fill_button(button, card, db, price)
	await process_frame
	await process_frame
	var issues := PackedStringArray()
	for button in cards.get_children():
		var details: Control = button.get_child(0)
		if details.get_child(2).text.is_empty() or not Rect2(Vector2.ZERO, button.size).grow(-12.0).encloses(details.get_rect()):
			issues.append("%s %s/%s" % [button.accessibility_name, button.size, details.get_rect()])
	_check(db.cards.size() == 32 and issues.is_empty(), "32 张人物的说明在初选、奖励、商店及事件卡片内完整显示", ", ".join(issues))
	cards.queue_free()
	_check(
		ProjectSettings.get_setting("display/window/size/window_width_override") == 1920
			and ProjectSettings.get_setting("display/window/size/window_height_override") == 1080,
		"游戏窗口默认 1920×1080", "")


func _test_mixed_merge_flow() -> void:
	var app := root.get_node("App")
	var service = RunService.new()
	service.setup_demo(_demo_fixture)
	var material: int = service.state.hand[0]
	var cell := Vector2i(5, 8)
	app.current_run = service
	if change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn") != OK:
		_check(false, "准备场景可加载", "")
		return
	await scene_changed
	var prep = current_scene
	var backdrop := prep.get_child(0) as TextureRect
	_check(backdrop != null and backdrop.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED
		and backdrop.size.is_equal_approx(prep.size), "部署地图等比铺满窗口", "")
	_check(is_equal_approx(prep.board.scale.x, prep.board.scale.y), "人物、射程与落点使用相同的横纵比例", "")
	var material_button: Button = prep.hand_bar.button_for(material)
	material_button.pressed.emit()
	await create_timer(0.55).timeout
	var name_text: String = prep._card_name.text
	var pact_text: String = prep._card_pacts.text
	var skill_text: String = prep._card_skill.text
	var quality: StringName = service.def_of(service.card(material)).quality_id
	_check(material_button.get_theme_color("font_color") == CardInfo.name_color(quality)
		and prep._card_name.get_theme_color("font_color") == CardInfo.name_color(quality),
		"手牌与人物详情使用相同的品质字色", "")
	_check(name_text == service.name_of(service.card(material)) and pact_text.begins_with("盟约") and not skill_text.is_empty(), "选中手牌时显示当前人物技能和盟约", name_text)
	_check(prep._card_stats.get_parent() == prep._card_skill.get_parent() and "攻击间隔" in prep._card_stats.text
		and prep._card_stats.text == CardInfo.waiting_attributes(service.battle_unit_row(service.card(material))),
		"准备阶段的属性和技能显示在同一框", prep._card_stats.text)
	_check(prep._table.aim_card == material_button
		and absf(prep._table.aim_card.modulate.a - 0.2) < 0.03 and prep._table.can_target.call(cell),
		"选择人物后卡牌淡到约两成不透明度，并标记可部署格", "")
	prep.board.cell_clicked.emit(cell)
	_check(prep._table.aim_card == null, "部署后清除瞄准状态", "")
	_check(prep._selected_field_uid == material and prep._card_name.text == name_text and prep._card_pacts.text == pact_text and prep._card_skill.text == skill_text, "部署后保留该人物的技能和盟约", "")
	_check("阻挡" in prep._card_stats.text and "攻击范围" in prep._card_stats.text, "部署后详情继续显示人物属性", prep._card_stats.text)
	_check(prep.wave_list.item_count == 3 and prep.wave_list.get_item_text(1).ends_with("R5"), "准备界面按真实出怪时间列出路线", "")
	prep.wave_list.item_clicked.emit(1, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	_check(prep.board.focused_route == &"R5", "点击出怪行高亮对应路线", "")
	prep.board.cell_clicked.emit(cell)
	var merge: Control = prep._map_hud.button(&"draw")
	var merge_point := merge.get_global_transform_with_canvas() * (merge.size * 0.5)
	_push_hand_button(merge_point, true)
	_push_hand_button(merge_point, false)
	await create_timer(1.5).timeout
	var combined: Array = service.hand_cards().filter(func(card): return card.star == 2)
	_check(service.state.field.is_empty() and not combined.is_empty() and not prep._merging,
		"选中场上卡点击合成后，场上腾空且二星卡返回手牌", "")
	app.current_run = null


func _test_preparation_hand_gestures() -> void:
	var db := ContentDB.new()
	db.load_campaign("res://content/campaigns/formal_preview.json")
	var run := RunService.new()
	run.setup_demo(db)
	var app := root.get_node("App")
	app.current_run = run
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	_check(is_zero_approx(float(prep._motion[&"aim_shake"])) and is_zero_approx(float(prep._motion[&"line_opacity"])),
		"新配置的速度线与视角抖动默认为零", "")
	var effect_values: Dictionary = prep._motion.duplicate()
	effect_values[&"aim_shake"] = 6.0
	effect_values[&"line_opacity"] = 66.0
	prep._motion_panel.set_values(effect_values)
	prep._set_motion_values(effect_values)
	var first_uid: int = run.state.hand[0]
	var clicked_uid: int = run.state.hand[1]
	var dragged_uid: int = run.state.hand[2]
	var first: Button = prep.hand_bar.button_for(first_uid)
	var clicked: Button = prep.hand_bar.button_for(clicked_uid)
	var dragged: Button = prep.hand_bar.button_for(dragged_uid)
	_move_hand_pointer(Vector2(65, 60))
	await create_timer(0.06).timeout
	var art := first.get_child(0) as TextureRect
	_check(first.visible and prep.hand_bar.is_entering() and not dragged.visible and art != null
		and art.texture.resource_path.begins_with("res://Cailiao/UI/卡牌/"), "入场用初选原图，从屏幕左侧错时飞入", "")
	if prep.hand_bar.is_entering():
		await prep.hand_bar.entrance_finished
	var idle_y := clicked.position.y
	var lower_cell := Vector2i(5, 10)
	var board_before: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(lower_cell)
	var hud_before: Vector2 = prep.hud.position
	var grid_corners_ok := true
	var map_rows: Array = run.state.map.cells
	for y in map_rows.size():
		for x in str(map_rows[y]).length():
			if map_rows[y][x] == "X":
				continue
			var cell := Vector2i(x, y)
			var polygon: PackedVector2Array = prep.board.cell_polygon(cell)
			if polygon.size() != 4 or prep.board.cell_at_pointer(prep.board.cell_center(cell)) != cell:
				grid_corners_ok = false
			var neighbor: PackedVector2Array = prep.board.cell_polygon(cell + Vector2i.RIGHT)
			if polygon.size() != 4 or neighbor.size() != 4 or polygon[1] != neighbor[0] or polygon[2] != neighbor[3]:
				grid_corners_ok = false
	_check(grid_corners_ok, "部署格是共边的四边形，原地图格心维持命中", "")
	var range_outline: PackedVector2Array = prep.board._range_outline(Vector2(4, 2), 2.0)
	var range_triangles := Geometry2D.triangulate_polygon(range_outline)
	_check(range_outline.size() == 64 and range_triangles.size() == (range_outline.size() - 2) * 3
		and Geometry2D.convex_hull(range_outline).size() == range_outline.size() + 1,
		"狭窄弯道的圆形射程保持平滑凸轮廓", "")
	_check(_screen_bounds(first).position.y >= 991.0 and _screen_bounds(clicked).position.y >= 991.0,
		"默认手牌的最高角留在地图下方", str(_screen_bounds(clicked)))
	var neighbor_x := first.position.x
	var card_point := _visible_hand_point(clicked)
	_move_hand_pointer(card_point)
	await create_timer(0.25).timeout
	var tag := clicked.get_meta("name_tag") as Label
	_check(clicked.position.y < idle_y - 140.0 and first.position.x < neighbor_x - 15.0
		and tag.position.y > clicked.size.y * 0.60 and _screen_bounds(tag).end.y < prep.size.y,
		"悬停完整露出飘带名字并挤开邻牌", str(_screen_bounds(tag)))
	_push_hand_button(card_point, true)
	_push_hand_button(card_point, false)
	await create_timer(0.11).timeout
	var playback: VideoStreamPlayer = prep._speed_lines
	var shake: Vector2 = prep.board._perspective.shake
	_check(playback.visible and playback.modulate.a > 0.1 and shake.length() > 0.0001
		and playback.stream.resource_path.ends_with("preparation_speed_lines.ogv"),
		"角色卡选中时播放指定素材并给地图加轻抖", str(shake))
	prep._refresh()
	_check(prep._aim_accent_age > 0.0, "刷新同一个选中角色时动效不会重播", "")
	await create_timer(0.78).timeout
	_check(playback.visible and playback.loop and playback.is_playing() and playback.modulate.a > 0.5
		and prep.board._perspective.shake.length() > 0.0001 and prep._table.aim_card == clicked,
		"选牌超过一轮视频后仍循环速度线和轻抖", str(prep._aim_accent_age))
	_check(prep.board._perspective.depth.x > 0.0 and is_equal_approx(float(prep._motion[&"map_zoom"]), 100.0),
		"实际选牌启用向右透视，默认缩放为 100%", "")
	var covered := lower_cell
	var center: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(covered)
	var nudged_hud: Vector2 = prep.hud.position
	_check(board_before.y - center.y > 80.0 and hud_before.distance_to(nudged_hud) > 4.0
		and hud_before.distance_to(nudged_hud) < board_before.distance_to(center) * 0.25,
		"瞄准时南侧格子向上移动，界面只跟随小幅位移", str(board_before - center))
	var offset_position := center + Vector2(13, 29)
	_move_hand_pointer(offset_position)
	await create_timer(0.30).timeout
	_check(prep.hand_bar.button_for(clicked_uid) == clicked and prep._table.aim_card == clicked
		and clicked.mouse_filter == Control.MOUSE_FILTER_IGNORE and prep.hand_bar.contains_pointer(clicked_uid, offset_position)
		and absf(clicked.modulate.a - 0.2) < 0.02 and _screen_bounds(first).position.y >= 1039.0,
		"选中复用同一张卡，缩淡到两成并让邻牌下沉，南侧落点在卡面下面", str(clicked.position))
	var arrow_point: Vector2 = prep._table.get_global_transform_with_canvas() * prep._table.get("_aim_pointer")
	_check(arrow_point.distance_to(offset_position) < 1.0 and arrow_point.distance_to(center) > 12.0
		and prep.board.cell_at_viewport_point(offset_position) == covered and prep._table.can_target.call(covered),
		"箭头端点跟随鼠标，部署白圈对应不同的格子中心", str(arrow_point))
	_push_hand_button(offset_position, true)
	_push_hand_button(offset_position, false)
	_check(run.state.field.get(covered, 0) == clicked_uid and prep._table.aim_card == null,
		"点击被半透明卡面盖住的地图可以部署", str(run.state.field))
	_check(not playback.visible and not playback.is_playing() and prep._aim_accent_age < 0.0,
		"部署成功时停止速度线和下一次抖动", "")

	await create_timer(0.4).timeout
	card_point = _visible_hand_point(dragged)
	_move_hand_pointer(card_point)
	_push_hand_button(card_point, true)
	var second_cell := Vector2i(6, 10)
	var drag_target: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(second_cell)
	_move_hand_pointer(drag_target, true)
	_check(prep._table.aim_card == dragged and run.state.field.size() == 1,
		"按住向上拖动进入瞄准，松手前未部署", "")
	_push_hand_button(drag_target, true, MOUSE_BUTTON_RIGHT)
	_push_hand_button(drag_target, false, MOUSE_BUTTON_RIGHT)
	_push_hand_button(drag_target, false)
	_check(prep._table.aim_card == null and run.state.field.size() == 1
		and not playback.visible and prep._aim_accent_age < 0.0,
		"右键取消停止动效，之后松开左键也不部署", "")

	await create_timer(0.4).timeout
	card_point = _visible_hand_point(dragged)
	_move_hand_pointer(card_point)
	_push_hand_button(card_point, true)
	_move_hand_pointer(card_point - Vector2(0, 50), true)
	var had_drag_aim: bool = prep._table.aim_card == dragged
	var outside_map := Vector2(20, 700)
	_move_hand_pointer(outside_map, true)
	_push_hand_button(outside_map, false)
	_check(had_drag_aim and prep._table.aim_card == null and run.state.hand.has(dragged_uid), "无效落点松手后卡牌回手", "")

	await create_timer(0.4).timeout
	card_point = _visible_hand_point(dragged)
	_move_hand_pointer(card_point)
	_push_hand_button(card_point, true)
	_move_hand_pointer(drag_target, true)
	await create_timer(0.45).timeout
	drag_target = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(second_cell)
	_move_hand_pointer(drag_target, true)
	_push_hand_button(drag_target, false)
	_check(run.state.field.get(second_cell, 0) == dragged_uid and prep._table.aim_card == null,
		"有效落点松手部署正确卡牌", str(run.state.field))

	var hotkey := InputEventKey.new()
	hotkey.keycode = KEY_F4
	hotkey.pressed = true
	root.push_input(hotkey, true)
	var panel = prep._motion_panel
	_check(panel.visible, "准备界面 F4 打开动效调整", "")
	panel._preview.select(3)
	panel._preview.item_selected.emit(3)
	await create_timer(0.5).timeout
	var before_adjust: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(lower_cell)
	panel._controls[&"map_lift"].value = 140.0
	var after_adjust: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(lower_cell)
	_check(is_equal_approx(before_adjust.y - after_adjust.y, 24.0) and prep._table.aim_card == null,
		"F4 瞄准预览实时应用位移，同时保持无部署选择", str(before_adjust.y - after_adjust.y))
	var right_cell := Vector2i(11, 10)
	panel._controls[&"map_yaw"].value = 0.0
	var straight: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(right_cell)
	panel._controls[&"map_yaw"].value = 8.0
	var turned: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(right_cell)
	var shake_offset: Vector2 = prep.board._perspective.shake * (prep.size / 2.0)
	var zoom_pivot := Vector2(prep.size.x / 2.0, prep.size.y / 2.0 - 140.0) + shake_offset
	panel._controls[&"map_zoom"].value = 110.0
	var zoomed: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(right_cell)
	_check(turned.x > straight.x + 12.0 and prep.board.cell_at_viewport_point(zoomed) == right_cell
		and zoomed.distance_to(zoom_pivot + (turned - zoom_pivot) * 1.1) < 0.1,
		"F4 向右透视与缩放叠加，放大后的格心仍命中原部署格", str(zoomed))
	panel._replay_aim()
	await create_timer(0.85).timeout
	_check(playback.visible and playback.is_playing() and prep._table.aim_card == null,
		"F4 重播会持续循环动效，且不进入真实部署", "")
	panel.hide()
	await create_timer(0.5).timeout
	var reset: Vector2 = prep.board.get_global_transform_with_canvas() * prep.board.cell_center(lower_cell)
	_check(reset.distance_to(board_before) < 2.0 and not playback.visible and prep.board._perspective.shake == Vector2.ZERO,
		"关闭预览会停掉循环并还原地图", str(reset))
	app.current_run = null


func _visible_hand_point(card: Button) -> Vector2:
	return card.get_global_transform_with_canvas() * Vector2(card.size.x * 0.5, 41.0)


func _hand_card_point(card: Button) -> Vector2:
	## 战斗手牌默认只露卡面顶部一条；取左上内侧的点，避开扇形排布中右侧邻牌的遮挡。
	return card.get_global_transform_with_canvas() * Vector2(16.0, 41.0)


func _screen_bounds(control: Control) -> Rect2:
	var affine := control.get_global_transform_with_canvas()
	return Rect2(affine * Vector2.ZERO, Vector2.ZERO).expand(affine * Vector2(control.size.x, 0.0)) \
		.expand(affine * Vector2(0.0, control.size.y)).expand(affine * control.size)


func _move_hand_pointer(point: Vector2, left_pressed: bool = false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if left_pressed else 0
	root.push_input(motion, true)


func _push_hand_button(point: Vector2, down: bool, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = down
	root.push_input(event, true)


func _test_event_flow() -> void:
	var app := root.get_node("App")
	var service = RunService.new()
	service.setup_demo(_demo_fixture)
	service.state.node_index = 2
	service.current_node()["eventId"] = "EV_E"
	app.current_run = service
	if change_scene_to_file("res://ui/screens/events/event_screen.tscn") != OK:
		_check(false, "事件场景可加载", "")
		return
	await scene_changed
	var targets: Array = service.event_targets("EV_E")
	var item = app.content.items[StringName(targets[0])]
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text.begins_with(item.name):
			button.pressed.emit()
			break
	if _press("花费 15 金币，取一份道具"):
		await scene_changed
		_check(current_scene.name == &"RunMap" and service.state.gold == 25, "事件 E 可通过界面购买并回到地图", "")
	app.current_run = null


func _test_purge_event_selection() -> void:
	var app := root.get_node("App")
	var service := RunService.new()
	service.setup_demo(_demo_fixture)
	var sold_uid: int = service.state.hand.back()
	_check(service.card(sold_uid).def_id == &"B24" and service.sell_card(sold_uid).ok, "事件 F 验收先卖掉一张同名一星", "")
	service.state.node_index = 2
	service.current_node()["eventId"] = "EV_F"
	var two_star := service.add_card_to_deck(&"B24")
	service.card(two_star).star = 2
	var one_stars: Array = service.state.deck.filter(func(uid): return service.card(uid).def_id == &"B24" and service.card(uid).star == 1)
	var one_star: int = one_stars[0]
	app.current_run = service
	if change_scene_to_file("res://ui/screens/events/event_screen.tscn") != OK:
		_check(false, "事件 F 场景可加载", "")
		return
	await scene_changed
	var scene = current_scene
	var rows: Array = service.event_targets("EV_F")
	scene._deck_box.get_child(rows.find(two_star)).pressed.emit()
	_check(scene._options.get_child(0).text.begins_with("剔除这张二星"), "事件 F 单选二星时预览剔除一张", "")
	scene._deck_box.get_child(rows.find(one_star)).pressed.emit()
	_check(scene._selected == one_star and scene._options.get_child(0).text.begins_with("剔除两张同名一星"), "选择一星后预览实际可剔除的两张", "")
	if _press("剔除两张同名一星，恢复 3 点大本营生命"):
		await scene_changed
		_check(current_scene.name == &"RunMap" and service.state.purged_cards == 2
			and one_stars.all(func(uid): return service.card(uid) == null) and service.card(two_star) != null,
			"只选一张一星即可剔除两张同名一星，并保留同名二星", "")
	app.current_run = null


func _test_battle_item_flow() -> void:
	var app := root.get_node("App")
	var workbook_source := ContentDB.resolve_live_workbook_path()
	var replay_workbook := ProjectSettings.globalize_path("res://").path_join(
		"../build/test_data/ui-replay-workbook.xlsx"
	).simplify_path()
	DirAccess.make_dir_recursive_absolute(replay_workbook.get_base_dir())
	_copy_file(workbook_source, replay_workbook)
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", replay_workbook)
	var records_before := _files_in(RuntimePaths.records_dir())
	var backups_before := _files_in(RuntimePaths.backups_dir())
	var service = RunService.new()
	service.setup_demo(_demo_fixture)
	var uid: int = service.add_card_to_hand(&"ITEM_HEAL")
	for card in service.hand_cards():
		if card.kind != &"character":
			continue
		var cells: Array = service.valid_deploy_cells(card)
		if not cells.is_empty() and service.deploy(card.uid, cells[0]).ok:
			break
	app.current_run = service
	app.pending_battle = service.build_battle_loadout()
	if change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn") != OK:
		_check(false, "战斗场景可加载", "")
		return
	await scene_changed
	var scene = current_scene
	await create_timer(1.2).timeout
	_check(scene.hud.is_visible_in_tree() and "剩余怪物" in scene.hud.text and "已击杀" in scene.hud.text,
		"战斗 HUD 常驻显示剩余怪物与已击杀数量", scene.hud.text)
	_check(scene._board_pacts.modulate.a == 1.0 and scene._slots.modulate.a < 0.1
		and scene._deck_button.modulate.a < 0.1
		and scene._battle_hand.get_parent().modulate.a == 1.0,
		"战斗淡出非必要 UI，保留盟约与手牌",
		"pacts=%s slots=%s deck=%s hand=%s" % [
			scene._board_pacts.modulate.a, scene._slots.modulate.a, scene._deck_button.modulate.a,
			scene._battle_hand.get_parent().modulate.a,
		])
	var f3 := InputEventKey.new()
	f3.keycode = KEY_F3
	f3.pressed = true
	scene._input(f3)
	_check(scene._tuning_panel.visible and scene.clock.paused and not scene._tuning_groups.is_empty(),
		"F3 打开场上人物与敌人基础数值面板",
		"groups=%d" % scene._tuning_groups.size())
	var tuning_card: Dictionary = {}
	for group in scene._tuning_groups:
		if str(group.kind) == "card":
			tuning_card = group
			break
	var tuning_inputs: Dictionary = scene._tuning_inputs.get(str(tuning_card.get("key", "")), {})
	_check(scene._skill_editor._groups.has(str(tuning_card.get("id", ""))), "当前场上人物出现在技能页", "")
	var tuning_hp: LineEdit = tuning_inputs.get("hp1", null)
	_check(not tuning_card.is_empty() and tuning_hp != null, "面板列出本场已出现人物", str(tuning_card))
	if tuning_hp != null:
		tuning_hp.text = "123"
		scene._on_tuning_apply()
		_check(str(scene._tuning_status.text).begins_with("已应用到本场"),
			"F3 面板数值可直接应用到本场", scene._tuning_status.text)
	var battle_index_before := int(service.state.battle_index)
	var hand_before: int = service.state.hand.size()
	var deck_before: int = service.state.deck.size()
	var field_before: int = service.state.field.size()
	tuning_inputs["hp1"].text = "137"
	tuning_inputs["hp2"].text = "191"
	scene._on_tuning_replay()
	var replayed_def = scene.sim.loadout.card_defs.get(StringName(str(tuning_card.get("id", ""))), null)
	_check(scene.sim != null and scene.sim.errors.is_empty()
		and int(service.state.battle_index) == battle_index_before
		and service.state.hand.size() == hand_before
		and service.state.deck.size() == deck_before
		and service.state.field.size() == field_before,
		"F3 重放重开本场且不推进关卡、不重复部署抽牌",
		"%d/%d/%d" % [service.state.hand.size(), service.state.deck.size(), service.state.field.size()])
	_check(replayed_def != null and is_equal_approx(replayed_def.hp1, 137.0)
		and is_equal_approx(replayed_def.hp2, 191.0),
		"F3 重放前写入的人物数值被重新读取",
		"%s/%s" % [replayed_def.hp1 if replayed_def != null else -1.0, replayed_def.hp2 if replayed_def != null else -1.0])
	_check(not scene._tuning_panel.visible and not scene.clock.paused and scene._board_pacts.modulate.a == 1.0,
		"重放后直接进入同一战斗，盟约 UI 保持显示", "")
	scene._input(f3)
	scene._input(f3)
	_check(not scene._tuning_panel.visible and not scene.clock.paused and scene._board_pacts.modulate.a == 1.0,
		"再次按 F3 关闭面板并恢复战斗，盟约仍显示", "")
	var ally_uid: int = scene.sim.state.ally_uids()[0]
	var ally = scene.sim.state.get_unit(ally_uid)
	var ally_def = scene.sim.loadout.card_defs.get(ally.def_id)
	var ally_click := InputEventMouseButton.new()
	ally_click.button_index = MOUSE_BUTTON_LEFT
	ally_click.pressed = true
	ally_click.position = scene.board.project_world(scene.board.display_position(ally))
	scene.board._gui_input(ally_click)
	_check(scene._unit_detail_panel.visible and scene._unit_detail_skill.text == CardInfo.skill_text(ally_def)
		and scene.board.mouse_filter == Control.MOUSE_FILTER_STOP,
		"战斗中点击角色显示人物技能", scene._unit_detail_skill.text)
	_check(scene._unit_detail_stats.get_parent() == scene._unit_detail_skill.get_parent()
		and "阻挡 %d" % ally.block_capacity in scene._unit_detail_stats.text and "攻击范围" in scene._unit_detail_stats.text
		and scene._unit_detail_stats.text.ends_with(scene._live_character_attributes(ally)),
		"战斗中查看当前属性和技能同框", scene._unit_detail_stats.text)
	_check(scene.clock.paused, "查看人物技能时暂停战斗", "")
	scene._hide_unit_details()
	_check(not scene._unit_detail_panel.visible and not scene.clock.paused, "关闭人物技能后恢复战斗", "")
	var character_uid := 0
	for row in scene.sim.hand:
		if not scene.sim.loadout.item_defs.has(StringName(row.get("card_id", ""))):
			character_uid = int(row.get("uid", 0))
			break
	if character_uid != 0:
		scene._battle_hand.card_activated.emit(character_uid)
		_check(scene._unit_detail_panel.visible and "生命" in scene._unit_detail_stats.text
			and "攻击间隔" in scene._unit_detail_stats.text, "点击战斗手牌也显示人物属性", scene._unit_detail_stats.text)
		scene._hide_unit_details()
	_check(scene._battle_hand.button_for(uid) != null, "战斗手牌用整张卡面显示道具", "")
	# 真实鼠标点击（不是直接调 _begin_item_aim）：button_mask 若为 0，Button.pressed
	# 不会发出，card_activated 就永远不到，点卡牌会毫无反应——这条断言专门守这个坑。
	# 重放后手牌会重新抽牌飞入（约 0.45s），等它落位再点，否则卡片还没显示。
	await create_timer(0.7).timeout
	var item_button: Button = scene._battle_hand.button_for(uid)
	_push_hand_button(_hand_card_point(item_button), true)
	_push_hand_button(_hand_card_point(item_button), false)
	_check(scene._selected_item_uid == uid and scene.board.item_targeting
		and is_equal_approx(scene.board.item_radius, 1.5) and "作用范围 1.5 格" in scene._item_message.text,
		"鼠标点击手牌里的道具进入施放瞄准", scene._item_message.text)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = Vector2(5.5, 8.5) * 56.0
	var initial_ap: int = scene.sim.action_points
	var item_motion := InputEventMouseMotion.new()
	item_motion.position = mouse.position
	scene.board._gui_input(item_motion)
	_check(scene.board.item_target != Vector2i(-1, -1) and is_equal_approx(scene.board.item_radius, 1.5),
		"道具瞄准时白圈锁定地面格", str(scene.board.item_target))
	scene._cancel_item()
	_check(scene._selected_item_uid == 0 and not scene.board.item_targeting
		and scene.sim.action_points == initial_ap and not scene.sim.available_items().is_empty(),
		"取消道具瞄准不扣行动点或道具", "")
	scene._on_battle_hand_pressed(uid, Vector2(960, 1040))
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(960, 900)
	scene._input(drag)
	_check(scene._dragging_item and scene._selected_item_uid == uid,
		"向上拖动手牌进入道具瞄准", "")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(30, 30)
	scene._input(release)
	_check(not scene._dragging_item and scene._selected_item_uid == 0
		and scene.sim.action_points == initial_ap and not scene.sim.available_items().is_empty(),
		"拖到空地松手取消施放", "")
	scene._begin_item_aim(uid)
	scene.board.gui_input.emit(mouse)
	_check(scene.sim.action_points == initial_ap - 1 and scene.sim.available_items().is_empty()
		and scene._selected_item_uid == 0,
		"点击地格直接施放道具并扣除行动点", "")
	scene.sim.state.result = &"win"
	scene._update_hud()
	_check(scene._end_panel.visible and scene._end_panel.z_index >= 20
		and scene._end_title.text == "胜利" and _visible_button("结算 / 继续") != null,
		"战斗胜利后自动显示结算面板", "")
	app.current_run = null
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", "")
	DirAccess.remove_absolute(replay_workbook)
	DirAccess.remove_absolute(replay_workbook.get_base_dir())
	for path in _files_in(RuntimePaths.records_dir()):
		if not records_before.has(path):
			DirAccess.remove_absolute(path)
	for path in _files_in(RuntimePaths.backups_dir()):
		if not backups_before.has(path):
			DirAccess.remove_absolute(path)
	app.reload_content()


func _test_spawn_tuning() -> void:
	var app := root.get_node("App")
	var source := ContentDB.resolve_live_workbook_path()
	var path := ProjectSettings.globalize_path("user://ui-spawn-replay.xlsx")
	var original_override := OS.get_environment("YONGCHANG_WORKBOOK_PATH")
	var records_before := _files_in(RuntimePaths.records_dir())
	var backups_before := _files_in(RuntimePaths.backups_dir())
	_copy_file(source, path)
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", path)
	var db := ContentDB.new()
	db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	var run := RunService.new()
	var offers := run.setup_initial_pick(db, 31, 1.0)
	_check(offers.size() >= 3 and run.confirm_initial_pick(offers.slice(0, 3)).ok, "正式战役出怪测试可开始", str(run.errors))
	app.current_run = run
	app.pending_battle = run.build_battle_loadout()
	change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")
	await scene_changed
	var scene = current_scene
	var group := run.spawn_group_for_battle(1)
	var before: Array = run.spawn_rows_for_battle(1).duplicate(true)
	var before_sheet: Dictionary = XlsxWorkbook.read(path).sheets.Sheet1.cells
	scene._open_tuning_panel()
	scene._tuning_tabs.current_tab = 1
	var editor = scene._spawn_editor
	_check(editor.group == group and editor._inputs.size() == before.size() and scene._tuning_groups.is_empty(),
		"F3 可在敌人出场前编辑本场抽中的候选组", str(group))
	editor._inputs[0].count.text = "0"
	scene._on_tuning_replay()
	_check(scene._tuning_panel.visible and FileAccess.get_sha256(path) == FileAccess.get_sha256(source),
		"无效出怪指令不能保存或重放", scene._tuning_status.text)
	editor._inputs[0].count.text = str(before[0].count)
	editor._inputs[0].time.text = "1.25"
	editor._add_wave()
	editor._inputs.back().time.text = "2.5"
	var hand_before: Array = run.state.hand.duplicate()
	var deck_before: Array = run.state.deck.duplicate()
	scene._on_tuning_replay()
	var planned := run.spawn_rows_for_battle(1)
	_check(not scene._tuning_panel.visible and scene.sim.errors.is_empty() and run.spawn_group_for_battle(1) == group
		and planned.size() == before.size() + 1 and is_equal_approx(float(planned[0].time), 1.25)
		and is_equal_approx(float(planned[1].time), 2.5)
		and run.state.hand == hand_before and run.state.deck == deck_before,
		"保存出怪后用同一组和相同手牌立即重放", scene._tuning_status.text)
	var fresh := ContentDB.new()
	fresh.load_campaign(ContentDB.MAIN_CAMPAIGN)
	var restarted := RunService.new()
	restarted.setup_initial_pick(fresh, 31, 1.0)
	_check(restarted.spawn_rows_for_battle(1) == planned, "新的游戏进程可从同级工作簿恢复出怪", "")
	var after_sheet: Dictionary = XlsxWorkbook.read(path).sheets.Sheet1.cells
	var only_current_group := true
	for coordinate in before_sheet.keys() + after_sheet.keys():
		if before_sheet.get(coordinate) == after_sheet.get(coordinate):
			continue
		var allowed_columns := ["BCDE", "FGHI", "JKLM", "NOPQ"]
		if not allowed_columns[group - 1].contains(coordinate[0]) or int(coordinate.substr(1)) not in range(14, 19):
			only_current_group = false
			break
	_check(before_sheet != after_sheet and only_current_group, "Sheet1 只更新当前关和候选组", "")
	scene._open_tuning_panel()
	var removed: Dictionary = scene.sim.loadout.spawn_rows[0]
	scene._spawn_editor._inputs[0].enemy.get_parent().get_child(5).pressed.emit()
	scene._on_tuning_replay()
	_check(run.spawn_rows_for_battle(1).size() == before.size()
		and not run.spawn_rows_for_battle(1).has(removed), "删除指令后可以保存并重放", scene._tuning_status.text)
	scene._open_tuning_panel()
	var before_rate := FileAccess.get_sha256(path)
	scene._spawn_editor._rate_input.text = "101"
	scene._on_tuning_replay()
	_check(scene._tuning_panel.visible and FileAccess.get_sha256(path) == before_rate, "F3 拒绝超出范围的变异率", scene._tuning_status.text)
	var sheet_before_rate: Dictionary = XlsxWorkbook.read(path).sheets.Sheet1.cells
	scene._spawn_editor._rate_input.text = "100"
	scene._on_tuning_replay()
	var rate_book := XlsxWorkbook.read(path)
	_check(not scene._tuning_panel.visible and scene.sim.loadout.mutation_rate == 100.0
		and run.spawn_mutation_count_for_battle(1) == scene.sim.state.director.total_count()
		and rate_book.sheets["关卡总表"].cells.get("P4") == 100
		and rate_book.sheets.Sheet1.cells == sheet_before_rate, "F3 保存本关共用变异率后同组重放",
		"面板=%s 游戏=%s 精英=%s 出怪=%s 表格=%s 波次未变=%s 错误=%s" % [
			scene._tuning_panel.visible, scene.sim.loadout.mutation_rate, run.spawn_mutation_count_for_battle(1),
			scene.sim.state.director.total_count(), rate_book.sheets["关卡总表"].cells.get("P4"),
			rate_book.sheets.Sheet1.cells == sheet_before_rate, scene._tuning_status.text,
		])
	_test_extended_f3(scene, run, path)
	app.current_run = null
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", original_override)
	DirAccess.remove_absolute(path)
	for file in _files_in(RuntimePaths.records_dir()):
		if file not in records_before:
			DirAccess.remove_absolute(file)
	for file in _files_in(RuntimePaths.backups_dir()):
		if file not in backups_before:
			DirAccess.remove_absolute(file)
	app.reload_content()


func _test_preparation_tuning() -> void:
	var app := root.get_node("App")
	var source := ContentDB.resolve_live_workbook_path()
	var path := ProjectSettings.globalize_path("user://ui-preparation-tuning.xlsx")
	var original_override := OS.get_environment("YONGCHANG_WORKBOOK_PATH")
	var records_before := _files_in(RuntimePaths.records_dir())
	var backups_before := _files_in(RuntimePaths.backups_dir())
	_copy_file(source, path)
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", path)

	var db := ContentDB.new()
	db.load_campaign(ContentDB.MAIN_CAMPAIGN)
	var run := RunService.new()
	run.setup_demo(db)
	app.current_run = run
	app.pending_battle = null
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var scene = current_scene
	var hand_before: Array = run.state.hand.duplicate()
	var deck_before: Array = run.state.deck.duplicate()
	var field_before: Dictionary = run.state.field.duplicate()
	var f3 := InputEventKey.new()
	f3.keycode = KEY_F3
	f3.pressed = true
	scene._input(f3)
	_check(scene._tuning_overlay.visible and scene._tuning_tabs.get_tab_count() == 4
		and not scene._tuning_groups.is_empty(),
		"准备阶段按 F3 打开四页数值面板", str(scene._tuning_groups))
	_check(not scene._tuning_tabs.is_tab_hidden(1)
		and scene._spawn_editor.battle == run.state.battle_index
		and not scene._spawn_editor._inputs.is_empty(),
		"准备阶段 F3 可读取当前关卡出怪", "")

	var group: Dictionary = scene._tuning_groups[0]
	var card_id := StringName(str(group.id))
	var card_row := 3 + int(str(card_id).substr(1))
	var old_hp := float(group.hp1)
	var target_hp := old_hp + 1.0
	scene._tuning_inputs[str(group.key)].hp1.text = str(target_hp)
	scene._spawn_editor._stage_inputs.deploySlots.text = "13"
	scene._on_tuning_save()
	var book := XlsxWorkbook.read(path)
	var cards_cells: Dictionary = book.sheets["人物数值"].cells
	var stage_cells: Dictionary = book.sheets["关卡总表"].cells
	_check(not scene._tuning_overlay.visible and scene.name == &"PreparationSandbox"
		and run.state.hand == hand_before and run.state.deck == deck_before
		and run.state.field == field_before and run.state.deploy_slots == 13,
		"准备阶段保存后刷新当前关且不改变手牌、牌组和场上", scene._tuning_status.text)
	_check(is_equal_approx(float(cards_cells.get("E%d" % card_row, -1)), target_hp)
		and stage_cells.get("E%d" % (3 + int(run.state.battle_index))) == 13
		and is_equal_approx(float(run.content_db.cards[card_id].hp1), target_hp),
		"准备阶段人物与部署位修改写回表格并重新读取", str(cards_cells.get("E%d" % card_row)))

	scene._input(f3)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	scene._input(escape)
	_check(not scene._tuning_overlay.visible, "准备阶段 Esc 关闭 F3 面板", "")

	app.current_run = null
	OS.set_environment("YONGCHANG_WORKBOOK_PATH", original_override)
	DirAccess.remove_absolute(path)
	for file in _files_in(RuntimePaths.records_dir()):
		if file not in records_before:
			DirAccess.remove_absolute(file)
	for file in _files_in(RuntimePaths.backups_dir()):
		if file not in backups_before:
			DirAccess.remove_absolute(file)
	app.reload_content()


func _test_extended_f3(scene, run, workbook: String) -> void:
	scene._open_tuning_panel()
	_check(scene._tuning_tabs.get_tab_count() == 4, "F3 有基础、出怪、盟约和人物技能四页", "")
	var picker: OptionButton = scene._card_picker
	var before_hand: int = scene.sim.hand.size()
	for index in range(picker.item_count):
		if picker.get_item_metadata(index) == "B02":
			picker.select(index)
			break
	scene._give_tuning_card()
	var card_uid: int = run.state.hand.back()
	_check(scene.sim.hand.size() == before_hand + 1 and run.card(card_uid).def_id == &"B02"
		and scene.sim.hand.back().uid == card_uid and scene._skill_editor._groups.has("B02"),
		"任意人物进入本场和本局的手牌，并出现在技能页", scene._tuning_status.text)

	var before: Dictionary = XlsxWorkbook.read(workbook).sheets["关卡总表"].cells
	scene._spawn_editor._stage_inputs.deploySlots.text = "9"
	scene._spawn_editor._stage_inputs.enemyHpMultiplier.text = "1.25"
	scene._spawn_editor._stage_inputs.enemyAtkMultiplier.text = "0.5"
	scene._pact_editor._drafts["A05"]["levels"] = "10"
	scene._pact_editor._drafts["A05"]["teamAttackPct"] = "2.5"
	scene._skill_editor._drafts["B02"]["skill/required"] = "33"
	scene._skill_editor._drafts["B02"]["rangeDiameter"] = "4.5"
	scene._skill_editor._drafts["B02"]["skill/rangeOverride"] = "2"
	scene._on_tuning_replay()
	var loaded: Dictionary = XlsxWorkbook.read(workbook).sheets["关卡总表"].cells
	_check(not scene._tuning_panel.visible and scene.sim.errors.is_empty() and run.state.deploy_slots == 9
		and loaded.get("E4") == 9 and loaded.get("Q4") == 1.25 and loaded.get("R4") == 0.5
		and loaded.get("E5") == before.get("E5") and loaded.get("Q5") == before.get("Q5")
		and loaded.get("R5") == before.get("R5"), "部署位和倍率写入该关，下一关的数据独立", scene._tuning_status.text)
	_check(int(run.state.pacts.get("A05", 0)) == 10 and scene.sim.effective_pact_stacks("A05") == 10
		and scene.sim.loadout.pact_defs[&"A05"].teamAttackPct == 2.5
		and scene.sim.loadout.card_defs[&"B02"].skill.required == 33.0
		and is_equal_approx(scene.sim.loadout.card_defs[&"B02"].skill.rangeOverride, 2.0)
		and is_equal_approx(scene.sim.loadout.card_defs[&"B02"].range_cells, 2.25)
		and run.state.hand.has(card_uid)
		and scene.sim.hand.any(func(row): return int(row.get("uid", 0)) == card_uid),
		"盟约层数、每层加成、人物与技能范围、人物技能和添加的人物进入重放", scene._tuning_status.text)
	var range_book: Dictionary = XlsxWorkbook.read(workbook).sheets["人物数值"].cells
	_check(range_book.get("W3") == "攻击范围（直径，格）" and range_book.get("W5") == 4.5,
		"第四页的角色范围写回人物数值表", str(range_book.get("W5")))
	for tick in range(150):
		if not scene.sim.state.enemy_uids().is_empty():
			break
		scene.sim.step(1.0 / 30.0)
	var enemies: Array = scene.sim.state.enemy_uids()
	if enemies.is_empty():
		_check(false, "出场敌人使用本关生命和攻击倍率", "未找到出场敌人")
		return
	var enemy = scene.sim.state.get_unit(enemies[0])
	var definition = scene.sim.loadout.enemy_defs[enemy.def_id]
	_check(is_equal_approx(float(enemy.max_hp), (definition.hp_base + definition.hp_add) * 1.25)
		and is_equal_approx(float(enemy.atk), (definition.atk_base + definition.atk_add) * 0.5),
		"出场精英按面板乘以本关生命和攻击倍率", "%s / %s" % [enemy.max_hp, enemy.atk])


func _test_deck_entry_points() -> void:
	var app := root.get_node("App")
	var service = RunService.new()
	service.setup_demo(_demo_fixture)
	service.ensure_shop()
	app.current_run = service
	change_scene_to_file("res://ui/screens/shop/shop_screen.tscn")
	await scene_changed
	var shop_deck := _visible_button("查看卡组")
	_check(shop_deck != null, "商店页提供查看卡组入口", "")
	if shop_deck != null:
		shop_deck.pressed.emit()
		var shop_dialog := _visible_deck_dialog()
		_check(shop_dialog != null, "商店页卡组窗口可打开", "")
		if shop_dialog != null:
			shop_dialog.queue_free()
	await process_frame
	var shop = current_scene
	var first_offer: Dictionary = service.state.shop_offers[0]
	var definition = service.content_db.cards.get(StringName(first_offer.defId))
	var offered_price := int(first_offer.price)
	var deck_count: int = service.state.deck.size()
	service.state.gold = 0
	shop._offer_buttons[0].pressed.emit()
	_check(shop._character_details.visible and shop._character_details.get_ok_button().disabled
		and shop._character_details.size.y <= int(ProjectSettings.get_setting("display/window/size/window_height_override"))
		and shop._character_stats.get_parent() == shop._character_skill.get_parent()
		and shop._character_stats.text == CardInfo.base_attributes(definition, service.state.stat_scale)
		and shop._character_skill.text == CardInfo.skill_text(definition),
		"商店金币不足时仍能同框查看人物技能和两星属性", shop._character_stats.text)
	shop._character_details.hide()
	service.state.gold = 1000
	shop._offer_buttons[0].pressed.emit()
	_check(service.state.gold == 1000 and service.state.deck.size() == deck_count,
		"点击商品人物只查看详情，购买前金币和牌组保持原值", "")
	shop._character_details.get_ok_button().pressed.emit()
	_check(service.state.gold == 1000 - offered_price and service.state.deck.size() == deck_count + 3,
		"通过人物详情里的购买按钮正常购买", "")
	var hand_uid: int = service.state.hand[0]
	shop._sell_box.get_child(0).pressed.emit()
	_check(shop._character_details.visible and service.card(hand_uid) != null
		and "生命" in shop._character_stats.text and not shop._character_skill.text.is_empty(),
		"出售前先查看手牌人物的属性和技能", shop._character_stats.text)
	shop._character_details.get_ok_button().pressed.emit()
	_check(service.card(hand_uid) == null, "通过详情里的出售按钮正常出售", "")

	service.state.pending_reward = true
	service.state.reward_rounds_remaining = 1
	service.state.reward_source_battle = 1
	service.state.reward_candidates = ["B25", "B24", "B32"]
	change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")
	await scene_changed
	var reward_deck := _visible_button("查看卡组")
	_check(reward_deck != null, "战后选卡页提供查看卡组入口", "")
	if reward_deck != null:
		reward_deck.pressed.emit()
		var reward_dialog := _visible_deck_dialog()
		_check(reward_dialog != null, "战后选卡页卡组窗口可打开", "")
		if reward_dialog != null:
			reward_dialog.queue_free()
	app.current_run = null


func _test_choice_trial() -> void:
	var app := root.get_node("App")
	var previous := RunService.new()
	previous.setup_demo(_demo_fixture)
	app.current_run = previous
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	if not _press("选牌门禁试验"):
		return
	await scene_changed
	var overlay = app._choice_overlay
	var trial = app.current_run
	_check(overlay.visible and trial.pending_choice().get("source") == "B09", "门禁试验从正常界面弹出 B09 入手选择", "")
	if not overlay.visible or overlay._options.get_child_count() == 0:
		return
	var hand_count: int = trial.state.hand.size()
	overlay._options.get_child(0).pressed.emit()
	overlay._confirm.pressed.emit()
	_check(overlay.visible and trial.pending_choice().get("source") == "B01"
		and trial.state.hand.size() == hand_count + 1,
		"界面确认 B09 后立即进入 B01 准备阶段剔除", "")

	overlay.close_requested.emit()
	_check(overlay.visible and current_scene.name == &"PreparationSandbox" and app.pending_battle == null,
		"杜槐选卡在准备阶段立即出现且不可关闭", "")
	if not overlay.visible or overlay._options.get_child_count() == 0:
		return
	overlay._options.get_child(0).pressed.emit()
	overlay._confirm.pressed.emit()
	_check(not overlay.visible and current_scene.name == &"PreparationSandbox"
		and not trial.has_pending_choice() and app.pending_battle == null,
		"确认剔除后继续停留在准备阶段", "")
	var start_button: Control = current_scene._map_hud.button(&"start")
	if start_button == null:
		return
	start_button.pressed.emit()
	await scene_changed
	_check(current_scene.name == &"BattleSandbox" and not overlay.visible and current_scene.sim.pacts.get("A01", 0) > 0, "确认后才进入正常战斗，剔除层数已生效", "")

	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	_check(app.current_run == previous, "试验结束后回主菜单恢复原本的本局", "")
	app.current_run = null


func _test_final_card_trials() -> void:
	var app := root.get_node("App")
	var previous := RunService.new()
	previous.setup_demo(_demo_fixture)
	app.current_run = previous
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	if not _press("本轮验收 · 关卡出怪"):
		return
	await scene_changed
	var spawn_run = app.current_run
	_check(current_scene.name == &"RunMap" and spawn_run != previous and spawn_run.content_db.cards.size() == 32 and spawn_run.state.run_nodes.size() == 12 and not spawn_run.spawn_rows_for_battle(1).is_empty(),
		"一键关卡出怪验收直接进入 12 节点地图并带好正式卡池", "")
	spawn_run.content_db.progression[1].mutationRate = 100
	spawn_run.reload_spawn_plan(spawn_run.content_db)
	var elite_count: int = spawn_run.spawn_mutation_count_for_battle(2)
	_check(elite_count > 0 and "精英" in current_scene._preview(2), "地图第二场预览显示该组的精英单位", "")
	for index in range(spawn_run.state.run_nodes.size()):
		if int(spawn_run.state.run_nodes[index].get("battle", 0)) == 2:
			spawn_run.state.node_index = index
			spawn_run.state.battle_index = 2
			break
	if not _press("进入当前节点"):
		return
	await scene_changed
	var wave_list: ItemList = current_scene.wave_list
	var marked_row := false
	for index in range(wave_list.item_count):
		marked_row = marked_row or "只精英" in wave_list.get_item_text(index)
	_check(marked_row and "精英 %d" % elite_count in current_scene.wave_title.text, "准备页显示精英总数并标明该批的出场序号", "")
	if not _press("返回菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "关卡出怪验收返回后恢复原局", "")
	if not _press("本轮验收 · B09/B10/B15/B16"):
		return
	await scene_changed
	var trial = app.current_run
	var ids: Array[StringName] = []
	for card in trial.field_cards():
		ids.append(card.def_id)
	_check(current_scene.name == &"PreparationSandbox" and ids.has(&"B09") and ids.has(&"B10") and ids.has(&"B16") and trial.hand_cards().any(func(card): return card.def_id == &"B15"),
		"本轮 B09/B10/B15/B16 验收入口从主菜单直接展示四张新卡", str(ids))
	if not _press("返回菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "结束收尾卡试验后恢复原局", "")
	if not _press("本轮验收 · B01换塔"):
		return
	await scene_changed
	trial = app.current_run
	ids.clear()
	for card in trial.field_cards():
		ids.append(card.def_id)
	_check(current_scene.name == &"PreparationSandbox" and ids.has(&"B01") and ids.has(&"B25") and ids.has(&"B32") and int(trial.state.pacts.get("A07", 0)) == 1900,
		"本轮 B01 验收入口展示杜槐与两座可替换塔", str(ids))
	if not _press("返回菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "结束换塔试验后恢复原局", "")
	app.current_run = null


func _test_enemy_skill_trial_entry() -> void:
	var app := root.get_node("App")
	var previous := RunService.new()
	previous.setup_demo(_demo_fixture)
	app.current_run = previous
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	if not _press("本轮验收 · 战士与肉盾"):
		return
	await scene_changed
	var scene = current_scene
	_check(scene.name == &"BattleSandbox" and not scene._run_mode and scene.sim.errors.is_empty()
		and scene.sim.loadout.spawn_rows.size() == 2 and scene.sim.loadout.allies.size() == 2,
		"主菜单从独立验收入口进入战士与肉盾试验", "")
	scene.sim.step(0.1)
	scene._open_tuning_panel()
	var has_enemy_group: bool = scene._tuning_groups.any(func(group): return str(group.kind) == "enemy")
	_check(has_enemy_group, "F3 面板列出本场已出现敌人", str(scene._tuning_groups))
	scene._close_tuning_panel()
	if not _press("菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "战士与肉盾试验返回后保留原局", "")
	if not _press("本轮验收 · 射手"):
		return
	await scene_changed
	scene = current_scene
	_check(scene.name == &"BattleSandbox" and not scene._run_mode and scene.sim.errors.is_empty()
		and scene.sim.loadout.allies.size() == 4 and scene.sim.loadout.spawn_rows[0].enemyId == "ARCHER",
		"主菜单进入射手试验并加载相邻与外围训练靶", "")
	if not _press("菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "射手试验返回后保留原局", "")
	if not _press("本轮验收 · 辅助"):
		return
	await scene_changed
	scene = current_scene
	_check(scene.name == &"BattleSandbox" and not scene._run_mode and scene.sim.errors.is_empty()
		and scene.sim.loadout.spawn_rows[0].enemyId == "SUPPORT",
		"主菜单可进入辅助敌人的独立试验", "")
	if not _press("菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "辅助试验返回后保留原局", "")
	if not _press("本轮验收 · 敌人变异"):
		return
	await scene_changed
	scene = current_scene
	scene.sim.step(1.0 / 30.0)
	var normal = scene.sim.state.get_unit(3)
	var mutant = scene.sim.state.get_unit(4)
	_check(scene.name == &"BattleSandbox" and not scene._run_mode and scene.sim.errors.is_empty()
		and normal != null and mutant != null and normal.max_hp == 50.0 and mutant.max_hp == 100.0 and mutant.mutated,
		"主菜单打开普通战士与变异战士的独立对照场景",
		"%s / %s / %s / %s" % [scene.sim.errors, normal.max_hp if normal != null else -1, mutant.max_hp if mutant != null else -1, mutant.mutated if mutant != null else false])
	if normal != null and mutant != null:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = scene.board.project_world(scene.board.display_position(mutant))
		scene.board._gui_input(click)
		_check(scene._unit_detail_panel.visible and scene._unit_detail_pacts.text == "精英怪"
			and "吸血" in scene._unit_detail_skill.text and "100/100" in scene._unit_detail_stats.text,
			"点击精英可看技能和实际面板", scene._unit_detail_stats.text)
		scene._hide_unit_details()
	if not _press("菜单"):
		return
	await scene_changed
	_check(app.current_run == previous, "变异试验返回后保留原局", "")
	app.current_run = null


func _press(button_text: String) -> bool:
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text == button_text and not button.disabled:
			button.pressed.emit()
			return true
	_check(false, "可点击 %s" % button_text, "")
	return false


func _visible_button(button_text: String) -> Button:
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text == button_text and button.is_visible_in_tree():
			return button
	return null


func _visible_deck_dialog() -> AcceptDialog:
	for child in current_scene.get_children():
		if child is AcceptDialog and child.visible:
			return child
	return null


func _copy_file(source: String, destination: String) -> void:
	var input := FileAccess.open(source, FileAccess.READ)
	var output := FileAccess.open(destination, FileAccess.WRITE)
	if input == null or output == null:
		return
	output.store_buffer(input.get_buffer(input.get_length()))
	input.close()
	output.close()


func _files_in(directory: String) -> Array[String]:
	var paths: Array[String] = []
	for file_name in DirAccess.get_files_at(directory):
		paths.append(directory.path_join(file_name))
	return paths


func _check(condition: bool, name: String, detail: String) -> void:
	if condition:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)
