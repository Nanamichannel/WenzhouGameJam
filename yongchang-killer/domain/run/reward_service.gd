class_name RewardService
extends RefCounted

## 战后奖励：按品质权重抽品质，再在该品质未使用的名称里等权抽。
## 纯函数 + 外部传入 RNG，便于分布测试。

const QUALITIES := ["white", "blue", "gold"]


static func weights_for(db, victories: int) -> Dictionary:
	var economy: Dictionary = db.raw_design.get("economy", {}) if db.raw_design.get("economy", {}) is Dictionary else {}
	var rows: Array = economy.get("qualityWeights", []) if economy.get("qualityWeights", []) is Array else []
	if rows.is_empty():
		return {"white": 100, "blue": 0, "gold": 0}
	var index: int = clampi(victories, 0, rows.size() - 1)
	var row: Dictionary = rows[index]
	return {
		"white": int(row.get("white", 0)),
		"blue": int(row.get("blue", 0)),
		"gold": int(row.get("gold", 0)),
	}


static func roll_quality(weights: Dictionary, rng, available: Dictionary) -> String:
	var total := 0
	var keys: Array = []
	for quality in QUALITIES:
		if not available.has(quality):
			continue
		var pool: Array = available[quality]
		if pool.is_empty():
			continue
		var weight: int = int(weights.get(quality, 0))
		if weight <= 0:
			continue
		total += weight
		keys.append(quality)

	if total <= 0:
		for quality in QUALITIES:
			if not available.has(quality):
				continue
			var fallback_pool: Array = available[quality]
			if not fallback_pool.is_empty():
				return quality
		return ""

	var roll: int = rng.randi_range(1, total)
	var cursor := 0
	for quality in keys:
		cursor += int(weights.get(quality, 0))
		if roll <= cursor:
			return quality
	return str(keys[keys.size() - 1])


static func generate_candidates(db, weights: Dictionary, rng, count: int = 3, allowed_qualities: Array = QUALITIES) -> Array:
	var pools := {"white": [], "blue": [], "gold": []}
	for id in db.cards.keys():
		var card = db.cards[id]
		var quality := str(card.quality_id)
		if pools.has(quality) and allowed_qualities.has(quality):
			pools[quality].append(str(id))

	var out: Array = []
	var used: Dictionary = {}

	for _i in range(maxi(0, count)):
		var available: Dictionary = {}
		for quality in QUALITIES:
			var remaining: Array = []
			for id in pools[quality]:
				if not used.has(id):
					remaining.append(id)
			if not remaining.is_empty():
				available[quality] = remaining

		if available.is_empty():
			break

		var quality := roll_quality(weights, rng, available)
		if quality == "":
			break
		var pool: Array = available[quality]
		var chosen: String = str(pool[rng.randi_range(0, pool.size() - 1)])
		out.append(chosen)
		used[chosen] = true

	return out
