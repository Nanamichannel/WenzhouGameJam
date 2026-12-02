extends Node

## 唯一的 Autoload：组装内容层、校验、调试覆盖层。
## M0 不创建本局/战斗；这些由后续模块接入。

const ContentDB = preload("res://content/content_db.gd")
const ContentValidator = preload("res://content/content_validator.gd")
const DebugOverlay = preload("res://ui/debug_overlay.gd")
const ChoiceOverlay = preload("res://ui/choice_overlay.gd")
const RunService = preload("res://domain/run/run_service.gd")
const ResponsiveUI = preload("res://ui/responsive_ui.gd")
const MenuPreferences = preload("res://ui/menu_preferences.gd")
const MapEntry = preload("res://ui/effects/map_entry_transition.gd")
const PickCampaign = preload("res://ui/effects/pick_to_campaign.gd")

const FONT_PATH := "res://ui/theme/fonts/NotoSansSC-VF.ttf"

var content
var report: Dictionary = {"errors": [], "warnings": []}
var overlay

## M4：跨场景保留的本局与待开战 loadout。
var current_run = null:
	set(value):
		if current_run == value:
			return
		if current_run != null:
			current_run.choice_changed.disconnect(_sync_choice)
		current_run = value
		if current_run != null:
			current_run.choice_changed.connect(_sync_choice)
		_sync_choice()
var pending_battle = null
var sandbox_scenario := ""
var _next_campaign_path := ""
var _choice_overlay: Window
var _trial_active := false
var _run_before_trial
var _responsive_ui
var map_entry: MapEntry
var pick_campaign_entry: CanvasLayer

func collect_into_campaign(source: Control,definitions: Array,buttons: Array) -> void:
	if is_instance_valid(pick_campaign_entry):return
	pick_campaign_entry=PickCampaign.new()
	add_child(pick_campaign_entry)
	pick_campaign_entry.start(source,definitions,buttons)

func enter_battle_map(source: Control) -> void:
	if is_instance_valid(map_entry): return
	map_entry=MapEntry.new()
	add_child(map_entry)
	map_entry.finished.connect(func(_success: bool):map_entry=null;_sync_choice())
	map_entry.start(self,source)


func open_initial_pick(campaign_path: String = "") -> void:
	_next_campaign_path = campaign_path
	get_tree().change_scene_to_file("res://ui/screens/initial_pick/initial_pick.tscn")


func draft_content():
	if _next_campaign_path.is_empty():
		return content
	return _load_campaign(_next_campaign_path)


func _load_campaign(path: String):
	var db := ContentDB.new()
	db.load_campaign(path)
	var validation := ContentValidator.new().validate(db)
	db.errors.assign(validation.errors)
	return db


func run_content():
	return current_run.content_db if current_run != null else content


func open_choice_trial() -> void:
	var db = _load_campaign("res://content/campaigns/choice_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("选牌门禁试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_card_to_hand(&"B01")
	var next := trial.add_card_to_deck(&"B09")
	trial.state.preferred_draw_uid = next
	trial.draw_to(trial.hand_occupancy() + 2)
	_open_preparation_trial(trial)


func open_wang_zheng_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b07_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("王诤技能试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_pact_stacks("A03", 19, null, "试验起始层数")
	trial.add_pact_stacks("A07", 100, null, "试验起始层数")
	trial.deploy(trial.add_card_to_hand(&"B07"), Vector2i(9, 7))
	trial.deploy(trial.add_card_to_hand(&"B06"), Vector2i(8, 7))
	_open_preparation_trial(trial)


func open_wang_shunie_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b08_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("王叔臬技能试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_pact_stacks("A07", 100, null, "试验起始层数")
	trial.deploy(trial.add_card_to_hand(&"B08"), Vector2i(8, 8))
	trial.deploy(trial.state.hand[0], Vector2i(6, 8))
	_open_preparation_trial(trial)


func open_shi_ji_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b03_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("史际技能试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_pact_stacks("A03", 19, null, "试验起始层数")
	trial.add_pact_stacks("A07", 150, null, "试验起始层数")
	trial.deploy(trial.add_card_to_hand(&"B03"), Vector2i(8, 8))
	trial.deploy(trial.add_card_to_hand(&"B18"), Vector2i(9, 8))
	_open_preparation_trial(trial)


func open_liaoyuan_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b11_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("燎原·王德技能试验加载失败：" + "\n".join(trial.errors))
		return
	trial.deploy(trial.add_card_to_hand(&"B11"), Vector2i(6, 8))
	trial.deploy(trial.state.hand[0], Vector2i(5, 8))
	_open_preparation_trial(trial)


func open_watchtower_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b02_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("王德小塔试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_pact_stacks("A07", 120, null, "试验起始层数")
	trial.deploy(trial.add_card_to_hand(&"B02"), Vector2i(9, 7))
	trial.deploy(trial.state.hand[0], Vector2i(8, 8))
	_open_preparation_trial(trial)


func open_retinue_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b05_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("王沛召集试验加载失败：" + "\n".join(trial.errors))
		return
	trial.state.wang_pei_seals = 19
	trial.deploy(trial.add_card_to_hand(&"B05"), Vector2i(9, 7))
	trial.deploy(trial.state.hand[0], Vector2i(7, 8))
	trial.add_card_to_deck(&"B05")
	trial.add_card_to_hand(&"B05")
	_open_preparation_trial(trial)


func open_final_cards_trial() -> void:
	var db = _load_campaign("res://content/campaigns/final_cards_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("血刃与商店双卡试验加载失败：" + "\n".join(trial.errors))
		return
	trial.deploy(trial.add_card_to_hand(&"B09"), Vector2i(9, 7))
	trial.deploy(trial.add_card_to_hand(&"B10"), Vector2i(6, 8))
	var guard_uid := trial.add_card_to_hand(&"B16")
	trial.card(guard_uid).hp = 50.0
	trial.deploy(guard_uid, Vector2i(7, 8))
	var merchant := trial.add_card_to_deck(&"B15")
	trial.state.preferred_draw_uid = merchant
	trial.draw_one()
	trial.add_card_to_hand(&"B16")
	_open_preparation_trial(trial)


func open_spawn_acceptance() -> void:
	var db = _load_campaign("res://content/campaigns/formal_preview.json")
	var trial := RunService.new()
	var offers := trial.setup_initial_pick(db, 31, 1.0)
	if offers.size() < 3 or not trial.confirm_initial_pick(offers.slice(0, 3)).ok:
		push_error("关卡出怪验收加载失败：" + "\n".join(trial.errors))
		return
	trial.state.metrics["acceptance"] = "spawn-table"
	_open_trial_scene(trial, "res://ui/screens/map/run_map.tscn")


func open_soul_tower_trial() -> void:
	var db = _load_campaign("res://content/campaigns/b01_trial.json")
	var trial := RunService.new()
	if not trial.setup_demo(db):
		push_error("杜槐换塔试验加载失败：" + "\n".join(trial.errors))
		return
	trial.add_pact_stacks("A07", 1900, null, "试验起始层数")
	trial.add_pact_stacks("A08", 200, null, "试验起始层数")
	trial.deploy(trial.add_card_to_hand(&"B01"), Vector2i(5, 5))
	trial.deploy(trial.add_card_to_hand(&"B25"), Vector2i(9, 8))
	trial.deploy(trial.add_card_to_hand(&"B32"), Vector2i(8, 8))
	_open_preparation_trial(trial)


func _open_preparation_trial(trial: RunService) -> void:
	_open_trial_scene(trial, "res://ui/screens/preparation/preparation_sandbox.tscn")


func _open_trial_scene(trial: RunService, scene_path: String) -> void:
	_run_before_trial = current_run
	_trial_active = true
	current_run = trial
	get_tree().change_scene_to_file(scene_path)


func restore_run_after_trial() -> void:
	if not _trial_active:
		return
	current_run = _run_before_trial
	_run_before_trial = null
	_trial_active = false


func _sync_choice() -> void:
	if _choice_overlay != null:
		if is_instance_valid(map_entry) and map_entry.blocks_choices:
			_choice_overlay.hide()
			return
		_choice_overlay.sync(current_run)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_apply_ui_scale()
	MenuPreferences.apply_saved(get_window())
	_responsive_ui = ResponsiveUI.new()
	_responsive_ui.name = "ResponsiveUI"
	add_child(_responsive_ui)
	_responsive_ui.install(get_tree())
	_apply_font()
	reload_content()
	_build_overlay()
	_choice_overlay = ChoiceOverlay.new()
	_choice_overlay.visible = false
	add_child(_choice_overlay)
	_sync_choice()


func _apply_ui_scale() -> void:
	get_window().content_scale_factor = 1.0


func _apply_font() -> void:
	var font: Font = null

	if ResourceLoader.exists(FONT_PATH):
		var resource = load(FONT_PATH)
		if resource is Font:
			font = resource

	if font == null:
		var absolute := ProjectSettings.globalize_path(FONT_PATH)
		if FileAccess.file_exists(absolute):
			var dynamic_font := FontFile.new()
			if dynamic_font.load_dynamic_font(absolute) == OK:
				font = dynamic_font

	if font == null:
		push_warning("未找到中文字体：%s，界面可能显示方框" % FONT_PATH)
		return

	ThemeDB.fallback_font = font
	ThemeDB.fallback_font_size = 16


func reload_content() -> void:
	content = ContentDB.new()
	content.load_campaign(ContentDB.MAIN_CAMPAIGN)
	report = ContentValidator.new().validate(content)

	if overlay != null:
		overlay.refresh(content, report)
	_log_report()


func _build_overlay() -> void:
	overlay = DebugOverlay.new()
	add_child(overlay)
	overlay.refresh(content, report)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if overlay == null:
		return
	match event.keycode:
		KEY_F1:
			overlay.toggle_visible()
			get_viewport().set_input_as_handled()
		KEY_F2:
			overlay.toggle_details()
			get_viewport().set_input_as_handled()
		KEY_F5:
			reload_content()
			get_viewport().set_input_as_handled()


func _log_report() -> void:
	if content == null:
		return
	var c: Dictionary = content.counts()
	print("[content] schema=%d cards=%d enemies=%d pacts=%d spawns=%d live_workbook=%s source=%s" % [
		content.schema_version,
		c.get("cards", 0),
		c.get("enemies", 0),
		c.get("pacts", 0),
		c.get("spawns", 0),
		content.live_workbook,
		content.source,
	])
	for error in report.get("errors", []):
		push_error(str(error))
	for warning in report.get("warnings", []):
		print("[warn] ", warning)
