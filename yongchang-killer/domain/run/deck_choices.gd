extends RefCounted

var _queued: Array[Dictionary] = []
var _next_id := 1
var _request: Dictionary = {}


func enqueue(run, action: Dictionary, source: String) -> void:
	_queued.append({"action": action, "source": source})
	_open_next(run)


func view() -> Dictionary:
	return _request.duplicate(true)


func pending() -> bool:
	return not _request.is_empty()


func resolve(run, request_id: int, uid: int) -> Dictionary:
	if _request.is_empty() or request_id != int(_request.id):
		return {"ok": false, "reason": "选择已处理或不存在"}
	var card = run.card(uid)
	if card == null or card.kind != &"character" or not run.state.deck.has(uid):
		return {"ok": false, "reason": "请选择当前牌组中的有效目标"}
	var action: Dictionary = _queued.front().action
	var definition = run.def_of(card)
	var layers := int(action.layers.get(str(definition.quality_id), 0))
	if card.star >= 2:
		layers *= int(action.get("mergedMultiplier", 1))
	var pacts: Array = definition.pacts if bool(action.get("useTargetPacts", false)) else [str(action.pact)]
	var gains := {}
	for pact in pacts:
		gains[pact] = int(gains.get(pact, 0)) + layers
	var source := str(_request.source)
	if not run.purge_deck_cards([uid]):
		return {"ok": false, "reason": "牌组已发生变化，请重新选择"}
	_queued.pop_front()
	for pact in gains:
		run.add_pact_stacks(str(pact), int(gains[pact]), null, source)
	_request.clear()
	_open_next(run)
	return {"ok": true, "purged": 1, "gains": gains}


func _open_next(run) -> void:
	if not _request.is_empty():
		return
	while not _queued.is_empty():
		var entry: Dictionary = _queued.front()
		var options: Array[Dictionary] = []
		for uid in run.state.deck:
			var card = run.card(uid)
			if card == null or card.kind != &"character":
				continue
			var definition = run.def_of(card)
			var label := "%s · %s" % [definition.name, "二星" if card.star >= 2 else "一星"]
			if uid == run.state.preferred_draw_uid:
				label += " · 指定抽牌"
			options.append({"value": uid, "text": label})
		if options.is_empty():
			_queued.pop_front()
			continue
		_request = {
			"id": _next_id, "prompt": str(entry.action.prompt), "source": entry.source,
			"options": options,
		}
		_next_id += 1
		return
