extends SceneTree

const Actor=preload("res://ui/actors/character_actor.gd")
const Enemy=preload("res://ui/actors/enemy_actor.gd")
const Art=preload("res://ui/actors/enemy_art.gd")
const Motion=preload("res://ui/actors/character_motion.gd")
const Flame=preload("res://ui/effects/character_flame.gd")
const DB=preload("res://content/content_db.gd")
const Sim=preload("res://domain/battle/battle_sim.gd")
const Loadout=preload("res://domain/battle/battle_loadout.gd")
var failed:=0
var checks:=0
const OUT="res://../build/enemy_portraits_review"

func _initialize()->void:_go.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failed+=1;printerr("FAIL ",label)
	else:print("PASS ",label)
func shot(name:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.get_texture().get_image().save_png(OUT.path_join(name))

func _go()->void:
	create_timer(55).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var canvas:=Control.new();canvas.set_meta("responsive_ui_scaled",true);canvas.size=Vector2(1920,1080);root.add_child(canvas);current_scene=canvas
	var bg:=ColorRect.new();bg.set_meta("responsive_ui_scaled",true);bg.size=canvas.size;bg.color=Color("#e6d2ad");canvas.add_child(bg)
	var actors:Array=[]
	for index in Art.IDS.size():
		var id:String=Art.IDS[index]
		var actor:=Enemy.new();canvas.add_child(actor);actor.configure(id,id not in Art.RANGED)
		actor.anchor=Vector2(220+(index%4)*480,320+(index/4 as int)*450)
		actor.age=100;actor.skill_active=index>=5;actor.flame_kind="red";actor.advance(0.4)
		actors.append(actor)
		check(actor._body!=null and actor._body.get_width()>60,id+" 真实透明立绘")
		check(actor.idle_pose().lift==0 and actor.idle_pose().scale==1.0,id+" 不上下悬浮")
		var angle:float=actor.motion_pose().angle;actor.advance(0.07)
		check(absf(actor.motion_pose().angle-angle)>0.0001,id+" 行进左右摇摆")
		actor.sync_locomotion({"motion_state":"aim"},0)
		actor.advance(0.3)
		check(is_zero_approx(actor.motion_pose().angle),id+" 站定停止摇摆")
		actor.play("attack",actor.anchor+Vector2(120,0),0.2)
		actor.advance(0.15)
		check(actor.motion_pose().offset.length()>0.1 if id not in Art.RANGED else actor.motion_pose().offset==Vector2.ZERO,
			id+" 共用近战／蓄势发射预设")
		actor.advance(1.0);actor.sync_locomotion({"motion_state":"walk"},0);actor.advance(0.2)
		check(actor._walk_weight>0.99,id+" 攻击后恢复摇摆")
		var label:=Label.new();label.set_meta("responsive_ui_scaled",true);label.text=Art.NAMES[index]+(" · 红色背焰" if index>=5 else "")
		label.position=actor.anchor+Vector2(-95,24);label.add_theme_color_override("font_color",Color("#543420"));canvas.add_child(label)
	check(actors[5].options.height>actors[0].options.height*1.4,"三Boss约为普通敌军1.5倍高")
	check(actors[4].options.sway_period<actors[0].options.sway_period and actors[4].options.sway_angle<actors[0].options.sway_angle,"刺客幅度更小、速度更快")
	check(actors[2].options.sway_period>actors[0].options.sway_period and actors[2].options.sway_angle>actors[0].options.sway_angle,"肉盾幅度更大、速度更慢")
	await shot("01_enemy_lineup.png")
	for index in Art.IDS.size():
		actors[index].sync_locomotion({"motion_state":"aim"},0);actors[index].advance(0.3)
		actors[index].play("attack",actors[index].anchor+Vector2(120,0),0.2);actors[index].advance(0.12)
	await shot("02_enemy_attack.png")
	for actor in actors:actor.hide()
	for index in 4:
		var a:=Actor.new();canvas.add_child(a);a.configure(["B26","B14","B04","B11"][index],true)
		a.anchor=Vector2(220+index*480,450);a.options.height=130;a.flame_kind=Flame.KINDS[index];a.flame_preview=true;a.advance(0.4)
		check(a._aura_weight>0.99 and Flame.shared().options(Flame.KINDS[index]).size>1.0,"四色背焰 "+Flame.KINDS[index])
	await shot("03_four_flames.png")
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	for id in ["ARCHER","SUPPORT"]:
		var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B03","cell":[5,8]}],
			"spawns":[{"battle":1,"time":0,"enemyId":id,"routeId":"R4","count":1,"interval":0}],
			"enemyOverrides":{id:{"hp":99999,"atk":0}}},db)
		var sim:=Sim.new();assert(sim.setup(loadout));sim.step(1.0/30.0)
		var enemy=sim.state.get_unit(sim.state.enemy_uids()[0]);var ally=sim.state.get_unit(sim.state.ally_uids()[0])
		enemy.route_distance=80.0;enemy.pos=enemy.route.position_at(80.0);ally.pos=enemy.pos+Vector2(0,70)
		ally.block_capacity=0;enemy.attack_progress=1.0
		sim._move_and_block(0.03)
		var start:Vector2=enemy.pos
		check(enemy.stopped and enemy.motion_state==&"aim",id+" 捕获目标站定")
		sim.drain_fx();sim._attack(0.03)
		var cues:Array=sim.drain_fx()
		check(cues.any(func(e):return e.kind=="actor_action" and e.uid==enemy.uid and e.impact_in>0),id+" 发出攻击前摇事件")
		check(enemy.pos==start and enemy.motion_state==&"attack",id+" 前摇不平移")
		check(cues.any(func(e):return e.kind=="skill_projectile" and e.get("impact_effect",true)==false),id+" 普攻弹体明确禁用我方受击效果")
		sim._attack(0.30)
		check(enemy.motion_state==&"recover" and enemy.attack_progress<1.0,id+" 发射后进入回正状态")
		sim._move_and_block(0.03);check(enemy.pos==start,id+" 回正期间不滑行")
		sim.state.time=enemy.attack_recovery_until+0.001;sim._move_and_block(0.1)
		check(enemy.motion_state==&"walk" and enemy.pos!=start,id+" 回正后继续行进")
	for id in ["WARRIOR","TANK","ASSASSIN"]:
		var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B03","cell":[5,8]}],
			"spawns":[{"battle":1,"time":0,"enemyId":id,"routeId":"R4","count":1,"interval":0}]},db)
		var sim:=Sim.new();assert(sim.setup(loadout));sim.step(1.0/30.0)
		var enemy=sim.state.get_unit(sim.state.enemy_uids()[0]);var ally=sim.state.get_unit(sim.state.ally_uids()[0])
		enemy.pos=ally.pos+Vector2(20,0);sim._link_block(ally,enemy);enemy.attack_progress=1.0
		sim._move_and_block(0.03)
		check(enemy.stopped and enemy.motion_state==&"blocked",id+" 被阻挡后停止行进")
		sim.drain_fx();sim._attack(0.03)
		check(enemy.motion_state==&"attack" and sim.drain_fx().any(func(e):return e.kind=="actor_action" and e.uid==enemy.uid),id+" 切换近战攻击状态")
		sim._perform_attack(enemy,ally)
		check(sim.drain_fx().all(func(e):return e.kind!="skill_melee"),id+" 普攻不在我方身上生成斩击特效")
		ally.alive=false;sim._move_and_block(0.1)
		check(enemy.motion_state==&"walk" and enemy.blocked_by==0,id+" 阻挡者消失后继续行进")
	# Real battle board: all eight new assets are used, effect anchors and freeze share actors.
	var spawns:Array=[]
	for id in Art.IDS:spawns.append({"battle":1,"time":0,"enemyId":id,"routeId":"R4","count":1,"interval":0})
	var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B03","cell":[5,8]}],"spawns":spawns},db)
	root.get_node("App").pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK);await scene_changed
	var battle=current_scene;battle.set_process(false);battle.board.set_process(false);battle.sim.step(1.0/30.0)
	battle.board._sync_characters(0.4)
	var uids:Array=battle.sim.state.enemy_uids()
	check(uids.size()==8 and uids.all(func(uid):return battle.board.characters.actors.has(uid)),"真实战斗显示八种敌军立绘")
	var ordinary=battle.sim.state.get_unit(uids[0]);var mutant=battle.sim.state.get_unit(uids[1]);mutant.mutated=true
	battle.board._sync_characters(0.4)
	check(not battle.board.characters.actors[ordinary.uid].skill_active and battle.board.characters.actors[mutant.uid]._aura_weight>0.99,"只有变异怪与Boss常驻红色背焰")
	check(uids.slice(5).all(func(uid):return battle.board.characters.actors[uid].skill_active),"三Boss常驻红色背焰")
	var shown=battle.board.characters.actors[ordinary.uid]
	check(shown.visual_center().distance_to(battle.board.effect_center(ordinary.uid,Vector2.ZERO))<0.01,"受击反馈跟随敌军身体中心")
	battle.clock.paused=true;var phase:float=shown._walk_phase;battle.board._process(0.5)
	check(shown._walk_phase==phase,"暂停冻结敌军摇摆")
	battle.clock.paused=false;battle.sim._apply_status(ordinary,"stun",1.0,0.0,0);battle.board._sync_characters(0.2)
	check(shown._walk_phase==phase,"眩晕冻结敌军动作")
	battle._motion_panel.open_character_editor();await process_frame
	var panel=battle._motion_panel._character_panel
	panel._card.select(34);panel._load_selection();panel._walk_preview.button_pressed=true;panel._actor.advance(0.2)
	check(panel._actor is Enemy and panel._actor.card_id=="ARCHER" and panel._actor._walk_weight>0.9,"F4敌军行进预览调用实际敌军节点")
	panel._flame_kind.select(3);panel._load_flame();panel._flame_preview.button_pressed=true;panel._actor.advance(0.4)
	check(panel._actor.flame_kind=="red" and panel._actor._aura_weight>0.99,"F4红色背焰预览可调用")
	await shot("04_f4_enemy_flame_panel.png")
	var settings:Dictionary=Flame.shared().edits.duplicate(true)
	var temp:="user://enemy_flame_test_%d.json"%OS.get_process_id()
	Flame.shared().edits.red={"size":1.45,"opacity":0.7,"speed":1.2}
	check(Flame.shared().save(temp)==OK,"背焰调节可以保存")
	Flame.shared().reload(temp);check(is_equal_approx(Flame.shared().options("red").size,1.45),"背焰配置可以重载")
	Flame.shared().edits=settings;DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
	print("RESULT enemy portraits: ",checks," checks, ",failed," failures")
	quit(1 if failed else 0)
