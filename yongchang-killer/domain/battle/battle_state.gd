class_name BattleState
extends RefCounted

## 单场聚合根。所有单场可变状态都在这里。

var time: float = 0.0
var tick: int = 0
var base_hp: int = 10
var base_max_hp: int = 10

var units: Dictionary = {}               # uid -> BattleUnit
var next_uid: int = 1
var result: StringName = &""             # "" / win / lose

var director: SpawnDirector
var map: Dictionary = {}
var routes: Dictionary = {}              # StringName -> BattleRoute
var rng := RandomNumberGenerator.new()

var fx: Array = []
var boss_log: Array = []
var damage_to_base: int = 0
var enemies_killed: int = 0
var damage_by_ally: Dictionary = {}      # uid -> float
var damage_taken_by_ally: Dictionary = {} # run_uid -> float
var team_attack_bonus: float = 0.0


func add_boss_log(text: String) -> void:
	boss_log.append("%.1fs %s" % [time, text])
	if boss_log.size() > 50:
		boss_log.pop_front()


func add_unit(unit: BattleUnit) -> void:
	unit.uid = next_uid
	next_uid += 1
	unit.previous_pos = unit.pos
	units[unit.uid] = unit


func get_unit(uid: int):
	return units.get(uid, null)


func heal_unit(unit: BattleUnit, amount: float) -> void:
	if not unit.alive or amount <= 0.0:
		return
	var recovery := minf(roundf(amount), unit.max_hp - unit.hp)
	if recovery > 0.0:
		unit.hp += recovery
		add_fx("heal", {"to": unit.uid, "amount": recovery, "pos": [unit.pos.x, unit.pos.y]})


func ally_uids() -> Array[int]:
	var out: Array[int] = []
	for uid in units.keys():
		if units[uid].is_ally():
			out.append(int(uid))
	out.sort()
	return out


func enemy_uids() -> Array[int]:
	var out: Array[int] = []
	for uid in units.keys():
		if units[uid].is_enemy():
			out.append(int(uid))
	out.sort()
	return out


func alive_enemy_count() -> int:
	var count := 0
	for uid in units.keys():
		var unit = units[uid]
		if unit.is_enemy() and unit.alive:
			count += 1
	return count


func remaining_enemy_count() -> int:
	if director == null:
		return alive_enemy_count()
	var unspawned := maxi(0, director.total_count() - director.spawned_count())
	return unspawned + alive_enemy_count()


func add_fx(kind: String, data: Dictionary = {}) -> void:
	var event := data.duplicate(true)
	event["kind"] = kind
	event["time"] = time
	fx.append(event)
	if fx.size() > 2000:
		fx.pop_front()
