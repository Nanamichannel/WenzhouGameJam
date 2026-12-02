extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")


static func prepare(run, report: Dictionary, allies: Dictionary) -> Dictionary:
	var actions = report.get("card_actions", [])
	var seals = report.get("wang_pei_seals", run.state.wang_pei_seals)
	if not actions is Array or not seals is int or seals < 0:
		return _fail("战斗卡牌操作或印章无效")
	var plan := {
		"ok": true, "copies": [], "post_copies": [], "summons": [], "seals": seals,
		"dead_discard": {}, "gold_gain": 0,
	}
	if actions.is_empty():
		return plan

	var occupied := {}
	for cell in run.state.field:
		var result: Dictionary = allies.get(run.state.field[cell], {})
		if bool(result.get("alive", true)):
			occupied[cell] = true
	var next_uid: int = run.state.next_uid
	var copies_by_uid := {}
	var moved := {}
	for action in actions:
		if not action is Dictionary or not action.get("uid") is int:
			return _fail("战斗卡牌操作缺少有效编号")
		var uid: int = action.uid
		match str(action.get("kind", "")):
			"copy_to_deck":
				var source = run.card(int(action.get("source_uid", 0)))
				if source == null or source.kind != &"character" or source.zone != &"field" or run.is_wang_pei_summon(source) or uid != next_uid:
					return _fail("战斗复制对应的原卡或编号无效")
				var deployment = action.get("deployment_override", {})
				if not Geometry.valid_deployment_override(deployment):
					return _fail("战斗复制的部署地形或阻挡数无效")
				copies_by_uid[uid] = {"source": source, "deployment": deployment}
				next_uid += 1
				plan.copies.append(action)
			"summon_card":
				var copy: Dictionary = copies_by_uid.get(uid, {})
				var card = copy.get("source", run.card(uid))
				if card == null or card.kind != &"character" or moved.has(uid) or not allies.has(uid):
					return _fail("召集对应的卡牌或战斗结果无效")
				if copy.is_empty() and card.zone not in [&"hand", &"deck"]:
					return _fail("只能召集手牌或牌组中的卡")
				var result: Dictionary = allies[uid]
				var cell := Vector2i(-1, -1)
				if bool(result.get("alive", false)):
					var coordinates = result.get("cell", [])
					if not coordinates is Array or coordinates.size() != 2:
						return _fail("存活召集单位缺少落点")
					cell = Vector2i(int(coordinates[0]), int(coordinates[1]))
					var deployment: Dictionary = copy.get("deployment", card.deployment_override)
					var terrain := Geometry.deployment_terrain(&"any", run.def_of(card).block, {}, deployment)
					if occupied.has(cell) or not Geometry.can_deploy(run.state.map, cell, terrain):
						return _fail("存活召集单位的落点无效或重复")
					occupied[cell] = true
				moved[uid] = true
				plan.summons.append({"uid": uid, "cell": cell, "result": result})
			"copy_on_destroyed":
				var source = run.card(int(action.get("source_uid", 0)))
				var dead_result: Dictionary = allies.get(int(action.source_uid), {})
				var destination := str(action.get("destination", "hand"))
				var base_scale = action.get("baseScale", 1.0)
				var gold_gain = action.get("goldGain", 0)
				var soul_exiled := bool(action.get("soul_exiled", false)) and bool(dead_result.get("soul_exiled", false)) \
					and not bool(action.get("discardDead", false))
				if source == null or source.kind != &"character" or source.zone != &"field" \
					or dead_result.is_empty() or (bool(dead_result.get("alive", true)) and not soul_exiled) \
					or uid != next_uid or destination not in ["hand", "deck"] \
					or not (base_scale is float or base_scale is int) or base_scale <= 0.0 \
					or not gold_gain is int or gold_gain < 0:
					return _fail("死亡复制对应的原卡、编号或去向无效")
				plan.post_copies.append({"action": action, "source": source})
				if bool(action.get("discardDead", false)):
					plan.dead_discard[source.uid] = true
				plan.gold_gain += int(gold_gain)
				next_uid += 1
			"gold_on_destroyed":
				var source_uid := int(action.get("source_uid", 0))
				var dead_result: Dictionary = allies.get(source_uid, {})
				var gold_gain = action.get("goldGain", 0)
				if run.card(source_uid) == null or dead_result.is_empty() \
					or bool(dead_result.get("alive", true)) \
					or not gold_gain is int or gold_gain < 0:
					return _fail("死亡出售的金币结算无效")
				plan.gold_gain += int(gold_gain)
			_:
				return _fail("未知的战斗卡牌操作")
	return plan


static func apply(run, plan: Dictionary) -> void:
	var state = run.state
	state.wang_pei_seals = plan.seals
	for action in plan.copies:
		var card = run._copy_card(run.card(action.source_uid), &"deck")
		card.price_override = int(action.get("price_override", -1))
		card.deployment_override = action.get("deployment_override", {}).duplicate()
		if card.def_id == &"B05":
			card.flags["wang_pei_battle_copy"] = true
			run._refresh_deployed_health(card, run.def_of(card))
		if bool(action.get("cannot_merge", false)):
			card.flags["cannot_merge"] = true
	if not plan.copies.is_empty():
		run._metric("cardsGained", plan.copies.size())
	for copy in plan.post_copies:
		var action: Dictionary = copy.action
		var source = copy.source
		var zone := StringName(str(action.get("destination", "hand")))
		if zone == &"hand" and run.hand_occupancy() >= state.hand_capacity:
			zone = &"deck"
		var card = run._copy_card(source, zone)
		card.price_override = int(action.get("priceOverride", source.price_override))
		card.base_scale *= float(action.get("baseScale", 1.0))
		if bool(action.get("protectionSummon", false)):
			card.flags["protection_summon"] = true
		if bool(action.get("cannotMerge", false)):
			card.flags["cannot_merge"] = true
		# Self-protection creates a main card, including reports from older battles.
		if card.def_id == &"B09" and not bool(action.get("protectionSummon", false)):
			card.flags.erase("cannot_merge")
		card.max_hp = run._card_base_hp(card, run.def_of(card))
		card.hp = card.max_hp
		run._metric("cardsGained", 1)
		if zone == &"hand":
			run._fire_card_trigger(&"enter_hand", card, "hand", state.hand.size() - 1)
	if int(plan.get("gold_gain", 0)) > 0:
		state.gold += int(plan.gold_gain)
		run._metric("goldEarned", int(plan.gold_gain))
	for summon in plan.summons:
		var card = run.card(summon.uid)
		state.hand.erase(card.uid)
		state.deck.erase(card.uid)
		if state.preferred_draw_uid == card.uid:
			state.preferred_draw_uid = 0
		card.flags.erase("frozen")
		card.flags.erase("free_deploy")
		var result: Dictionary = summon.result
		if bool(result.get("alive", false)):
			card.zone = &"field"
			card.cell = summon.cell
			card.deploy_order = state.next_deploy_order
			state.next_deploy_order += 1
			card.is_retinue = true
			card.hp = float(result.hp)
			card.max_hp = float(result.max_hp)
			state.field[card.cell] = card.uid
		else:
			run._return_destroyed_card_to_deck(card)


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
