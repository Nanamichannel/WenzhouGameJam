extends Node2D

const Art = preload("res://ui/actors/character_art.gd")
const Motion = preload("res://ui/actors/character_motion.gd")
const Death = preload("res://ui/actors/character_death_motion.gd")
const InkDissolve = preload("res://ui/actors/character_ink_dissolve.gd")
const Anchors = preload("res://ui/effects/combat_anchors.gd")
const Flame = preload("res://ui/effects/character_flame.gd")
const DEATH_STYLE := 1
var card_id := "B01"
var melee := false
var anchor := Vector2.ZERO
var project_point := Callable()
var options := {}
var age := 100.0
var direction := Vector2.RIGHT
var target_distance := 0.0
var _priority := -1
var _fading := false
var _fade_age := 0.0
var _dying := false
var _death_age := 0.0
var _death_side := -1.0
var _death_from := {}
var _death_gold_from := {}
var _death_idle := {}
var _death_gold_idle := {}
var _body: Texture2D
var _gold: Texture2D
var _ground_shadow: Texture2D
var _tower_atlas: Texture2D
var _last_event := ""
var _idle_age := 0.0
var _blend_from := {}
var _tower_flame_phase := 0.0
var skill_active := false
var charged := false
var flame_kind := ""
var flame_preview := false
var _aura_weight := 0.0
var _charge_weight := 0.0
var _aura_texture: Texture2D
const BLEND_TIME := 0.075
var face_target := true
## Zero uses the faction default; deployed allies can rest toward their tile's side.
var idle_facing := 0.0
var _facing := 1.0
var _turn_from := 1.0
var _turn_to := 1.0
var _turn_age := 1.0
var _turn_duration := 0.065
var _death_facing := 1.0
var _return_to_default := false

func configure(id: String, close_combat: bool) -> void:
	card_id = id
	melee = close_combat
	_body = Art.character_layer(id,"body") if Art.BASE.has(id) else Art.texture(id)
	_gold = Art.texture(id, true) if Art.is_gold(id) else null
	_ground_shadow = Art.character_layer(id,"shadow")
	_tower_atlas = Art.tower_atlas() if id == "B02_TOWER" else null
	options = Motion.shared().options(card_id, "attack", melee)
	_facing=default_facing();_turn_from=_facing;_turn_to=_facing;_turn_age=1.0;_death_facing=texture_facing()
	_return_to_default=false
	age = 100.0
	_idle_age = float(int(id.substr(1))) * 0.57 if Art.BASE.has(id) else 0.0
	_blend_from = {}
	_priority = -1
	_fading = false
	_fade_age = 0.0
	_dying = false
	_death_age = 0.0
	_death_from = {}
	_death_gold_from = {}
	_death_idle = {}
	_death_gold_idle = {}
	_last_event = ""
	_tower_flame_phase = 0.0
	skill_active=false;charged=false;_aura_weight=0.0;_charge_weight=0.0
	if ResourceLoader.exists("res://ui/art/combat/skill_flame.png"):_aura_texture=load("res://ui/art/combat/skill_flame.png")
	queue_redraw()

func play(event: String, target: Vector2 = Vector2.ZERO, timing := -1.0, interval := 1.0) -> void:
	if _dying: return
	# Facing is independent of animation priority: a busy cast cannot suppress it.
	if event in ["attack","skill_attack","empowered_attack","heal"]:
		aim_at(target,timing)
	if event == "reflect" and _last_event == "reflect" and age < 0.09: return
	var priority := 0 if event in ["attack", "skill_attack", "heal", "pulse"] else 1
	if (card_id in Motion.HIGH_IDS or card_id=="B02_TOWER") and event in ["attack","skill_attack","heal"]:
		priority = 1
	if card_id == "B02_TOWER" and _last_event == "deploy" and age < float(options.out):
		return
	if event == "reflect": priority = 2
	if age < float(options.get("out",0.0))+float(options.get("hold",0.0))+float(options.get("back",0.0)) and priority < _priority:
		return
	var previous := motion_pose()
	var interrupted: bool = not previous.done
	options = Motion.shared().options(card_id, event, melee)
	if event in ["attack", "skill_attack", "empowered_attack", "heal"]:
		var total: float = options.out+options.hold+options.back
		var compression := minf(1.0, maxf(0.05, interval*0.85)/total)
		for field in ["out", "hold", "back"]: options[field] *= compression
		if timing >= 0.0 and options.preset in ["jab", "dash"]:
			options.out = maxf(0.025, timing)
		if timing >= 0.0 and options.preset in ["aim_shot","tower_shot"]:
			# The forward release, rather than the back-lean, meets the projectile launch.
			if timing>0.0:
				options.hold=minf(float(options.hold),timing*0.45)
				options.out=maxf(0.025,timing-float(options.hold))
	_priority = priority
	_last_event = event
	if card_id == "B02_TOWER" and event == "deploy":
		_tower_flame_phase = -_idle_age-float(options.out)
	direction = (target-anchor).normalized() if target.distance_squared_to(anchor)>0.001 else (direction if _smooth_motion() else Vector2.RIGHT)
	target_distance = target.distance_to(anchor)
	age = 0.0
	_blend_from = previous if _smooth_motion() and interrupted and event != "deploy" else {}
	if card_id in Motion.HIGH_IDS and options.preset=="aim_shot":
		_blend_from=previous
	_fading = false
	queue_redraw()

func aim_at(target:Vector2,impact_in:float=-1.0) -> void:
	if face_target and not _dying:
		_return_to_default=false
		_turn_toward(target,impact_in)

func clear_attack_target() -> void:
	if not _dying and not _fading:_return_to_default=true

func default_facing() -> float:
	# World direction, not texture scale. A tile override applies only to allies.
	if Art.EnemyArt.supported(card_id): return -1.0
	return idle_facing if not is_zero_approx(idle_facing) else 1.0

func texture_facing() -> float:
	# _facing is the desired world direction; texture scale also depends on
	# which way this particular source image points before any mirroring.
	return _facing * Art.native_facing(card_id)

func _turn_toward(target: Vector2, impact_in: float) -> void:
	var origin:Vector2=project_point.call(anchor) if project_point.is_valid() else anchor
	var destination:Vector2=project_point.call(target) if project_point.is_valid() else target
	# Near vertical targets keep the current side, preventing tiny pointer/target jitter.
	if absf(destination.x-origin.x)<2.0:return
	var desired:float=-1.0 if destination.x<origin.x else 1.0
	if desired==_turn_to:
		if impact_in>=0.0 and impact_in<_turn_duration-_turn_age:
			_turn_from=_facing;_turn_age=0.0;_turn_duration=impact_in*0.65
		if impact_in==0.0:
			_facing=desired;_turn_duration=0.0
		return
	_turn_from=_facing;_turn_to=desired;_turn_age=0.0
	var deadline:float=impact_in if impact_in>=0.0 else float(options.out)
	_turn_duration=minf(float(options.get("turn_time",0.065)),maxf(0.0,deadline)*0.65)
	if _turn_duration<=0.001:_facing=desired

func _advance_turn(delta:float) -> void:
	_turn_age+=maxf(0.0,delta)
	var progress:=1.0 if _turn_duration<=0.001 else smoothstep(0.0,_turn_duration,_turn_age)
	_facing=lerpf(_turn_from,_turn_to,progress)

func _restore_idle_facing() -> void:
	if not _return_to_default or _dying or _fading:return
	if not motion_pose().done:return
	var resting:=default_facing()
	if _turn_to!=resting:
		_turn_from=_facing;_turn_to=resting;_turn_age=0.0
		_turn_duration=float(options.get("turn_time",0.065))

func fade_out() -> void:
	if _dying: return
	if not _fading:
		_fading = true
		_fade_age = 0.0

func die() -> void:
	if _dying: return
	# Summoned towers retain their authored retirement; B applies to the 32 people.
	if not Art.BASE.has(card_id) and not Art.EnemyArt.supported(card_id):
		fade_out()
		return
	_death_from = motion_pose().duplicate(true)
	_death_facing=texture_facing()
	_death_idle = idle_pose().duplicate(true)
	var delay := minf(float(options.shadow_delay),(float(options.out)+float(options.hold)+float(options.back))*0.4)
	_death_gold_from = motion_pose(delay).duplicate(true)
	_death_gold_idle = idle_pose(delay).duplicate(true)
	var fade := clampf(1.0-_fade_age/0.20,0.0,1.0) if _fading else 1.0
	_death_from.alpha *= fade
	_death_gold_from.alpha *= fade
	_death_side = -1.0 if direction.x>=0.0 else 1.0
	_dying = true
	_fading = false
	_death_age = 0.0
	queue_redraw()

func advance(delta: float) -> void:
	_aura_weight=move_toward(_aura_weight,1.0 if (skill_active or flame_preview) and not _dying else 0.0,maxf(delta,0.0)*5.0)
	_charge_weight=move_toward(_charge_weight,1.0 if charged and not _dying else 0.0,maxf(delta,0.0)*7.0)
	if _dying:
		_death_age += maxf(0.0,delta)
	else:
		_advance_turn(delta)
		age += maxf(0.0,delta)
		_restore_idle_facing()
		_idle_age += maxf(0.0,delta)
		if _fading: _fade_age += maxf(0.0,delta)
	position = project_point.call(anchor) if project_point.is_valid() else anchor
	queue_redraw()

func expired() -> bool:
	if _dying: return _death_age>=float(Death.DURATIONS[DEATH_STYLE])
	return _fading and _fade_age >= 0.20

func _smooth_motion() -> bool:
	return Art.is_gold(card_id) or card_id in Motion.HIGH_IDS or card_id == "B02_TOWER"

func body_point() -> Vector2:
	var pose := motion_pose()
	var foot: Vector2 = project_point.call(anchor+pose.offset) if project_point.is_valid() else anchor+pose.offset
	return foot+Vector2.UP*float(idle_pose().lift)

func idle_pose(delay := 0.0) -> Dictionary:
	return Motion.idle(options,_idle_age-delay) if Art.BASE.has(card_id) or card_id=="B02_TOWER" else Motion.idle({},0.0)

func motion_pose(delay := 0.0) -> Dictionary:
	var time := maxf(0.0,age-delay)
	var pose := Motion.sample(options,time,direction,target_distance)
	if not _blend_from.is_empty() and time < BLEND_TIME:
		var blend := smoothstep(0.0,BLEND_TIME,time)
		pose.offset = Vector2(_blend_from.offset).lerp(pose.offset,blend)
		for key in ["angle","scale","alpha"]: pose[key] = lerpf(float(_blend_from[key]),float(pose[key]),blend)
		pose.tint = Color(_blend_from.tint).lerp(pose.tint,blend)
		pose.stretch = Vector2(_blend_from.stretch).lerp(pose.stretch,blend)
	if card_id in Motion.HIGH_IDS and options.preset=="aim_shot" and not _blend_from.is_empty() and time<float(options.out):
		var side:=direction.x if absf(direction.x)>0.15 else 0.4
		pose.angle=lerpf(float(_blend_from.angle),-deg_to_rad(float(options.lean))*side,smoothstep(0.0,float(options.out),time))
	if _last_event=="empowered_attack" and time<float(options.out):
		var progress:=clampf(time/maxf(0.001,float(options.out)),0.0,1.0)
		var anticipation:=sin(PI*progress)
		if melee and options.preset in ["jab", "dash"]:
			# Store weight behind the feet, then deliver one clear strike.
			var pull := -direction*float(options.height)*0.16
			var strike := Motion.sample(options,float(options.out),direction,target_distance)
			if progress < 0.65:
				pose.offset = pull*smoothstep(0.0,0.65,progress)
			else:
				pose.offset = pull.lerp(strike.offset,smoothstep(0.65,1.0,progress))
			pose.angle -= deg_to_rad(4.0)*direction.x*anticipation
		else:
			# High-platform characters keep their feet planted while charging.
			pose.angle -= deg_to_rad(3.0)*direction.x*anticipation
		pose.scale*=1.0+0.045*anticipation
		pose.tint=Color(pose.tint).lerp(_quality_tint().lightened(0.55),anticipation*0.32)
	return pose

func visual_center(pose: Dictionary = {}, idle: Dictionary = {}) -> Vector2:
	if pose.is_empty(): pose = motion_pose()
	if idle.is_empty(): idle = idle_pose()
	var foot: Vector2 = project_point.call(anchor+pose.offset) if project_point.is_valid() else anchor+pose.offset
	var extent := _body.get_size()*(float(options.height)/_body.get_height())*float(pose.scale)*float(idle.scale)
	var offset := (Anchors.center("portraits",0,_body)-Vector2(0.5,1.0))*extent
	offset.x*=texture_facing()
	return foot-Vector2(0,float(idle.lift))+offset.rotated(float(pose.angle))

func hit_rect() -> Rect2:
	var height: float = options.get("height",68.0)
	return Rect2(body_point()-Vector2(height*0.48,height),Vector2(height*0.96,height+12.0))

func _draw() -> void:
	if _body == null or options.is_empty(): return
	if _dying:
		_draw_death()
		return
	var pose := motion_pose()
	var idle := idle_pose()
	var fade := clampf(1.0-_fade_age/0.20,0.0,1.0) if _fading else 1.0
	var height: float = options.height
	_draw_skill_aura(pose,idle,height)
	if _tower_atlas != null:
		_draw_watchtower(pose,idle,fade)
		return
	if _ground_shadow != null:
		var ground_color := Color(1,1,1,float(pose.alpha)*fade*float(idle.shadow_alpha))
		_draw_sprite(_ground_shadow,pose.offset,height,1.0,ground_color,0.0,Vector2(float(idle.shadow_scale),float(idle.shadow_scale)))
	if _gold != null:
		var delay := minf(float(options.shadow_delay),(float(options.out)+float(options.hold)+float(options.back))*0.4)
		var shadow := motion_pose(delay)
		var shadow_idle := idle_pose(delay)
		var color := Color(1,1,1,float(shadow.alpha)*fade*float(options.shadow_opacity))
		_draw_sprite(_gold,shadow.offset+Vector2(4,-4),height*0.97,shadow.scale*shadow_idle.scale,color,shadow.angle,Vector2.ONE,shadow_idle.lift,texture_facing())
	var tint: Color = pose.tint
	tint.a = float(pose.alpha)*fade
	_draw_sprite(_body,pose.offset,height,pose.scale*idle.scale,tint,pose.angle,Vector2.ONE,idle.lift,texture_facing())

func _quality_tint() -> Color:
	if Art.EnemyArt.supported(card_id): return Flame.COLORS[3]
	var number:=int(card_id.substr(1))
	return Color(1.0,0.75,0.27) if number<=8 else (Color(0.35,0.67,1.0) if number<=23 else Color(0.70,0.73,0.75))

func _draw_skill_aura(pose: Dictionary, idle: Dictionary, height: float) -> void:
	if _aura_texture==null or not Art.supported(card_id):return
	var center := visual_center(pose,idle)-position
	var tint:=_quality_tint()
	var windup:=_last_event=="empowered_attack" and age<float(options.out)
	if _aura_weight>0.005:
		var number:=int(card_id.substr(1)) if Art.BASE.has(card_id) else 0
		var kind:=flame_kind if flame_kind in Flame.KINDS else ("gold" if number<=8 else ("blue" if number<=23 else "white"))
		Flame.shared().draw_on(self,_aura_texture,kind,center,height*float(pose.scale)*float(idle.scale),_idle_age,
			_aura_weight*float(pose.alpha)*(1.0-clampf(_fade_age/0.20,0.0,1.0) if _fading else 1.0))
	# Charged energy is readiness, not a lasting skill. Show no flame or idle ring.
	if windup:
		var progress := clampf(age/maxf(0.001,float(options.out)),0.0,1.0)
		var strength := sin(PI*progress)*0.85
		for index in 3:
			var radius:=height*lerpf(0.62,0.20,progress)
			var angle:=progress*0.9+float(index)*TAU/3.0
			draw_arc(center,radius,angle,angle+0.85,12,Color(tint,strength),2.0,true)

func _draw_death() -> void:
	var death := Death.sample(DEATH_STYLE,_death_age,_death_side)
	var height: float = options.height
	if _ground_shadow != null:
		var s: Array = death.shadow
		var shadow_scale := Vector2(s[0],s[1])*float(_death_idle.shadow_scale)
		var opacity := float(_death_from.alpha)*float(_death_idle.shadow_alpha)*float(s[2])
		_draw_sprite(_ground_shadow,_death_from.offset,height,1.0,Color(1,1,1,opacity),0.0,shadow_scale)
	if _gold != null:
		_draw_death_layer(_gold,_death_gold_from,_death_gold_idle,height*0.97,
			Death.sample(DEATH_STYLE,_death_age-Death.GOLD_DELAY,_death_side),Vector2(4,-4),float(options.shadow_opacity))
	_draw_death_layer(_body,_death_from,_death_idle,height,death,Vector2.ZERO,1.0)

func _draw_death_layer(texture: Texture2D, initial: Dictionary, idle: Dictionary, height: float,
		death: Dictionary, offset: Vector2, opacity: float) -> void:
	var origin: Vector2 = project_point.call(anchor+initial.offset+offset)-position if project_point.is_valid() else initial.offset+offset
	# Keep the visible action pose and gently let the frozen breath settle into the slump.
	origin -= Vector2(0,float(idle.lift)*(1.0-smoothstep(0.0,0.25,_death_age)))
	var color := Color(initial.tint).lerp(Color.WHITE,smoothstep(0.0,0.18,_death_age))
	color.a = float(initial.alpha)*opacity
	InkDissolve.draw_layer(self,texture,death,origin,height,Vector2(_death_facing,1.0)*float(initial.scale)*float(idle.scale),float(initial.angle),color)

func _draw_watchtower(pose: Dictionary, idle: Dictionary, fade: float) -> void:
	var definition := Art.tower_definition()
	var arriving := _last_event == "deploy" and age < float(options.out)
	var flame_age := age if arriving else _idle_age+_tower_flame_phase
	var frame: Array = definition.frames[Art.tower_frame(flame_age,arriving,float(options.out))]
	var resting: Array = definition.frames[Art.TOWER_SETTLED_FRAME]
	var factor := float(options.height)/float(resting[3])
	var alpha := float(pose.alpha)*fade
	# A grounded shadow and fixed atlas anchor stop the trimmed flame frames from bobbing sideways.
	var shadow_alpha := alpha*float(idle.shadow_alpha)*0.22
	if arriving: shadow_alpha *= smoothstep(float(options.out)*0.35,float(options.out)*0.85,age)
	draw_set_transform(Vector2.ZERO,0,Vector2(1.0,float(idle.shadow_scale)*0.28))
	draw_circle(Vector2.ZERO,12.0*factor*4.0,Color(0.15,0.11,0.22,shadow_alpha))
	draw_set_transform(Vector2.ZERO)
	var retire := smoothstep(0.0,0.20,_fade_age) if _fading else 0.0
	var glow := 0.0
	if options.preset == "tower_shot":
		glow = (1.0-smoothstep(0.0,0.13,absf(age-float(options.out)-float(options.hold))))*0.20
	var tint: Color = pose.tint
	tint = tint.lerp(Color(1.25,1.18,1.45),glow)
	tint.a = alpha
	var anchor_point := Vector2(float(resting[4])+float(resting[2])*0.5,float(resting[5])+float(resting[3]))
	var offset := (Vector2(frame[4],frame[5])-anchor_point)*factor
	var extent := Vector2(frame[2],frame[3])*factor
	draw_set_transform(Vector2(0,-float(idle.lift)+retire*5.0),float(pose.angle),
		Vector2(pose.stretch)*float(pose.scale)*float(idle.scale)*Vector2(1.0-retire*0.04,1.0-retire*0.12))
	draw_texture_rect_region(_tower_atlas,Rect2(offset,extent),Rect2(frame[0],frame[1],frame[2],frame[3]),tint)
	draw_set_transform(Vector2.ZERO)

func _draw_sprite(texture: Texture2D, offset: Vector2, height: float, factor: float, color: Color, angle := 0.0, stretch := Vector2.ONE, lift := 0.0, facing := 1.0) -> void:
	var foot: Vector2 = project_point.call(anchor+offset)-position if project_point.is_valid() else offset
	var extent := texture.get_size() * (height/texture.get_height()) * factor * stretch
	draw_set_transform(foot-Vector2(0,lift),angle,Vector2(facing,1.0))
	draw_texture_rect(texture,Rect2(-Vector2(extent.x*0.5,extent.y),extent),false,color)
	draw_set_transform(Vector2.ZERO)
