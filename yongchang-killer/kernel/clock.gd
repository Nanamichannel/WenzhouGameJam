class_name BattleClock
extends RefCounted

## 30Hz 固定步长。倍速只改变 delta 的供给，暂停不累积。

const STEP := 1.0 / 30.0

var accumulator: float = 0.0
var speed: float = 1.0
var paused: bool = false
var max_steps_per_frame: int = 4


func advance(delta: float, simulation) -> int:
	if paused:
		return 0

	# A long stall slows simulation instead of replaying a backlog across many frames.
	accumulator = minf(accumulator + maxf(delta, 0.0) * speed, STEP * max_steps_per_frame)
	var steps := 0
	while accumulator >= STEP and steps < max_steps_per_frame:
		accumulator -= STEP
		simulation.step(STEP)
		steps += 1
	return steps


func interpolation_weight() -> float:
	return clampf(accumulator / STEP, 0.0, 1.0)


func reset() -> void:
	accumulator = 0.0
