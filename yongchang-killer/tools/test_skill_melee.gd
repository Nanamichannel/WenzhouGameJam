extends SceneTree

const DB = preload("res://content/content_db.gd")
const Loadout = preload("res://domain/battle/battle_loadout.gd")
const Sim = preload("res://domain/battle/battle_sim.gd")
const Config = preload("res://domain/battle/skill_melee.gd")

func _initialize() -> void:
	_go.call_deferred()

func _make(db, id: String):
	var loadout = Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":id,"cell":[5,8]}],
		"spawns":[{"battle":1,"time":0.0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0.0}],
		"enemyOverrides":{"WARRIOR":{"hp":9999}}},db)
	var sim = Sim.new()
	assert(sim.setup(loadout),str(sim.errors))
	sim.step(1.0/30.0)
	return sim

func _go() -> void:
	create_timer(40.0).timeout.connect(func(): quit(1))
	var db = DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	for id in ["B02","B03","B04","B06","B11","B13","B17","B19","B21","B22","B24","B27","B31"]:
		var sim = _make(db,id)
		var owner = sim.state.get_unit(1)
		var enemy = sim.state.get_unit(sim.state.enemy_uids()[0])
		enemy.pos = owner.pos+Vector2(28,0)
		var before: float = enemy.hp
		sim.drain_fx()
		sim._perform_attack(owner,enemy)
		assert(enemy.hp<before and sim._pending_skill_projectiles.is_empty(),id+" basic attack unchanged")
		assert(sim.drain_fx().any(func(event): return event.kind == "skill_melee" and event.get("ordinary",false)))
		owner.skill_until = sim.state.time+10
		if owner.skill_kind == &"enhanced":
			owner.energy = owner.energy_required
		if id == "B04":
			owner.blocking.append(enemy.uid)
		before = enemy.hp
		sim._perform_attack(owner,enemy)
		assert(enemy.hp==before and sim._pending_skill_projectiles.size()>0,id+" skill hit delayed to slash")
		var events: Array = sim.drain_fx().filter(func(event): return event.kind=="skill_melee")
		assert(events.size()>0 and events[0].asset==str(Config.ASSETS[StringName(id)]))
		sim.state.time += 0.31
		sim._resolve_skill_projectiles()
		assert(enemy.hp<before)
		print("PASS basic slash plus stronger skill/impact ",id)
	var sim = _make(db,"B08")
	var owner = sim.state.get_unit(1)
	sim.drain_fx()
	sim._start_active_skill(owner)
	assert(sim.drain_fx().any(func(event): return event.kind=="skill_melee" and event.asset=="slash_10"))
	print("PASS B08 global skill cross slash")
	root.get_node("App").pending_battle = sim.loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle = current_scene
	battle.set_process(false)
	var layer = battle._skill_melee
	assert(layer._clips.size()==16)
	for index in 16:
		var from := Vector2(40+(index%4)*145,90+(index/4)*110)
		layer.push({"asset":"slash_%02d"%(index+1),"origin":from,"destination":from+Vector2(40,0),"to":0,"time":battle.sim.state.time})
		layer._slashes[-1].age = 0.28
	layer.set_process(false)
	layer.queue_redraw()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/melee_battle_preview.png")
	var age: float = layer._slashes[0].age
	battle.clock.paused=true
	layer._process(0.1)
	assert(layer._slashes[0].age==age)
	battle.clock.paused=false
	battle.clock.speed=0.2
	layer._process(0.1)
	assert(is_equal_approx(layer._slashes[0].age,age+0.02))
	battle.clock.speed=1.0
	layer._process(2.0)
	assert(layer._slashes.is_empty())
	print("PASS 16 transparent clips; all bindings; delayed hit; pause/0.2 speed; cleanup")
	quit()
