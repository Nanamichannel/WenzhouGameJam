extends RefCounted


static func assign(rows: Array, percent: float, enemies: Dictionary, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for row in rows:
		if not enemies.has(StringName(row.get("enemyId", ""))) or row.has("mutationSlots"):
			continue
		var slots: Array[int] = []
		for index in range(int(row.count)):
			if rolls_elite(rng, percent):
				slots.append(index)
		row["mutationSlots"] = slots


static func valid_rate(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0 and value <= 100


static func rolls_elite(rng: RandomNumberGenerator, percent: float) -> bool:
	var roll := rng.randf() * 100.0
	return percent >= 100.0 or roll < percent
