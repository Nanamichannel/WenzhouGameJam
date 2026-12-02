extends Node2D

const Art = preload("res://ui/actors/character_art.gd")
const Actor = preload("res://ui/actors/character_actor.gd")
const EnemyActor = preload("res://ui/actors/enemy_actor.gd")
var board: Control
var initial_immediate := false
var actors := {}
var _initialized := false

func _init() -> void:
	y_sort_enabled = true
	show_behind_parent = true

func sync(rows: Array, delta: float) -> void:
	var present := {}
	for row in rows:
		var id := str(row.id)
		if not Art.supported(id): continue
		var key: int = row.uid
		present[key] = true
		var resting: float = float(row.get("idle_facing",0.0))
		if not actors.has(key):
			var actor: Actor = EnemyActor.new() if Art.EnemyArt.supported(id) else Actor.new()
			actor.project_point = Callable(board,"project_art")
			actor.idle_facing = resting
			actor.configure(id,bool(row.melee))
			actor.anchor = row.position
			actors[key] = actor
			add_child(actor)
			if _initialized or not initial_immediate: actor.play("deploy",actor.anchor)
		var actor: Actor = actors[key]
		actor.idle_facing = resting
		actor.anchor = row.position
		actor.skill_active=bool(row.get("skill_active",false))
		actor.charged=bool(row.get("charged",false))
		actor.face_target=bool(row.get("face_target",true))
		if row.has("attack_target") and not row.get("disabled",false):
			actor.aim_at(row.attack_target,float(row.get("attack_in",-1.0)))
		elif not row.get("disabled",false):
			actor.clear_attack_target()
		if actor is EnemyActor: actor.sync_locomotion(row,delta)
		actor.advance(0.0 if row.get("disabled",false) else delta)
	for key in actors.keys():
		if present.has(key): continue
		var actor: Actor = actors[key]
		actor.fade_out()
		actor.advance(delta)
		if actor.expired():
			actors.erase(key)
			actor.queue_free()
	_initialized = true

func clear() -> void:
	for actor in actors.values(): actor.queue_free()
	actors.clear()
	_initialized = false

func handoff(next_board: Control, uid_map: Dictionary) -> void:
	board = next_board
	var retained := {}
	for uid in actors:
		var actor: Actor = actors[uid]
		if uid_map.has(uid):
			actor.project_point = Callable(board, "project_art")
			retained[uid_map[uid]] = actor
		else:
			actor.queue_free()
	actors = retained
	_initialized = false

func die(uid: int) -> void:
	if actors.has(uid): actors[uid].die()

func push(event: Dictionary) -> void:
	var uid := int(event.get("uid",0))
	if not actors.has(uid): return
	var actor: Actor = actors[uid]
	var target: Vector2 = event.get("target",Vector2.ZERO)
	actor.play(str(event.event),board.world_to_art(target) if event.has("target") else actor.anchor,
		float(event.get("impact_in",-1.0)),float(event.get("interval",1.0)))

func unit_at(point: Vector2) -> int:
	var keys := actors.keys()
	keys.reverse()
	for key in keys:
		if not actors[key]._fading and not actors[key]._dying and actors[key].hit_rect().has_point(point): return int(key)
	return 0
