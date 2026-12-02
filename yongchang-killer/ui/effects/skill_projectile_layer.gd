extends Control

const ASSET_DIR := "res://ui/art/projectiles/"
const Config = preload("res://domain/battle/skill_projectiles.gd")
const Anchors = preload("res://ui/effects/combat_anchors.gd")
var effect_scale := 1.8
var flight_speed := Config.DEFAULT_SPEED
var board: Control
var clock
var sim
var _shots: Array[Dictionary] = []
var _textures := {}
var _bursts: Array[Dictionary]=[]
var _impact_texture: Texture2D

func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)
	if ResourceLoader.exists("res://ui/art/combat/impact_fire.png"):_impact_texture=load("res://ui/art/combat/impact_fire.png")

func push(event: Dictionary) -> void:
	var asset := str(event.asset)
	var texture_key: String="ordinary_"+asset if bool(event.get("ordinary",false)) else asset
	if not _textures.has(texture_key):
		var path: String="res://ui/art/combat/"+texture_key+".png" if bool(event.get("ordinary",false)) else ASSET_DIR+asset+".png"
		_textures[texture_key] = load(path) if ResourceLoader.exists(path) else load(ASSET_DIR+asset+".png")
	var duration := float(event.duration) * float(event.get("speed", 1.0))
	var origin: Vector2 = board.world_to_art(event.origin)
	var destination: Vector2 = board.world_to_art(event.destination)
	var offset := destination - origin
	var source_lift := 0.0
	var target_lift := 0.0
	if bool(event.get("gold_high",false)) or bool(event.get("raised_origin",false)):
		var actor = board.characters.actors.get(int(event.from))
		source_lift = float(actor.options.height)*0.52 if actor != null else 35.0
	var shot := {"asset": asset, "origin": origin, "last": destination, "span": offset,
		"impact_effect":bool(event.get("impact_effect",true)),
		"texture_key":texture_key,
		"delay":maxf(0.0,float(event.get("launch_delay",0.0))-(sim.state.time-float(event.time))),"ordinary":bool(event.get("ordinary",false)),"impacted":false,
		"position": origin, "velocity": offset / maxf(duration, 0.001),
		"distance": offset.length(), "to": int(event.to), "age": 0.0,
		# age/duration 都使用原速素材时间；改飞速不跳位置，也不提前结束命中。
		"duration": duration,"size":float(event.get("size",1.0)),"source_lift":source_lift,"target_lift":target_lift}
	shot["target_offset"] = _target_center(int(shot.to),destination)-_point(destination)
	_advance(shot, maxf(0.0, sim.state.time - float(event.time)-float(event.get("launch_delay",0.0))) * flight_speed, destination)
	_shots.append(shot)
	set_process(true)
	queue_redraw()

func clear() -> void:
	_shots.clear()
	_bursts.clear()
	set_process(false)
	queue_redraw()

func set_effect_options(size_multiplier: float, speed_multiplier: float) -> void:
	effect_scale = clampf(size_multiplier, 0.5, 4.0)
	flight_speed = clampf(speed_multiplier, 0.25, 4.0)
	queue_redraw()

func _process(delta: float) -> void:
	var speed: float = 0.0 if clock.paused else clock.speed
	if str(sim.state.result) != "":
		speed = 1.0
	for index in range(_shots.size()-1,-1,-1):
		var shot: Dictionary = _shots[index]
		var step:=delta*speed
		if float(shot.delay)>0.0:
			var used:=minf(step,float(shot.delay))
			shot.delay-=used;step-=used
			if step<=0.0:continue
		var destination: Vector2 = shot.last
		var target = sim.state.get_unit(int(shot.to))
		if target != null and shot.age < shot.duration:
			destination = board.world_to_art(board.display_position(target))
		_advance(shot, step * flight_speed, destination)
		if target != null:
			shot.target_offset = _target_center(int(shot.to),shot.last)-_point(shot.last)
		if shot.age>=shot.duration and not shot.impacted:
			shot.impacted=true
			if shot.impact_effect:
				_bursts.append({"at":shot.position,"to":shot.to,"asset":shot.asset,
					"offset":shot.target_offset,
					"age":maxf(0.0,(float(shot.age)-float(shot.duration))/flight_speed),"new":true,"ordinary":shot.ordinary})
		if shot.age > shot.duration + 0.16:
			_shots.remove_at(index)
	for index in range(_bursts.size()-1,-1,-1):
		var burst:Dictionary=_bursts[index]
		if bool(burst.get("new",false)):burst.new=false
		else:burst.age+=delta*speed
		var victim=sim.state.get_unit(int(burst.to))
		if victim!=null and burst.age<0.10:
			burst.at=board.world_to_art(board.display_position(victim))
			burst.offset=_target_center(int(burst.to),burst.at)-_point(burst.at)
		if burst.age>=0.43:_bursts.remove_at(index)
	set_process(not _shots.is_empty() or not _bursts.is_empty())
	queue_redraw()

## Steer in map-art space so the cell mesh cannot add bends to the flight path.
## Replan from the current position and flight tangent, never from the launch point.
## Hermite steering preserves velocity through target turns and reaches the existing hit time.
func _advance(shot: Dictionary, step: float, destination: Vector2) -> void:
	if step <= 0.0:
		return
	var remaining := maxf(0.0, float(shot.duration) - float(shot.age))
	if remaining > 0.0:
		var position: Vector2 = shot.position
		var velocity: Vector2 = shot.velocity
		var offset := destination - position
		var arrival_velocity := offset.normalized() * float(shot.distance) / maxf(float(shot.duration), 0.001)
		var t := minf(step / remaining, 1.0)
		var t2 := t * t
		var t3 := t2 * t
		# Relative terms avoid cancelling large absolute coordinates near impact.
		shot.position = position \
			+ (t3 - 2.0*t2 + t) * remaining * velocity \
			+ (-2.0*t3 + 3.0*t2) * offset \
			+ (t3 - t2) * remaining * arrival_velocity
		shot.velocity = (3.0*t2 - 4.0*t + 1.0) * velocity \
			+ (-6.0*t2 + 6.0*t) * offset / remaining \
			+ (3.0*t2 - 2.0*t) * arrival_velocity
		shot.last = destination
	shot.age += step

func _point(art: Vector2) -> Vector2:
	var screen: Vector2 = board.get_global_transform_with_canvas() * board.project_art(art)
	return get_global_transform_with_canvas().affine_inverse() * screen

func _target_center(uid: int, art: Vector2) -> Vector2:
	if not board.has_method("effect_center"): return _point(art)
	var screen: Vector2 = board.get_global_transform_with_canvas()*board.effect_center(uid,art)
	return get_global_transform_with_canvas().affine_inverse()*screen

func _burst_center(burst: Dictionary) -> Vector2:
	return _point(burst.at)+Vector2(burst.get("offset",Vector2.ZERO))

func _draw() -> void:
	if board == null or sim == null:
		return
	for shot in _shots:
		if float(shot.get("delay",0.0))>0.0:continue
		var progress := clampf(float(shot.age)/float(shot.duration),0.0,1.0)
		var lift := lerpf(float(shot.source_lift),float(shot.target_lift),progress)
		var start := _point(shot.origin)-Vector2(0,float(shot.source_lift))
		var position := _point(shot.position)-Vector2(0,lift)+Vector2(shot.target_offset)*progress
		# Project the flight tangent through the same board perspective as its position.
		var velocity: Vector2 = shot.velocity
		var tangent_time := 1.0/maxf(velocity.length(),1.0)
		var direction := _point(shot.position + velocity*tangent_time)-_point(shot.position)
		if progress < 1.0:
			direction.y -= (float(shot.target_lift)-float(shot.source_lift))*tangent_time/float(shot.duration)
			direction += Vector2(shot.target_offset)*tangent_time/float(shot.duration)
		if direction.length_squared() < 0.01:
			continue
		var age: float = shot.age
		var duration: float = shot.duration
		var fade_in := smoothstep(0.0,0.07,age)
		var fade_out := 1.0-smoothstep(duration,duration+0.16,age)
		var shrink := lerpf(1.0,0.2,smoothstep(duration,duration+0.16,age))
		var shot_scale := effect_scale*float(shot.size)
		var width := clampf(_point(shot.origin + shot.span).distance_to(_point(shot.origin))*0.48,100.0,190.0) * shot_scale
		var zoom := Vector2.ONE*(width/256.0)*lerpf(0.3,1.0,fade_in)*shrink
		draw_set_transform(position,direction.angle(),zoom)
		var frame := int(age*60.0)%16
		var source := Rect2((frame%4)*256,(frame/4)*256,256,256)
		# Move the luminous head forward, keeping the tail behind the flight position.
		draw_texture_rect_region(_textures[shot.texture_key],Rect2(-196,-128,256,256),source,Color(1,1,1,fade_in*fade_out))
		draw_set_transform(Vector2.ZERO)
		if age < 0.12:
			draw_circle(start,10.0*shot_scale*(1.0-age/0.12),Color(0.9,0.85,1.0,0.3*(1.0-age/0.12)))
		if age >= duration:
			var impact := (age-duration)/0.16
			draw_arc(position,(5.0+impact*15.0)*shot_scale,0,TAU,24,Color(1,0.9,0.7,(1.0-impact)*0.4),1.5,true)
	if _impact_texture!=null:
		for burst in _bursts:
			var t:=clampf(float(burst.age)/0.43,0.0,0.999)
			var frame:=mini(15,int(t*16.0))
			var extent:float=(38.0 if burst.ordinary else 70.0)*effect_scale
			var center:=_burst_center(burst)
			var tint:Color=Config.TINTS.get(burst.asset,Color.WHITE)
			tint.a=0.78 if burst.ordinary else 0.92
			draw_texture_rect_region(_impact_texture,Rect2(center-Anchors.center("impact",frame)*extent,Vector2.ONE*extent),
				Rect2((frame%4)*256,(frame/4)*256,256,256),tint)
