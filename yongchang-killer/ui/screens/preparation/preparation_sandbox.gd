extends Control

## 准备阶段：手牌、棋盘、行动点和部署操作。

const ContentDBScript = preload("res://content/content_db.gd")
const WorkbookDesignScript = preload("res://infrastructure/workbook_design.gd")
const RuntimePathsScript = preload("res://infrastructure/runtime_paths.gd")
const PrepBoardScript = preload("res://ui/screens/preparation/prep_board.gd")
const SpawnCatalogScript = preload("res://domain/spawn/spawn_catalog.gd")
const SpawnEditor = preload("res://ui/screens/battle/spawn_editor.gd")
const ParameterEditor = preload("res://ui/screens/battle/parameter_editor.gd")
const TuningParameters = preload("res://domain/run/tuning_parameters.gd")
const CardInfo = preload("res://ui/card_info.gd")
const DetailPanel = preload("res://ui/card_detail_panel.gd")
const CardFace = preload("res://ui/card_face.gd")
const PreparationHand = preload("res://ui/screens/preparation/preparation_hand.gd")
const MergeAnimation = preload("res://ui/screens/preparation/merge_animation.gd")
var _merging := false
const Table = preload("res://ui/battle_table.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MotionPanel = preload("res://ui/screens/preparation/motion_panel.gd")
const MapHud = preload("res://ui/map_hud.gd")
const BattleStartSequence = preload("res://ui/screens/preparation/battle_start_sequence.gd")
const BATTLE_SCENE := "res://ui/screens/battle/battle_sandbox.tscn"
const TargetEffects = preload("res://ui/effects/target_effect_player.gd")
const DeploymentCards = preload("res://ui/effects/deployment_card_player.gd")
const TargetEffectPreview = preload("res://ui/effects/target_effect_preview.gd")
var _target_effects: Control
var _deployment_cards: DeploymentCards
var _start_after_deployment := false
var _effect_preview: Control
const MAP_PERSPECTIVE_SHADER = preload("res://ui/screens/preparation/map_perspective.gdshader")
const SPEED_LINES = preload("res://ui/art/preparation_speed_lines.ogv")
const SPEED_LINES_SHADER = preload("res://ui/screens/preparation/speed_lines.gdshader")

const TUNING_ORIGIN := Vector2(210, 62)
const TUNING_SIZE := Vector2(860, 600)
const HAND_DRAG_THRESHOLD := 18.0

var _table
var _map_backdrop: TextureRect
var _map_material: ShaderMaterial
var _motion_panel: MotionPanel
var _motion := {}
var _preview_pose := MotionPanel.Preview.FOLLOW
var _map_aim := 0.0
var _aim_accent_age := -1.0
var _speed_lines: VideoStreamPlayer
var _floating_controls: Array[Control] = []
var _float_offsets: Dictionary[Control, Vector2] = {}
var _pacts: Label
var _ap: Label
var _slots: Label
var _details: DetailPanel
var _pressed_hand_uid := 0
var _hand_press_origin := Vector2.ZERO
var _dragging_hand := false

var service
var board
var hud: Label
var info: Label
var _map_hud: MapHud
var _action_panel: PanelContainer
var _card_name: Label
var _card_pacts: Label
var _card_skill: Label
var _card_stats: Label
var _card_action: Label
var wave_title: Label
var wave_list: ItemList
var _wave_routes: Array[StringName] = []
var _focused_wave := -1
var hand_bar: PreparationHand
var _withdraw_button: Button
var _freeze_button: Button
var _debug_option: OptionButton
var _debug_controls: Array[Control] = []
var _tuning_overlay: ColorRect
var _tuning_panel: PanelContainer
var _tuning_tabs: TabContainer
var _tuning_rows: VBoxContainer
var _tuning_status: Label
var _tuning_source: Label
var _tuning_notice: Label
var _tuning_groups: Array[Dictionary] = []
var _tuning_inputs := {}
var _tuning_workbook_hash := ""
var _tuning_busy := false
var _spawn_editor: SpawnEditor
var _pact_editor: ParameterEditor
var _skill_editor: ParameterEditor
var _card_picker: OptionButton

var _selected_hand_uid: int = 0
var _selected_field_uid: int = 0
var _start_after_choice := false
var _freeze_mode := false
var _freeze_status_text := ""
var _battle_presentation_started := false
var _hand_entrance_pending := true
var _start_after_hand_entrance := false
var _battle_start_sequence: BattleStartSequence
var _warmed_battle: Control
var _battle_loadout = null
var _battle_start_finished := false
var _battle_entered := false
var _map_entry_waiting := false
var _map_entry_active := false


func _ready() -> void:
	_motion = Motion.load_saved()
	if float(_motion[&"line_opacity"]) <= 0.0:
		_motion[&"line_opacity"] = 35.0
	_build_ui()
	_setup()
	_warm_battle_scene.call_deferred()


func _warm_battle_scene() -> void:
	# Load scripts/textures while deployment remains interactive. Never block on
	# load_threaded_get until the worker reports completion.
	if ResourceLoader.load_threaded_request(BATTLE_SCENE, "PackedScene") != OK:
		push_error("Cannot warm battle scene")
		return
	_poll_battle_scene()


func _poll_battle_scene() -> void:
	var status := ResourceLoader.load_threaded_get_status(BATTLE_SCENE)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		get_tree().process_frame.connect(_poll_battle_scene, CONNECT_ONE_SHOT)
		return
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		push_error("Battle scene warmup failed")
		return
	var packed := ResourceLoader.load_threaded_get(BATTLE_SCENE) as PackedScene
	if packed == null: return
	_warmed_battle = packed.instantiate()
	_warmed_battle.staged_start = true
	_warmed_battle.process_mode = Node.PROCESS_MODE_DISABLED
	_warmed_battle.hide()
	_warmed_battle.staging_finished.connect(_prepare_warmed_battle, CONNECT_ONE_SHOT)
	add_child(_warmed_battle)


func _prepare_warmed_battle() -> void:
	if not is_instance_valid(_warmed_battle) or not _warmed_battle.staging_ready or _battle_loadout == null:
		return
	if _warmed_battle.sim == null:
		_warmed_battle.prepare_start(_battle_loadout, _motion)
	if _battle_start_finished:
		_enter_battle.call_deferred()


func _build_ui() -> void:
	theme = Table.theme_for_table()
	_map_backdrop = Table.add_map(self)
	_map_material = ShaderMaterial.new()
	_map_material.shader = MAP_PERSPECTIVE_SHADER
	_map_backdrop.configure_projection(_map_material)
	_speed_lines = VideoStreamPlayer.new()
	_speed_lines.set_meta("responsive_ui_scaled", true)
	_speed_lines.stream = SPEED_LINES
	_speed_lines.loop = true
	_speed_lines.expand = true
	_speed_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line_material := ShaderMaterial.new()
	line_material.shader = SPEED_LINES_SHADER
	_speed_lines.material = line_material
	_speed_lines.hide()
	add_child(_speed_lines)
	_speed_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	hud = Label.new()
	hud.position = Vector2(205, 54)
	hud.add_theme_font_size_override("font_size", 14)
	hud.add_theme_color_override("font_color", Color(0.9, 0.92, 0.96))
	add_child(hud)
	hud.visible = false

	info = Label.new()
	info.position = Vector2(330, 80)
	info.add_theme_font_size_override("font_size", 13)
	info.add_theme_color_override("font_color", Color(0.64, 0.7, 0.78))
	add_child(info)

	board = PrepBoardScript.new()
	board.cell_clicked.connect(_on_cell_clicked)
	add_child(board)
	move_child(board, 1)
	Table.place_board(board)

	_pacts = Label.new()
	_pacts.position = Vector2(112, 14)
	_pacts.size.x = 950
	_pacts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pacts.add_theme_font_size_override("font_size", 17)
	add_child(_pacts)
	_pacts.visible = false
	_slots = Label.new()
	_slots.position = Vector2(1100, 14)
	add_child(_slots)
	_slots.visible = false

	_table = Table.new()
	add_child(_table)

	var hand_dock := Control.new()
	hand_dock.set_meta("responsive_ui_scaled", true)
	hand_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hand_dock)
	hand_dock.anchor_left = 0.5
	hand_dock.anchor_right = 0.5
	hand_dock.anchor_top = 1.0
	hand_dock.anchor_bottom = 1.0
	hand_dock.z_index = 1
	hand_bar = PreparationHand.new()
	hand_bar.set_meta("responsive_ui_scaled", true)
	hand_dock.add_child(hand_bar)
	hand_bar.card_pressed.connect(_on_hand_pressed)
	hand_bar.card_activated.connect(_on_hand_clicked)
	hand_bar.entrance_finished.connect(_on_hand_entrance_finished)

	var action_panel := PanelContainer.new()
	action_panel.position = Vector2(13, 94)
	action_panel.hide()
	action_panel.z_index = 4
	add_child(action_panel)
	_action_panel = action_panel
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 5)
	action_panel.add_child(panel)

	_details = DetailPanel.new()
	add_child(_details)
	_details.close_requested.connect(_cancel_hand_selection)
	_card_name = _details.title_label
	_card_pacts = _details.pacts_label
	_card_stats = _details.stats_label
	_card_skill = _details.skill_label
	_card_action = _details.footer_label

	var buttons := GridContainer.new()
	buttons.columns = 2
	buttons.add_theme_constant_override("h_separation", 8)
	buttons.add_theme_constant_override("v_separation", 4)
	panel.add_child(buttons)
	var settings := _make_button(self, "设置", func(): action_panel.visible = not action_panel.visible)
	settings.position = Vector2(13, 13)
	settings.visible = false
	var shop := _make_button(self, "商店", _on_shop)
	shop.position = Vector2(1181, 108)
	_freeze_button = _make_button(self, "冻结", _toggle_freeze_mode)
	_freeze_button.position = Vector2(1181, 143)
	_freeze_button.visible = false
	_freeze_button.accessibility_description = "进入冻结模式后，点击手牌冻结或解冻"
	var start := _make_button(self, "开战（下一场）", _on_start_battle)
	start.position = Vector2(1100, 682)
	start.visible = false
	var deck_button := _make_button(self, "查看卡组", _show_deck)
	deck_button.position = Vector2(1100, 651)
	deck_button.visible = false
	_ap = Label.new()
	_ap.position = Vector2(1175, 620)
	add_child(_ap)
	_ap.visible = false
	_withdraw_button = _make_button(self, "撤下", _on_withdraw)
	_withdraw_button.position = Vector2(1180, 500)
	_withdraw_button.accessibility_description = "选中场上人物后撤下"
	_withdraw_button.disabled = true

	_make_button(buttons, "战后奖励", _on_rewards)
	_make_button(buttons, "盟约", _on_pacts)
	_make_button(buttons, "地图", _on_map)
	_debug_controls.append(_make_button(buttons, "补到目标", _on_draw_to))
	_debug_controls.append(_make_button(buttons, "补一张", _on_draw_one))
	var restart := _make_button(buttons, "重开本局", _on_restart_run)
	var menu := _make_button(buttons, "返回菜单", _on_menu)

	var debug_row := HBoxContainer.new()
	debug_row.add_theme_constant_override("separation", 6)
	panel.add_child(debug_row)
	_debug_controls.append(debug_row)

	_debug_option = OptionButton.new()
	for debug_id in ["B14", "B18", "B20", "B28", "B30", "B19", "B32"]:
		_debug_option.add_item(debug_id)
	debug_row.add_child(_debug_option)
	_make_button(debug_row, "发到手牌", _on_debug_draw).custom_minimum_size.x = 118
	_make_button(debug_row, "准备开始", _on_prepare_start).custom_minimum_size.x = 118
	_make_button(debug_row, "A03+20", _on_debug_a03).custom_minimum_size.x = 118

	wave_title = Label.new()
	wave_title.add_theme_font_size_override("font_size", 15)
	panel.add_child(wave_title)

	wave_list = ItemList.new()
	wave_list.custom_minimum_size = Vector2(584, 112)
	wave_list.add_theme_font_size_override("font_size", 14)
	wave_list.item_clicked.connect(_on_wave_clicked)
	panel.add_child(wave_list)

	_build_tuning_panel()
	for label in [hud, info, _pacts, _slots, _ap]:
		Table.float_label(label)
	_map_hud = MapHud.new()
	_map_hud.z_index = 6
	add_child(_map_hud)
	_map_hud.start_pressed.connect(_on_start_battle)
	_map_hud.freeze_pressed.connect(_toggle_freeze_mode)
	_map_hud.deck_pressed.connect(_show_deck)
	_map_hud.merge_pressed.connect(_on_merge)
	_map_hud.settings_pressed.connect(_toggle_action_panel)
	_target_effects = TargetEffects.new()
	_target_effects.z_index = 5
	add_child(_target_effects)
	_deployment_cards = DeploymentCards.new()
	_deployment_cards.z_index = 12
	add_child(_deployment_cards)
	_deployment_cards.finished.connect(_on_deployment_finished)
	var effect_preview := TargetEffectPreview.new()
	_effect_preview = effect_preview
	effect_preview.player = _target_effects
	add_child(effect_preview)
	info.reparent(panel, false)
	panel.move_child(info, 1)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_bar.draw_source = _map_hud.button(&"draw")
	for button in [start, deck_button, _ap]:
		Table.pin(button, Vector2.ONE)
	_floating_controls.assign([hud, _pacts, _slots, _ap, settings, shop, _freeze_button, start,
		deck_button, _withdraw_button, action_panel])
	_floating_controls.append_array(_map_hud.controls())
	_motion_panel = MotionPanel.new()
	_motion_panel.set_meta("responsive_ui_scaled", true)
	_motion_panel.position = Vector2(20, 76)
	_motion_panel.hide()
	add_child(_motion_panel)
	_motion_panel.set_values(_motion)
	_motion_panel.values_changed.connect(_set_motion_values)
	_motion_panel.preview_changed.connect(_set_motion_preview)
	_motion_panel.replay_entrance.connect(_map_hud.play_entrance)
	_apply_breath()
	hand_bar.set_motion(_motion, _preview_pose)
	resized.connect(_apply_map_motion)
	_apply_map_motion()
	set_process(false)


func _set_motion_values(values: Dictionary) -> void:
	_motion = values
	hand_bar.set_motion(_motion, _preview_pose)
	_apply_breath()
	_apply_map_motion()


func _apply_breath() -> void:
	if _map_hud == null:
		return
	_map_hud.set_breath(float(_motion[&"ui_breathe"]), float(_motion[&"ui_breathe_time"]))


func _set_motion_preview(pose: int) -> void:
	_preview_pose = pose
	hand_bar.set_motion(_motion, _preview_pose)
	if pose != MotionPanel.Preview.FOLLOW and (_selected_hand_uid != 0 or _pressed_hand_uid != 0):
		_cancel_hand_selection()
	if pose == MotionPanel.Preview.AIM:
		_start_aim_accent()
	set_process(true)


func _start_aim_accent() -> void:
	_aim_accent_age = 0.0
	_speed_lines.stop()
	_speed_lines.hide()
	_speed_lines.modulate.a = 0.0
	set_process(true)


func _stop_aim_accent() -> void:
	if _aim_accent_age < 0.0:
		return
	_aim_accent_age = -1.0
	_speed_lines.stop()
	_speed_lines.hide()


func _process(delta: float) -> void:
	if _battle_presentation_started:
		return
	var target := 1.0 if _preview_pose == MotionPanel.Preview.AIM or (
		_preview_pose == MotionPanel.Preview.FOLLOW and _details.active) else 0.0
	_map_aim = lerpf(_map_aim, target, 1.0 - exp(-delta * 4.6 / float(_motion[&"map_time"])))
	if _aim_accent_age >= 0.0:
		_aim_accent_age += delta
		var opacity := float(_motion[&"line_opacity"]) / 100.0
		if opacity > 0.0 and not _speed_lines.visible:
			_speed_lines.show()
			_speed_lines.play()
		elif opacity <= 0.0 and _speed_lines.visible:
			_speed_lines.stop()
			_speed_lines.hide()
		_speed_lines.modulate.a = _map_aim * opacity
	if absf(_map_aim - target) < 0.001:
		_map_aim = target
		if target == 0.0:
			_stop_aim_accent()
		if _aim_accent_age < 0.0:
			set_process(false)
	_details.set_reveal(_map_aim)
	_apply_map_motion()


func _apply_map_motion() -> void:
	var half_extent := (size / 2.0).max(Vector2.ONE)
	var zoom := lerpf(1.0, float(_motion[&"map_zoom"]) / 100.0, _map_aim)
	var pose := Motion.projection(_motion[&"map_tilt"] * _map_aim, _motion[&"map_yaw"] * _map_aim,
		zoom, _motion[&"map_lift"] * _map_aim, half_extent.y)
	if _aim_accent_age >= 0.0:
		var period := float(_motion[&"accent_time"])
		var phase := fposmod(_aim_accent_age, period) / period * TAU
		var strength := float(_motion[&"aim_shake"]) * lerpf(1.0, 0.5, smoothstep(0.0, period, _aim_accent_age))
		pose.shake = Vector2(sin(phase * 5.0), sin(phase * 4.0) * 0.55) * strength / half_extent
	var texture_size := _map_backdrop.texture.get_size()
	var coverage := maxf(size.x / texture_size.x, size.y / texture_size.y)
	_map_material.set_shader_parameter("display_size", size)
	_map_material.set_shader_parameter("cover_fraction", size / (texture_size * maxf(coverage, 0.001)))
	_map_material.set_shader_parameter("perspective_depth", pose.depth)
	_map_material.set_shader_parameter("projection_stretch", pose.stretch)
	_map_material.set_shader_parameter("lift_fraction", pose.lift)
	_map_material.set_shader_parameter("shake_fraction", pose.shake)
	board.set_perspective(pose)
	var follow := float(_motion[&"ui_follow"]) / 100.0
	for control in _floating_controls:
		var home: Vector2 = control.position - _float_offsets.get(control, Vector2.ZERO)
		var center := home + control.size * 0.5
		var shift := (pose.project(center, half_extent, half_extent) - center) * follow
		control.position = home + shift
		_float_offsets[control] = shift


func _make_button(parent: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(78, 30)
	button.pressed.connect(callback)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.mouse_entered.connect(_hover_pop.bind(button, true))
	button.mouse_exited.connect(_hover_pop.bind(button, false))
	parent.add_child(button)
	return button


func _hover_pop(button: Button, on: bool) -> void:
	## 文字按钮的悬停：约 4% 的放大，先稍微过冲再收回，比主题自带的描边变化更明显一点。
	if not is_instance_valid(button) or button.disabled:
		return
	button.pivot_offset = button.size * 0.5
	var previous = button.get_meta("hover_tween", null)
	if previous is Tween and previous.is_valid():
		previous.kill()
	var from: float = float(button.get_meta("hover_amount", 0.0))
	var target := 1.0 if on else 0.0
	var tween := button.create_tween()
	button.set_meta("hover_tween", tween)
	tween.tween_method(
		func(t: float):
			var amount := lerpf(from, target, t)
			button.set_meta("hover_amount", amount)
			button.scale = Vector2.ONE * (1.0 + 0.04 * amount),
		0.0, 1.0, 0.16).set_trans(
			Tween.TRANS_BACK if on else Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _build_tuning_panel() -> void:
	_tuning_overlay = ColorRect.new()
	_tuning_overlay.color = Color("#05080cc4")
	_tuning_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tuning_overlay.z_index = 79
	add_child(_tuning_overlay)
	_tuning_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tuning_overlay.hide()

	_tuning_panel = PanelContainer.new()
	_tuning_panel.position = TUNING_ORIGIN
	_tuning_panel.custom_minimum_size = TUNING_SIZE
	_tuning_panel.size = TUNING_SIZE
	_tuning_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := Table.surface(Color("#111720fa"))
	panel_style.set_border_width_all(2)
	panel_style.border_color = Color("#d3b66dcc")
	panel_style.set_corner_radius_all(12)
	_tuning_panel.add_theme_stylebox_override("panel", panel_style)
	_tuning_overlay.add_child(_tuning_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	_tuning_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	margin.add_child(box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	box.add_child(title_row)
	var title := Label.new()
	title.text = "战斗前数值调试"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color("#f1d99c"))
	title_row.add_child(title)
	var close := Button.new()
	close.text = "关闭  F3"
	close.custom_minimum_size = Vector2(96, 30)
	close.pressed.connect(_close_tuning_panel)
	title_row.add_child(close)

	_tuning_source = Label.new()
	_tuning_source.text = "数值表：读取中"
	_tuning_source.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_tuning_source.add_theme_font_size_override("font_size", 12)
	_tuning_source.add_theme_color_override("font_color", Color("#8291a6"))
	box.add_child(_tuning_source)

	_tuning_tabs = TabContainer.new()
	_tuning_tabs.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_tuning_tabs)
	var stats_tab := VBoxContainer.new()
	stats_tab.name = "基础数值"
	_tuning_tabs.add_child(stats_tab)
	_spawn_editor = SpawnEditor.new()
	_spawn_editor.name = "关卡出怪"
	_tuning_tabs.add_child(_spawn_editor)
	_pact_editor = ParameterEditor.new()
	_pact_editor.name = "盟约"
	_tuning_tabs.add_child(_pact_editor)
	_skill_editor = ParameterEditor.new()
	_skill_editor.name = "人物技能与范围"
	_tuning_tabs.add_child(_skill_editor)

	var give_row := HBoxContainer.new()
	give_row.add_theme_constant_override("separation", 8)
	stats_tab.add_child(give_row)
	_card_picker = OptionButton.new()
	_card_picker.custom_minimum_size.x = 220
	give_row.add_child(_card_picker)
	_make_button(give_row, "添加人物到手牌", _give_tuning_card)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	stats_tab.add_child(header)
	_add_tuning_header(header, "对象", 128)
	_add_tuning_header(header, "类型", 84)
	_add_tuning_header(header, "生命·一星", 68)
	_add_tuning_header(header, "攻击·一星", 68)
	_add_tuning_header(header, "生命·二星", 68)
	_add_tuning_header(header, "攻击·二星", 68)
	_add_tuning_header(header, "攻击间隔", 68)
	_add_tuning_header(header, "阻挡", 68)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_tab.add_child(scroll)
	_tuning_rows = VBoxContainer.new()
	_tuning_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_tuning_rows.add_theme_constant_override("separation", 4)
	scroll.add_child(_tuning_rows)

	_tuning_status = Label.new()
	_tuning_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tuning_status.add_theme_font_size_override("font_size", 13)
	_tuning_status.add_theme_color_override("font_color", Color("#9aa9bd"))
	box.add_child(_tuning_status)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	box.add_child(actions)
	var save := Button.new()
	save.text = "保存并刷新准备"
	save.custom_minimum_size = Vector2(174, 34)
	save.pressed.connect(_on_tuning_save)
	actions.add_child(save)

	_tuning_notice = Label.new()
	_tuning_notice.position = Vector2(420, 18)
	_tuning_notice.size = Vector2(440, 34)
	_tuning_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tuning_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tuning_notice.add_theme_font_size_override("font_size", 16)
	_tuning_notice.add_theme_color_override("font_color", Color("#f7e8bb"))
	_tuning_notice.add_theme_color_override("font_outline_color", Color("#10151d"))
	_tuning_notice.add_theme_constant_override("outline_size", 5)
	_tuning_notice.z_index = 95
	_tuning_notice.hide()
	add_child(_tuning_notice)


func _add_tuning_header(parent: HBoxContainer, text: String, width: float) -> void:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = width
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color("#d7cba9"))
	parent.add_child(label)


func _toggle_tuning_panel() -> void:
	if _tuning_overlay != null and _tuning_overlay.visible:
		_close_tuning_panel()
	else:
		_open_tuning_panel()


func _open_tuning_panel() -> void:
	if service == null or service.state == null or _tuning_panel == null:
		return
	_tuning_busy = false
	var workbook_path := ContentDBScript.resolve_live_workbook_path()
	_tuning_source.text = (
		"数值表：%s" % workbook_path
		if workbook_path != ""
		else "未找到外部数值表。准备阶段无法保存修改。"
	)
	_tuning_workbook_hash = service.content_db.live_workbook_hash
	_refresh_tuning_rows()
	_load_parameter_tabs(service.content_db)
	var show_spawns: bool = (
		service.content_db.campaign_path == ContentDBScript.MAIN_CAMPAIGN
		and not service.current_battle_row().is_empty()
	)
	_tuning_tabs.set_tab_hidden(1, not show_spawns)
	if show_spawns:
		var row: Dictionary = service.current_battle_row()
		_spawn_editor.load_waves(
			int(service.state.battle_index),
			service.spawn_group_for_battle(int(service.state.battle_index)),
			service.spawn_rows_for_battle(int(service.state.battle_index)),
			service.content_db.route_ids(),
			float(row.get("mutationRate", 0.0)),
			{
				"deploySlots": service.state.deploy_slots,
				"enemyHpMultiplier": float(row.get("enemyHpMultiplier", 1.0)),
				"enemyAtkMultiplier": float(row.get("enemyAtkMultiplier", 1.0)),
			}
		)
	_tuning_status.text = ""
	_tuning_status.add_theme_color_override("font_color", Color("#9aa9bd"))
	if _selected_hand_uid != 0 or _pressed_hand_uid != 0:
		_cancel_hand_selection()
	_tuning_overlay.show()
	_tuning_panel.show()


func _close_tuning_panel() -> void:
	if _tuning_overlay == null or not _tuning_overlay.visible:
		return
	_tuning_panel.hide()
	_tuning_overlay.hide()


func _refresh_tuning_rows() -> void:
	for child in _tuning_rows.get_children():
		_tuning_rows.remove_child(child)
		child.queue_free()
	_tuning_groups = _collect_tuning_groups()
	_tuning_inputs.clear()
	if _tuning_groups.is_empty():
		var empty := Label.new()
		empty.text = "当前手牌和场上没有人物。"
		empty.add_theme_color_override("font_color", Color("#8d99aa"))
		_tuning_rows.add_child(empty)
		return
	for group in _tuning_groups:
		_add_tuning_row(group)


func _collect_tuning_groups() -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	if service == null or service.content_db == null:
		return groups
	var cards: Array = service.hand_cards()
	cards.append_array(service.field_cards())
	var seen := {}
	for card in cards:
		if card == null or card.kind != &"character":
			continue
		var card_id := str(card.def_id)
		if seen.has(card_id):
			var group_index := int(seen[card_id])
			groups[group_index]["count"] = int(groups[group_index]["count"]) + 1
			continue
		var definition = service.content_db.cards.get(card.def_id, null)
		if definition == null:
			continue
		seen[card_id] = groups.size()
		groups.append({
			"key": "card:%s" % card_id,
			"kind": "card",
			"id": card_id,
			"name": definition.name,
			"label": "人物" + (" · " + definition.quality if definition.quality != "" else ""),
			"quality_id": str(definition.quality_id),
			"supported": true,
			"count": 1,
			"hp1": definition.hp1,
			"atk1": definition.atk1,
			"hp2": definition.hp2,
			"atk2": definition.atk2,
			"interval": definition.interval,
			"block": definition.block,
		})
	return groups


func _add_tuning_row(group: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size.y = 34
	_tuning_rows.add_child(row)

	var name_label := Label.new()
	name_label.text = "%s ×%d" % [str(group.name), int(group["count"])]
	name_label.custom_minimum_size.x = 128
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", CardInfo.name_color(StringName(group["quality_id"])))
	row.add_child(name_label)

	var type_label := Label.new()
	type_label.text = str(group["label"])
	type_label.custom_minimum_size.x = 84
	type_label.add_theme_font_size_override("font_size", 12)
	type_label.add_theme_color_override("font_color", Color("#8f9eb3"))
	row.add_child(type_label)

	var inputs := {}
	for stat in ["hp1", "atk1", "hp2", "atk2", "interval", "block"]:
		inputs[stat] = _make_tuning_field(group[stat], stat)
		row.add_child(inputs[stat])
	_tuning_inputs[str(group["key"])] = inputs


func _make_tuning_field(value, stat: String) -> LineEdit:
	var field := LineEdit.new()
	field.text = _tuning_number_text(float(value))
	field.custom_minimum_size = Vector2(68, 30)
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.select_all_on_focus = true
	field.add_theme_font_size_override("font_size", 14)
	field.accessibility_description = {
		"hp1": "一星基础生命",
		"atk1": "一星基础攻击",
		"hp2": "二星基础生命",
		"atk2": "二星基础攻击",
		"interval": "基础攻击间隔（秒）",
		"block": "阻挡数",
	}.get(stat, stat)
	return field


func _tuning_number_text(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return String.num(value, 4).trim_suffix("0").trim_suffix(".")


func _read_tuning_edits(changed_only: bool = false) -> Dictionary:
	var edits: Array = []
	for raw_group in _tuning_groups:
		var group: Dictionary = raw_group
		var inputs: Dictionary = _tuning_inputs.get(str(group["key"]), {})
		var parsed := _parse_tuning_fields(inputs)
		if not bool(parsed.ok):
			return parsed
		if changed_only and not _tuning_values_changed(group, parsed.values):
			continue
		edits.append({
			"kind": "card",
			"id": str(group["id"]),
			"hp1": float(parsed.values.hp1),
			"atk1": float(parsed.values.atk1),
			"hp2": float(parsed.values.hp2),
			"atk2": float(parsed.values.atk2),
			"interval": float(parsed.values.interval),
			"block": int(round(float(parsed.values.block))),
		})
	return {"ok": true, "error": "", "edits": edits}


func _tuning_values_changed(group: Dictionary, values: Dictionary) -> bool:
	for key in values:
		if _tuning_number_text(values[key]) != _tuning_number_text(group[key]):
			return true
	return false


func _parse_tuning_fields(inputs: Dictionary) -> Dictionary:
	var values := {}
	for name in ["hp1", "atk1", "hp2", "atk2", "interval", "block"]:
		var field = inputs.get(name, null)
		if not field is LineEdit:
			return {"ok": false, "error": "缺少数值输入框：%s" % name, "values": {}}
		var text := String(field.text).replace(",", "").strip_edges()
		if not text.is_valid_float():
			return {"ok": false, "error": "“%s”不是有效数字" % name, "values": {}}
		var value := text.to_float()
		if not is_finite(value) or (name in ["hp1", "hp2"] and value < 1.0) \
				or (name in ["atk1", "atk2", "block"] and value < 0.0) \
				or (name == "interval" and value < 0.05):
			return {"ok": false, "error": "“%s”超出允许范围" % name, "values": {}}
		if name == "block" and not is_equal_approx(value, roundf(value)):
			return {"ok": false, "error": "阻挡数必须是整数", "values": {}}
		values[name] = value
	return {"ok": true, "error": "", "values": values}


func _load_parameter_tabs(content) -> void:
	var pacts := {}
	for id in TuningParameters.PACT_FIELDS:
		if not content.pacts.has(StringName(id)):
			continue
		var definition: Dictionary = content.pacts[StringName(id)]
		var values := {"levels": int(service.state.pacts.get(id, 0))}
		values.merge(TuningParameters.pact_values(id, definition))
		pacts[id] = {"title": "%s · %s" % [id, definition.name], "values": values}
	_pact_editor.load_groups(pacts)

	var present := {}
	var cards: Array = service.hand_cards()
	cards.append_array(service.field_cards())
	for card in cards:
		if card != null and card.kind == &"character":
			present[str(card.def_id)] = true
	var card_ids: Array = content.cards.keys()
	card_ids.sort()
	var previous := str(_card_picker.get_selected_metadata()) if _card_picker.selected >= 0 else ""
	_card_picker.clear()
	var skills := {}
	for id in card_ids:
		var card = content.cards[id]
		var title := "%s · %s" % [id, card.name]
		var index := _card_picker.item_count
		_card_picker.add_item(title)
		_card_picker.set_item_metadata(index, str(id))
		if str(id) == previous:
			_card_picker.select(index)
		if present.has(str(id)):
			skills[str(id)] = {"title": title, "values": _skill_tuning_values(card)}
	_skill_editor.load_groups(skills)


func _skill_tuning_values(card) -> Dictionary:
	var source := TuningParameters.skill_source(card)
	source.skill = source.skill.duplicate(true)
	if not source.skill.is_empty() and not source.skill.has("rangeOverride"):
		source.skill["rangeOverride"] = 0.0
	var values := {"rangeDiameter": card.range_cells * 2.0}
	values.merge(TuningParameters.numeric_fields(source))
	return values


func _give_tuning_card() -> void:
	if _card_picker.selected < 0 or service == null:
		return
	var card_id := StringName(_card_picker.get_selected_metadata())
	var definition = service.content_db.cards.get(card_id)
	if definition == null:
		return
	var row: Dictionary = service.add_debug_character_to_hand(card_id, int(service.state.next_uid))
	if row.is_empty():
		_set_tuning_error("无法添加人物卡")
		return
	_refresh_tuning_rows()
	_load_parameter_tabs(service.content_db)
	_refresh()
	_write_tuning_audit([], {}, "", {}, {"addedCard": str(card_id)})
	_tuning_status.text = "%s已加入手牌。" % definition.name
	_tuning_status.add_theme_color_override("font_color", Color("#a9d8b4"))


func _on_tuning_save() -> void:
	if _tuning_busy or service == null or service.state == null:
		return
	var parsed := _read_tuning_edits(true)
	if not bool(parsed.ok):
		_set_tuning_error(str(parsed.error))
		return

	var spawn_change := {}
	if not _tuning_tabs.is_tab_hidden(1):
		var draft := _spawn_editor.read_changes()
		if not str(draft.error).is_empty():
			_set_tuning_error(draft.error)
			return
		spawn_change = draft.change
		if spawn_change.has("rows"):
			var validated: Dictionary = service.content_db.validate_spawn_edit(
				spawn_change.battle, spawn_change.group, spawn_change.rows
			)
			if not str(validated.error).is_empty():
				_set_tuning_error(validated.error)
				return

	var pact_draft := _pact_editor.read_changes()
	var skill_draft := _skill_editor.read_changes()
	for draft in [pact_draft, skill_draft]:
		if not str(draft.error).is_empty():
			_set_tuning_error(str(draft.error))
			return

	var layers := {}
	var rates := {}
	for id in pact_draft.changes:
		var fields: Dictionary = pact_draft.changes[id]
		if fields.has("levels"):
			layers[id] = int(fields.levels)
			fields.erase("levels")
		if not fields.is_empty():
			rates[id] = fields
	var card_ranges := {}
	var skill_changes := {}
	for id in skill_draft.changes:
		var fields: Dictionary = skill_draft.changes[id]
		if fields.has("rangeDiameter"):
			card_ranges[id] = fields.rangeDiameter
			fields.erase("rangeDiameter")
		if not fields.is_empty():
			skill_changes[id] = fields
	var parameters := {"pacts": rates, "skills": skill_changes, "cardRanges": card_ranges}
	var needs_workbook: bool = not parsed.edits.is_empty() or not spawn_change.is_empty() \
		or not rates.is_empty() or not skill_changes.is_empty() or not card_ranges.is_empty()
	if not needs_workbook and layers.is_empty():
		_set_tuning_error("当前没有可保存的修改")
		return

	var workbook_path := ContentDBScript.resolve_live_workbook_path()
	if needs_workbook and workbook_path.is_empty():
		_set_tuning_error("未找到外部数值表，无法保存")
		return
	_tuning_busy = true
	var result := {}
	if needs_workbook:
		result = WorkbookDesignScript.save_battle_stats(
			workbook_path,
			parsed.edits,
			RuntimePathsScript.backups_dir(),
			spawn_change,
			_tuning_workbook_hash,
			parameters
		)
		if not bool(result.get("ok", false)):
			_tuning_busy = false
			_set_tuning_error("写表失败：%s" % str(result.get("error", "未知错误")))
			return

	var reload := _reload_run_workbook(
		spawn_change.has("rows") or spawn_change.has("mutationRate"),
		layers,
		not parsed.edits.is_empty() or not layers.is_empty()
	)
	if not bool(reload.get("ok", false)):
		_tuning_busy = false
		_set_tuning_error("无法刷新准备阶段：%s" % str(reload.get("error", "")))
		return
	parameters["pactLevels"] = layers
	_write_tuning_audit(parsed.edits, result, workbook_path, spawn_change, parameters)
	_tuning_busy = false
	_close_tuning_panel()
	_build_wave_preview()
	_refresh()
	_show_tuning_notice("修改已保存，准备阶段已刷新")


func _reload_run_workbook(refresh_spawns: bool, layers: Dictionary, refresh_health: bool) -> Dictionary:
	var app := get_node_or_null("/root/App")
	var db = ContentDBScript.new()
	var campaign_path := str(service.content_db.campaign_path)
	if campaign_path == "":
		db.load_all()
	else:
		db.load_campaign(campaign_path)
	if not db.errors.is_empty():
		return {"ok": false, "error": "；".join(db.errors)}
	if refresh_spawns:
		var spawn_error: String = service.reload_spawn_plan(db)
		if not spawn_error.is_empty():
			return {"ok": false, "error": spawn_error}
	else:
		service.content_db = db
	service.apply_battle_tuning(layers, refresh_health)
	if app != null:
		app.content = db
	return {"ok": true, "error": ""}


func _write_tuning_audit(
	edits: Array, result: Dictionary, workbook_path: String,
	spawn_change: Dictionary, parameters: Dictionary
) -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := RuntimePathsScript.records_dir().path_join(
		"准备数值修改_%s_%d-%d.json" % [stamp, OS.get_process_id(), Time.get_ticks_usec()]
	)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"time": Time.get_datetime_string_from_system(true),
		"phase": "preparation",
		"workbook": workbook_path,
		"backup": str(result.get("backup", "")),
		"patchedCells": int(result.get("patched_cells", 0)),
		"battle": service.state.battle_index if service != null and service.state != null else 0,
		"edits": edits,
		"spawnChange": spawn_change,
		"parameters": parameters,
	}, "  "))
	file.close()


func _set_tuning_error(message: String) -> void:
	_tuning_status.text = message
	_tuning_status.add_theme_color_override("font_color", Color("#ef9b91"))


func _show_tuning_notice(message: String) -> void:
	if _tuning_notice == null:
		return
	_tuning_notice.text = message
	_tuning_notice.modulate.a = 1.0
	_tuning_notice.show()
	var tween := create_tween()
	tween.tween_interval(2.5)
	tween.tween_property(_tuning_notice, "modulate:a", 0.0, 0.8)
	tween.tween_callback(_tuning_notice.hide)


func _setup() -> void:
	var app := get_node_or_null("/root/App")
	if app == null or app.current_run == null:
		get_tree().call_deferred("change_scene_to_file", "res://ui/screens/initial_pick/initial_pick.tscn")
		return
	service = app.current_run

	board.service = service
	board.configure_map(service.state.map, PrepBoardScript.CELL)
	service.choice_changed.connect(_on_choice_changed)
	_build_wave_preview()
	for control in _debug_controls:
		control.visible = not service.state.metrics.has("starterPicks")
	board.queue_redraw()
	_refresh()
	if is_instance_valid(app.map_entry):
		_map_entry_waiting=true
		_map_entry_active=true
		if app.map_entry.accept_preparation(self):return
		_map_entry_waiting=false
		_map_entry_active=false
	_map_hud.play_entrance()
	_play_initial_hand_entrance()


func _play_initial_hand_entrance() -> void:
	if _map_entry_waiting or not _hand_entrance_pending or service == null or service.has_pending_choice():
		return
	_hand_entrance_pending = false
	hand_bar.play_left_entrance()


func _on_hand_entrance_finished() -> void:
	if _start_after_hand_entrance:
		_start_after_hand_entrance = false
		_on_start_battle.call_deferred()


func _refresh() -> void:
	if service == null or service.state == null:
		return
	if _battle_presentation_started:
		_map_hud.set_hp(service.state.base_hp, service.state.base_max_hp)
		return

	var state = service.state
	if _selected_hand_uid != 0 and not state.hand.has(_selected_hand_uid):
		_selected_hand_uid = 0
	if _selected_field_uid != 0 and not service.state.cards.has(_selected_field_uid):
		_selected_field_uid = 0

	hud.text = "第 %d 场   大本营 %d/%d   金币 %d" % [state.battle_index, state.base_hp, state.base_max_hp, state.gold]
	_slots.text = "部署位  %d/%d" % [service.capacity_used(), state.deploy_slots]
	_ap.text = "行动点  %d/%d" % [state.action_points, state.max_action_points]
	_withdraw_button.disabled = _selected_field_uid == 0
	var merge_target = service.card(_selected_hand_uid if _selected_hand_uid != 0 else _selected_field_uid)
	_map_hud.button(&"draw").accessibility_description = ("当前合成目标：%s。" % service.name_of(merge_target) if merge_target != null else "") \
		+ "右键取消选择后自动查找手牌和场上的同名材料。"
	if state.additional_merge_enabled:
		_map_hud.button(&"draw").accessibility_description += "选中二星人物后，可用两张同名一星追加合成。"
	_freeze_button.text = "退出冻结" if _freeze_mode else "冻结"
	_freeze_button.modulate = Color(1.0, 1.0, 1.0, 1.0 if _freeze_mode else 0.5)
	_freeze_button.accessibility_description = "冻结 %d/%d · 再次点击退出" % [
		service.frozen_count(), state.freeze_limit,
	] if _freeze_mode else "进入冻结模式后，点击手牌冻结或解冻"
	_pacts.text = Table.pact_text(service.content_db, state.pacts)
	_map_hud.set_hp(state.base_hp, state.base_max_hp)
	_map_hud.set_gold(state.gold)
	_map_hud.set_deck_count(state.deck.size())
	_map_hud.set_deploy(service.capacity_used(), state.deploy_slots)
	_map_hud.set_action_points(state.action_points, state.max_action_points)
	_map_hud.set_pacts(_pact_values())
	_map_hud.set_frozen(_freeze_mode)

	_update_card_details()
	hand_bar.sync(service, _selected_hand_uid)
	if _hand_entrance_pending:
		# Start after opening choices close, so the whole flight stays visible.
		hand_bar.set_process(false)

	var preview_card = service.card(_selected_hand_uid if _selected_hand_uid != 0 else _selected_field_uid)
	var aim_card := hand_bar.button_for(_selected_hand_uid)
	if preview_card != null and preview_card.kind == &"item":
		aim_card = null
	_map_hud.set_deployment_aiming(aim_card != null)
	board.set_selection(service.available_deploy_cells(preview_card) if aim_card != null else [], preview_card)
	if _details.active and _aim_accent_age < 0.0:
		_start_aim_accent()
	_table.aim(aim_card, board, func(cell): return board.highlight.has(cell), true)
	set_process(true)
	_update_info()
	service.trigger_before_battle_choice()

func _build_wave_preview() -> void:
	wave_list.clear()
	_wave_routes.clear()
	_focused_wave = -1
	var total := 0
	var uses_mutations := false
	var mutation_count := 0
	var battle: int = service.state.battle_index
	var group: int = service.spawn_group_for_battle(battle)
	var events := SpawnCatalogScript.build(service.spawn_rows_for_battle(battle), battle)
	for event in events:
		total += event.count
		uses_mutations = uses_mutations or event.uses_mutation_stats
		mutation_count += event.mutation_slots.size()
		_wave_routes.append(event.route_id)
		var enemy = service.content_db.enemies.get(event.enemy_id)
		var boss: Dictionary = service.content_db.bosses.get(event.enemy_id, {})
		var enemy_name: String = enemy.name if enemy != null else str(boss.get("name", event.enemy_id))
		var timing := "%.1f 秒" % event.time
		if event.count > 1 and event.interval > 0.0:
			timing += "起 · 每 %.1f 秒" % event.interval
		var note := ""
		if not event.mutation_slots.is_empty():
			var indices := PackedStringArray()
			for slot in event.mutation_slots:
				indices.append(str(slot + 1))
			note = "（第 %s 只精英）" % "/".join(indices)
		wave_list.add_item("%s   %s ×%d%s   %s" % [timing, enemy_name, event.count, note, event.route_id])
	var group_text := "第 %d 组" % group if group > 0 else "本场出怪"
	var mutation_text := " · 精英 %d" % mutation_count if uses_mutations else ""
	wave_title.text = "%s · %d 个%s（点一行高亮路线）" % [group_text, total, mutation_text]
	board.set_wave_routes(_wave_routes)


func _on_wave_clicked(index: int, _click_position: Vector2, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	if index == _focused_wave:
		_focused_wave = -1
		wave_list.deselect_all()
	else:
		_focused_wave = index
	var route: StringName = _wave_routes[_focused_wave] if _focused_wave >= 0 else &""
	board.set_wave_routes(_wave_routes, route)


func _update_info() -> void:
	info.text = _freeze_status_text if _freeze_mode else ""


func _update_card_details() -> void:
	var card = service.card(_selected_hand_uid if _selected_hand_uid != 0 else _selected_field_uid)
	var def = service.def_of(card)
	if def == null:
		_details.dismiss()
		return
	if card.kind == &"item":
		_details.show_other(service.name_of(card), "道具", def.effect, "道具")
		_details.battle_label.text = ""
		return
	var action := "已部署"
	if _selected_hand_uid != 0:
		action = "%s · %d 行动点 · %d 部署位%s" % [
			_terrain_text(service.terrain_of(card)), service.deploy_cost(card, def), service.slot_cost(card, def),
			" · 已冻结" if card.is_frozen() else ""]
	if card.has_flag("cannot_merge"):
		action += " · 保护复制品，禁止合成"
	_details.show_character(def, service.content_db, card.star,
		CardInfo.waiting_attributes(service.battle_unit_row(card)), service.is_wang_pei_summon(card), action)


func _show_deck() -> void:
	var names := PackedStringArray()
	var colors := PackedColorArray()
	var definitions: Array=[]
	for uid in service.state.deck:
		var card = service.card(uid)
		names.append(service.name_of(card))
		var def = service.def_of(card)
		definitions.append(def)
		colors.append(CardInfo.name_color(def.quality_id) if def != null and card.kind == &"character" else Color.WHITE)
	Table.show_deck(self, names, colors,definitions,service.content_db)


func _star_text(card) -> String:
	if card.upgrades > 0:
		return "二星 +%d" % card.upgrades
	return "二星" if card.star >= 2 else "一星"


func _terrain_text(terrain: StringName) -> String:
	match str(terrain):
		"ground":
			return "地面"
		"high":
			return "高台"
		"any":
			return "地面 / 高台"
		_:
			return "—"


func _on_hand_clicked(uid: int) -> void:
	if _battle_presentation_started or hand_bar.is_entering() or _hand_entrance_pending:
		return
	if _motion_panel.is_preview_only():
		return
	if _freeze_mode:
		var result: Dictionary = service.toggle_freeze(uid)
		var card = service.card(uid)
		_freeze_status_text = ("%s · %s" % ["已冻结" if card.is_frozen() else "已解冻", service.name_of(card)]) \
			if bool(result.get("ok", false)) else str(result.get("reason", "无法切换冻结"))
		_refresh()
		return
	_selected_hand_uid = 0 if _selected_hand_uid == uid else uid
	_selected_field_uid = 0
	_refresh()
	var selected = service.card(_selected_hand_uid)
	if selected != null and selected.kind == &"character":
		var definition = service.def_of(selected)
		if service.state.action_points < service.deploy_cost(selected, definition):
			_map_hud.flash_resource_shortage("行动点不足")
		if service.capacity_used() + service.slot_cost(selected, definition) > service.state.deploy_slots:
			_map_hud.flash_resource_shortage("部署位不足")


func _on_hand_pressed(uid: int, viewport_point: Vector2) -> void:
	if _battle_presentation_started or hand_bar.is_entering() or _hand_entrance_pending:
		return
	if service == null or service.has_pending_choice() or _tuning_overlay.visible:
		return
	_pressed_hand_uid = uid
	_hand_press_origin = viewport_point


func _input(event: InputEvent) -> void:
	if _map_entry_active: return
	if _motion_panel != null and _motion_panel.handle_character_input(event): return
	if _merging:
		return
	if _effect_preview != null and _effect_preview.visible:
		return
	if _battle_presentation_started:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4:
		if not _tuning_overlay.visible:
			_motion_panel.visible = not _motion_panel.visible
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_motion_panel.hide()
		_toggle_tuning_panel()
		get_viewport().set_input_as_handled()
		return
	if _tuning_overlay != null and _tuning_overlay.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_close_tuning_panel()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse and is_instance_valid(_table):
		_table.point_at_viewport(event.position)
		board.point_at_viewport(event.position)
	var right_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed
	if _motion_panel.visible and event.is_action_pressed("ui_cancel"):
		_motion_panel.hide()
		get_viewport().set_input_as_handled()
		return
	if _motion_panel.is_preview_only():
		if right_click:
			_motion_panel.hide()
			get_viewport().set_input_as_handled()
		return
	if (_selected_hand_uid != 0 or _pressed_hand_uid != 0 or _selected_field_uid != 0) and (right_click or event.is_action_pressed("ui_cancel")):
		_cancel_hand_selection()
		get_viewport().set_input_as_handled()
		return
	if _selected_field_uid != 0 and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		# Keep the target for the two actions which consume the field selection.
		if not _withdraw_button.get_global_rect().has_point(event.position) \
				and not _map_hud.button(&"draw").get_global_rect().has_point(event.position):
			_cancel_hand_selection()

	if _pressed_hand_uid == 0:
		return
	if event is InputEventMouseMotion and not _dragging_hand and not _freeze_mode:
		if _hand_press_origin.y - event.position.y >= HAND_DRAG_THRESHOLD:
			_dragging_hand = true
			_selected_hand_uid = _pressed_hand_uid
			_selected_field_uid = 0
			_refresh()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var uid := _pressed_hand_uid
		_pressed_hand_uid = 0
		if _dragging_hand:
			_dragging_hand = false
			var cell: Vector2i = board.cell_at_viewport_point(event.position)
			if not _try_deploy_selected(cell):
				_cancel_hand_selection()
		elif hand_bar.contains_pointer(uid, event.position, 6.0):
			_on_hand_clicked(uid)
		get_viewport().set_input_as_handled()


func _cancel_hand_selection() -> void:
	_pressed_hand_uid = 0
	_dragging_hand = false
	_selected_hand_uid = 0
	_selected_field_uid = 0
	_refresh()


func _on_cell_clicked(cell: Vector2i) -> void:
	if _battle_presentation_started:
		return
	if service == null or _motion_panel.is_preview_only():
		return
	if _table.aim_card != null:
		if not _try_deploy_selected(cell):
			_cancel_hand_selection()
		return
	if service.state.field.has(cell):
		_selected_hand_uid = 0
		_selected_field_uid = service.state.field[cell]
		_refresh()
	else:
		_cancel_hand_selection()


func _try_deploy_selected(cell: Vector2i) -> bool:
	if _battle_presentation_started or _merging:
		return false
	if _selected_hand_uid == 0 or not service.valid_deploy_cells(service.card(_selected_hand_uid)).has(cell):
		return false
	var uid := _selected_hand_uid
	# Capture the actual hand pose before service signals rebuild the hand.
	var source := hand_bar.button_for(uid)
	if source != null:
		_deployment_cards.play(uid, source, _map_hud.button(&"start"))
	var result: Dictionary = service.deploy(_selected_hand_uid, cell)
	if result.get("ok", false):
		_selected_field_uid = 0
		_selected_hand_uid = 0
		_refresh()
		# The unit and its landing effect appear immediately, alongside the hand-card exit.
		_target_effects.play_on_cell(&"deploy", board, cell)
		return true
	# Rejected deployments keep the original card and emit no flight/landing effect.
	_deployment_cards.cancel(uid)
	_refresh()
	info.text = str(result.get("reason", "无法部署"))
	_map_hud.flash_resource_shortage(info.text)
	return false


func _on_deployment_finished(_uid: int) -> void:
	if _start_after_deployment and not _deployment_cards.is_playing():
		_start_after_deployment = false
		_on_start_battle.call_deferred()


func _on_withdraw() -> void:
	if hand_bar.is_entering() or _hand_entrance_pending or _deployment_cards.is_playing():
		return
	if _selected_field_uid != 0:
		service.withdraw(_selected_field_uid)
		_selected_field_uid = 0
		_refresh()


func _toggle_action_panel() -> void:
	if _action_panel == null:
		return
	_action_panel.visible = not _action_panel.visible
	if _action_panel.visible:
		_action_panel.reset_size()
		call_deferred("_fit_action_panel")


func _fit_action_panel() -> void:
	if _action_panel == null or not _action_panel.visible:
		return
	_action_panel.size = Vector2(_action_panel.size.x, _action_panel.get_combined_minimum_size().y)


func _pact_values() -> Array:
	var values: Array = []
	for id in service.content_db.pacts:
		values.append(int(service.state.pacts.get(id, 0)))
	return values


func _toggle_freeze_mode() -> void:
	_freeze_mode = not _freeze_mode
	_selected_hand_uid = 0
	_selected_field_uid = 0
	_freeze_status_text = ""
	_refresh()


func _on_merge() -> void:
	if hand_bar.is_entering() or _hand_entrance_pending or _merging or _battle_presentation_started or _deployment_cards.is_playing():
		return
	var sources := {}
	for card in service.hand_cards() + service.field_cards():
		var point: Vector2
		var hand_button := hand_bar.button_for(card.uid)
		if card.zone == &"hand" and hand_button != null:
			point = hand_button.get_global_transform_with_canvas() * (hand_button.size * 0.5)
		else:
			point = board.get_global_transform_with_canvas() * board.cell_center(card.cell)
		sources[card.uid] = {"definition": service.def_of(card), "point": point, "star": card.star}
	var preferred := _selected_hand_uid if _selected_hand_uid != 0 else _selected_field_uid
	var result: Dictionary = service.auto_merge(preferred)
	if not result.get("ok", false):
		_map_hud.flash_merge_rejected()
		_map_hud.flash_resource_shortage(str(result.get("reason", "")))
		return
	_merging = true
	_selected_field_uid = 0
	_selected_hand_uid = 0
	_refresh()
	var materials: Array = []
	for uid in sources:
		if service.card(uid) == null or uid == result.uid:
			materials.append(sources[uid])
	var target := hand_bar.button_for(result.uid)
	if target != null:
		hand_bar.restore_poses(hand_bar.capture_poses())
		target.hide()
	var animation := MergeAnimation.new()
	add_child(animation)
	await animation.play(materials, service.def_of(service.card(result.uid)), hand_bar, result.uid)
	if is_instance_valid(target):
		target.show()
	animation.queue_free()
	_merging = false


func _on_draw_to() -> void:
	service.draw_to(service.state.draw_target)
	_refresh()


func _on_draw_one() -> void:
	service.draw_one()
	_refresh()


func _on_start_battle() -> void:
	if _map_entry_active: return
	if hand_bar.is_entering():
		_start_after_hand_entrance = true
		return
	if _merging:
		return
	if _deployment_cards.is_playing():
		_start_after_deployment = true
		return
	if _battle_presentation_started:
		return
	if _selected_hand_uid != 0 or _dragging_hand:
		return
	if service == null or service.state == null:
		return
	if service.state.pending_reward:
		get_tree().change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")
		return
	if str(service.state.result) != "":
		info.text = "本局已结束"
		return
	if service.has_pending_choice():
		return
	service.trigger_before_battle_choice()
	if service.has_pending_choice():
		_start_after_choice = true
		return
	_play_battle_start_presentation()


func _play_battle_start_presentation() -> void:
	_battle_presentation_started = true
	_selected_hand_uid = 0
	_selected_field_uid = 0
	_pressed_hand_uid = 0
	_dragging_hand = false
	hand_bar.set_motion(_motion, MotionPanel.Preview.FOLLOW)
	hand_bar.sync(service, 0)
	hand_bar.play_battle_settle()
	_table.aim(null, board, Callable())
	board.set_selection([], null)
	_map_aim = 0.0
	_stop_aim_accent()
	_apply_map_motion()
	set_process(false)
	# Keep the existing hand node and HUD breathing phases alive.
	hand_bar.get_parent().z_index = 7
	_map_hud.play_battle_exit()
	for child in get_children():
		if not child is Control or not child.visible:
			continue
		if child in [_map_backdrop, board, _map_hud, hand_bar.get_parent(), _table, _speed_lines]:
			continue
		var tween := create_tween().set_parallel(true)
		tween.tween_property(child, "position", child.position + Vector2(0, -180), 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_property(child, "modulate:a", 0.0, 0.55)
		tween.chain().tween_callback(child.hide)
	_battle_start_sequence = BattleStartSequence.new()
	_battle_start_sequence.z_index = 4
	add_child(_battle_start_sequence)
	_battle_start_sequence.finished.connect(_enter_battle)
	_battle_start_sequence.play()
	# Snapshot only after all before-battle choices have resolved. Setup does not
	# advance simulation time; the existing preparation actors keep animating.
	_battle_loadout = service.build_battle_loadout(false)
	_prepare_warmed_battle.call_deferred()


func _enter_battle() -> void:
	_battle_start_finished = true
	if _battle_entered or not is_instance_valid(_warmed_battle) or _warmed_battle.sim == null:
		return
	_battle_entered = true
	service.mark_battle_started()
	var tree := get_tree()
	var battle := _warmed_battle
	battle.reparent(tree.root, false)
	battle.accept_preparation(self)
	tree.current_scene = battle
	battle.show()
	battle.process_mode = Node.PROCESS_MODE_INHERIT
	queue_free()
	tree.scene_changed.emit()


func _on_choice_changed() -> void:
	if service.has_pending_choice():
		return
	if _hand_entrance_pending:
		_refresh()
		_play_initial_hand_entrance()
	if _start_after_choice:
		_start_after_choice = false
		_on_start_battle.call_deferred()
	else:
		_refresh()


func _on_map() -> void:
	get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")


func _on_pacts() -> void:
	if service == null:
		return
	get_tree().change_scene_to_file("res://ui/screens/pacts/pact_screen.tscn")


func _on_debug_draw() -> void:
	if service == null or _debug_option == null:
		return
	var card_id := _debug_option.get_item_text(_debug_option.selected)
	service.add_card_to_hand(StringName(card_id))
	_refresh()


func _on_prepare_start() -> void:
	if service == null:
		return
	service.prepare_start_effects()
	_refresh()


func _on_debug_a03() -> void:
	if service == null:
		return
	service.add_pact_stacks("A03", 20, null, "调试")
	_refresh()


func _on_shop() -> void:
	if service == null or service.state == null:
		return
	if not service.shop_available():
		info.text = "本场不开放商店"
		return
	service.ensure_shop()
	get_tree().change_scene_to_file("res://ui/screens/shop/shop_screen.tscn")


func _on_rewards() -> void:
	if service == null or service.state == null:
		return
	if service.state.pending_reward:
		get_tree().change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")
	else:
		info.text = "当前没有待领奖励"


func _on_restart_run() -> void:
	get_node("/root/App").open_initial_pick(service.content_db.campaign_path)


func _on_end() -> void:
	service.end_preparation()
	_selected_hand_uid = 0
	_selected_field_uid = 0
	_refresh()


func _on_menu() -> void:
	get_tree().change_scene_to_file("res://app/main.tscn")
