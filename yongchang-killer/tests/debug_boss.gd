extends SceneTree

const ContentDB = preload("res://content/content_db.gd")
const BattleLoadout = preload("res://domain/battle/battle_loadout.gd")
const BattleSim = preload("res://domain/battle/battle_sim.gd")


func _initialize() -> void:
	var db = ContentDB.new()
	db.load_all()
	print("db.bosses=", db.bosses.keys())
	print("db.spawns battle4=", _battle4(db.spawns))

	var data := {
		"battle": 4,
		"baseHp": 10,
		"seed": 1,
		"statScale": 1.0,
		"allies": [{"cardId": "B25", "cell": [8, 9]}],
		"spawns": [
			{"battle": 4, "time": 0.0, "enemyId": "BOSS_A", "count": 1, "routeId": "R3", "interval": 0.0},
		],
	}
	var loadout = BattleLoadout.from_dict(data, db)
	print("loadout.boss_defs=", loadout.boss_defs.keys())
	print("loadout.spawn_rows=", loadout.spawn_rows)
	print("loadout.battle_index=", loadout.battle_index, " errors=", loadout.errors)

	var sim = BattleSim.new()
	var ok: bool = sim.setup(loadout)
	print("setup ok=", ok, " errors=", sim.errors)
	print("director total=", sim.state.director.total_count(), " spawned=", sim.state.director.spawned_count())
	print("units before=", sim.state.units.size())

	sim.step(1.0 / 30.0)
	print("after step units=", sim.state.units.size(), " spawned=", sim.state.director.spawned_count())
	for uid in sim.state.units:
		var unit = sim.state.units[uid]
		print("  uid=", uid, " def=", unit.def_id, " boss=", unit.is_boss, " hp=", unit.hp)
	quit()


func _battle4(spawns: Array) -> Array:
	var out: Array = []
	for row in spawns:
		if int(row.get("battle", 0)) == 4:
			out.append(row)
	return out
