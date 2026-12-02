extends SceneTree

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var hud := preload("res://ui/map_hud.gd").new()
	root.add_child(hud)
	hud.set_hp(10, 10)
	assert(not hud._flash_tweens.has(&"hp"))
	hud.set_hp(9, 10)
	var flash: Tween = hud._flash_tweens[&"hp"]
	flash.pause()
	flash.custom_step(0.1)
	assert(hud._pictures[&"hp"].modulate.g < 0.2)
	assert(hud._holder(&"hp_now").modulate.g < 0.2)
	flash.custom_step(0.58)
	assert(hud._pictures[&"hp"].modulate.is_equal_approx(Color.WHITE))
	hud.set_hp(8, 10)
	var previous: Tween = hud._flash_tweens[&"hp"]
	hud.set_hp(7, 10)
	assert(not previous.is_valid())
	hud.set_hp(9, 10)
	var same: Tween = hud._flash_tweens[&"hp"]
	hud.set_hp(9, 10)
	assert(same == hud._flash_tweens[&"hp"])
	var battle := (load("res://ui/screens/battle/battle_sandbox.tscn") as PackedScene).instantiate()
	root.add_child(battle)
	battle.set_process(false)
	assert(battle._base_damage_flash == null)
	battle.sim.state.base_hp -= 1
	battle._update_hud()
	assert(battle._base_damage_flash != null)
	battle._base_damage_flash.pause()
	battle._base_damage_flash.custom_step(0.1)
	assert(battle.hud.modulate.g < 0.2)
	battle._base_damage_flash.custom_step(0.58)
	assert(battle.hud.modulate.is_equal_approx(Color.WHITE))
	battle.queue_free()
	hud.queue_free()
	await process_frame
	print("PASS: HP loss flashes red twice and restores; initialization/healing/unchanged HP do not trigger; repeated damage restarts; battle connected")
	quit()