extends Control

signal animated_menu_load_finished

## 主菜单与战斗沙盒入口。

const ContentDB = preload("res://content/content_db.gd")
const MAIN_MENU := "res://scenes/主界面.tscn"
const MAIN_MENU_ART := "res://generated/背景.tscn"

var _loading_animated_menu := false


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		app.restore_run_after_trial()
	if not OS.get_cmdline_user_args().has("--trials") and not get_tree().get_meta("trial_menu", false):
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_load_animated_menu()
		return

	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var title := Label.new()
	title.text = "永昌堡"
	title.position = Vector2(660, 150)
	title.custom_minimum_size = Vector2(600, 82)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 58)
	title.add_theme_color_override("font_color", Color(0.9, 0.92, 0.96))
	add_child(title)

	var subtitle := Label.new()
	subtitle.text = "组建牌组，守住永昌堡"
	subtitle.position = Vector2(660, 238)
	subtitle.custom_minimum_size = Vector2(600, 40)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 23)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.66, 0.74))
	add_child(subtitle)

	var columns := HBoxContainer.new()
	columns.position = Vector2(660, 340)
	columns.add_theme_constant_override("separation", 32)
	add_child(columns)
	var play := VBoxContainer.new()
	play.add_theme_constant_override("separation", 16)
	columns.add_child(play)
	var has_run: bool = app != null and app.current_run != null and app.current_run.state.result == &""
	_button(play, "继续本局" if has_run else "开始新局", _open_run)
	_button(play, "退出", _quit)
	columns.position = Vector2(250, 300)
	var trials := GridContainer.new()
	trials.columns = 2
	trials.custom_minimum_size = Vector2(780, 0)
	trials.add_theme_constant_override("h_separation", 16)
	trials.add_theme_constant_override("v_separation", 16)
	columns.add_child(trials)

	_add_campaign_menu(play)
	_button(play, "M2 战斗沙盒", _open_battle)
	if app != null:
		_button(trials, "本轮验收 · 敌人变异", _open_battle.bind("res://content/demo/scenarios/mutation_01.json"), 252)
		_button(trials, "本轮验收 · 辅助", _open_battle.bind("res://content/demo/scenarios/support_01.json"), 252)
		_button(trials, "本轮验收 · 射手", _open_battle.bind("res://content/demo/scenarios/archer_01.json"), 252)
		_button(trials, "本轮验收 · 战士与肉盾", _open_battle.bind("res://content/demo/scenarios/enemy_skills_01.json"), 252)
		_button(trials, "本轮验收 · 关卡出怪", app.open_spawn_acceptance, 252)
		_button(trials, "本轮验收 · B09/B10/B15/B16", app.open_final_cards_trial, 252)
		_button(trials, "本轮验收 · B01换塔", app.open_soul_tower_trial, 252)
		_button(trials, "刺客试验", _open_battle.bind("res://content/demo/scenarios/assassin_01.json"), 252)
		_button(trials, "王名世技能试验", _open_battle.bind("res://content/demo/scenarios/b06_01.json"), 252)
		_button(trials, "王诤技能试验", app.open_wang_zheng_trial, 252)
		_button(trials, "王叔臬技能试验", app.open_wang_shunie_trial, 252)
		_button(trials, "史际技能试验", app.open_shi_ji_trial, 252)
		_button(trials, "燎原·王德技能试验", app.open_liaoyuan_trial, 252)
		_button(trials, "王德小塔试验", app.open_watchtower_trial, 252)
		_button(trials, "王沛召集试验", app.open_retinue_trial, 252)
		_button(trials, "选牌门禁试验", app.open_choice_trial, 252)



func wait_for_animated_menu() -> Node:
	if _loading_animated_menu:
		await animated_menu_load_finished
	return get_node_or_null("主界面")


func _load_animated_menu() -> void:
	if ResourceLoader.has_cached(MAIN_MENU):
		var cached := load(MAIN_MENU) as PackedScene
		if cached != null:
			add_child(cached.instantiate())
			return

	var message := Label.new()
	message.text = "正在加载主菜单…"
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.add_theme_font_size_override("font_size", 26)
	add_child(message)
	message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 单独预载带全部序列帧的场景，避免父场景和它的子资源并行递归加载。
	var err := ResourceLoader.load_threaded_request(MAIN_MENU_ART, "PackedScene", true)
	if err != OK:
		message.text = "主菜单加载失败"
		push_error("无法加载主菜单：%s" % error_string(err))
		return

	_loading_animated_menu = true
	while ResourceLoader.load_threaded_get_status(MAIN_MENU_ART) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var art := ResourceLoader.load_threaded_get(MAIN_MENU_ART) as PackedScene
	var menu := load(MAIN_MENU) as PackedScene if art != null else null
	if menu == null:
		message.text = "主菜单加载失败"
	else:
		remove_child(message)
		message.queue_free()
		add_child(menu.instantiate())
	_loading_animated_menu = false
	animated_menu_load_finished.emit()


func _button(parent: Control, text: String, callback: Callable, width: float = 480.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, 64)
	button.add_theme_font_size_override("font_size", 20 if width < 400.0 else 24)
	if text.begins_with("本轮验收"):
		button.add_theme_color_override("font_color", Color(1.0, 0.82, 0.38))
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _add_campaign_menu(parent: Control) -> void:
	var choices := ContentDB.list_campaigns()
	if choices.is_empty():
		return
	if choices.size() == 1:
		_button(parent, choices[0].title, _open_campaign.bind(choices[0].path))
		return
	var menu := MenuButton.new()
	menu.text = "选择关卡配置"
	menu.custom_minimum_size = Vector2(480, 64)
	menu.add_theme_font_size_override("font_size", 24)
	parent.add_child(menu)
	var popup := menu.get_popup()
	for index in range(choices.size()):
		popup.add_item(choices[index].title, index)
	popup.id_pressed.connect(func(index: int) -> void: _open_campaign(choices[index].path))


func _open_campaign(path: String) -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		app.open_initial_pick(path)


func _open_run() -> void:
	var app := get_node_or_null("/root/App")
	if app != null and app.current_run != null and app.current_run.state.result == &"":
		get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")
	elif app != null:
		app.open_initial_pick()


func _open_battle(scenario := "") -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		app.sandbox_scenario = scenario
	get_tree().change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")


func _quit() -> void:
	get_tree().quit()
