extends SceneTree
const DB=preload("res://content/content_db.gd")
const Sim=preload("res://domain/battle/battle_sim.gd")
const Loadout=preload("res://domain/battle/battle_loadout.gd")
const Shots=preload("res://domain/battle/skill_projectiles.gd")
const Slashes=preload("res://domain/battle/skill_melee.gd")
var failed:=0
var ranged:=0
var melee:=0
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	if ok:print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func _go() -> void:
	create_timer(30).timeout.connect(func():quit(1))
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	for id in db.cards:
		var definition=db.cards[id]
		var high:bool=definition.deployment_terrain()==&"high"
		var visual_ranged:bool=str(id) in Shots.HIGH_ACTORS
		var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":str(id),"cell":[9,7] if high else [5,8]}],
			"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],"enemyOverrides":{"WARRIOR":{"hp":999999,"atk":0}}},db)
		var sim:=Sim.new();assert(sim.setup(loadout),str(sim.errors));sim.step(1.0/30.0)
		var unit=sim.state.get_unit(sim.state.ally_uids()[0]);var enemy=sim.state.get_unit(sim.state.enemy_uids()[0])
		enemy.pos=unit.pos+Vector2(36,0)
		unit.skill_until=0.0;unit.heal_uses_left=0;unit.energy=0.0;unit.energy_required=maxf(100.0,unit.energy_required)
		unit.first_attack_started=true
		sim._pending_skill_projectiles.clear();sim.drain_fx()
		var hp:float=enemy.hp
		sim._actor_attack(unit,enemy,0.30)
		var pre: Array=sim.drain_fx()
		unit.actor_attack_anticipated=true
		sim._perform_attack(unit,enemy)
		var events:Array=pre+sim.drain_fx()
		if visual_ranged:
			ranged+=1
			var shots:Array=events.filter(func(e):return e.kind=="skill_projectile")
			check(shots.size()==1 and shots[0].ordinary and shots[0].size<=0.60,"%s 普攻只有一发对应小型弹体"%id)
			if not Shots.GOLD_HIGH.has(id):check(enemy.hp<hp and sim._pending_skill_projectiles.is_empty(),"%s 新普通弹体不改原伤害结算"%id)
			else:
				check(enemy.hp==hp,"%s 原金卡飞行命中时机保留"%id)
				for shot in sim._pending_skill_projectiles:sim.state.time=maxf(sim.state.time,float(shot.at)+0.001)
				sim._resolve_skill_projectiles();check(enemy.hp<hp,"%s 金卡抵达后造成伤害"%id)
		else:
			melee+=1
			check(events.any(func(e):return e.kind=="skill_melee" and e.get("ordinary",false)) and enemy.hp<hp,
				"%s 普攻命中时出简化刀痕并保留伤害"%id)
	check(ranged==13 and melee==19,"覆盖全部13高台远程与19地面近战")
	print("RESULT ordinary: ranged=",ranged," melee=",melee," failures=",failed)
	quit(1 if failed else 0)
