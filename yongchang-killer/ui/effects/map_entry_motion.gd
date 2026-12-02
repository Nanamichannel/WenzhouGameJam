extends RefCounted

## Live A is the approved left map-window expansion. Old sample poses below
## remain available for historical previews; the live shader uses window bounds.
const NAMES := ["窗口直入","节点入镜","翻页入城"]
const HUD_START := [0.68,0.82,1.00]
const HAND_START := [1.04,1.12,1.35]
const DURATIONS := [2.88,3.12,3.38]

static func sample(style: int, seconds: float) -> Array:
	var t := maxf(seconds,0.0)
	# source alpha, source scale, source x/y; map scale, map x/y;
	# reveal, paper fold, HUD local time, hand local time, click ripple
	var source_alpha := 1.0
	var source_scale := 1.0
	var source_x := 0.0
	var source_y := 0.0
	var map_scale := 1.0
	var map_x := 0.0
	var map_y := 0.0
	var reveal := 0.0
	var fold := 0.0
	match style:
		0:
			source_alpha=1.0-smoothstep(0.15,0.66,t)
			source_scale=lerpf(1.0,0.97,smoothstep(0.12,0.68,t))
			reveal=smoothstep(0.24,0.98,t)
			map_scale=lerpf(0.94,1.0,smoothstep(0.24,1.10,t))
			map_y=lerpf(0.025,0.0,smoothstep(0.24,1.10,t))
			fold=sin(PI*reveal)
		1:
			var push := smoothstep(0.12,0.84,t)
			source_alpha=1.0-smoothstep(0.47,0.87,t)
			source_scale=lerpf(1.0,2.15,push)
			source_x=0.12*push
			source_y=0.05*push
			reveal=smoothstep(0.21,0.85,t)
			map_scale=lerpf(1.22,1.0,smoothstep(0.36,1.20,t))
			map_x=lerpf(0.045,0.0,smoothstep(0.36,1.20,t))
			map_y=lerpf(0.028,0.0,smoothstep(0.36,1.20,t))
		2:
			var turn := smoothstep(0.18,1.04,t)
			reveal=turn
			source_x=-0.08*turn
			source_y=-0.015*sin(PI*turn)
			source_scale=1.0-0.04*turn
			source_alpha=1.0-smoothstep(0.94,1.04,t)
			map_scale=lerpf(0.975,1.0,smoothstep(0.36,1.26,t))
			map_y=lerpf(0.018,0.0,smoothstep(0.36,1.26,t))
			fold=sin(PI*turn)
	return [source_alpha,source_scale,source_x,source_y,map_scale,map_x,map_y,reveal,fold,
		seconds-float(HUD_START[style]),seconds-float(HAND_START[style]),1.0-smoothstep(0.0,0.32,t)]
