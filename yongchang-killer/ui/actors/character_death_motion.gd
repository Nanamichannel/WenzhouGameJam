extends RefCounted

## Candidate presentation curves. No battle state or saved tuning is changed.
## Offsets are relative to portrait height; pieces use normalized texture coordinates.
const NAMES := ["失力侧倒", "墨影消散", "纸片飘散"]
const DURATIONS := [1.12, 1.08, 1.16]
const GOLD_DELAY := 0.065
const PIECES := [
	[[0.0,0.0],[0.48,0.0],[0.42,0.28],[0.0,0.36]],
	[[0.48,0.0],[1.0,0.0],[1.0,0.33],[0.42,0.28]],
	[[0.0,0.36],[0.42,0.28],[0.55,0.57],[0.0,0.65]],
	[[0.42,0.28],[1.0,0.33],[1.0,0.60],[0.55,0.57]],
	[[0.0,0.65],[0.55,0.57],[0.46,0.83],[0.0,1.0]],
	[[0.55,0.57],[1.0,0.60],[1.0,1.0],[0.46,0.83]],
	[[0.0,1.0],[0.46,0.83],[1.0,1.0]],
]
const INK_CUT := [
	0.018,-0.012,0.007,-0.022,0.011,-0.006,0.021,-0.014,0.004,-0.019,0.014,-0.005,
	-0.014,0.009,-0.003,0.017,-0.021,0.006,-0.011,0.020,-0.007,0.012,-0.018,0.003,
	0.009,-0.020,0.015,-0.005,0.019,-0.013,0.002,-0.016,0.011,-0.008,0.022,-0.004,
]
const INK_FLECKS := [
	[[0.27,0.16],[0.33,0.14],[0.35,0.22],[0.29,0.24]],
	[[0.63,0.28],[0.70,0.31],[0.67,0.38],[0.61,0.34]],
	[[0.42,0.45],[0.50,0.44],[0.51,0.50],[0.44,0.52]],
	[[0.22,0.64],[0.28,0.63],[0.31,0.70],[0.24,0.72]],
	[[0.65,0.72],[0.71,0.71],[0.74,0.79],[0.67,0.80]],
	[[0.44,0.84],[0.51,0.85],[0.50,0.92],[0.43,0.91]],
]

static func sample(style: int, age: float, side := -1.0) -> Dictionary:
	var t := maxf(0.0,age)
	# x, y, angle, scale_x, scale_y, alpha, ink shade, erased fraction
	var body := [0.0,0.0,0.0,1.0,1.0,1.0,0.0,-0.2]
	var shadow := [1.0,1.0,1.0]
	var pieces := []
	match style:
		0:
			var stagger := smoothstep(0.0,0.12,t)
			var fall := clampf((t-0.12)/0.38,0.0,1.0)
			var gravity := fall*fall*(2.0-fall)
			var bounce := sin(clampf((t-0.50)/0.13,0.0,1.0)*PI)*0.035
			body[0] = side*(0.045*stagger+0.07*gravity)
			body[1] = 0.025*gravity-bounce*0.12
			body[2] = side*(0.10*stagger+1.28*gravity-bounce)
			body[4] = 1.0-0.035*gravity
			body[5] = 1.0-smoothstep(0.66,1.04,t)
			body[6] = 0.20*smoothstep(0.0,0.28,t)
			shadow = [1.0+0.52*gravity,1.0-0.22*gravity,1.0-smoothstep(0.55,1.07,t)]
		1:
			var slump := smoothstep(0.0,0.25,t)
			body[0] = side*0.018*slump
			body[1] = 0.045*slump
			body[2] = side*0.065*slump
			body[5] = 1.0-smoothstep(0.66,0.95,t)
			body[6] = 0.54*smoothstep(0.0,0.23,t)
			body[7] = lerpf(-0.14,1.14,smoothstep(0.12,0.90,t))
			shadow = [1.0-0.25*smoothstep(0.2,0.9,t),1.0,1.0-smoothstep(0.22,0.97,t)]
			for index in INK_FLECKS.size():
				var start := 0.22+float(index)*0.065
				var drift := maxf(0.0,t-start)
				var visible := smoothstep(start,start+0.045,t)*(1.0-smoothstep(start+0.20,start+0.43,t))
				pieces.append([side*(0.03+float(index%3)*0.025)*drift*4.0,
					-drift*0.31,side*drift*(0.9+float(index%2)*0.6),1.0,1.0,visible,0.32])
		2:
			var hit := smoothstep(0.0,0.11,t)
			body[0] = side*0.025*hit
			body[2] = side*0.055*hit
			body[6] = 0.12*hit
			shadow = [1.0,1.0,1.0-smoothstep(0.16,0.73,t)]
			for index in PIECES.size():
				var start := 0.13+float(index%3)*0.018
				var flight := maxf(0.0,t-start)
				var spread := 1.0-exp(-flight*4.0)
				var drift: float = [-0.18,0.17,-0.24,0.20,-0.13,0.16,0.04][index]
				var spin: float = [-0.60,0.47,-0.32,0.73,-0.68,0.42,0.28][index]
				var lift: float = [0.26,0.34,0.15,0.22,0.12,0.17,0.07][index]
				var visible := 1.0-smoothstep(0.43+float(index%3)*0.045,0.94+float(index%2)*0.04,flight)
				pieces.append([float(drift)*spread+side*0.08*flight,
					-float(lift)*flight+0.52*flight*flight,float(spin)*spread,
					1.0-0.055*spread,1.0-0.025*spread,visible,0.12+0.13*spread])
	return {"body":body,"shadow":shadow,"pieces":pieces,"done":t>=float(DURATIONS[style])}

static func polygon_center(points: Array) -> Vector2:
	var center := Vector2.ZERO
	for point in points: center += Vector2(point[0],point[1])
	return center/float(points.size())
