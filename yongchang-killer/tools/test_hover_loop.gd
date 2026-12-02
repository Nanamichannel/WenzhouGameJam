extends SceneTree

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var scene := (load("res://scenes/主界面.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	scene._hold("intro", scene.INTRO_END)
	scene._state = scene.State.IDLE
	for button in scene._hover_for.keys():
		scene._on_btn_hover(button)
		var sprite: AnimatedSprite2D = scene._hover_for[button]
		scene._advance_hover(0.0)
		var entry_position := sprite.position
		for i in 30:
			scene._advance_hover(1.0 / 60.0)
		assert(not sprite.position.is_equal_approx(entry_position), "Authored entrance must move")
		for i in 90:
			scene._advance_hover(1.0 / 60.0)
		var settled := sprite.position
		var seen := {}
		var wraps := 0
		var previous := sprite.frame
		for i in 51 * 6:
			scene._advance_hover(1.0 / 60.0)
			assert(sprite.position.is_equal_approx(settled), "Loop placement moved")
			assert(sprite.frame >= 51 and sprite.frame <= 101, "Loop left complete texture cycle")
			if sprite.frame < previous:
				assert(previous >= 100 and sprite.frame <= 52, "Unexpected frame jump")
				wraps += 1
			seen[sprite.frame] = true
			previous = sprite.frame
		assert(seen.size() == 51 and wraps >= 5)
		scene._hide_hover()
	print("PASS: authored entrance moves; all three buttons loop full 51-frame cycle with stable position")
	scene.queue_free()
	await process_frame
	quit()