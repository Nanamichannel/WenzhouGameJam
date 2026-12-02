extends Control

signal staging_finished

## M2 战斗沙盒界面：固定 tick、能力触发、技力/状态、调参面板与触发日志。

const ContentDBScript = preload("res://content/content_db.gd")
const BattleLoadoutScript = preload("res://domain/battle/battle_loadout.gd")
const BattleSimScript = preload("res://domain/battle/battle_sim.gd")
const BattleClockScript = preload("res://kernel/clock.gd")
const BattleBoardScript = preload("res://ui/screens/battle/battle_board.gd")
const WorkbookDesignScript = preload("res://infrastructure/workbook_design.gd")
const RuntimePathsScript = preload("res://infrastructure/runtime_paths.gd")
const SpawnEditor = preload("res://ui/screens/battle/spawn_editor.gd")
const ParameterEditor = preload("res://ui/screens/battle/parameter_editor.gd")
const TuningParameters = preload("res://domain/run/tuning_parameters.gd")

const SCENARIO_PATH := "res://content/demo/scenarios/sandbox_01.json"
const Table = preload("res://ui/battle_table.gd")
const CardInfo = preload("res://ui/card_info.gd")
const DetailPanel = preload("res://ui/card_detail_panel.gd")
const BattleHand = preload("res://ui/screens/preparation/preparation_hand.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MotionPanel = preload("res://ui/screens/preparation/motion_panel.gd")
const ValueFlash = preload("res://ui/value_flash.gd")
const TargetEffects = preload("res://ui/effects/target_effect_player.gd")
const SkillProjectileLayer = preload("res://ui/effects/skill_projectile_layer.gd")
const SkillMeleeLayer = preload("res://ui/effects/skill_melee_layer.gd")
var _skill_melee: Control
var _skill_projectiles: Control
const TargetEffectPreview = preload("res://ui/effects/target_effect_preview.gd")
var _target_effects: Control
var _effect_preview: Control
var _battle_notice: Button
const MapHud = preload("res://ui/map_hud.gd")
const MAP_PERSPECTIVE_SHADER = preload("res://ui/screens/preparation/map_perspective.gdshader")
const SPEED_LINES = preload("res://ui/art/preparation_speed_lines.ogv")
const SPEED_LINES_SHADER = preload("res://ui/screens/preparation/speed_lines.gdshader")
const ABILITY_ORIGIN := Vector2(780, 56)
const TUNING_ORIGIN := Vector2(210, 62)
const TUNING_SIZE := Vector2(860, 600)
const HUD_INTERVAL := 0.1
const VictorySequence = preload("res://ui/effects/battle_victory_sequence.gd")
const VictoryRewardTransition = preload("res://ui/effects/victory_reward_candidates.gd")
var _victory_sequence: CanvasLayer
var _reward_transition: CanvasLayer
var _victory_started := false
var _victory_ready := false
var _settlement_started := false

var sim
var clock
var board
var hud: Label
var status: Label
var boss_label: Label
var _end_panel: PanelContainer
var _end_title: Label
var _end_detail: Label
var pause_button: Button
var speed_button: Button
var _map_backdrop: TextureRect
var _map_hud: MapHud
var _map_material: ShaderMaterial
var _speed_lines: VideoStreamPlayer
var _motion := {}
var _motion_panel: MotionPanel
var _map_aim := 0.0
var _aim_accent_age := -1.0

var _hand_label: Label
var _pacts_label: Label
var _log_label: RichTextLabel

var _run_mode := false
var _run_loadout = null
var _tuning_panel: PanelContainer
var _tuning_rows: VBoxContainer
var _tuning_status: Label
var _tuning_source: Label
var _tuning_groups: Array[Dictionary] = []
var _tuning_inputs: Dictionary = {}
var _tuning_resume_clock := true
var _tuning_busy := false
var _tuning_notice: Label
var _tuning_workbook_hash := ""
var _tuning_tabs: TabContainer
var _spawn_editor: SpawnEditor
var _pact_editor: ParameterEditor
var _skill_editor: ParameterEditor
var _card_picker: OptionButton
var _sandbox_extra_cards: Array[Dictionary] = []
var _sandbox_pact_layers := {}
var _ability_debug: HBoxContainer
var _item_panel: VBoxContainer
var _item_message: Label
var _item_cell := Vector2i(-1, -1)
var _item_revision := -1
var _selected_item_uid := 0
var _pressed_hand_uid := 0
var _hand_press_origin := Vector2.ZERO
var _dragging_item := false
var _damage_base_button: Button
var _hud_elapsed := 0.0
var _awaiting_post_battle_choice := false
var _table
var _battle_hand
var _hand_snapshot: Array = []
var _board_pacts: Label
var _ap: Label
var _slots: Label
var _ability_panel: VBoxContainer
var _unit_detail_panel: DetailPanel
var _inspected_unit_uid := 0
var _inspected_hand_uid := 0
var _unit_detail_name: Label
var _unit_detail_pacts: Label
var _unit_detail_skill: Label
var _unit_detail_stats: Label
var _normal_speed := 1.0
var _shop_button: Button
var _deck_button: Button
var _fade_controls: Array[Control] = []
var _fade_tween: Tween
var _battle_view: Control
var _breath_root: Node2D
var _last_base_hp := -1
var _base_damage_flash: Tween
var staged_start := false
var staging_ready := false
var _debug_buttons: Control
var _menu_button: Button
var _settings_button: Button


func _ready() -> void:
	_motion = Motion.load_saved()
	if float(_motion[&"line_opacity"]) <= 0.0:
		_motion[&"line_opacity"] = 35.0
	clock = BattleClockScript.new()
	_build_ui()


func _continue_build(next: Callable) -> void:
	# One section per frame while warming. Node-bound callbacks are disconnected
	# automatically if preparation is left before construction finishes.
	if staged_start:
		get_tree().process_frame.connect(next, CONNECT_ONE_SHOT)
	else:
		next.call()


func prepare_start(loadout, motion: Dictionary) -> void:
	_motion = motion.duplicate()
	_motion_panel.set_values(_motion)
	_run_mode = true
	_run_loadout = loadout
	_restart()


func accept_preparation(preparation: Control) -> void:
	# Transfer actual nodes, including animation clocks and existing card Buttons.
	# The staged scene has no populated hand or actors to discard/rebuild.
	var empty_dock: Control = _battle_hand.get_parent()
	_battle_hand = preparation.hand_bar
	var live_dock: Control = _battle_hand.get_parent()
	for signal_name in [&"card_pressed", &"card_activated", &"entrance_finished"]:
		for connection in _battle_hand.get_signal_connection_list(signal_name):
			_battle_hand.disconnect(signal_name, connection.callable)
	live_dock.reparent(self, false)
	live_dock.z_index = 3
	empty_dock.queue_free()
	_battle_hand.press_signal = true
	_battle_hand.draw_source = _deck_button
	_battle_hand.card_activated.connect(_on_battle_hand_card)
	_battle_hand.card_pressed.connect(_on_battle_hand_pressed)
	for signal_name in [&"start_pressed", &"freeze_pressed", &"deck_pressed", &"merge_pressed", &"settings_pressed"]:
		for connection in preparation._map_hud.get_signal_connection_list(signal_name):
			preparation._map_hud.disconnect(signal_name, connection.callable)
	_install_map_hud(preparation._map_hud)
	_map_backdrop.queue_free()
	_map_backdrop = preparation._map_backdrop
	_map_backdrop.reparent(_battle_view, false)
	_battle_view.move_child(_map_backdrop, 0)
	_map_material = preparation._map_material
	board.retain_preparation_characters(preparation.board.characters)
	staged_start = false
	_update_hud()
	_fade_noncombat_ui()
	clock.reset()


func _install_map_hud(live_hud: MapHud) -> void:
	_map_hud = live_hud
	_map_hud.z_index = 4
	if _map_hud.get_parent() != null:
		_map_hud.reparent(self, false)
	else:
		add_child(_map_hud)
	_map_hud.set_breath(float(_motion[&"ui_breathe"]), float(_motion[&"ui_breathe_time"]))
	_map_hud.show_battle_hud()
	_map_hud.deck_pressed.connect(_show_deck)
	_map_hud.settings_pressed.connect(_toggle_debug_controls)


func _toggle_debug_controls() -> void:
	_debug_buttons.visible = not _debug_buttons.visible
	_ability_panel.visible = _debug_buttons.visible and not _run_mode


func _build_ui() -> void:
	theme = Table.theme_for_table()
	_breath_root = Node2D.new()
	add_child(_breath_root)
	_battle_view = Control.new()
	_battle_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_battle_view.set_meta("responsive_ui_scaled", true)
	_breath_root.add_child(_battle_view)
	var fit_world := func() -> void: _battle_view.size = size
	resized.connect(fit_world)
	fit_world.call()
	_battle_view.position = Vector2.ZERO
	_map_backdrop = Table.add_map(_battle_view)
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
	_battle_view.add_child(_speed_lines)
	_speed_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	hud = Label.new()
	hud.position = Vector2(205, 53)
	hud.add_theme_font_size_override("font_size", 14)
	hud.add_theme_color_override("font_color", Color(0.9, 0.92, 0.96))
	add_child(hud)

	status = Label.new()
	status.position = Vector2(630, 53)
	status.add_theme_font_size_override("font_size", 14)
	status.add_theme_color_override("font_color", Color(0.62, 0.68, 0.76))
	add_child(status)

	boss_label = Label.new()
	boss_label.position = Vector2(157, 601)
	boss_label.add_theme_font_size_override("font_size", 12)
	boss_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.4))
	add_child(boss_label)

	var buttons := HBoxContainer.new()
	_debug_buttons = buttons
	buttons.position = Vector2(13, 91)
	buttons.z_index = 3
	buttons.hide()
	buttons.add_theme_constant_override("separation", 8)
	add_child(buttons)

	pause_button = _make_button(buttons, "暂停", _toggle_pause)
	speed_button = _make_button(buttons, "1×", _cycle_speed)
	_make_button(buttons, "重开", _restart)
	_make_button(buttons, "结算", _on_settle)
	_damage_base_button = _make_button(buttons, "基地-1", _damage_base)
	var menu := _make_button(self, "菜单", _return_menu)
	_menu_button = menu
	menu.position = Vector2(13, 683)

	board = BattleBoardScript.new()
	_battle_view.add_child(board)
	_battle_view.move_child(board, 2)
	Table.place_board(board)
	board.gui_input.connect(_pick_item_cell)
	board.unit_clicked.connect(_show_unit_details)
	board.empty_clicked.connect(_hide_unit_details)
	_continue_build(_build_controls)


func _build_controls() -> void:
	var buttons := _debug_buttons

	var settings := _make_button(self, "设置", func():
		buttons.visible = not buttons.visible
		_ability_panel.visible = buttons.visible and not _run_mode)
	_settings_button = settings
	settings.position = Vector2(13, 13)
	settings.custom_minimum_size.x = 75
	if get_node_or_null("/root/App") != null:
		_shop_button = Button.new()
		_shop_button.text = "商店"
		_shop_button.disabled = true
		_shop_button.accessibility_description = "商店在准备阶段开放"
		_shop_button.position = Vector2(1181, 108)
		_shop_button.custom_minimum_size = Vector2(78, 30)
		add_child(_shop_button)
	_board_pacts = Label.new()
	_board_pacts.position = Vector2(111, 14)
	_board_pacts.size.x = 955
	_board_pacts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_board_pacts.add_theme_font_size_override("font_size", 17)
	add_child(_board_pacts)
	_slots = _small_label("")
	_slots.position = Vector2(1100, 15)
	add_child(_slots)
	_ap = _small_label("")
	_ap.position = Vector2(1175, 620)
	add_child(_ap)
	_deck_button = _make_button(self, "查看卡组", _show_deck)
	_deck_button.position = Vector2(1100, 651)

	var hand_dock := Control.new()
	hand_dock.set_meta("responsive_ui_scaled", true)
	hand_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_dock.anchor_left = 0.5
	hand_dock.anchor_right = 0.5
	hand_dock.anchor_top = 1.0
	hand_dock.anchor_bottom = 1.0
	hand_dock.z_index = 3
	add_child(hand_dock)
	_battle_hand = BattleHand.new()
	_battle_hand.set_meta("responsive_ui_scaled", true)
	_battle_hand.press_signal = true
	_battle_hand.draw_source = _deck_button
	_battle_hand.set_motion(Motion.load_saved(), MotionPanel.Preview.FOLLOW)
	hand_dock.add_child(_battle_hand)
	_battle_hand.card_activated.connect(_on_battle_hand_card)
	_battle_hand.card_pressed.connect(_on_battle_hand_pressed)
	_table = Table.new()
	add_child(_table)

	_build_ability_panel()
	_build_unit_detail_panel()
	_continue_build(_build_tuning_ui)


func _build_tuning_ui() -> void:
	_build_tuning_panel()
	_continue_build(_finish_ui)


func _finish_ui() -> void:
	_build_item_panel()
	_build_end_panel()
	for label in [hud, status, _board_pacts, _slots, _ap]:
		Table.float_label(label)
	Table.float_label(boss_label)
	Table.pin(_ap, Vector2.ONE)
	Table.pin(_deck_button, Vector2.ONE)
	Table.pin(_menu_button, Vector2(0, 1))
	_ap.z_index = 4
	_deck_button.z_index = 4
	_fade_controls = [status, _slots, _shop_button, _deck_button]
	for control in [hud, status, boss_label, _board_pacts, _slots, _ap, _menu_button, _settings_button, _shop_button, _deck_button]:
		if control != null:
			control.hide()
	if not staged_start:
		if get_tree().has_meta("battle_map_hud"):
			var retained_hud: MapHud = get_tree().get_meta("battle_map_hud")
			get_tree().remove_meta("battle_map_hud")
			_install_map_hud(retained_hud)
		else:
			_install_map_hud(MapHud.new())
	_target_effects = TargetEffects.new()
	_target_effects.z_index = 3
	_target_effects.time_source = func(): return 0.0 if clock.paused else clock.speed
	add_child(_target_effects)
	_skill_projectiles = SkillProjectileLayer.new()
	_skill_projectiles.board = board
	_skill_projectiles.clock = clock
	_skill_projectiles.z_index = 3
	add_child(_skill_projectiles)
	board.skill_projectile.connect(_skill_projectiles.push)
	_skill_melee = SkillMeleeLayer.new()
	_skill_melee.board = board
	_skill_melee.clock = clock
	_skill_melee.z_index = 3
	add_child(_skill_melee)
	board.skill_melee.connect(_skill_melee.push)
	board.clock = clock
	_motion_panel = MotionPanel.new()
	_motion_panel.set_meta("responsive_ui_scaled", true)
	_motion_panel.battle_effects_only = true
	_motion_panel.position = Vector2(20, 76)
	_motion_panel.hide()
	add_child(_motion_panel)
	_motion_panel.set_values(_motion)
	_motion_panel.values_changed.connect(_set_effect_motion_values)
	_apply_skill_effect_options()
	board.targeted_effect.connect(func(kind: StringName, cell: Vector2i): _target_effects.play_on_cell(kind, board, cell))
	var effect_preview := TargetEffectPreview.new()
	_effect_preview = effect_preview
	effect_preview.player = _target_effects
	add_child(effect_preview)
	_battle_notice = Button.new()
	_battle_notice.set_meta("responsive_ui_scaled", true)
	_battle_notice.position = Vector2(600, 110)
	_battle_notice.size = Vector2(720, 48)
	_battle_notice.z_index = 30
	_battle_notice.pressed.connect(func():
		if _tuning_panel != null and _tuning_panel.visible:
			_close_tuning_panel()
		else:
			clock.paused = false
			_update_hud())
	_battle_notice.hide()
	add_child(_battle_notice)
	staging_ready = true
	if staged_start:
		staging_finished.emit()
	else:
		_restart()


func _set_effect_motion_values(values: Dictionary) -> void:
	_motion = values
	_apply_skill_effect_options()


func _apply_skill_effect_options() -> void:
	var projectile_speed := float(_motion[&"projectile_speed"]) / 100.0
	var melee_speed := float(_motion[&"melee_speed"]) / 100.0
	_skill_projectiles.set_effect_options(float(_motion[&"projectile_scale"]) / 100.0, projectile_speed)
	_skill_melee.set_effect_options(float(_motion[&"melee_scale"]) / 100.0, melee_speed)
	if sim != null:
		sim.set_skill_effect_speeds(projectile_speed, melee_speed)


func _build_ability_panel() -> void:
	var panel := VBoxContainer.new()
	_ability_panel = panel
	panel.z_index = 2
	panel.position = ABILITY_ORIGIN
	panel.custom_minimum_size = Vector2(460, 0)
	panel.add_theme_constant_override("separation", 5)
	add_child(panel)
	panel.hide()

	var title := Label.new()
	title.text = "能力 / 触发"
	title.add_theme_font_size_override("font_size", 18)
	panel.add_child(title)

	_hand_label = Label.new()
	_hand_label.add_theme_font_size_override("font_size", 13)
	panel.add_child(_hand_label)

	var row := HBoxContainer.new()
	_ability_debug = row
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	_make_button(row, "准备开始", _on_round_start)
	_make_button(row, "入手 B29", _on_enter.bind("B29"))
	_make_button(row, "入手 B18", _on_enter.bind("B18"))

	_pacts_label = Label.new()
	_pacts_label.add_theme_font_size_override("font_size", 13)
	_pacts_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9))
	panel.add_child(_pacts_label)

	_log_label = RichTextLabel.new()
	_log_label.bbcode_enabled = false
	_log_label.scroll_active = true
	_log_label.scroll_following = true
	_log_label.custom_minimum_size = Vector2(460, 170)
	_log_label.add_theme_font_size_override("normal_font_size", 12)
	panel.add_child(_log_label)


func _build_item_panel() -> void:
	_item_panel = VBoxContainer.new()
	_item_panel.position = Vector2(60, 596)
	_item_panel.custom_minimum_size = Vector2(1160, 0)
	_item_panel.z_index = 4
	_item_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_item_panel)

	_item_message = Label.new()
	_item_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_item_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_item_message.custom_minimum_size.x = 1160
	_item_message.add_theme_color_override("font_color", Color("#ffe6a6"))
	_item_message.add_theme_font_size_override("font_size", 15)
	_item_panel.add_child(_item_message)
	Table.float_label(_item_message)
	_item_panel.hide()


func _build_unit_detail_panel() -> void:
	_unit_detail_panel = DetailPanel.new()
	add_child(_unit_detail_panel)
	_unit_detail_panel.close_requested.connect(_cancel_inspection)
	_unit_detail_panel.visibility_changed.connect(_on_unit_details_visibility_changed)
	_unit_detail_name = _unit_detail_panel.title_label
	_unit_detail_pacts = _unit_detail_panel.pacts_label
	_unit_detail_stats = _unit_detail_panel.stats_label
	_unit_detail_skill = _unit_detail_panel.skill_label


func _show_unit_details(uid: int) -> void:
	if sim == null or sim.state == null:
		return
	var unit = sim.state.get_unit(uid)
	if unit == null or not unit.alive:
		return
	if _selected_item_uid != 0:
		_cancel_item()
	_inspected_unit_uid = uid
	_inspected_hand_uid = 0
	_refresh_inspected_unit()


func _refresh_inspected_unit() -> void:
	var unit = sim.state.get_unit(_inspected_unit_uid)
	if unit == null or not unit.alive:
		_hide_unit_details()
		return
	if unit.is_enemy():
		_show_enemy_details(unit)
		return
	var db = _get_content()
	var def = db.cards.get(unit.def_id, db.cards.get(unit.card_id, null))
	if def == null:
		_unit_detail_panel.show_other(unit.name, _live_character_attributes(unit),
			"该单位没有独立人物技能。", "召唤单位")
	else:
		_show_definition_details(def, unit)
	_pause_for_unit_details()


func _show_enemy_details(unit) -> void:
	var skills: PackedStringArray = []
	if unit.mutated:
		var definition = sim.loadout.enemy_defs.get(unit.def_id)
		for skill in [definition.skill1, definition.skill2]:
			if not str(skill).is_empty():
				skills.append(str(skill))
	elif unit.is_boss:
		for skill in unit.boss_skills:
			var label := str(skill.get("name", ""))
			if not label.is_empty():
				skills.append(label)
	var attributes := "生命 %d/%d · 攻击 %s · 间隔 %s 秒 · 移速 %s" % [
		roundi(unit.hp), roundi(unit.max_hp), String.num(sim.effective_atk(unit), 2),
		String.num(sim.effective_interval(unit), 2), String.num(sim.effective_move_speed(unit), 2)]
	_unit_detail_panel.show_other(unit.name, attributes,
		" · ".join(skills) if not skills.is_empty() else ("普通攻击" if unit.attack_kind != &"none" else "嘲讽诱饵"),
		"Boss" if unit.is_boss else ("精英怪" if unit.mutated else "小怪"))
	_pause_for_unit_details()


func _show_definition_details(def, unit = null, hand_unit: Dictionary = {}) -> void:
	if def == null:
		return
	var is_retinue: bool = unit.is_retinue if unit != null else bool(hand_unit.get("retinue", false))
	var stars: int = unit.star if unit != null else int(hand_unit.get("star",1))
	var attributes := CardInfo.base_attributes(def) if hand_unit.is_empty() else CardInfo.waiting_attributes(hand_unit)
	var status := ""
	if unit != null:
		attributes = _live_character_attributes(unit)
		if unit.energy_required > 0:
			status = "当前技力 %s/%s" % [CardInfo._number(unit.energy), CardInfo._number(unit.energy_required)]
		if unit.skill_until > sim.state.time:
			status += " · 生效中，剩余 %.1f 秒" % (unit.skill_until-sim.state.time)
	_unit_detail_panel.show_character(def, _get_content(), stars, attributes, is_retinue,
		"场上人物" if unit != null else "手牌人物", status)
	_pause_for_unit_details()


func _live_character_attributes(unit) -> String:
	return CardInfo.character_attributes(
		unit.hp, unit.max_hp, sim.effective_atk(unit), sim.effective_interval(unit),
		unit.block_capacity, sim.effective_range(unit), str(sim.effective_range_pattern(unit))
	)


func _pause_for_unit_details() -> void:
	if _aim_accent_age < 0.0:
		_aim_accent_age = 0.0
	_unit_detail_panel.present()
	_update_selection_speed()


func _hide_unit_details() -> void:
	_inspected_unit_uid = 0
	_inspected_hand_uid = 0
	if _unit_detail_panel != null:
		_unit_detail_panel.dismiss()
	_resume_unit_details_clock()
	if _battle_hand != null and sim != null and sim.state != null:
		_battle_hand.sync_rows(_hand_rows(), _selected_item_uid)


func _cancel_inspection() -> void:
	if _selected_item_uid != 0:
		_cancel_item()
	else:
		_hide_unit_details()


func _on_unit_details_visibility_changed() -> void:
	if not _unit_detail_panel.is_visible_in_tree():
		_resume_unit_details_clock()


func _resume_unit_details_clock() -> void:
	_update_selection_speed()


func _update_selection_speed() -> void:
	if clock == null:
		return
	var selected := _selected_item_uid != 0 or (_unit_detail_panel != null and _unit_detail_panel.active and _unit_detail_panel.is_visible_in_tree())
	clock.speed = 0.2 if selected else _normal_speed
	if speed_button != null:
		speed_button.text = "0.2×" if selected else "%d×" % int(_normal_speed)


func _refresh_item_panel() -> void:
	_item_revision = sim.item_revision
	if _selected_item_uid != 0 and _item_for(_selected_item_uid).is_empty():
		_cancel_item()
	_item_panel.visible = _selected_item_uid != 0


func _item_for(uid: int) -> Dictionary:
	for item in sim.available_items():
		if int(item.uid) == uid:
			return item
	return {}


func _on_battle_hand_card(uid: int) -> void:
	if sim == null:
		return
	if not _item_for(uid).is_empty():
		_begin_item_aim(uid)
		return
	for row in sim.hand:
		if int(row.get("uid", 0)) != uid:
			continue
		var def = sim.loadout.card_defs.get(StringName(row.get("card_id", "")))
		if def != null:
			if _selected_item_uid != 0:
				_cancel_item()
			_inspected_hand_uid = uid
			_inspected_unit_uid = 0
			_show_definition_details(def, null, row.get("unit", {}))
			_battle_hand.sync_rows(_hand_rows(), uid)
		return


func _on_battle_hand_pressed(uid: int, viewport_point: Vector2) -> void:
	if sim == null or str(sim.state.result) != "" or _item_for(uid).is_empty():
		return
	_pressed_hand_uid = uid
	_hand_press_origin = viewport_point


func _begin_item_aim(uid: int) -> void:
	var item := _item_for(uid)
	if item.is_empty():
		return
	_hide_unit_details()
	_selected_item_uid = uid
	_unit_detail_panel.show_other(str(item.name), "道具 · 作用范围 %.1f 格" % float(item.radius),
		str(item.effect), "道具")
	_unit_detail_panel.battle_label.text = ""
	_pause_for_unit_details()
	_item_cell = Vector2i(-1, -1)
	board.item_target = Vector2i(-1, -1)
	board.item_radius = float(item.radius)
	board.item_color = Color("#72d79a") if str(item.side) == "ally" else Color("#d88ac6")
	board.item_preview_locked = false
	board.item_targeting = true
	board.mouse_filter = Control.MOUSE_FILTER_STOP
	board.queue_redraw()
	_table.aim(_battle_hand.button_for(uid), board, func(cell): return sim.can_target_item(cell))
	_item_panel.show()
	_item_message.text = "%s · 作用范围 %.1f 格" % [
		str(item.name), float(item.radius),
	]
	_battle_hand.sync_rows(_hand_rows(), uid)


func _pick_item_cell(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _selected_item_uid == 0 or str(sim.state.result) != "":
		return
	_cast_item_at(board.cell_at_pointer(event.position))


func _cancel_item() -> void:
	_selected_item_uid = 0
	_hide_unit_details()
	_update_selection_speed()
	_pressed_hand_uid = 0
	_dragging_item = false
	_item_cell = Vector2i(-1, -1)
	if board != null:
		board.item_target = Vector2i(-1, -1)
		board.item_radius = 0.0
		board.item_preview_locked = false
		board.item_targeting = false
		if sim != null and sim.state != null:
			board.queue_redraw()
	if _table != null:
		_table.aim(null, board, Callable())
	if _item_panel != null:
		_item_panel.hide()
	if _item_message != null:
		_item_message.text = ""
	if _battle_hand != null:
		_battle_hand.sync_rows(_hand_rows(), 0)


func _cast_item_at(cell: Vector2i) -> bool:
	if _selected_item_uid == 0:
		return false
	if not sim.can_target_item(cell):
		_item_message.text = ""
		return false
	var result: Dictionary = sim.use_item(_selected_item_uid, cell)
	if not result.get("ok", false):
		_item_message.text = str(result.get("reason", "无法施放"))
		_map_hud.set_action_points(sim.action_points, sim.action_points)
		_map_hud.flash_resource_shortage(_item_message.text)
		return false
	board.push_fx(sim.drain_fx())
	_cancel_item()
	_refresh_item_panel()
	_update_hud()
	_update_combat_hand()
	return true


func _hand_rows() -> Array:
	var rows: Array = []
	if sim == null:
		return rows
	var free: bool = sim.items_are_free()
	for row in sim.hand:
		var uid: int = int(row.get("uid", 0))
		if uid <= 0:
			continue
		var id := StringName(row.get("card_id", str(row)))
		var item_def = sim.loadout.item_defs.get(id)
		if item_def != null:
			rows.append({
				"uid": uid,
				"def_id": id,
				"quality": &"item",
				"name": str(item_def.name),
				"status": "道具 · %d 行动点" % (0 if free else int(item_def.field("castCost", 1))),
				"details": str(item_def.effect),
				"tint": Color(1.0, 0.97, 0.9),
			})
			continue
		var def = sim.loadout.card_defs.get(id)
		if def == null:
			continue
		rows.append({
			"uid": uid,
			"def_id": id,
			"quality": def.quality_id,
			"name": str(def.name),
			"status": "一星" if int(row.get("star", 1)) < 2 else "二星",
			"details": CardInfo.preview_text(def, _get_content()),
		})
	return rows


func _build_tuning_panel() -> void:
	_tuning_panel = PanelContainer.new()
	_tuning_panel.position = TUNING_ORIGIN
	_tuning_panel.custom_minimum_size = TUNING_SIZE
	_tuning_panel.size = TUNING_SIZE
	_tuning_panel.z_index = 80
	_tuning_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := Table.surface(Color("#111720f7"))
	panel_style.set_border_width_all(2)
	panel_style.border_color = Color("#d3b66dcc")
	panel_style.set_corner_radius_all(12)
	_tuning_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_tuning_panel)
	_tuning_panel.hide()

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
	title.text = "战斗数值调试"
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
	_add_tuning_header(header, "阻挡/移速", 68)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stats_tab.add_child(scroll)
	_tuning_rows = VBoxContainer.new()
	_tuning_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	var apply := Button.new()
	apply.text = "应用到本场"
	apply.custom_minimum_size = Vector2(130, 34)
	apply.pressed.connect(_on_tuning_apply)
	actions.add_child(apply)
	_tuning_tabs.tab_changed.connect(func(tab: int) -> void: apply.visible = tab == 0)
	var replay := Button.new()
	replay.text = "保存并重放"
	replay.custom_minimum_size = Vector2(174, 34)
	replay.pressed.connect(_on_tuning_replay)
	actions.add_child(replay)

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
	if _tuning_panel != null and _tuning_panel.visible:
		_close_tuning_panel()
	else:
		_open_tuning_panel()


func _open_tuning_panel() -> void:
	if sim == null or sim.state == null or _tuning_panel == null:
		return
	_hide_unit_details()
	_tuning_resume_clock = not clock.paused
	_tuning_busy = false
	var workbook_path := ContentDBScript.resolve_live_workbook_path()
	_tuning_source.text = (
		"数值表：%s" % workbook_path
		if workbook_path != ""
		else "未找到外部数值表。本场可临时修改，无法写回。"
	)
	_refresh_tuning_rows()
	var content = _get_content()
	_tuning_workbook_hash = content.live_workbook_hash
	var show_spawns: bool = _run_mode and content.campaign_path == ContentDBScript.MAIN_CAMPAIGN
	_tuning_tabs.set_tab_hidden(1, not show_spawns)
	if show_spawns:
		var battle: int = sim.loadout.battle_index
		var service = get_node("/root/App").current_run
		_spawn_editor.load_waves(
			battle, service.spawn_group_for_battle(battle), sim.loadout.spawn_rows,
			content.route_ids(), sim.loadout.mutation_rate, {
				"deploySlots": service.state.deploy_slots,
				"enemyHpMultiplier": sim.loadout.enemy_hp_multiplier,
				"enemyAtkMultiplier": sim.loadout.enemy_atk_multiplier,
			}
		)
	_load_parameter_tabs(content)
	_tuning_status.text = ""
	_tuning_status.add_theme_color_override("font_color", Color("#9aa9bd"))
	_tuning_panel.show()
	clock.paused = true
	_update_hud()


func _load_parameter_tabs(content) -> void:
	var pacts := {}
	for id in TuningParameters.PACT_FIELDS:
		if not content.pacts.has(StringName(id)):
			continue
		var definition: Dictionary = content.pacts[StringName(id)]
		var values := {"levels": int(sim.loadout.pacts.get(id, 0))}
		values.merge(TuningParameters.pact_values(id, definition))
		pacts[id] = {"title": "%s · %s" % [id, definition.name], "values": values}
	_pact_editor.load_groups(pacts)

	var present := {}
	for row in sim.hand:
		present[str(row.card_id)] = true
	for uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(uid)
		if unit.alive and not unit.is_retinue:
			present[str(unit.card_id)] = true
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
	if _card_picker.selected < 0 or sim == null:
		return
	var card_id := StringName(_card_picker.get_selected_metadata())
	var definition = _get_content().cards.get(card_id)
	if definition == null:
		return
	var minimum_uid: int = sim.allocate_settlement_uid()
	var row := {"uid": minimum_uid, "card_id": card_id}
	if _run_mode:
		var service = get_node("/root/App").current_run
		row = service.add_debug_character_to_hand(card_id, minimum_uid)
		if row.is_empty():
			_set_tuning_error("无法添加人物卡")
			return
		_run_loadout.hand.append(row.duplicate(true))
	else:
		_sandbox_extra_cards.append(row.duplicate(true))
	sim.add_debug_character(row)
	_skill_editor.add_group(str(card_id), "%s · %s" % [card_id, definition.name],
		_skill_tuning_values(definition))
	_write_tuning_audit([], {}, "", {}, {"addedCard": str(card_id)})
	_tuning_status.text = "%s已加入手牌。" % definition.name
	_tuning_status.add_theme_color_override("font_color", Color("#a9d8b4"))
	_update_hud()


func _close_tuning_panel() -> void:
	if _tuning_panel == null or not _tuning_panel.visible:
		return
	_tuning_panel.hide()
	if clock != null:
		clock.paused = not _tuning_resume_clock
	_update_hud()


func _refresh_tuning_rows() -> void:
	for child in _tuning_rows.get_children():
		_tuning_rows.remove_child(child)
		child.queue_free()
	_tuning_groups = _collect_tuning_groups()
	_tuning_inputs.clear()
	if _tuning_groups.is_empty():
		var empty := Label.new()
		empty.text = "本场还没有已经出现的角色或敌人。"
		empty.add_theme_color_override("font_color", Color("#8d99aa"))
		_tuning_rows.add_child(empty)
		return
	for group in _tuning_groups:
		_add_tuning_row(group)


func _collect_tuning_groups() -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	if sim == null or sim.state == null:
		return groups
	var content = _get_content()
	var seen := {}
	var uids: Array = sim.state.units.keys()
	uids.sort()
	for raw_uid in uids:
		var unit = sim.state.units[raw_uid]
		var key := ""
		if unit.is_ally():
			var card_id := str(unit.card_id)
			if card_id == "":
				card_id = str(unit.def_id)
			key = "card:%s" % card_id
			if not seen.has(key):
				var card = content.cards.get(StringName(card_id), null) if content != null else null
				var supported: bool = card != null
				var group := {
					"key": key,
					"kind": "card",
					"id": card_id,
					"name": card.name if card != null else unit.name,
					"label": "人物" + (" · " + card.quality if card != null and card.quality != "" else ""),
					"quality_id": str(card.quality_id) if card != null else "",
					"supported": supported,
					"count": 0,
					"hp1": card.hp1 if card != null else unit.base_max_hp,
					"atk1": card.atk1 if card != null else unit.base_atk,
					"hp2": card.hp2 if card != null else unit.base_max_hp,
					"atk2": card.atk2 if card != null else unit.base_atk,
					"interval": card.interval if card != null else unit.base_interval,
					"block": card.block if card != null else unit.block_capacity,
				}
				seen[key] = groups.size()
				groups.append(group)
			var group_index := int(seen[key])
			groups[group_index]["count"] = int(groups[group_index]["count"]) + 1
		else:
			var enemy_id := str(unit.def_id)
			key = "enemy:%s" % enemy_id
			if not seen.has(key):
				var base := _unit_enemy_base(enemy_id, unit)
				var group := {
					"key": key,
					"kind": "enemy",
					"id": enemy_id,
					"name": unit.name.trim_prefix("精英·"),
					"label": "Boss" if unit.is_boss else "敌人",
					"quality_id": "",
					"supported": unit.is_boss or sim.loadout.enemy_defs.has(unit.def_id),
					"count": 0,
					"mutated": false,
					"hp": base.hp,
					"atk": base.atk,
					"interval": base.interval,
					"speed": base.speed,
				}
				seen[key] = groups.size()
				groups.append(group)
			var enemy_index := int(seen[key])
			groups[enemy_index]["count"] = int(groups[enemy_index]["count"]) + 1
			groups[enemy_index]["mutated"] = bool(groups[enemy_index]["mutated"]) or unit.mutated
	return groups


func _unit_enemy_base(enemy_id: String, unit) -> Dictionary:
	var content = _get_content()
	var hp: float = unit.base_max_hp
	var atk: float = unit.base_atk
	var interval: float = unit.base_interval
	var speed: float = unit.move_speed
	if content != null:
		for raw_enemy in content.raw_design.get("enemies", []):
			if not raw_enemy is Dictionary or str(raw_enemy.get("id", "")) != enemy_id:
				continue
			hp = float(raw_enemy.get("hpBase", hp))
			atk = float(raw_enemy.get("atkBase", atk))
			interval = float(raw_enemy.get("intervalBase", interval))
			speed = float(raw_enemy.get("speed", speed))
			break
	return {"hp": hp, "atk": atk, "interval": interval, "speed": speed}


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
	name_label.add_theme_color_override(
		"font_color",
		CardInfo.name_color(StringName(group["quality_id"]))
		if str(group["kind"]) == "card"
		else Color("#f0b29a") if str(group["label"]) == "Boss" else Color("#d7e0ed")
	)
	row.add_child(name_label)

	var type_label := Label.new()
	var type_text := str(group["label"])
	if bool(group.get("mutated", false)):
		type_text += " · 含精英"
	if not bool(group["supported"]):
		type_text += " · 不可写表"
	type_label.text = type_text
	type_label.custom_minimum_size.x = 84
	type_label.add_theme_font_size_override("font_size", 12)
	type_label.add_theme_color_override("font_color", Color("#8f9eb3"))
	row.add_child(type_label)

	var inputs := {}
	if str(group["kind"]) == "card":
		for stat in ["hp1", "atk1", "hp2", "atk2", "interval", "block"]:
			inputs[stat] = _make_tuning_field(group[stat], stat, bool(group["supported"]))
			row.add_child(inputs[stat])
	else:
		for stat in ["hp", "atk"]:
			inputs[stat] = _make_tuning_field(group[stat], stat, bool(group["supported"]))
			row.add_child(inputs[stat])
		_add_tuning_spacer(row)
		_add_tuning_spacer(row)
		inputs["interval"] = _make_tuning_field(group["interval"], "interval", bool(group["supported"]))
		row.add_child(inputs["interval"])
		inputs["speed"] = _make_tuning_field(group["speed"], "speed", bool(group["supported"]))
		row.add_child(inputs["speed"])
	_tuning_inputs[str(group["key"])] = inputs


func _add_tuning_spacer(parent: HBoxContainer) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 68
	parent.add_child(spacer)


func _make_tuning_field(value, stat: String, enabled: bool) -> LineEdit:
	var field := LineEdit.new()
	field.text = _tuning_number_text(float(value))
	field.custom_minimum_size = Vector2(68, 30)
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.select_all_on_focus = true
	field.editable = enabled
	field.add_theme_font_size_override("font_size", 14)
	field.set_meta("stat", stat)
	field.accessibility_description = {
		"hp1": "一星基础生命",
		"atk1": "一星基础攻击",
		"hp2": "二星基础生命",
		"atk2": "二星基础攻击",
		"hp": "基础生命",
		"atk": "基础攻击",
		"interval": "基础攻击间隔（秒）",
		"block": "阻挡数",
		"speed": "移动速度（格/秒）",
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
		if not bool(group.get("supported", false)):
			continue
		var key := str(group["key"])
		var inputs: Dictionary = _tuning_inputs.get(key, {})
		if str(group["kind"]) == "card":
			var parsed := _parse_tuning_fields(inputs, [
				"hp1", "atk1", "hp2", "atk2", "interval", "block",
			])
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
		else:
			var parsed := _parse_tuning_fields(inputs, ["hp", "atk", "interval", "speed"])
			if not bool(parsed.ok):
				return parsed
			if changed_only and not _tuning_values_changed(group, parsed.values):
				continue
			edits.append({
				"kind": "enemy",
				"id": str(group["id"]),
				"hp": float(parsed.values.hp),
				"atk": float(parsed.values.atk),
				"interval": float(parsed.values.interval),
				"speed": float(parsed.values.speed),
			})
	return {"ok": true, "error": "", "edits": edits}


func _tuning_values_changed(group: Dictionary, values: Dictionary) -> bool:
	for key in values:
		if _tuning_number_text(values[key]) != _tuning_number_text(group[key]):
			return true
	return false


func _parse_tuning_fields(inputs: Dictionary, names: Array) -> Dictionary:
	var values := {}
	for raw_name in names:
		var name := str(raw_name)
		var field = inputs.get(name, null)
		if not field is LineEdit:
			return {"ok": false, "error": "缺少数值输入框：%s" % name, "values": {}}
		var text := String(field.text).replace(",", "").strip_edges()
		if not text.is_valid_float():
			return {"ok": false, "error": "“%s”不是有效数字" % name, "values": {}}
		var value := text.to_float()
		if not is_finite(value) or (name in ["hp", "hp1", "hp2"] and value < 1.0) \
				or (name in ["atk", "atk1", "atk2", "block", "speed"] and value < 0.0) \
				or (name == "interval" and value < 0.05):
			return {"ok": false, "error": "“%s”超出允许范围" % name, "values": {}}
		if name == "block" and not is_equal_approx(value, roundf(value)):
			return {"ok": false, "error": "阻挡数必须是整数", "values": {}}
		values[name] = value
	return {"ok": true, "error": "", "values": values}


func _on_tuning_apply() -> void:
	if _tuning_busy:
		return
	var parsed := _read_tuning_edits()
	if not bool(parsed.ok):
		_set_tuning_error(str(parsed.error))
		return
	if parsed.edits.is_empty():
		_set_tuning_error("当前面板没有可修改的人物或敌人")
		return
	_apply_tuning_edits(parsed.edits)
	_tuning_status.text = "已应用到本场"
	_tuning_status.add_theme_color_override("font_color", Color("#a9d8b4"))


func _apply_tuning_edits(edits: Array) -> void:
	if sim == null or sim.state == null:
		return
	for raw_edit in edits:
		var edit: Dictionary = raw_edit
		var edit_id := str(edit.get("id", ""))
		for raw_uid in sim.state.units.keys():
			var unit = sim.state.units[raw_uid]
			if unit.is_ally():
				var card_id := str(unit.card_id)
				if card_id == "":
					card_id = str(unit.def_id)
				if str(edit.get("kind", "")) != "card" or card_id != edit_id:
					continue
				unit.base_max_hp = maxf(1.0, float(edit.get("hp2" if unit.star >= 2 else "hp1", unit.base_max_hp)))
				unit.base_atk = maxf(0.0, float(edit.get("atk2" if unit.star >= 2 else "atk1", unit.base_atk)))
				unit.base_interval = maxf(0.05, float(edit.get("interval", unit.base_interval)))
				unit.block_capacity = maxi(0, int(edit.get("block", unit.block_capacity)))
				sim._recompute_ally_hp(unit)
			elif str(edit.get("kind", "")) == "enemy" and str(unit.def_id) == edit_id:
				var ratio := clampf(unit.hp / maxf(0.001, unit.max_hp), 0.0, 1.0)
				var definition = sim.loadout.enemy_defs.get(unit.def_id) if unit.mutated else null
				var hp := float(edit.hp) + float(definition.hp_add if definition != null else 0.0)
				unit.base_max_hp = maxf(1.0, hp * sim.loadout.enemy_hp_multiplier)
				unit.max_hp = unit.base_max_hp
				unit.hp = clampf(unit.max_hp * ratio, 0.0, unit.max_hp)
				var attack := float(edit.atk) + float(definition.atk_add if definition != null else 0.0)
				unit.base_atk = maxf(0.0, attack * sim.loadout.enemy_atk_multiplier)
				unit.atk = unit.base_atk
				unit.base_interval = maxf(0.05, float(edit.interval) + (definition.interval_add if definition != null else 0.0))
				unit.interval = unit.base_interval
				unit.move_speed = maxf(0.0, float(edit.get("speed", unit.move_speed)))
				if unit.is_boss:
					unit.boss_base_interval = unit.base_interval
					unit.boss_base_speed = unit.move_speed
	_update_hud()


func _on_tuning_replay() -> void:
	if _tuning_busy:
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
			var content = _get_content()
			var validated: Dictionary = content.validate_spawn_edit(spawn_change.battle, spawn_change.group, spawn_change.rows)
			if not str(validated.error).is_empty():
				_set_tuning_error(validated.error)
				return
	var pact_draft := _pact_editor.read_changes()
	var skill_draft := _skill_editor.read_changes()
	for draft in [pact_draft, skill_draft]:
		if not str(draft.error).is_empty():
			_set_tuning_error(draft.error)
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
		_set_tuning_error("当前面板没有可保存的修改")
		return
	var workbook_path := ContentDBScript.resolve_live_workbook_path()
	if needs_workbook and workbook_path.is_empty():
		_set_tuning_error("未找到外部数值表，无法持久化并重放")
		return
	_tuning_busy = true
	var result := {}
	if needs_workbook:
		result = WorkbookDesignScript.save_battle_stats(
			workbook_path, parsed.edits, RuntimePathsScript.backups_dir(), spawn_change, _tuning_workbook_hash, parameters
		)
		if not bool(result.get("ok", false)):
			_tuning_busy = false
			_set_tuning_error("写表失败：%s" % str(result.get("error", "未知错误")))
			return
	var reload := _reload_tuning_content(spawn_change.has("rows") or spawn_change.has("mutationRate"), layers, not rates.is_empty())
	if not bool(reload.get("ok", false)):
		_tuning_busy = false
		_set_tuning_error("无法重放本场：%s" % str(reload.get("error", "")))
		return
	parameters["pactLevels"] = layers
	_write_tuning_audit(parsed.edits, result, workbook_path, spawn_change, parameters)
	_tuning_busy = false
	_close_tuning_panel()
	_restart()
	_show_tuning_notice("修改已保存，本场已重放")


func _reload_tuning_content(refresh_spawns: bool, layers: Dictionary, refresh_health: bool) -> Dictionary:
	var app := get_node_or_null("/root/App")
	var db = ContentDBScript.new()
	if _run_mode and app != null and app.current_run != null:
		var campaign_path := str(app.current_run.content_db.campaign_path)
		if campaign_path == "":
			db.load_all()
		else:
			db.load_campaign(campaign_path)
		if not db.errors.is_empty():
			return {"ok": false, "error": "；".join(db.errors)}
		if refresh_spawns:
			var spawn_error: String = app.current_run.reload_spawn_plan(db)
			if not spawn_error.is_empty():
				return {"ok": false, "error": spawn_error}
		else:
			app.current_run.content_db = db
		app.current_run.apply_battle_tuning(layers, refresh_health)
		app.content = db
		var loadout = app.current_run.build_battle_loadout()
		if loadout == null:
			return {"ok": false, "error": "无法重建本场战斗输入"}
		_run_loadout = loadout
	else:
		db.load_all()
		if not db.errors.is_empty():
			return {"ok": false, "error": "；".join(db.errors)}
		if app != null:
			app.content = db
		_sandbox_pact_layers.merge(layers, true)
	return {"ok": true, "error": ""}


func _write_tuning_audit(edits: Array, result: Dictionary, workbook_path: String, spawn_change: Dictionary, parameters: Dictionary) -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := RuntimePathsScript.records_dir().path_join(
		"数值修改_%s_%d-%d.json" % [stamp, OS.get_process_id(), Time.get_ticks_usec()]
	)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"time": Time.get_datetime_string_from_system(true),
		"workbook": workbook_path,
		"backup": str(result.get("backup", "")),
		"patchedCells": int(result.get("patched_cells", 0)),
		"battle": sim.loadout.battle_index if sim != null and sim.loadout != null else 0,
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


func _small_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.6, 0.66, 0.74))
	return label


func _build_end_panel() -> void:
	_end_panel = PanelContainer.new()
	_end_panel.position = Vector2(340, 170)
	_end_panel.custom_minimum_size = Vector2(600, 320)
	_end_panel.z_index = 20
	_end_panel.visible = false
	add_child(_end_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.09, 0.96)
	style.set_corner_radius_all(10)
	style.set_border_width_all(2)
	style.border_color = Color(1.0, 0.82, 0.35)
	_end_panel.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	_end_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)

	_end_title = Label.new()
	_end_title.text = "战斗结束"
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_title.add_theme_font_size_override("font_size", 34)
	_end_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	box.add_child(_end_title)

	_end_detail = Label.new()
	_end_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_detail.add_theme_font_size_override("font_size", 15)
	_end_detail.add_theme_color_override("font_color", Color(0.78, 0.84, 0.9))
	box.add_child(_end_detail)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)

	var settle := Button.new()
	settle.text = "结算 / 继续"
	settle.custom_minimum_size = Vector2(160, 40)
	settle.pressed.connect(_on_settle)
	buttons.add_child(settle)

	var restart := Button.new()
	restart.text = "重开本场"
	restart.custom_minimum_size = Vector2(140, 40)
	restart.pressed.connect(_restart)
	buttons.add_child(restart)

	var menu := Button.new()
	menu.text = "返回菜单"
	menu.custom_minimum_size = Vector2(140, 40)
	menu.pressed.connect(_return_menu)
	buttons.add_child(menu)


func _make_button(parent: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(72, 30)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _restart() -> void:
	if is_instance_valid(_reward_transition):_reward_transition.queue_free()
	_reward_transition=null
	if is_instance_valid(_victory_sequence):
		_victory_sequence.queue_free()
	_victory_sequence=null
	_victory_started=false
	_victory_ready=false
	_settlement_started=false
	if _target_effects != null:
		_target_effects.clear()
	_hide_unit_details()
	_map_aim = 0.0
	_aim_accent_age = -1.0
	_speed_lines.stop()
	_speed_lines.hide()
	_last_base_hp = -1
	if _base_damage_flash != null and _base_damage_flash.is_valid():
		_base_damage_flash.kill()
	hud.modulate = Color.WHITE
	_battle_view.position = Vector2.ZERO
	_breath_root.position = Vector2.ZERO
	var app := get_node_or_null("/root/App")
	_awaiting_post_battle_choice = false
	if app != null and app.current_run != null and app.current_run.choice_changed.is_connected(_on_post_battle_choice_changed):
		app.current_run.choice_changed.disconnect(_on_post_battle_choice_changed)
	if app != null and app.pending_battle != null:
		_run_mode = true
		_run_loadout = app.pending_battle
		app.pending_battle = null

	var loadout = null
	if _run_mode and _run_loadout != null:
		loadout = _run_loadout
	else:
		_run_mode = false
		var content = _get_content()
		if content == null:
			status.text = "内容层未加载"
			return
		var scenario: String = app.sandbox_scenario if app != null and app.sandbox_scenario != "" else SCENARIO_PATH
		loadout = BattleLoadoutScript.from_scenario(scenario, content)
		loadout.pacts.merge(_sandbox_pact_layers, true)
		for row in _sandbox_extra_cards:
			loadout.hand.append(row.duplicate(true))
			loadout.next_card_uid = maxi(loadout.next_card_uid, int(row.uid) + 1)

	if _tuning_panel != null:
		_tuning_panel.hide()
	_ability_panel.hide()
	_ability_debug.visible = not _run_mode
	_damage_base_button.visible = not _run_mode

	sim = BattleSimScript.new()
	_skill_projectiles.clear()
	_skill_projectiles.sim = sim
	_skill_melee.clear()
	_skill_melee.sim = sim
	_hand_snapshot.clear()
	_selected_item_uid = 0
	_pressed_hand_uid = 0
	_dragging_item = false
	if _battle_hand != null:
		_battle_hand.sync_rows([], 0)
	var ok: bool = sim.setup(loadout)
	_apply_skill_effect_options()
	_refresh_item_panel()

	if board != null:
		board.set_simulation(sim, not staged_start)

	clock.reset()
	clock.paused = false
	pause_button.text = "暂停"
	if _end_panel != null:
		_end_panel.visible = false

	if not ok:
		if not staged_start:
			_update_hud()
		status.text = "场景加载失败：" + _join_errors(sim.errors)
		return
	if staged_start:
		return

	_update_hud()
	_fade_noncombat_ui()
	var retained_hand := false
	if get_tree().has_meta("battle_hand_poses"):
		if _run_mode:
			_battle_hand.restore_poses(get_tree().get_meta("battle_hand_poses"))
			retained_hand = true
		get_tree().remove_meta("battle_hand_poses")
	_battle_hand.play_battle_settle(false)
	if not retained_hand:
		_battle_hand.play_left_entrance()


func _get_content():
	var app := get_node_or_null("/root/App")
	if app != null and app.content != null:
		return app.run_content() if _run_mode else app.content
	var db = ContentDBScript.new()
	db.load_all()
	return db


func _process(delta: float) -> void:
	if staged_start:
		return
	_update_battle_notice()
	_update_detail_motion(delta)
	if _battle_hand.is_entering():
		return
	if sim == null or sim.state == null or not sim.errors.is_empty() or not String(sim.state.result).is_empty() or clock.paused:
		return
	var steps: int = clock.advance(delta, sim)
	var finished: bool = not String(sim.state.result).is_empty()
	board.update_positions(1.0 if finished else clock.interpolation_weight(), steps > 0)
	if steps > 0:
		board.push_fx(sim.drain_fx())
		if sim.item_revision != _item_revision:
			_refresh_item_panel()
	_hud_elapsed += delta
	if finished or (steps > 0 and _hud_elapsed >= HUD_INTERVAL):
		_update_hud()


func _update_battle_notice() -> void:
	if _battle_notice == null or sim == null or sim.state == null:
		return
	if not sim.errors.is_empty():
		_battle_notice.text = "战斗加载失败：" + _join_errors(sim.errors)
		_battle_notice.disabled = true
		_battle_notice.show()
	elif clock.paused and str(sim.state.result).is_empty():
		_battle_notice.text = "已暂停"
		_battle_notice.disabled = false
		_battle_notice.show()
	else:
		_battle_notice.hide()


func _update_hud() -> void:
	_hud_elapsed = 0.0
	if sim == null or sim.state == null:
		return
	var state = sim.state
	if _inspected_unit_uid != 0 and _unit_detail_panel.active:
		_refresh_inspected_unit()
	if _last_base_hp >= 0 and state.base_hp < _last_base_hp:
		if _base_damage_flash != null and _base_damage_flash.is_valid():
			_base_damage_flash.kill()
		_base_damage_flash = ValueFlash.play(self, [hud], Color(1.0, 0.12, 0.08, 0.82), 2)
	_last_base_hp = state.base_hp
	_map_hud.set_hp(maxi(0, state.base_hp), state.base_max_hp)
	_map_hud.set_deck_count(sim.deck.size())
	var pact_values: Array = []
	for id in _get_content().pacts:
		pact_values.append(int(sim.effective_pact_stacks(id)))
	_map_hud.set_pacts(pact_values)
	hud.text = "大本营 %d/%d    时间 %.1fs    剩余怪物 %d    已击杀 %d" % [
		maxi(0, state.base_hp),
		state.base_max_hp,
		state.time,
		state.remaining_enemy_count(),
		state.enemies_killed,
	]

	if str(state.result) == "win":
		status.text = "战斗胜利"
	elif str(state.result) == "lose":
		status.text = "战斗失败"
	elif clock.paused:
		status.text = "已暂停"
	else:
		status.text = ""

	if state.boss_log.is_empty():
		boss_label.text = ""
		boss_label.hide()
	else:
		boss_label.show()
		var start: int = maxi(0, state.boss_log.size() - 2)
		boss_label.text = "Boss：" + _join_strings(state.boss_log.slice(start), "    ")
		boss_label.hide()

	_update_ability_panel()
	_update_combat_hand()
	_update_end_panel()


func _update_detail_motion(delta: float) -> void:
	var target := 1.0 if _unit_detail_panel.active or _selected_item_uid != 0 else 0.0
	_map_aim = lerpf(_map_aim, target, 1.0 - exp(-delta * 4.6 / float(_motion[&"map_time"])))
	if absf(_map_aim - target) < 0.001:
		_map_aim = target
	if _map_aim == 0.0 and target == 0.0:
		_aim_accent_age = -1.0
		if _speed_lines.visible:
			_speed_lines.stop()
			_speed_lines.hide()
	else:
		_aim_accent_age = maxf(0.0, _aim_accent_age) + delta
		var opacity := float(_motion[&"line_opacity"]) / 100.0
		if opacity > 0.0 and not _speed_lines.visible:
			_speed_lines.show()
			_speed_lines.play()
		_speed_lines.modulate.a = _map_aim * opacity
	_unit_detail_panel.set_reveal(_map_aim)

	var half_extent := (_battle_view.size / 2.0).max(Vector2.ONE)
	var zoom := lerpf(1.0, float(_motion[&"map_zoom"]) / 100.0, _map_aim)
	var pose := Motion.projection(_motion[&"map_tilt"] * _map_aim, _motion[&"map_yaw"] * _map_aim,
		zoom, _motion[&"map_lift"] * _map_aim, half_extent.y)
	if _aim_accent_age >= 0.0:
		var period := float(_motion[&"accent_time"])
		var phase := fposmod(_aim_accent_age, period) / period * TAU
		var strength := float(_motion[&"aim_shake"]) * lerpf(1.0, 0.5, smoothstep(0.0, period, _aim_accent_age))
		pose.shake = Vector2(sin(phase * 5.0), sin(phase * 4.0) * 0.55) * strength / half_extent
	var texture_size := _map_backdrop.texture.get_size()
	var coverage := maxf(_battle_view.size.x / texture_size.x, _battle_view.size.y / texture_size.y)
	_map_material.set_shader_parameter("display_size", _battle_view.size)
	_map_material.set_shader_parameter("cover_fraction", _battle_view.size / (texture_size * maxf(coverage, 0.001)))
	_map_material.set_shader_parameter("perspective_depth", pose.depth)
	_map_material.set_shader_parameter("projection_stretch", pose.stretch)
	_map_material.set_shader_parameter("lift_fraction", pose.lift)
	_map_material.set_shader_parameter("shake_fraction", pose.shake)
	board.set_perspective(pose)

func _fade_noncombat_ui() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	for control in _fade_controls:
		if control != null:
			control.modulate.a = 1.0
	if _deck_button != null:
		_deck_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_tween = create_tween().set_parallel(true)
	for control in _fade_controls:
		if control != null:
			_fade_tween.tween_property(control, "modulate:a", 0.06, 0.8).set_delay(0.3) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	if _board_pacts != null:
		_board_pacts.modulate.a = 1.0


func _battle_card_name(row) -> String:
	var id := StringName(row.get("card_id", "") if row is Dictionary else str(row))
	var definition = _get_content().cards.get(id)
	if definition == null:
		definition = sim.loadout.item_defs.get(id)
	return definition.name if definition != null else str(id)


func _show_deck() -> void:
	var names := PackedStringArray()
	var colors := PackedColorArray()
	var definitions: Array=[]
	for row in sim.deck:
		names.append(_battle_card_name(row))
		var id := StringName(row.get("card_id", "") if row is Dictionary else str(row))
		var def = sim.loadout.card_defs.get(id)
		definitions.append(def if def!=null else sim.loadout.item_defs.get(id))
		colors.append(CardInfo.name_color(def.quality_id) if def != null else Color.WHITE)
	Table.show_deck(self, names, colors,definitions,_get_content())


func _update_combat_hand() -> void:
	_board_pacts.text = Table.pact_text(_get_content(), sim.pacts, sim.effective_pact_stacks)
	_ap.text = "行动点 %d" % sim.action_points
	if _run_mode:
		var run = get_node("/root/App").current_run
		if run != null:
			_slots.text = "部署位 %d/%d" % [run.capacity_used(), run.state.deploy_slots]
	if _hand_snapshot == sim.hand:
		return
	_hand_snapshot = sim.hand.duplicate(true)
	_battle_hand.sync_rows(_hand_rows(), _selected_item_uid)
	var hand_ids: Array = []
	for row in sim.hand:
		hand_ids.append(str(row.get("card_id", "")))
	_hand_label.text = "手牌 %s    牌组 %d" % [_join_strings(hand_ids, " "), sim.deck.size()]


func _animate_combat_draw(button: Button, index: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_instance_valid(button):
		return
	button.modulate.a = 0.0
	var flight: Tween = _table.fly_card(button.text, str(button.get_meta("quality")), Table.PILE, button.get_global_rect().get_center(), index * 0.065)
	flight.finished.connect(func():
		if is_instance_valid(button):
			button.modulate.a = 1.0)


func _update_ability_panel() -> void:
	if sim == null or sim.ability_engine == null:
		return

	var hand_ids: Array = []
	for row in sim.hand:
		hand_ids.append(str(row["card_id"]))
	_hand_label.text = "手牌 %s    牌组 %d" % [_join_strings(hand_ids, " "), sim.deck.size()]

	var pact_labels: PackedStringArray = []
	for pact in ["A01", "A02", "A03", "A04", "A05", "A06", "A07", "A08"]:
		var permanent := int(sim.pacts.get(pact, 0))
		var temporary: int = sim.effective_pact_stacks(pact) - permanent
		var stacks := "%d+%d" % [permanent, temporary] if temporary > 0 else str(permanent)
		pact_labels.append("%s %s" % [pact, stacks])
	_pacts_label.text = "盟约  " + "   ".join(pact_labels)
	if sim.retinue.seals > 0 or sim.retinue.summoned_this_battle:
		_pacts_label.text += "   印章 %d" % sim.retinue.seals

	var entries: Array = []
	var log = sim.ability_engine.log
	var start: int = maxi(0, log.size() - 9)
	for index in range(start, log.size()):
		var record = log[index]
		entries.append("%5.1fs  %-3s %-14s %s" % [
			float(record["time"]),
			str(record["card"]),
			str(record["trigger"]),
			_actions_summary(record),
		])
	var text := _join_strings(entries, "\n")
	if _log_label.text != text:
		_log_label.text = text


func _update_end_panel() -> void:
	if _end_panel == null or sim == null or sim.state == null:
		return
	if _run_mode and str(sim.state.result)=="win":
		_end_panel.hide()
		_begin_victory()
		return
	if str(sim.state.result) == "":
		_end_panel.visible = false
		return

	_end_panel.visible = true
	if str(sim.state.result) == "win":
		_end_title.text = "胜利"
	else:
		_end_title.text = "失败"
	_end_detail.text = "用时 %.1f 秒    大本营 %d/%d    出怪 %d/%d" % [
		float(sim.state.time),
		maxi(0, int(sim.state.base_hp)),
		int(sim.state.base_max_hp),
		int(sim.state.director.spawned_count()),
		int(sim.state.director.total_count()),
	]


func _begin_victory() -> void:
	if _victory_started:return
	_victory_started=true
	_cancel_item()
	_hide_unit_details()
	clock.paused=false
	# Presentation finishes at normal speed even after aim slow motion or 3x play.
	clock.speed=1.0
	_victory_sequence=VictorySequence.new()
	_victory_sequence.board=board
	add_child(_victory_sequence)
	_victory_sequence.finished.connect(_on_victory_finished)


func _on_victory_finished() -> void:
	_victory_ready=true
	_on_settle()


func _enter_reward_page() -> void:
	if is_instance_valid(_reward_transition):return
	if is_instance_valid(_victory_sequence):_victory_sequence.hide()
	_reward_transition=VictoryRewardTransition.new()
	add_child(_reward_transition)
	_reward_transition.start_live(self)


func _actions_summary(record: Dictionary) -> String:
	var parts: Array = []
	for action in record.get("actions", []):
		if not action is Dictionary:
			continue
		if str(action.get("kind", "")) == "escalating_strike" and action.has("result"):
			var result: Dictionary = action.result
			var bonus := String.num(float(result.teamAttackBonus) * 100.0, 2).trim_suffix(".0")
			var energy := String.num(float(result.nextEnergy), 2).trim_suffix(".0")
			parts.append("全队加攻 %s%% · 下次 %s 技力" % [bonus, energy])
		elif str(action.get("kind", "")) == "add_seal_and_summon" and action.has("result"):
			var result: Dictionary = action.result
			parts.append("印章 %d · 召集 %d" % [result.seals, result.summoned] if result.summoned > 0 else "印章 %d" % result.seals)
		else:
			parts.append(str(action.get("kind", "")))
	return _join_strings(parts, ",")


func _on_round_start() -> void:
	if sim == null:
		return
	sim.simulate_round_start()
	_update_hud()


func _on_enter(card_id: String) -> void:
	if sim == null:
		return
	sim.simulate_enter_hand(StringName(card_id))
	_update_hud()


func _toggle_pause() -> void:
	clock.paused = not clock.paused
	pause_button.text = "继续" if clock.paused else "暂停"
	_update_hud()


func _cycle_speed() -> void:
	if _normal_speed < 1.5:
		_set_speed(2.0)
	elif _normal_speed < 2.5:
		_set_speed(3.0)
	else:
		_set_speed(1.0)


func _set_speed(value: float) -> void:
	_normal_speed = value
	_update_selection_speed()


func _damage_base() -> void:
	if sim == null or sim.state == null:
		return
	sim.state.base_hp -= 1
	sim.state.add_fx("debug_base", {})
	_update_hud()


func _on_settle() -> void:
	if sim == null or sim.state == null:
		return
	if str(sim.state.result) == "":
		return
	if _settlement_started or (_run_mode and str(sim.state.result)=="win" and not _victory_ready):
		return
	if not _run_mode:
		_return_menu()
		return

	var app := get_node_or_null("/root/App")
	if app == null or app.current_run == null:
		_return_menu()
		return

	var run = app.current_run
	_settlement_started=true
	if not run.choice_changed.is_connected(_on_post_battle_choice_changed):
		run.choice_changed.connect(_on_post_battle_choice_changed)
	var summary = run.apply_battle_report(sim.build_report())
	if not summary.get("ok", false):
		_settlement_started=false
		if is_instance_valid(_victory_sequence):_victory_sequence.queue_free()
		_end_panel.show()
		status.text = str(summary.get("reason", "结算失败"))
		return
	if summary.get("choice_pending", false):
		_awaiting_post_battle_choice = true
		status.text = "战后入手触发选牌，请先完成弹窗"
		return
	if run.choice_changed.is_connected(_on_post_battle_choice_changed):
		run.choice_changed.disconnect(_on_post_battle_choice_changed)
	if summary.get("lose", false) or summary.get("complete", false):
		get_tree().change_scene_to_file("res://ui/screens/summary/run_summary.tscn")
	elif summary.get("reward_pending", false):
		_enter_reward_page()
	else:
		get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")


func _on_post_battle_choice_changed() -> void:
	var app := get_node_or_null("/root/App")
	if not _awaiting_post_battle_choice or app == null or app.current_run == null or app.current_run.has_pending_choice():
		return
	_awaiting_post_battle_choice = false
	if app.current_run.choice_changed.is_connected(_on_post_battle_choice_changed):
		app.current_run.choice_changed.disconnect(_on_post_battle_choice_changed)
	call_deferred("_route_after_post_battle_choice")


func _route_after_post_battle_choice() -> void:
	var app := get_node_or_null("/root/App")
	if app == null or app.current_run == null:
		_return_menu()
		return
	var run = app.current_run
	if str(run.state.result) != "" or run.current_node().is_empty():
		get_tree().change_scene_to_file("res://ui/screens/summary/run_summary.tscn")
	elif run.state.pending_reward:
		_enter_reward_page()
	else:
		get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")


func _return_menu() -> void:
	get_tree().change_scene_to_file("res://app/main.tscn")


func _input(event: InputEvent) -> void:
	if _victory_started:
		if event is InputEventMouseButton or event is InputEventMouseMotion or event is InputEventKey:
			get_viewport().set_input_as_handled()
		return
	if _motion_panel != null and _motion_panel.handle_character_input(event): return
	if _effect_preview != null and _effect_preview.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4:
		if not _tuning_panel.visible:
			_motion_panel.visible = not _motion_panel.visible
		get_viewport().set_input_as_handled()
		return
	if _motion_panel.visible and event.is_action_pressed("ui_cancel"):
		_motion_panel.hide()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_motion_panel.hide()
		_toggle_tuning_panel()
		get_viewport().set_input_as_handled()
		return
	if _tuning_panel != null and _tuning_panel.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_close_tuning_panel()
			get_viewport().set_input_as_handled()
		return
	if (_unit_detail_panel.active or _selected_item_uid != 0) and (event.is_action_pressed("ui_cancel")
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT)):
		_cancel_inspection()
		get_viewport().set_input_as_handled()
		return
	if _unit_detail_panel.active and _selected_item_uid == 0 and event is InputEventMouseButton \
			and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# GUI dispatch may select a different unit/card later in this same frame.
		_hide_unit_details()

	if _pressed_hand_uid != 0:
		if event is InputEventMouseMotion and not _dragging_item:
			if _hand_press_origin.y - event.position.y >= 46.0:
				_dragging_item = true
				_begin_item_aim(_pressed_hand_uid)
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			var uid := _pressed_hand_uid
			_pressed_hand_uid = 0
			if _dragging_item:
				_dragging_item = false
				var local: Vector2 = board.get_global_transform_with_canvas().affine_inverse() * event.position
				if _selected_item_uid == 0 or not _cast_item_at(board.cell_at_pointer(local)):
					_cancel_item()
				get_viewport().set_input_as_handled()
				return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE:
			_toggle_pause()
		KEY_R:
			_restart()
		KEY_1:
			_set_speed(1.0)
		KEY_2:
			_set_speed(2.0)
		KEY_3:
			_set_speed(3.0)


func _join_errors(errors: Array) -> String:
	var text := ""
	for error in errors:
		text += str(error) + "；"
	return text


func _join_strings(parts: Array, separator: String) -> String:
	var text := ""
	for index in range(parts.size()):
		if index > 0:
			text += separator
		text += str(parts[index])
	return text
