extends SceneTree
const Actor=preload("res://ui/actors/character_actor.gd")
const Projectile=preload("res://ui/effects/skill_projectile_layer.gd")
const Melee=preload("res://ui/effects/skill_melee_layer.gd")
const Config=preload("res://domain/battle/skill_projectiles.gd")
var failed:=0
class Clock extends RefCounted:
	var paused:=false
	var speed:=1.0
class State extends RefCounted:
	var time:=0.0
	var result:=""
	var units:={}
	func get_unit(uid:int):return units.get(uid)
class Sim extends RefCounted:
	var state:=State.new()
class Board extends Control:
	var characters:={"actors":{}}
	var targets:Array=[]
	func _draw()->void:
		for point in targets:draw_circle(point,13.0,Color("#c0664c"))
	func world_to_art(v:Vector2)->Vector2:return v
	func project_art(v:Vector2)->Vector2:return v
	func project_world(v:Vector2)->Vector2:return v
	func display_position(unit)->Vector2:return unit.pos
	func effect_center(uid:int,art:Vector2)->Vector2:
		return characters.actors[uid].visual_center() if characters.actors.has(uid) else art
func _initialize() -> void:_go.call_deferred()
func check(ok:bool,label:String)->void:
	if ok:print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func shot(file:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var out:=ProjectSettings.globalize_path("res://../build/combat_visuals");DirAccess.make_dir_recursive_absolute(out)
	root.get_texture().get_image().save_png(out.path_join(file))
func _go()->void:
	create_timer(35).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var scene:=Control.new();scene.set_meta("responsive_ui_scaled",true);root.add_child(scene);current_scene=scene
	var bg:=ColorRect.new();bg.set_meta("responsive_ui_scaled",true);bg.color=Color("#eddfc7");bg.size=Vector2(1920,1080);scene.add_child(bg)
	var board:=Board.new();board.set_meta("responsive_ui_scaled",true);board.size=bg.size;scene.add_child(board)
	var sim:=Sim.new();var clock:=Clock.new()
	var projectile:=Projectile.new();projectile.board=board;projectile.sim=sim;projectile.clock=clock;scene.add_child(projectile);projectile.set_effect_options(1.6,1.0)
	var melee:=Melee.new();melee.board=board;melee.sim=sim;melee.clock=clock;scene.add_child(melee);melee.set_effect_options(1.4,1.0)
	var actors:Array=[]
	for index in 3:
		var actor:=Actor.new();board.add_child(actor);actor.configure(["B04","B14","B26"][index],index<2)
		actor.options.height=106;actor.anchor=Vector2(310+index*620,960);actor.skill_active=true;actor.advance(0.4);actors.append(actor)
		board.characters.actors[index+1]=actor
	check(actors.all(func(a):return a._aura_texture!=null),"品质火焰图集加载成功")
	check(actors[0]._quality_tint()!=actors[1]._quality_tint() and actors[1]._quality_tint()!=actors[2]._quality_tint(),"金蓝白品质使用不同火焰颜色")
	check(projectile._impact_texture!=null,"生成的火焰炸开图集已接入实际弹体层")
	for index in Config.TINTS.size():
		var asset:String=Config.TINTS.keys()[index]
		var origin:=Vector2(90+(index%3)*620,150+(index/3 as int)*180)
		var target:=origin+Vector2(350,0)
		board.targets.append(target);board.queue_redraw()
		sim.state.units[index+10]={"pos":target,"alive":true}
		projectile.push({"asset":asset,"origin":origin,"destination":target,"to":index+10,"from":1,"time":0.0,"duration":0.30,"speed":1.0,"ordinary":false})
		var label:=Label.new();label.set_meta("responsive_ui_scaled",true);label.text=asset;label.position=origin+Vector2(0,-60);label.add_theme_color_override("font_color",Color("#55391f"));scene.add_child(label)
	for index in 3:
		melee.push({"asset":["slash_01","slash_06","slash_12"][index],"origin":Vector2(150+index*620,680),"destination":Vector2(430+index*620,680),"to":0,"time":0.0,"ordinary":true})
	projectile._process(0.14);projectile.set_process(false);melee._process(0.08);melee.set_process(false)
	await shot("01_projectiles_slashes_auras.png")
	projectile._process(0.17);projectile.set_process(false)
	check(projectile._bursts.size()==9,"九种飞行物抵达后均生成火焰爆裂")
	clock.paused=true;var before:float=projectile._bursts[0].age;projectile._process(0.1);projectile.set_process(false)
	check(projectile._bursts[0].age==before,"暂停冻结爆裂动画")
	clock.paused=false;projectile._process(0.08);projectile.set_process(false)
	check(projectile._bursts.all(func(b):return projectile._burst_center(b).distance_to(projectile._point(b.at))<0.01),"命中焰与敌人圆形身体中心重合，不再固定向上偏16px")
	await shot("02_nine_flame_impacts.png")
	sim.state.units.clear();projectile._process(0.05);projectile.set_process(false)
	check(projectile._bursts.size()==9,"目标阵亡移除后仍完整播放命中火焰")
	actors[1].configure("B11",true)
	for actor in actors:
		actor.skill_active=false;actor.charged=true;actor.advance(0.25);actor.play("empowered_attack",actor.anchor+Vector2(100,0),0.3);actor.options.height=106;actor.advance(0.12)
	check(actors.all(func(a):return a._charge_weight>0.5 and a.motion_pose().scale>1.0),"强化攻击有独立蓄力环与更明显的后蓄姿态")
	check(actors.all(func(a):return a._aura_weight==0.0),"强化就绪及强化前摇不再显示持续火焰")
	await shot("03_empowered_charge.png")
	projectile._process(1.0);projectile.set_process(false);melee._process(1.0);melee.set_process(false)
	check(projectile._shots.is_empty() and projectile._bursts.is_empty() and melee._slashes.is_empty(),"弹体、爆裂、刀痕播放后全部清理")
	projectile.push({"asset":"cyan_arrow","origin":Vector2(100,100),"destination":Vector2(200,100),
		"from":1,"to":0,"time":sim.state.time,"duration":0.30,"speed":1.0,"ordinary":true,"impact_effect":false})
	check(projectile._shots.size()==1,"敌方普攻保留箭矢飞行")
	projectile._process(0.35);projectile.set_process(false)
	check(projectile._bursts.is_empty(),"敌方普攻抵达我方不生成受击爆焰")
	projectile._process(1.0);projectile.set_process(false)
	var db=preload("res://content/content_db.gd").new();db.load_campaign(db.MAIN_CAMPAIGN)
	var loadout=preload("res://domain/battle/battle_loadout.gd").from_dict({"battle":1,"baseHp":100,
		"allies":[{"cardId":"B01","cell":[9,7]},{"cardId":"B11","cell":[5,8]}],
		"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}]},db)
	root.get_node("App").pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle=current_scene;battle.set_process(false);battle.board.set_process(false)
	var units:Array=battle.sim.state.ally_uids()
	var persistent=battle.sim.state.get_unit(units[0]);var empowered=battle.sim.state.get_unit(units[1])
	persistent.skill_until=battle.sim.state.time+1.0
	empowered.energy=empowered.energy_required
	battle.board._process(0.3)
	var active_actor=battle.board.characters.actors[persistent.uid];var charge_actor=battle.board.characters.actors[empowered.uid]
	check(active_actor.skill_active and active_actor._aura_weight>0.9 and charge_actor.charged and charge_actor._charge_weight>0.9,"真实战斗技能状态驱动持续火焰与强化蓄力")
	check(not charge_actor.skill_active and charge_actor._aura_weight==0.0,"燎原王德储存强化次数不视为持续技能")
	var center:Vector2=active_actor.visual_center()
	check(center.distance_to(battle.board.effect_center(persistent.uid,Vector2.ZERO))<0.01,"背焰与命中反馈共用人物视觉中心")
	var effects=battle._skill_projectiles
	check(effects._target_center(persistent.uid,persistent.pos).distance_to(
		effects.get_global_transform_with_canvas().affine_inverse()*(battle.board.get_global_transform_with_canvas()*center))<0.01,"有立绘的受击对象使用身体中心，包含呼吸与当前动作")
	charge_actor.play("empowered_attack",charge_actor.anchor+Vector2(100,0),0.30)
	charge_actor.advance(float(charge_actor.options.out)*0.5)
	check(charge_actor.motion_pose().offset.x<0.0,"燎原王德强化攻击先后蓄、再向前出手")
	await shot("04_actual_skill_center.png")
	battle.clock.paused=true;var aura_time:float=active_actor._idle_age;battle.board._process(0.3)
	check(active_actor._idle_age==aura_time,"角色背焰在暂停时冻结")
	battle.clock.paused=false;persistent.skill_until=0.0;empowered.energy=0.0;battle.board._process(0.4)
	check(active_actor._aura_weight==0.0 and charge_actor._charge_weight==0.0,"技能结束或强化消耗后效果平顺消退")
	print("RESULT combat visuals: failures=",failed)
	quit(1 if failed else 0)
