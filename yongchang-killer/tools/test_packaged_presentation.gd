extends SceneTree

const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func _run() -> void:
	create_timer(30.0).timeout.connect(func(): quit(1))
	var args := OS.get_cmdline_user_args()
	assert(args.size() == 1, "Expected source Godot motion config")
	var expected := ConfigFile.new()
	assert(expected.load(args[0]) == OK)
	print("PACKAGED CONFIG EXISTS: ", FileAccess.file_exists(Motion.PACKAGED_DEFAULTS))
	print("MOTION USER PATH: ", ProjectSettings.globalize_path(Motion.FILE))
	var loaded := Motion.load_saved()
	var matches := true
	for row in Motion.ROWS:
		matches = matches and is_equal_approx(float(loaded[row[0]]), float(expected.get_value("motion", row[0], row[2])))
	_check(matches, "全部 21 项透视、手牌、速度线和技能特效参数与 Godot 保存值一致")
	_check(is_equal_approx(loaded.map_tilt, 3.75) and is_equal_approx(loaded.map_yaw, -6.75)
		and is_equal_approx(loaded.map_lift, 86.0), "使用用户的透视角度和上移距离")
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var loadout = Loadout.from_dict({"battle": 1, "baseHp": 100,
		"allies": [{"cardId": "B01", "cell": [9, 7]}], "spawns": []}, db)
	root.get_node("App").pending_battle = loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn") == OK)
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	_check(is_equal_approx(battle._skill_projectiles.effect_scale, 2.0)
		and is_equal_approx(battle._skill_projectiles.flight_speed, 2.1)
		and is_equal_approx(battle._skill_melee.effect_scale, 2.0), "实际战斗特效读入 Godot 的大小和速度")
	var pose := Motion.projection(loaded.map_tilt, loaded.map_yaw, loaded.map_zoom / 100.0, loaded.map_lift, 540.0)
	var center := Vector2(960, 540)
	var point := Vector2(1500, 260)
	_check(pose.project(point, center, center).distance_to(point) > 1.0
		and pose.unproject(pose.project(point, center, center), center, center).distance_to(point) < 0.01,
		"用户透视参数的显示及落点反算保持一致")
	var saved_bytes := FileAccess.get_file_as_bytes(Motion.FILE) if FileAccess.file_exists(Motion.FILE) else PackedByteArray()
	var existed := FileAccess.file_exists(Motion.FILE)
	var override_config := ConfigFile.new()
	override_config.set_value("motion", "projectile_scale", 215.0)
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	var save_error := override_config.save(Motion.FILE)
	_check(save_error == OK, "本机动效配置可写入")
	if save_error != OK:
		printerr("CONFIG SAVE ERROR: ", error_string(save_error))
		quit(1)
		return
	var overridden := Motion.load_saved()
	_check(is_equal_approx(overridden.projectile_scale, 215.0) and is_equal_approx(overridden.map_yaw, -6.75),
		"包内参数作为基线，之后的本机修改优先且缺省项保留基线")
	if existed:
		var restored := FileAccess.open(Motion.FILE, FileAccess.WRITE)
		restored.store_buffer(saved_bytes)
		restored.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Motion.FILE))
	print("RESULT: ", "FAIL" if failed else "PASS", " packaged Godot presentation settings")
	quit(1 if failed else 0)
