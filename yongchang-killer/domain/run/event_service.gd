extends RefCounted

const Rewards = preload("res://domain/run/reward_service.gd")

var _candidate_node := -1
var _candidate_event := ""
var _candidates: Array = []


func targets(run, event_id: String) -> Array:
	var state = run.state
	var event: Dictionary = run.content_db.events.get(StringName(event_id), {})
	if _candidate_node != state.node_index or _candidate_event != event_id:
		_candidate_node = state.node_index
		_candidate_event = event_id
		_candidates = []
		match event_id:
			"EV_B":
				_candidates = Rewards.generate_candidates(run.content_db, run.current_quality_weights(), state.event_rng, int(event.get("offerCount", 3)))
			"EV_C":
				_roll_bridge_target(run)
			"EV_E":
				var choices: Array = run.content_db.items.keys()
				while not choices.is_empty() and _candidates.size() < int(event.get("offerCount", 3)):
					_candidates.append(str(choices.pop_at(state.event_rng.randi_range(0, choices.size() - 1))))
	match event_id:
		"EV_B", "EV_C", "EV_E":
			return _candidates.duplicate()
		"EV_F", "EV_G":
			return _purge_choices(run, event_id).keys()
		"EV_D", "EV_H":
			return _deck_targets(run, event_id)
		_:
			return []


func resolve(run, event_id: String, event: Dictionary, option: String, target) -> Dictionary:
	if option == "leave":
		return {"ok": true, "message": "不执行"}
	if event_id in ["EV_F", "EV_G"]:
		return _resolve_purge_event(run, event_id, event, option, target)
	var state = run.state
	var eligible := targets(run, event_id)
	match event_id:
		"EV_A":
			if option != "execute":
				return run._fail("请选择执行或离开")
			var payment := _pay_life(run, int(event.get("baseHpCost", 2)))
			if not payment.ok or payment.get("lose", false):
				return payment
			var gold := int(event.get("goldGain", 80))
			state.gold += gold
			run._metric("goldEarned", gold)
			return {"ok": true, "message": "获得 %d 金币" % gold}
		"EV_B", "EV_E":
			if option != "buy" or not eligible.has(str(target)):
				return run._fail("请选择一个有效候选")
			var price := int(event.get("goldCost", 0))
			if state.gold < price:
				return run._fail("金币不足")
			state.gold -= price
			run._metric("goldSpent", price)
			if event_id == "EV_B":
				run._acquire_bundle(StringName(str(target)), 3, &"deck")
				run._metric("cardsGained", 3)
			else:
				if run.can_receive_item():
					run.add_card_to_hand(StringName(str(target)))
				else:
					run.add_card_to_deck(StringName(str(target)))
				run._metric("cardsGained", 1)
			return {"ok": true, "message": "支付 %d 金币" % price}
		"EV_C":
			if eligible.is_empty():
				return run._fail("牌组没有可展示的人物")
			if option == "reroll":
				var payment := _pay_life(run, int(event.get("rerollHpCost", 1)))
				if not payment.ok or payment.get("lose", false):
					return payment
				_roll_bridge_target(run)
				return {"ok": true, "stay": true, "message": "已重选吊桥目标"}
			if option == "purge":
				_purge(run, eligible)
				return {"ok": true, "message": "剔除了一张人物卡"}
		"EV_D":
			if option != "copy" or not eligible.has(target):
				return run._fail("请选择牌组中的人物")
			var payment := _pay_life(run, int(event.get("baseHpCost", 2)))
			if not payment.ok or payment.get("lose", false):
				return payment
			var copies := int(event.get("copyCount", 3))
			var source = state.cards[target]
			for _index in range(copies):
				run._copy_card(source, &"deck")
			run._metric("cardsGained", copies)
			return {"ok": true, "message": "复制 %d 张 %s" % [copies, run.name_of(source)]}
		"EV_H":
			if option != "mark" or not eligible.has(target):
				return run._fail("请选择牌组中的一张卡")
			state.preferred_draw_uid = target
			return {"ok": true, "message": "已指定下一次抽牌"}
	return run._fail("无效事件选项")


func _deck_targets(run, event_id: String) -> Array:
	var eligible: Array = []
	for uid in run.state.deck:
		var card = run.state.cards[uid]
		if event_id != "EV_H" and card.kind != &"character":
			continue
		if event_id == "EV_G" and run.def_of(card).pacts.is_empty():
			continue
		eligible.append(uid)
	return eligible


func _roll_bridge_target(run) -> void:
	var choices := _deck_targets(run, "EV_C")
	_candidates = []
	if not choices.is_empty():
		_candidates.append(choices[run.state.event_rng.randi_range(0, choices.size() - 1)])


func _pay_life(run, cost: int) -> Dictionary:
	if run.state.base_hp < cost:
		return run._fail("大本营生命不足")
	run.state.base_hp -= cost
	run._metric("baseHpPaid", cost)
	return {"ok": true, "lose": run.state.base_hp <= 0, "message": "支付 %d 点大本营生命" % cost}


func _purge_choices(run, event_id: String) -> Dictionary:
	var eligible := _deck_targets(run, event_id)
	var one_stars := {}
	for uid in eligible:
		var card = run.state.cards[uid]
		if card.star == 1:
			if not one_stars.has(card.def_id):
				one_stars[card.def_id] = []
			one_stars[card.def_id].append(uid)

	var choices := {}
	for uid in eligible:
		var card = run.state.cards[uid]
		if card.star == 2:
			choices[uid] = [uid]
		elif card.star == 1:
			var matches: Array = one_stars[card.def_id]
			var materials := [uid]
			for match_uid in matches:
				if match_uid != uid:
					materials.append(match_uid)
				if materials.size() == 3:
					break
			choices[uid] = materials
	return choices


func purge_materials(run, event_id: String, target: int) -> Array:
	return _purge_choices(run, event_id).get(target, [])


func _resolve_purge_event(run, event_id: String, event: Dictionary, option: String, target) -> Dictionary:
	if option != "purge" or not target is int:
		return run._fail("请选择一张牌组人物卡")
	var materials := purge_materials(run, event_id, target)
	if materials.is_empty():
		return run._fail("请选择当前牌组中符合事件条件的人物卡")
	var definition = run.def_of(run.state.cards[target])
	if not run.purge_deck_cards(materials):
		return run._fail("牌组材料已变化，请重新选择")

	if event_id == "EV_F":
		var state = run.state
		state.base_hp = mini(state.base_max_hp, state.base_hp + int(event.get("heal", 3)))
		return {"ok": true, "message": "剔除 %d 张并恢复大本营生命" % materials.size()}
	var stacks: Dictionary = event.get("stacksByQuality", {})
	for pact in definition.pacts:
		run.add_pact_stacks(pact, int(stacks.get(str(definition.quality_id), 0)), null, "事件 G")
	return {"ok": true, "message": "剔除 %d 张并增加盟约层数" % materials.size()}


func _purge(run, group: Array) -> void:
	run.purge_deck_cards(group)
