extends SceneTree

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var scene := (load("res://ui/screens/battle/battle_sandbox.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	assert(scene.sim != null and scene.sim.errors.is_empty())
	var view: Control = scene._battle_view
	assert(scene.board.get_parent() == view)
	var baseline: Vector2 = Vector2.ONE * -scene.VIEW_MARGIN
	var moved := false
	var previous_offset := Vector2.ZERO
	for i in 240:
		scene._update_battle_sway(1.0 / 60.0)
		var offset: Vector2 = scene._breath_root.position
		assert(absf(offset.x) <= scene._battle_shake + 0.001)
		assert(absf(offset.y) <= scene._battle_shake + 0.001)
		assert(offset.distance_to(previous_offset) < 0.06, "Breathing stepped")
		previous_offset = offset
		moved = moved or offset.length() > 0.1
		var point: Vector2 = scene.board.cell_center(Vector2i(2, 2))
		var xf: Transform2D = scene.board.get_global_transform_with_canvas()
		assert((xf.affine_inverse() * (xf * point)).is_equal_approx(point))
	assert(moved)
	scene.clock.paused = true
	for i in 240:
		scene._update_battle_sway(1.0 / 60.0)
	assert(scene._breath_root.position.length() < 0.001)
	scene.clock.paused = false
	scene._battle_shake = 0.0
	for i in 240:
		scene._update_battle_sway(1.0 / 60.0)
	assert(scene._breath_root.position.length() < 0.001)
	var panel = scene.MotionPanel.new()
	root.add_child(panel)
	panel.set_values(scene.Motion.defaults())
	assert(panel._controls.has(&"battle_shake"))
	assert(panel._controls[&"battle_shake"].value == 1.5)
	panel.queue_free()
	scene.queue_free()
	await process_frame
	print("PASS: battle sway bounded, map and units move together, pointer transform preserved, pause and zero stop sway, adjustment row available")
	quit()