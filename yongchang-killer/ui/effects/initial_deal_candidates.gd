extends RefCounted
## Shared by the playable comparison, initial pick and battle reward deals.
const DEFAULT_STYLE := 0 # User explicitly selected version 1: A 连贯轻抛.
const NAMES := ["连贯轻抛","顺风刷入","浅弧展牌"]
const FLIGHT := [.45,.48,.54]
const GAP := [.095,.085,.09]
const GROUP_PAUSE := [.12,.12,.13]

static func start_time(style: int,index: int) -> float:
	var group:=index/3
	return float(index%3)*float(GAP[style])+group*(2.0*float(GAP[style])+float(FLIGHT[style])+float(GROUP_PAUSE[style]))

static func duration(style: int) -> float:
	return start_time(style,5)+float(FLIGHT[style])

static func sample(style: int,index: int,seconds: float,landing: Vector2) -> Dictionary:
	var local:=seconds-start_time(style,index)
	var p:=clampf(local/float(FLIGHT[style]),0,1)
	var smooth:=p*p*(3-2*p)
	var position:=landing
	var rotation:=0.0
	var zoom:=1.0
	match style:
		0:
			# A long central glide with soft acceleration and only a short landing.
			var travel:=1.0-pow(1-p,1.7)
			var start:=Vector2(960,1375)
			position=_bezier(start,start+Vector2((landing.x-960)*.65,-350),landing+Vector2(0,110),landing,travel)
			rotation=deg_to_rad((landing.x-960)/380*8)*(1-smooth)
		1:
			# A wrist-like sideways deal. Reaches its exact landing with zero speed.
			var start:=Vector2(-240,landing.y+160)
			var travel:=1.0-pow(1-p,1.9)
			position=_bezier(start,start+Vector2(610,-80),landing+Vector2(-170,-20),landing,travel)
			rotation=deg_to_rad(-14)*(1-smooth)+deg_to_rad(3)*sin(p*PI)*(1-p)
		2:
			# A shallow fan emerging from below, no high toss or visible rebound.
			var start:=Vector2(960+(index%3-1)*55,1250)
			var travel:=smooth
			position=_bezier(start,start+Vector2((landing.x-start.x)*.15,-230),landing+Vector2((landing.x-960)*.09,130),landing,travel)
			rotation=deg_to_rad((index%3-1)*17)*(1-smooth)
			zoom=lerpf(.91,1,smooth)
	if local>=float(FLIGHT[style]):position=landing;rotation=0;zoom=1
	return {"position":position,"rotation":rotation,"scale":zoom,"visible":local>=0}

static func _bezier(a: Vector2,b: Vector2,c: Vector2,d: Vector2,t: float) -> Vector2:
	return a*pow(1-t,3)+b*3*pow(1-t,2)*t+c*3*(1-t)*t*t+d*t*t*t
