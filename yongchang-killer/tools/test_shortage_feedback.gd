extends SceneTree

const Hud = preload("res://ui/map_hud.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var hud := Hud.new()
	root.add_child(hud)
	hud.set_breath(0, 3.4)
	hud.set_deploy(2, 2)
	hud.set_action_points(0, 8)
	await create_timer(0.1).timeout
	var merge: Control = hud.button(&"draw")
	var nodes := [hud._pictures[&"ap"], hud._pictures[&"deploy"], merge]
	var homes := {}
	for node in nodes:
		homes[node] = node.position
	hud._set_hover(merge, true)
	await create_timer(0.2).timeout
	for attempt in 3:
		hud.flash_resource_shortage("行动点不足，部署位不足")
		hud.flash_merge_rejected()
		await create_timer(0.11).timeout
		for node in nodes:
			assert(node.modulate.r > node.modulate.g + 0.2, "资源和按钮都显示红闪")
			assert(absf(node.rotation) > 0.001, "资源和按钮同时小幅震动")
			assert(node.position.is_equal_approx(homes[node]), "不改写地图跟随位置")
		if attempt == 1 and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://build/interaction_review/shortage_flash.png")
	# 最后一轮重复触发结束后，颜色、角度和层级恢复。
	await create_timer(0.65).timeout
	assert(hud._shortage_groups.is_empty())
	for node in nodes:
		assert(is_zero_approx(node.rotation))
		assert(node.modulate.g > 0.99 and node.position.is_equal_approx(homes[node]))
	hud._set_hover(merge, false)
	await create_timer(0.2).timeout
	assert(merge.modulate == Color.WHITE)
	print("PASS action, deployment and merge red flash + shake; hover cannot erase feedback; repeated triggers restore without drift")
	hud.queue_free()
	await process_frame
	quit()
