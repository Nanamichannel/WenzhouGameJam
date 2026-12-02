extends SceneTree

const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const MotionPanel = preload("res://ui/screens/preparation/motion_panel.gd")
const Projectile = preload("res://domain/battle/skill_projectiles.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	_failed = _failed or not ok


func _run() -> void:
	create_timer(40).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920, 1080)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B01","cell":[9,7]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":99999}}}, db)
	root.get_node("App").pending_battle = loadout
	change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	battle.sim.step(1.0/30.0)
	battle.clock.paused = true
	var hotkey := InputEventKey.new()
	hotkey.keycode = KEY_F4
	hotkey.pressed = true
	root.push_input(hotkey, true)
	await process_frame
	var panel: MotionPanel = battle._motion_panel
	check(panel.visible and panel._controls.size() == 4, "战斗 F4 打开四个特效调节项")
	var original_motion: Dictionary = Motion.load_saved()
	check(battle._skill_projectiles.effect_scale == original_motion.projectile_scale / 100.0
		and battle._skill_melee.effect_scale == original_motion.melee_scale / 100.0, "战斗读入保存的大小")
	check(is_equal_approx(Projectile.duration(Vector2.ZERO, Vector2(150, 0)) * 1.8,
		Projectile.duration(Vector2.ZERO, Vector2(150, 0), 1.0)), "默认飞速为原来的1.8倍")
	panel._controls[&"projectile_scale"].value = 220
	panel._controls[&"projectile_speed"].value = 100
	panel._controls[&"melee_scale"].value = 200
	panel._controls[&"melee_speed"].value = 150
	check(is_equal_approx(battle._skill_projectiles.effect_scale, 2.2)
		and is_equal_approx(battle._skill_melee.effect_scale, 2.0), "F4 大小即时应用到两类特效")
	var sim: Sim = battle.sim
	var source = sim.state.get_unit(1)
	var target = sim.state.get_unit(sim.state.enemy_uids()[0])
	target.pos = source.pos + Vector2(150, 0)
	var hp: float = target.hp
	source.skill_until = sim.state.time + 10
	sim.drain_fx()
	sim._perform_attack(source, target)
	var shot: Dictionary = sim._pending_skill_projectiles[0]
	var original_duration: float = shot.at - sim.state.time
	battle.board.push_fx(sim.drain_fx())
	var layer = battle._skill_projectiles
	layer.set_process(false)
	battle.clock.paused = false
	layer._process(original_duration * 0.25)
	sim.state.time += original_duration * 0.25
	var age: float = layer._shots[0].age
	panel._controls[&"projectile_speed"].value = 200
	check(is_equal_approx(shot.at - sim.state.time, original_duration * 0.375)
		and layer._shots[0].age == age, "飞行途中改速同步缩短剩余命中时间且画面不跳位")
	layer._process(original_duration * 0.375 - 0.002)
	sim.state.time = float(shot.at) - 0.002
	sim._resolve_skill_projectiles()
	check(target.hp == hp and layer._shots[0].age < layer._shots[0].duration, "飞行抵达前不提前造成伤害")
	layer._process(0.004)
	sim.state.time = float(shot.at) + 0.002
	sim._resolve_skill_projectiles()
	check(target.hp < hp and layer._shots[0].age >= layer._shots[0].duration, "飞行画面抵达与伤害同步")
	var slash_layer = battle._skill_melee
	slash_layer.push({"asset":"slash_01","origin":source.pos,"destination":target.pos,"to":0,"time":sim.state.time})
	slash_layer.set_process(false)
	slash_layer._process(0.1)
	check(is_equal_approx(slash_layer._slashes[0].age, 0.15), "近战播放速度即时生效")
	var slash_age: float = slash_layer._slashes[0].age
	battle.clock.paused = true
	slash_layer._process(0.2)
	check(slash_layer._slashes[0].age == slash_age, "调速后仍遵守战斗暂停")
	var pending_melee := {"at":sim.state.time+0.20,"effect_kind":&"melee"}
	sim._pending_skill_projectiles.append(pending_melee)
	panel._controls[&"melee_speed"].value = 300
	check(is_equal_approx(pending_melee.at - sim.state.time, 0.10), "近战播放改速同步调整剩余命中时机")
	sim._pending_skill_projectiles.clear()
	var test_file := "res://build/skill_effect_settings_test.cfg"
	check(Motion.save(panel._values, test_file) == OK, "四项数值可以保存")
	var saved := Motion.load_saved(test_file)
	check(saved.projectile_scale == 220 and saved.projectile_speed == 200
		and saved.melee_scale == 200 and saved.melee_speed == 300, "保存后完整读回特效大小与速度")
	var old_config := ConfigFile.new()
	old_config.set_value("motion", "idle_exposure", 99.0)
	old_config.save(test_file)
	var migrated := Motion.load_saved(test_file)
	check(migrated.idle_exposure == 99 and migrated.projectile_scale == 180
		and migrated.projectile_speed == 180 and migrated.melee_scale == 160, "旧设置兼容，新增参数使用放大加速默认值")
	if DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/skill_fx_review"))
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://build/skill_fx_review/F4_battle.png")
	var paused: bool = battle.clock.paused
	panel._restore_defaults()
	check(battle.clock.paused == paused and panel._values.idle_exposure == original_motion.idle_exposure,
		"恢复特效默认值不改暂停状态及其他动效参数")
	root.push_input(hotkey, true)
	check(not panel.visible, "F4 再次按下关闭面板")
	battle._restart()
	battle.set_process(false)
	check(battle._skill_projectiles._shots.is_empty() and battle._skill_melee._slashes.is_empty()
		and battle.sim.skill_projectile_speed == 1.8, "重开清理特效并保留调节后的速度设置")
	var prep_panel := MotionPanel.new()
	prep_panel.set_meta("responsive_ui_scaled", true)
	prep_panel.position = Vector2(20,76)
	root.add_child(prep_panel)
	prep_panel.set_values(Motion.defaults())
	await process_frame
	await process_frame
	check(Motion.SKILL_EFFECT_KEYS.all(func(key): return prep_panel._controls.has(key)), "准备页F4与主菜单共用面板包含全部新增项")
	check(prep_panel.get_global_rect().end.y <= 1080, "增加设置后面板仍完整位于视口内")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://build/skill_fx_review/F4_full.png")
	prep_panel.queue_free()
	print("RESULT: ", "FAIL" if _failed else "PASS", " skill effect settings, live speed/impact sync, persistence and F4 layout")
	quit(1 if _failed else 0)
