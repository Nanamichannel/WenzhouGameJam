extends RefCounted


static func sacrifice_stacks(
	stacks: int, member: bool, purged_cards: int,
	per_stack_percent: float = 1.0, purge_bonus_percent: float = 1.0
) -> float:
	var base := stacks * per_stack_percent
	return base * (1.0 + purged_cards * purge_bonus_percent / 100.0) if member else base


static func max_hp(base: float, life_stacks: int, sacrifice: float, per_stack_percent: float = 1.0) -> float:
	return base * (1.0 + 0.01 * (life_stacks * per_stack_percent + sacrifice))


static func resize_hp(hp: float, old_max: float, new_max: float) -> float:
	if new_max < old_max:
		return minf(new_max, maxf(1.0, roundf(hp * new_max / old_max)))
	return clampf(hp + new_max - old_max, 0.0, new_max)
