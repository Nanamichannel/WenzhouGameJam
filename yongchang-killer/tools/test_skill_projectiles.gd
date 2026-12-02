extends SceneTree

const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Config = preload("res://domain/battle/skill_projectiles.gd")
const Layer = preload("res://ui/effects/skill_projectile_layer.gd")

func _initialize() -> void:
	_go.call_deferred()

func _make(db, id: String):
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":id,"cell":[9,7]}],
		"spawns":[{"battle":1,"time":0.0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0.0}],
		"enemyOverrides":{"WARRIOR":{"hp":9999}}},db)
	var sim = Sim.new()
	assert(sim.setup(loadout), str(sim.errors))
	sim.step(1.0/30.0)
	return sim

func _go() -> void:
	create_timer(40.0).timeout.connect(func(): quit(1))
	var db = DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	for id in Config.HIGH_ACTORS:
		var sim = _make(db,id)
		var owner = sim.state.get_unit(1)
		var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
		enemy.pos = owner.pos+Vector2(100,0)
		var before: float = enemy.hp
		sim._perform_attack(owner,enemy)
		if Config.GOLD_HIGH.has(StringName(id)):
			assert(enemy.hp==before and not sim._pending_skill_projectiles.is_empty(),id+" gold high ordinary attacks use flight")
			var ordinary: Dictionary=sim._pending_skill_projectiles[0]
			sim.state.time=float(ordinary.at)+0.001
			sim._resolve_skill_projectiles()
		assert(enemy.hp < before and sim._pending_skill_projectiles.is_empty(), id+" ordinary attack resolves once")
		owner.skill_until = sim.state.time+10.0
		if owner.skill_kind == &"enhanced":
			owner.energy = owner.energy_required
		before = enemy.hp
		sim.drain_fx()
		sim._perform_attack(owner,enemy)
		assert(enemy.hp == before and sim._pending_skill_projectiles.size() > 0, id+" damage must wait for flight")
		var events: Array = sim.drain_fx().filter(func(event): return event.kind == "skill_projectile")
		assert(events.size() > 0 and events[0].asset == str(Config.ASSETS.get(StringName(id),Config.GOLD_HIGH.get(StringName(id),&""))))
		var shot: Dictionary = sim._pending_skill_projectiles[0]
		if id == "B32":
			assert(not sim.has_status(enemy,"stun"), "励锋眩晕在箭矢命中时施加")
		sim.state.time = float(shot.at)-0.001
		sim._resolve_skill_projectiles()
		assert(enemy.hp == before)
		sim.state.time = float(shot.at)+0.001
		sim._resolve_skill_projectiles()
		assert(enemy.hp < before and sim._pending_skill_projectiles.is_empty())
		if id == "B32":
			assert(sim.has_status(enemy,"stun"))
		print("PASS ordinary/skill/delayed impact ",id)
	var sim = _make(db,"B29")
	var healer = sim.state.get_unit(1)
	healer.hp = healer.max_hp*0.5
	healer.skill_until = sim.state.time+10
	healer.attack_progress = 1.0
	var hp: float = healer.hp
	sim._attack_as_healer(healer,0.0)
	assert(healer.hp == hp and sim._pending_skill_projectiles.size() == 1)
	var healing_shot: Dictionary = sim._pending_skill_projectiles[0]
	sim.state.time = float(healing_shot.at)+0.01
	sim._resolve_skill_projectiles()
	assert(healer.hp > hp)
	print("PASS healing waits for green projectile")
	root.get_node("App").pending_battle = sim.loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn") == OK)
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	var layer = battle._skill_projectiles
	layer.clear()
	var assets := ["red_lance","cyan_arrow","violet_bolt","purple_orb","green_star","orange_flame","fire","portal","frost"]
	for index in assets.size():
		var start := Vector2(100+(index%3)*180,100+(index/3)*140)
		layer.push({"asset":assets[index],"origin":start,"destination":start+Vector2(140,20),"to":0,"time":battle.sim.state.time,"duration":0.6})
		layer._advance(layer._shots[-1], 0.30, battle.board.world_to_art(start+Vector2(140,20)))
	layer.set_process(false)
	layer.queue_redraw()
	var first_age: float = layer._shots[0].age
	battle.clock.paused = true
	layer._process(0.1)
	assert(layer._shots[0].age == first_age)
	battle.clock.paused = false
	battle.clock.speed = 0.2
	layer._process(0.1)
	assert(is_equal_approx(layer._shots[0].age,first_age+0.02*layer.flight_speed))
	battle.clock.speed = 1.0
	layer.set_process(false)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/projectile_battle_preview.png")
	for shot in layer._shots:
		layer._advance(shot, maxf(0.0, 0.64-float(shot.age)), shot.last)
	layer.queue_redraw()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/projectile_fade_preview.png")
	layer._process(2.0)
	assert(layer._shots.is_empty())
	print("PASS 9 visuals; impact fade; cleanup; delayed healing; gold high ordinary shots; other ordinary attacks unchanged")
	quit()
