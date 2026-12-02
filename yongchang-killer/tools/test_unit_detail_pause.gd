extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var battle = load("res://ui/screens/battle/battle_sandbox.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)
	battle._pause_for_unit_details()
	assert(battle.clock.paused)
	battle._unit_detail_panel.hide()
	assert(not battle.clock.paused, "Hiding details must release their pause")
	battle.clock.paused = true
	battle._pause_for_unit_details()
	battle._hide_unit_details()
	assert(battle.clock.paused, "Manual pause must survive closing details")
	battle.clock.paused = false
	battle.hide()
	battle._pause_for_unit_details()
	assert(not battle.clock.paused, "Invisible details must not pause combat")
	battle.show()
	battle._hide_unit_details()
	for key in [KEY_ESCAPE, MOUSE_BUTTON_RIGHT]:
		battle._pause_for_unit_details()
		var event: InputEvent
		if key == KEY_ESCAPE:
			event = InputEventKey.new()
			event.keycode = KEY_ESCAPE
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = true
		battle._input(event)
		assert(not battle.clock.paused and not battle._unit_detail_panel.visible)
	battle._pause_for_unit_details()
	battle.hide()
	assert(not battle.clock.paused, "Hiding a parent must also release the pause")
	battle.queue_free()
	await process_frame
	print("PASS: detail hiding, hidden parent, manual pause, Escape and right-click")
	quit()
