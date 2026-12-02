extends SceneTree

const Run = preload("res://domain/run/run_service.gd")
var samples: Array[Dictionary] = []
var started := 0
var finished := 0
var entered := 0
var last_frame := 0
var phase := "idle"

func _initialize() -> void:
	_run.call_deferred()

func _sample() -> void:
	var now := Time.get_ticks_usec()
	if last_frame > 0:
		samples.append({"phase": phase, "ms": float(now-last_frame)/1000.0})
	last_frame = now

func _run() -> void:
	create_timer(60).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920,1080)
	var app := root.get_node("App")
	var run := Run.new()
	assert(run.setup_demo(app.content))
	app.current_run = run
	# Include an actual moving ally in addition to the live hand/HUD.
	run.deploy(run.state.hand[0], Vector2i(6,8))
	change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")
	await scene_changed
	var prep = current_scene
	process_frame.connect(_sample)
	phase = "preparation_warmup"
	if prep.hand_bar.is_entering(): await prep.hand_bar.entrance_finished
	await create_timer(0.2).timeout
	started = Time.get_ticks_usec()
	phase = "animation"
	prep._on_start_battle()
	var sequence = prep._battle_start_sequence
	sequence.finished.disconnect(prep._enter_battle)
	sequence.finished.connect(func():
		finished = Time.get_ticks_usec()
		phase = "handoff")
	sequence.finished.connect(prep._enter_battle)
	await scene_changed
	entered = Time.get_ticks_usec()
	var battle = current_scene
	phase = "first_ticks"
	while battle.sim.state.time <= 0.0: await process_frame
	var first_tick := Time.get_ticks_usec()
	await create_timer(0.75).timeout
	process_frame.disconnect(_sample)
	var stats := {}
	for row in samples:
		if not stats.has(row.phase): stats[row.phase] = []
		stats[row.phase].append(row.ms)
	for key in stats:
		var values: Array = stats[key]
		values.sort()
		stats[key] = {"frames": values.size(), "max_ms": values[-1],
			"p95_ms": values[mini(values.size()-1, int(values.size()*0.95))]}
	print("BATTLE_START_PROFILE ", JSON.stringify({"animation_ms": (finished-started)/1000.0,
		"handoff_ms": (entered-finished)/1000.0, "first_tick_ms": (first_tick-finished)/1000.0,
		"frames": stats}))
	current_scene.queue_free()
	await process_frame
	await process_frame
	quit()
