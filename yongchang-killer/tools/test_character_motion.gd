extends SceneTree

const Art = preload("res://ui/actors/character_art.gd")
const Motion = preload("res://ui/actors/character_motion.gd")
const Actor = preload("res://ui/actors/character_actor.gd")
const ActorPanel = preload("res://ui/actors/character_motion_panel.gd")
const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Projectiles = preload("res://domain/battle/skill_projectiles.gd")
var failed := 0
var passed := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: passed += 1; print("PASS ",label)
	else: failed += 1; printerr("FAIL ",label)

func _go() -> void:
	create_timer(50).timeout.connect(func(): quit(1))
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	check(Art.ORDER == ["B04","B07","B08","B01","B05","B02","B06","B03"],"金卡素材按两行顺序准确对应")
	var all_art := true
	for id in db.cards:
		var texture: Texture2D = Art.texture(str(id))
		all_art = all_art and texture != null and texture.get_height()>20
	check(all_art and Art.BASE.size()==32,"全部 32 张人物卡都有对应人物立绘")
	check(Art.BASE.B26=="B07" and Art.BASE.B30=="B01" and Art.texture("B01",true)!=null,"破阵正确对应王诤，其他白卡及金卡投影正确复用")
	var blue_manifest=JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/characters/blue_manifest.json"))
	var blue_paths:={}
	var blue_correct:=true
	for index in Art.BLUE_ORDER.size():
		var id: String=Art.BLUE_ORDER[index]
		var texture: Texture2D=Art.texture(id)
		var body_texture: Texture2D=Art.character_layer(id,"body")
		var shadow_texture: Texture2D=Art.character_layer(id,"shadow")
		blue_correct=blue_correct and int(blue_manifest.sprites[id].number)==index+1 \
			and texture.resource_path.ends_with("blue_%s.png"%id) and not blue_paths.has(texture.resource_path) \
			and body_texture.get_size()==texture.get_size() and shadow_texture.get_size()==texture.get_size() \
			and texture.get_height()<200
		blue_paths[texture.resource_path]=true
	check(blue_correct and blue_paths.size()==15,"15张蓝卡按原图编号使用独立新立绘，身体和脚底阴影同锚点，不包含手写编号")
	check(Art.texture("B01_SOUL_TOWER")!=null and Art.texture("B02_TOWER")!=null,"塔魔与王德小塔保留独立场上立绘")
	var gold_layers := true
	for id in Art.ORDER:
		gold_layers = gold_layers and Art.gold_layer(id,"body")!=null and Art.gold_layer(id,"shadow")!=null
	check(gold_layers,"八张金卡的脚底阴影与身体分层，原图不变")
	var breathing := Motion.defaults("B02","attack",false)
	var low := Motion.idle(breathing,0.0)
	var high := Motion.idle(breathing,float(breathing.breath_period)*0.5)
	check(high.lift>3.0 and high.lift<5.0 and high.shadow_scale<low.shadow_scale and high.shadow_alpha<low.shadow_alpha,
		"呼吸起伏更明显，身体抬高时脚底阴影缩小变淡")
	var unchanged := true
	for index in range(9,33):
		var id := "B%02d" % index
		for event in Motion.EVENTS:
			var values := Motion.defaults(id,event,true)
			if id not in Motion.HIGH_IDS:
				unchanged = unchanged and (event=="attack" or not values.get("natural",false)) and values.breath>3.0 and values.preset!="aim_shot"
	check(unchanged,"蓝白地面普攻改为短促前探，其余动作和呼吸保留，高台独立发射")
	var stationary := true
	var matched_terrain:=true
	for id in db.cards:
		matched_terrain=matched_terrain and ((str(id) in Motion.HIGH_IDS)==(db.cards[id].deployment_terrain()==&"high"))
	check(matched_terrain,"13高台发射、19地面近战，与圈定立绘一致")
	for id in Motion.HIGH_IDS:
		for event in ["attack","empowered_attack","skill_attack","skill_start"]:
			var shot := Motion.defaults(id,event,false)
			var back_lean := Motion.sample(shot,shot.out,Vector2.RIGHT,200)
			var release := Motion.sample(shot,shot.out+shot.hold,Vector2.RIGHT,200)
			var settled := Motion.sample(shot,2.0,Vector2.RIGHT,200)
			stationary = stationary and back_lean.offset==Vector2.ZERO and release.offset==Vector2.ZERO \
				and back_lean.angle<0.0 and release.angle>0.0 and absf(back_lean.angle)<0.10 and settled.angle==0.0
	check(stationary,"全部高台普攻与技能脚底不位移，以后仰、前倾、回正连贯发射")
	var right_pose := Motion.sample(breathing,breathing.out,Vector2.RIGHT,200)
	var left_pose := Motion.sample(breathing,breathing.out,Vector2.LEFT,200)
	check(is_equal_approx(right_pose.angle,-left_pose.angle),"高台蓄势朝向跟随目标，不固定向右")
	var actor := Actor.new()
	root.add_child(actor)
	actor.configure("B04",true)
	actor.anchor = Vector2(200,200)
	actor.play("deploy",actor.anchor)
	check(Motion.sample(actor.options,0,Vector2.RIGHT,0).alpha==0,"部署在原地从透明开始")
	actor.advance(0.11)
	var halfway := Motion.sample(actor.options,actor.age,Vector2.RIGHT,0)
	check(halfway.alpha>0 and halfway.alpha<1 and halfway.offset==Vector2.ZERO,"部署淡入中立绘不缩放、不换位置")
	actor.age = 100
	actor.play("attack",actor.anchor+Vector2(250,0))
	actor.advance(float(actor.options.out))
	check(is_equal_approx(actor.body_point().x,200.0+float(actor.options.height)*0.16),"近战普攻只向前短促移动一小段，不长距离穿人")
	var body := Motion.sample(actor.options,actor.age,Vector2.RIGHT,250)
	var shadow := Motion.sample(actor.options,actor.age-float(actor.options.shadow_delay),Vector2.RIGHT,250)
	check(body.offset.x>shadow.offset.x,"金色投影落后于前冲本体")
	actor.advance(1.0)
	check(actor.motion_pose().offset.length()<0.001,"动作结束精确回部署锚点，保留连续呼吸")
	actor.play("attack",actor.anchor+Vector2(250,0))
	actor.advance(0.055)
	var interrupted: Dictionary=actor.motion_pose()
	var breath_time: float=actor._idle_age
	actor.play("reflect",actor.anchor+Vector2(-100,0))
	check(actor.motion_pose().offset.distance_to(interrupted.offset)<0.001 and actor._idle_age==breath_time,
		"插入反击时姿态连续过渡，呼吸不重新起拍")
	actor.configure("B05",false)
	actor.play("attack",actor.anchor+Vector2(250,0),0.28)
	actor.advance(0.28)
	check(actor.motion_pose().angle>0.0 and actor.motion_pose().offset==Vector2.ZERO,"发射时机对齐前倾释放姿态")
	var continuity:=true
	for id in Motion.HIGH_IDS:
		actor.configure(id,false)
		actor.play("attack",actor.anchor+Vector2(160,0),0.42,0.85)
		actor.advance(0.45)
		var previous_angle:float=actor.motion_pose().angle
		actor.play("skill_attack",actor.anchor+Vector2(-160,0),0.42,0.85)
		continuity=continuity and is_equal_approx(actor.motion_pose().angle,previous_angle)
		actor.advance(0.15)
		continuity=continuity and actor.motion_pose().offset==Vector2.ZERO and actor.options.out>=0.15 and actor.options.hold>=0.12
	check(continuity,"高台连续出手或切换方向时承接上个姿态，后仰和前倾不缩成抽动")
	var orbit: Dictionary = Motion.shared().options("B06","skill_start",true)
	var orbit_total: float = orbit.out+orbit.hold+orbit.back
	check(Motion.sample(orbit,orbit_total*0.4,Vector2.RIGHT,200).offset.length()>10
		and Motion.sample(orbit,orbit_total,Vector2.RIGHT,200).offset.length()<0.001,"环绕群攻走圆弧并回原点")
	var blink: Dictionary = Motion.shared().options("B08","skill_start",true)
	check(Motion.sample(blink,blink.out+0.02,Vector2.RIGHT,0).alpha<0.01
		and Motion.sample(blink,1.0,Vector2.RIGHT,0).alpha==1,"王叔臬全屏技能消失后归位")
	var recoil: Dictionary = Motion.shared().options("B03","reflect",true)
	var peak := Motion.sample(recoil,recoil.out,Vector2.RIGHT,0)
	check(peak.scale>1.10 and peak.scale<1.16 and peak.tint.g<0.65,"史际反击保留短暂放大红闪，减轻夸张程度")
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B01","cell":[9,7]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
		"enemyOverrides":{"WARRIOR":{"hp":99999}}},db)
	var sim := Sim.new()
	var ready := sim.setup(loadout)
	check(ready,"建立真实战斗动作场景")
	if not ready:
		printerr(sim.errors)
		quit(1)
		return
	sim.step(1.0/30.0)
	var unit = sim.state.get_unit(sim.state.ally_uids()[0])
	var target = sim.state.get_unit(sim.state.enemy_uids()[0])
	target.pos=unit.pos+Vector2(50,0)
	var anchor: Vector2 = unit.pos
	var hp: float = target.hp
	sim.drain_fx()
	sim._perform_attack(unit,target)
	var fx: Array = sim.drain_fx()
	check(fx.any(func(e):return e.kind=="actor_action" and e.event=="attack") and unit.pos==anchor and target.hp==hp
		and fx.any(func(e):return e.kind=="skill_projectile" and e.asset=="purple_orb" and e.size<0.5),
		"高台普攻发射专属小飞行物，部署位置不变，命中前不提前扣血")
	var launched: Dictionary=fx.filter(func(e):return e.kind=="skill_projectile")[0]
	sim.state.time+=float(launched.duration)
	sim._resolve_skill_projectiles()
	check(target.hp<hp,"高台普通飞行物抵达时结算伤害")
	var ordinary_assets := true
	for pair in [["B01","purple_orb"],["B05","portal"],["B07","frost"]]:
		unit.card_id=StringName(pair[0])
		ordinary_assets = ordinary_assets and str(Projectiles.asset(unit,false))==pair[1]
	unit.card_id=&"B20"
	check(ordinary_assets and Projectiles.ordinary_asset(unit)==&"cyan_arrow","金卡普攻按技能分配弹体，蓝白远程也有对应普通弹体")
	unit.card_id=&"B01"
	unit.target_uid=target.uid
	unit.attack_progress=1.0-0.30/sim.effective_interval(unit)
	sim.drain_fx()
	sim._attack(1.0/30.0)
	check(sim.drain_fx().any(func(e):return e.kind=="actor_action" and e.impact_in>0.20),"高台普攻提前蓄势，留出从容的后仰时间")
	unit.actor_attack_anticipated=false
	unit.attack_progress=1.0
	sim._pending_skill_projectiles.clear()
	sim._attack(1.0/30.0)
	var acquired: Array=sim.drain_fx()
	check(acquired.any(func(e):return e.kind=="actor_action" and e.impact_in>0.20)
		and not acquired.any(func(e):return e.kind=="skill_projectile"),"等待后首次发现目标也先蓄势，不直接射出再后仰")
	sim._start_active_skill(unit)
	check(sim.drain_fx().any(func(e):return e.kind=="actor_action" and e.event=="skill_start"),"真实技能开始触发人物动作")
	root.get_node("App").pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle=current_scene
	battle.set_process(false)
	check(battle.board.characters.actors.has(battle.sim.state.ally_uids()[0]),"进入战斗保持人物立绘，敌军使用独立人物节点")
	var shown: Actor=battle.board.characters.actors.values()[0]
	check(shown.age>1,"准备进入战斗的已有角色不重播部署淡入")
	battle.sim.step(1.0/30.0)
	var enemy=battle.sim.state.get_unit(battle.sim.state.enemy_uids()[0])
	var ally=battle.sim.state.get_unit(battle.sim.state.ally_uids()[0])
	ally.target_uid=enemy.uid;ally.attack_progress=0.70
	enemy.pos=ally.pos+Vector2(-70,0);enemy.previous_pos=enemy.pos
	shown.play("reflect",shown.anchor+Vector2(120,0));battle.board._sync_characters(0.07)
	check(shown._facing==-1.0,"真实棋盘在高优先级动作期间跟随当前左侧攻击目标转向")
	enemy.pos=ally.pos+Vector2(70,0);enemy.previous_pos=enemy.pos
	battle.board._sync_characters(0.07)
	check(shown._facing==1.0,"真实棋盘目标切到右侧时无需等下一次攻击事件")
	enemy.pos=ally.pos+Vector2(-70,0);enemy.previous_pos=enemy.pos
	battle.board._sync_characters(0.07)
	ally.target_uid=0
	battle.board._sync_characters(1.0);battle.board._sync_characters(0.08)
	check(shown._facing==shown.default_facing(),"真实棋盘没有攻击目标时回到默认朝向")
	shown.play("skill_start",shown.anchor+Vector2(120,0))
	var before: float=shown.age
	battle.clock.paused=true
	battle.board._process(0.1)
	check(shown.age==before,"人物动作遵守战斗暂停")
	battle.clock.paused=false
	battle.board._process(0.05)
	check(shown.age>before,"恢复战斗后动作继续")
	check(battle.board.ally_at_position(shown.body_point()-Vector2(0,20))==int(battle.sim.state.ally_uids()[0]),"移动中的立绘仍可点击查看角色")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var output:=ProjectSettings.globalize_path("res://../build/character_review")
		DirAccess.make_dir_recursive_absolute(output)
		root.get_texture().get_image().save_png(output.path_join("gold_in_battle.png"))
	battle._motion_panel.open_character_editor()
	await process_frame
	var panel: ActorPanel=battle._motion_panel._character_panel
	check(panel.visible and panel._ids.size()==41 and panel._fields.size()==19,"F4人物动作面板覆盖人物、敌军、行进摇摆与攻击翻转参数")
	panel._card.select(7)
	panel._event.select(3)
	panel._load_selection()
	check(panel._actor.card_id=="B08" and panel._actor.options.preset=="blink","面板选人物后播放同一套战斗动作")
	var saved_path: String=preload("res://infrastructure/runtime_paths.gd").reports_dir().path_join("character_motion_test_%d.json" % OS.get_process_id())
	panel.storage_path=saved_path
	var old_edits: Dictionary=Motion.shared().edits.duplicate(true)
	panel._fields.shadow_delay.value=0.08
	panel._fields.breath.value=2.1
	panel._fields.lean.value=3.0
	panel._save()
	Motion.shared().reload(saved_path)
	var reloaded: Dictionary=Motion.shared().options("B08","skill_start",true)
	check(is_equal_approx(reloaded.shadow_delay,0.08) and is_equal_approx(reloaded.breath,2.1) and is_equal_approx(reloaded.lean,3.0),
		"面板保存的呼吸、旋转与投影参数可重新加载")
	Motion.shared().edits=old_edits
	DirAccess.remove_absolute(ProjectSettings.globalize_path(saved_path))
	panel._event.select(1)
	panel._load_selection()
	panel._actor.advance(1.0)
	check(battle._motion_panel.handle_character_input(InputEventKey.new()) and battle._motion_panel._character_blocker.visible,
		"人物预览面板拦截场景快捷键并阻挡穿透点击")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var output:=ProjectSettings.globalize_path("res://../build/character_review")
		DirAccess.make_dir_recursive_absolute(output)
		root.get_texture().get_image().save_png(output.path_join("motion_panel.png"))
	panel.queue_free()
	actor.queue_free()
	print("RESULT: %d passed, %d failed" % [passed,failed])
	quit(1 if failed>0 else 0)
