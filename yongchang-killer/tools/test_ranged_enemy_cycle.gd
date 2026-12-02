extends SceneTree

const DB=preload("res://content/content_db.gd")
const Sim=preload("res://domain/battle/battle_sim.gd")
const Loadout=preload("res://domain/battle/battle_loadout.gd")
var failed:=0
var checks:=0
func _initialize()->void:
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	for id in ["ARCHER","SUPPORT","BOSS_A","BOSS_B","BOSS_C"]:
		for blocked in [false,true]:_cycle(db,id,blocked,0.05)
		_cycle(db,id,false,0.0)
	print("RESULT ranged cycle: ",checks," checks, ",failed," failures")
	quit(1 if failed else 0)
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failed+=1;printerr("FAIL ",label)
	else:print("PASS ",label)
func _cycle(db,id:String,blocked:bool,move_speed:float)->void:
	var carry=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":"B03","cell":[5,8]}],
		"spawns":[{"battle":1,"time":0,"enemyId":id,"routeId":"R4","count":1,"interval":0}]},db)
	var sim:=Sim.new()
	if not sim.setup(carry):check(false,id+" setup "+str(sim.errors));return
	sim.step(1.0/30.0)
	var enemy=sim.state.get_unit(sim.state.enemy_uids()[0]);var ally=sim.state.get_unit(sim.state.ally_uids()[0])
	enemy.route_distance=80;enemy.pos=enemy.route.position_at(80);enemy.previous_pos=enemy.pos
	ally.pos=enemy.pos+Vector2(0,20 if blocked else 70);ally.previous_pos=ally.pos
	ally.atk=0;ally.base_atk=0;ally.hp=999999;ally.max_hp=999999;ally.block_capacity=1 if blocked else 0
	enemy.boss_skills=[];enemy.move_speed=move_speed;enemy.base_interval=1.0;enemy.interval=1.0
	enemy.hp=99999;enemy.max_hp=99999;enemy.atk=10;enemy.base_atk=10
	enemy.attack_progress=1.0;enemy.actor_attack_anticipated=false;enemy.target_uid=0;enemy.attack_recovery_until=0
	enemy.attack_splash_damage=0;enemy.attack_damage_over_time={};enemy.poison_on_hit={}
	if blocked:sim._link_block(ally,enemy)
	sim.drain_fx()
	var fired:Array[float]=[];var states:={};var attacking_position:=Vector2.ZERO;var planted:=true;var hp:float=ally.hp
	var start:float=enemy.route_distance
	for index in 180:
		sim.step(1.0/30.0)
		states[enemy.motion_state]=true
		if ally.hp<hp:
			fired.append(sim.state.time);hp=ally.hp
		for cue in sim.drain_fx():
			if cue.kind=="actor_action" and cue.uid==enemy.uid and cue.event=="attack":attacking_position=enemy.pos
		if enemy.motion_state in [&"attack",&"recover"]:
			planted=planted and enemy.pos.distance_to(attacking_position)<0.001
	var label:="%s blocked=%s speed=%.2f"%[id,blocked,move_speed]
	check(fired.size()>=5,label+" 六秒内至少连续五次实际伤害")
	check(fired.size()>1 and fired[1]-fired[0]<1.5,label+" 第二发遵守攻速，不等待移动距离")
	check(states.has(&"attack") and states.has(&"recover") and planted,label+" 每次攻击与回正均站定")
	check(enemy.route_distance==start if blocked or move_speed==0 else enemy.route_distance>start,label+" 阻挡或零移速仍攻击，自由时继续移动")
	if not blocked:check(states.has(&"walk"),label+" 多轮循环包含继续行进")
	# Lose and reacquire the target without retaining a stale attack cue.
	ally.pos=enemy.pos+Vector2(1000,0);enemy.blocked_by=0;ally.blocking.clear()
	for i in 40:sim.step(1.0/30.0)
	check(enemy.target_uid==0 and not enemy.actor_attack_anticipated,label+" 目标离开后清除瞄准")
	ally.pos=enemy.pos+Vector2(0,70);hp=ally.hp
	for i in 60:sim.step(1.0/30.0)
	check(ally.hp<hp,label+" 目标重新进入后恢复攻击")
