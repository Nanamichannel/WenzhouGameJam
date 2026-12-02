extends SceneTree

const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const Deal = preload("res://ui/card_deal.gd")

func _initialize() -> void:
	_go.call_deferred()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/" + path)

func _go() -> void:
	root.size = Vector2i(1920, 1080)
	var db = DB.new()
	db.load_all()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run = Run.new()
	assert(run.setup_demo(db))
	root.get_node("App").current_run = run
	run.state.pending_reward = true
	run.state.reward_rounds_remaining = 2
	run.state.reward_source_battle = 1
	run.state.reward_candidates = ["B25", "B12", "B04"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn") == OK)
	await scene_changed
	await create_timer(0.55).timeout
	await _shot("reward_dealing.png")
	await create_timer(2.0).timeout
	assert(current_scene._cards_box.get_child_count() == 3)
	for card in current_scene._cards_box.get_children():
		assert(not card.disabled and is_equal_approx(card.position.y, 336.0))
	await _shot("reward_dealt.png")
	var reward = current_scene
	var cards_before: int = run.state.cards.size()
	for id in ["B25", "B12", "B04"]:
		reward._card_buttons[id].pressed.emit()
		assert(not reward._confirm.disabled and reward._selected_id == id)
		assert(reward._selection_targets[id].has_node("SelectionEffect"))
		assert(run.state.cards.size() == cards_before and run.state.pending_reward, "Selecting must not claim")
		await create_timer(0.3).timeout
		await _shot("reward_selected_" + id + ".png")
	reward._confirm.pressed.emit()
	assert(run.state.reward_rounds_remaining == 1 and run.state.cards.size() >= cards_before + 3)
	assert(reward._confirm.disabled and reward._selected_id.is_empty())
	run.state.pending_reward = false
	for row in db.progression:
		row["shop"] = true
	run.state.shop_active = true
	run.state.gold = 9999
	run.ensure_shop()
	assert(change_scene_to_file("res://ui/screens/shop/shop_screen.tscn") == OK)
	await scene_changed
	await create_timer(2.5).timeout
	var shop = current_scene
	assert(shop._offer_buttons.size() == 6)
	await _shot("shop_dealt.png")
	var retained = shop._offer_buttons[1]
	shop._on_buy(0)
	assert(shop._offer_buttons[1] == retained, "Buying must not rebuild unchanged offers")
	await create_timer(0.6).timeout
	await _shot("shop_purchase_dealing.png")
	await create_timer(2.3).timeout
	shop._on_refresh()
	await create_timer(2.5).timeout
	assert(shop._offer_buttons[1] != retained)
	print("PASS: fast AE deal; centered rewards; white/blue/gold selection FX; explicit confirm; shop deals; retained offers; purchase; reroll")
	quit()
