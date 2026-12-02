extends SceneTree

const Art = preload("res://ui/actors/character_art.gd")
const Motion = preload("res://ui/actors/character_motion.gd")
const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Projectiles = preload("res://domain/battle/skill_projectiles.gd")
const OUTPUT := "res://../build/watchtower_review"
var passed := 0
var failed := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: passed+=1; print("PASS ",label)
	else: failed+=1; printerr("FAIL ",label)

func _shot(filename: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	var output := ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(output)
	root.get_texture().get_image().save_png(output.path_join(filename))

func _go() -> void:
	create_timer(35).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B02","cell":[9,8]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":99999,"atk":0}}},db)
	root.get_node("App").pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle=current_scene
	battle.set_process(false)
	battle.board.set_process(false)
	var sim=battle.sim
	sim.step(1.0/30.0)
	var owner=sim.state.get_unit(sim.state.ally_uids()[0])
	sim.drain_fx()
	sim._start_active_skill(owner)
	var events: Array=sim.drain_fx()
	battle.board.push_fx(events)
	var towers: Array=sim.state.ally_uids().filter(func(uid):return sim.state.get_unit(uid).def_id==&"B02_TOWER")
	check(towers.size()==2 and events.filter(func(e):return e.kind=="summon").size()==2,"王德真实施法创建两座独立小塔")
	var actor=battle.board.characters.actors[towers[0]]
	var other=battle.board.characters.actors[towers[1]]
	check(actor._last_event=="deploy" and other._last_event=="deploy" and actor.options.preset=="tower_arrive",
		"两座小塔自动播放落地成形，沿用原画序列")
	check(Art.tower_frame(0.0,true)==0 and Art.tower_frame(0.36,true)==Art.TOWER_SETTLED_FRAME,"落地播放到成形，避免把原素材消散帧当成持续立绘")
	actor.play("attack",actor.anchor+Vector2(100,0),0.2)
	check(actor._last_event=="deploy","落地序列不会被刚出现时的攻击预告截断")
	battle.board._process(0.25)
	await _shot("01_landing.png")
	battle.board._process(0.35)
	check(actor.age>=0.36 and actor.idle_pose().lift>0.0 and actor.idle_pose().lift<1.0,"小塔落地后接轻微呼吸，不突然腾挪")
	var settled := true
	for i in 100:
		var frame:=Art.tower_frame(float(i)*0.05,false)
		settled=settled and frame>=Art.TOWER_SETTLED_FRAME and frame<=Art.TOWER_IDLE_LAST_FRAME
	check(settled and Art.tower_frame(0.1,false)!=Art.tower_frame(0.6,false),"待机只循环稳定塔焰，避免重复下落")
	await _shot("02_idle.png")
	var before: float=actor.age
	var before_idle: float=actor._idle_age
	battle.clock.paused=true
	battle.board._process(0.4)
	check(actor.age==before and actor._idle_age==before_idle,"暂停同时冻结塔身、塔焰和呼吸")
	battle.clock.paused=false
	battle.clock.speed=2.0
	battle.board._process(0.05)
	check(is_equal_approx(actor.age-before,0.10),"小塔动作遵守战斗倍速")
	battle.clock.speed=1.0
	var tower=sim.state.get_unit(towers[0])
	var enemy=sim.state.get_unit(sim.state.enemy_uids()[0])
	enemy.pos=tower.pos+Vector2(65,0)
	enemy.previous_pos=enemy.pos
	tower.target_uid=enemy.uid
	tower.attack_progress=1.0
	tower.actor_attack_anticipated=false
	var hp: float=enemy.hp
	sim._attack(1.0/30.0)
	events=sim.drain_fx()
	check(events.any(func(e):return e.kind=="actor_action" and e.uid==tower.uid and e.impact_in>0.15)
		and not events.any(func(e):return e.kind=="skill_projectile"),"小塔首次瞄准先蓄势，再发射")
	battle.board.push_fx(events)
	var fixed: Vector2=actor.anchor
	battle.board._process(float(actor.options.out))
	var lean: Dictionary=actor.motion_pose()
	check(lean.offset==Vector2.ZERO and lean.angle<0.0 and lean.stretch.y<1.0,"小塔脚底固定，轻微后仰压缩蓄力")
	await _shot("03_windup.png")
	battle.board._process(float(actor.options.hold))
	var released: Dictionary=actor.motion_pose()
	check(released.offset==Vector2.ZERO and released.angle>0.0 and released.stretch.y>1.0 and actor.anchor==fixed,
		"小幅前倾回弹释放，单位坐标与锚点不变")
	sim.state.time+=0.18
	sim._attack(0.18)
	events=sim.drain_fx()
	var shots: Array=events.filter(func(e):return e.kind=="skill_projectile")
	check(shots.size()==1 and shots[0].asset=="violet_bolt" and shots[0].raised_origin and shots[0].size<0.3,
		"小塔发射紫色小弹体，从塔身高度出发")
	check(enemy.hp==hp and sim._pending_skill_projectiles.size()==1,"小塔飞行物命中前不提前生成伤害与减速区")
	battle.board.push_fx(events)
	var layer=battle._skill_projectiles
	layer.set_process(false)
	var shot: Dictionary=sim._pending_skill_projectiles[0]
	var flight: float=float(shot.at)-sim.state.time
	layer._process(flight*0.5)
	layer.set_process(false)
	check(layer._shots.size()==1 and layer._shots[0].source_lift>25.0,"真实战斗特效层收到小塔弹体，起点不贴地")
	await _shot("04_shot.png")
	sim.state.time=float(shot.at)+0.001
	sim._resolve_skill_projectiles()
	check(enemy.hp==hp-10.0 and sim.watchtowers.zone.get("center",Vector2.INF)==enemy.pos,
		"命中保持原有10点伤害及减速圆区逻辑")
	check(Projectiles.asset(tower,false)==&"violet_bolt" and Projectiles.asset(owner,false)==&"",
		"王德本体使用近战，小塔保留独立弹体")
	battle.board._process(0.5)
	check(actor.motion_pose().offset==Vector2.ZERO and absf(actor.motion_pose().angle)<0.0001,"攻击结束自然回正，塔焰连续播放")
	battle._motion_panel.open_character_editor()
	var panel=battle._motion_panel._character_panel
	panel._card.select(panel._ids.find("B02_TOWER"))
	panel._event.select(Motion.EVENTS.find("attack"))
	panel._load_selection()
	check(panel._actor.card_id=="B02_TOWER" and panel._actor.options.preset=="tower_shot","F4提供独立的王德召唤小塔预览入口")
	var old_edits: Dictionary=Motion.shared().edits.duplicate(true)
	var save_path: String=preload("res://infrastructure/runtime_paths.gd").reports_dir().path_join("watchtower_motion_%d.json"%OS.get_process_id())
	panel.storage_path=save_path
	panel._fields.lean.value=2.0
	panel._save()
	Motion.shared().reload(save_path)
	check(is_equal_approx(Motion.shared().options("B02_TOWER","attack",false).lean,2.0),"小塔参数单独保存，不覆盖王德本体")
	Motion.shared().edits=old_edits
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	panel.hide()
	sim.watchtowers.end_cast(sim,owner)
	battle.board._process(0.07)
	check(actor._fading and other._fading,"技能结束两座小塔同时收束退场")
	await _shot("05_retire.png")
	battle.board._process(0.2)
	check(not battle.board.characters.actors.has(towers[0]) and not battle.board.characters.actors.has(towers[1]),"退场完成清理两座小塔节点")
	print("RESULT: %d passed, %d failed"%[passed,failed])
	quit(1 if failed>0 else 0)
