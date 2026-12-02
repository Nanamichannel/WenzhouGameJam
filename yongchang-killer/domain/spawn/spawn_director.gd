class_name SpawnDirector
extends RefCounted

## 独立出怪模块：只按时间发请求、维护存活数、判断清空。
## 不创建节点、不算伤害、不读 UI。

signal spawn_requested(request)
signal all_spawned()
signal cleared()

const TIME_EPSILON := 1e-8

var _events: Array = []
var _index: int = 0
var _running: Array = []
var _now: float = 0.0
var _active_tokens: Dictionary = {}
var _active_count: int = 0
var _spawned_total: int = 0
var _started := false
var _enemy_cap := 0
var _next_token := 1
var _all_spawned_emitted := false
var _cleared_emitted := false
var _pending: Array = []


func setup(events: Array, enemy_cap: int = 0) -> void:
	_events = events.duplicate()
	_index = 0
	_running = []
	_now = 0.0
	_active_tokens = {}
	_active_count = 0
	_spawned_total = 0
	_started = false
	_enemy_cap = maxi(0, enemy_cap)
	_next_token = 1
	_all_spawned_emitted = false
	_cleared_emitted = false
	_pending = []


func start() -> void:
	_started = true
	if _events.is_empty():
		_emit_all_spawned()


func advance(delta: float) -> void:
	if not _started:
		return

	_now += delta

	while _index < _events.size() and float(_events[_index].time) <= _now + TIME_EPSILON:
		var event: SpawnEvent = _events[_index]
		_running.append({
			"event": event,
			"spawned": 0,
			"next_at": event.time,
		})
		_index += 1

	for run in _running:
		_pump(run)

	if _index >= _events.size() and _all_running_done():
		_emit_all_spawned()


func notify_enemy_finished(token: int) -> void:
	if not _active_tokens.has(token):
		return
	_active_tokens.erase(token)
	_active_count = maxi(0, _active_count - 1)
	if is_all_spawned() and _active_count == 0:
		_emit_cleared()


func is_all_spawned() -> bool:
	return _index >= _events.size() and _all_running_done()


func is_cleared() -> bool:
	return is_all_spawned() and _active_count == 0


func drain_requests() -> Array:
	var out := _pending.duplicate()
	_pending.clear()
	return out


func total_count() -> int:
	var total := 0
	for event in _events:
		total += int(event.count)
	return total


func spawned_count() -> int:
	return _spawned_total


func active_count() -> int:
	return _active_count


func preview() -> Array:
	var out: Array = []
	for event in _events:
		var row := {
			"time": event.time,
			"enemyId": str(event.enemy_id),
			"routeId": str(event.route_id),
			"count": event.count,
			"interval": event.interval,
			"row": event.row,
		}
		if event.uses_mutation_stats:
			row["mutationSlots"] = event.mutation_slots.duplicate()
		out.append(row)
	return out


func _pump(run: Dictionary) -> void:
	var event: SpawnEvent = run["event"]

	while int(run["spawned"]) < event.count:
		if _enemy_cap > 0 and _active_count >= _enemy_cap:
			break
		if _now + TIME_EPSILON < float(run["next_at"]):
			break

		var request := SpawnRequest.new(
			_next_token,
			event.enemy_id,
			event.route_id,
			str(event.enemy_id).begins_with("BOSS")
		)
		if event.uses_mutation_stats:
			request.stats = SpawnRequest.Stats.MUTATED if event.mutation_slots.has(int(run.spawned)) else SpawnRequest.Stats.BASE
		_next_token += 1

		run["spawned"] = int(run["spawned"]) + 1
		# Without a spawn cap, keep the authored timeline independent of tick rounding.
		var anchor := _now if _enemy_cap > 0 else float(run["next_at"])
		run["next_at"] = anchor + event.interval
		_spawned_total += 1
		_active_count += 1
		_active_tokens[request.token] = run
		_pending.append(request)
		spawn_requested.emit(request)


func _all_running_done() -> bool:
	for run in _running:
		var event: SpawnEvent = run["event"]
		if int(run["spawned"]) < event.count:
			return false
	return true


func _emit_all_spawned() -> void:
	if _all_spawned_emitted:
		return
	_all_spawned_emitted = true
	all_spawned.emit()


func _emit_cleared() -> void:
	if _cleared_emitted:
		return
	_cleared_emitted = true
	cleared.emit()
