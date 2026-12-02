extends "res://ui/actors/character_actor.gd"

## Visual states follow simulation; walk sways blend out as an attack plants the feet.
var locomotion: StringName = &"walk"
var moving := true
var _walk_weight := 0.0
var _walk_phase := 0.0

func configure(id: String, close_combat: bool) -> void:
	super.configure(id,close_combat)
	_walk_phase=float(id.hash()%97)*0.19
	_idle_age=float(id.hash()%97)*0.13
	_walk_weight=0.0
	flame_kind="red"

func sync_locomotion(row: Dictionary, _delta: float) -> void:
	locomotion=StringName(row.get("motion_state","walk"))
	moving=locomotion==&"walk"

func advance(delta: float) -> void:
	var walking:=moving and not _dying and not _fading
	_walk_weight=move_toward(_walk_weight,1.0 if walking else 0.0,maxf(delta,0.0)*13.0)
	if walking:
		_walk_phase+=delta*TAU/maxf(0.1,float(options.get("sway_period",0.48)))
	super.advance(delta)

func idle_pose(_delay:=0.0) -> Dictionary:
	return {"lift":0.0,"scale":1.0,"shadow_scale":1.0,"shadow_alpha":1.0}

func motion_pose(delay:=0.0) -> Dictionary:
	var pose:=super.motion_pose(delay)
	var weight:=_walk_weight
	pose.angle+=sin(_walk_phase)*deg_to_rad(float(options.get("sway_angle",3.0)))*weight
	pose.offset+=Vector2(sin(_walk_phase)*float(options.get("sway_shift",0.8))*weight,0)
	return pose

func _draw() -> void:
	if _body==null:return
	var pose:=motion_pose()
	var foot:Vector2=project_point.call(anchor+pose.offset)-position if project_point.is_valid() else pose.offset
	var height:float=options.height
	var opacity:=0.23*float(pose.alpha)
	if _fading:opacity*=1.0-clampf(_fade_age/0.20,0.0,1.0)
	if _dying:opacity*=1.0-clampf(_death_age/0.6,0.0,1.0)
	# A separate grounded, soft oval: no rotation, lift, or shadow pixels on feet.
	for index in range(5,0,-1):
		var factor:=float(index)/5.0
		draw_set_transform(foot+Vector2(0,1.0),0,Vector2(1.0,0.23))
		draw_circle(Vector2.ZERO,height*0.31*(0.65+factor*0.35),Color(0.12,0.10,0.10,opacity*0.19))
	draw_set_transform(Vector2.ZERO)
	super._draw()
