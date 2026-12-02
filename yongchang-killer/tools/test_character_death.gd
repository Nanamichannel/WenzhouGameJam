extends SceneTree

const Actor = preload("res://ui/actors/character_actor.gd")
const Art = preload("res://ui/actors/character_art.gd")
const Death = preload("res://ui/actors/character_death_motion.gd")
const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const OUTPUT := "res://../build/character_death_integration"
var passed := 0
var failed := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: passed+=1; print("PASS ",label)
	else: failed+=1; printerr("FAIL ",label)

func _shot(file: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	var folder := ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(folder)
	root.get_texture().get_image().save_png(folder.path_join(file))

func _go() -> void:
	create_timer(35.0).timeout.connect(func():push_error("Death test timed out");quit(1))
	root.size=Vector2i(1920,1080)
	var all_people := true
	for id in Art.BASE:
		var actor := Actor.new()
		actor.configure(id,false)
		actor.play("attack",Vector2(120,0))
		actor.advance(0.04)
		var action := actor.motion_pose()
		var idle := actor.idle_pose()
		actor.die()
		all_people = all_people and actor._dying and actor._death_from==action and actor._death_idle==idle
		actor.advance(0.25)
		all_people = all_people and not actor.expired()
		actor.advance(1.0)
		all_people = all_people and actor.expired()
		actor.free()
	check(all_people,"全部32张人物卡承接当前动作及呼吸，完整播放B阵亡后结束")
	var tower := Actor.new()
	tower.configure("B02_TOWER",false)
	tower.die()
	tower.advance(0.21)
	check(not tower._dying and tower._fading and tower.expired(),"召唤小塔沿用原退场，不套用人物阵亡")
	tower.free()
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B07","cell":[9,7]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":99999,"atk":0}}},db)
	root.get_node("App").pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle=current_scene
	battle.set_process(false)
	battle.board.set_process(false)
	battle.sim.step(1.0/30.0)
	battle.sim.drain_fx()
	var unit=battle.sim.state.get_unit(battle.sim.state.ally_uids()[0])
	var uid: int=unit.uid
	var actor: Actor=battle.board.characters.actors[uid]
	actor.play("attack",actor.anchor+Vector2(120,0),0.46)
	actor.advance(0.16)
	var old_pose := actor.motion_pose().duplicate(true)
	var old_idle := actor.idle_pose().duplicate(true)
	var old_anchor := actor.anchor
	var old_age := actor.age
	await _shot("01_before_death.png")
	battle.sim._kill(unit)
	var events: Array=battle.sim.drain_fx()
	# A preceding attack cue must not erase the pose visible when this batch arrives.
	events.push_front({"kind":"actor_action","uid":uid,"event":"attack","target":unit.pos+Vector2(120,0),"impact_in":0.1})
	battle.board.push_fx(events)
	check(events.any(func(e):return e.kind=="ally_died") and actor._dying and not actor._fading,
		"真实阵亡事件启用B，人物不会被普通0.2秒淡出覆盖")
	check(actor._death_from==old_pose and actor._death_idle==old_idle and actor.age==old_age,
		"同批攻击提示不重置阵亡起始姿态，保持当时倾角与呼吸")
	check(not unit.alive and unit.hp==0.0,"阵亡视觉不延迟实际死亡和生命结算")
	check(battle.board.characters.unit_at(actor.body_point()-Vector2(0,20))==0,"消散中的人物立刻停止拦截点击")
	await _shot("02_death_start.png")
	battle.clock.paused=true
	battle.board._process(0.5)
	check(actor._death_age==0.0,"暂停时阵亡动画与阴影停在当前帧")
	battle.clock.paused=false
	battle.clock.speed=2.0
	battle.board._process(0.125)
	check(is_equal_approx(actor._death_age,0.25),"二倍速同步推进阵亡效果")
	actor.die()
	actor.fade_out()
	actor.play("reflect")
	check(actor._death_age==0.25 and actor.age==old_age and not actor._fading,"重复阵亡和晚到动作不会重播或打断消散")
	check(actor.anchor==old_anchor and battle.board.characters.actors.has(uid),"阵亡锚点保持原位，超过0.2秒仍保留完整动效")
	await _shot("03_slump.png")
	battle.clock.speed=1.0
	battle.board._process(0.25)
	var pose := Death.sample(Actor.DEATH_STYLE,actor._death_age)
	var gold := Death.sample(Actor.DEATH_STYLE,actor._death_age-Death.GOLD_DELAY)
	check(float(pose.body[7])>float(gold.body[7]) and float(pose.body[7])>0.0,"金色投影延迟消散，主体自上而下逐渐化开")
	await _shot("04_ink_dissolve.png")
	battle.board._process(0.50)
	check(battle.board.characters.actors.has(uid),"完整尾段仍保留墨片与金色投影")
	await _shot("05_last_flecks.png")
	battle.board._process(0.09)
	check(not battle.board.characters.actors.has(uid),"1.08秒后清理节点，无残留阴影和碎片")
	await _shot("06_finished.png")
	var layer=battle.board.characters
	layer.sync([{"uid":999,"id":"B27","melee":true,"position":Vector2(300,300)}],0.0)
	var retreat: Actor=layer.actors[999]
	layer.sync([],0.1)
	check(retreat._fading and not retreat._dying,"没有阵亡事件的撤回仍用原退场方式")
	layer.sync([],0.11)
	check(not layer.actors.has(999),"普通退场仍在0.2秒结束")
	print("RESULT: %d passed, %d failed"%[passed,failed])
	quit(1 if failed else 0)
