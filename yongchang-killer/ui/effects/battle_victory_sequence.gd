extends CanvasLayer
## Wall-clock victory presentation. Death animations finish before the quiet beat.
signal finished
signal landed

const ART = preload("res://ui/art/battle_victory.png")
const EnemyArt = preload("res://ui/actors/enemy_art.gd")
const REST := 1.0
const IMPACT_AT := 0.30
const DURATION := 1.72
var board: Control
var phase := "deaths"
var rest_age := 0.0
var age := 0.0
var _surface: Control
var _landed := false

func _ready() -> void:
	layer=90
	_surface=Control.new()
	_surface.set_meta("responsive_ui_scaled",true)
	_surface.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(_surface)
	_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_surface.draw.connect(_draw)

func has_enemy_visuals() -> bool:
	if not is_instance_valid(board) or board.characters==null:return false
	for actor in board.characters.actors.values():
		if is_instance_valid(actor) and EnemyArt.supported(actor.card_id) and not actor.expired():return true
	return false

func _process(delta: float) -> void:
	advance(delta)

func advance(delta: float) -> void:
	match phase:
		"deaths":
			if not has_enemy_visuals():
				phase="rest"
				rest_age=0.0
		"rest":
			# A late visual (e.g. queued last-hit FX) must finish before counting.
			if has_enemy_visuals():
				phase="deaths";rest_age=0.0
			else:
				rest_age+=maxf(0.0,delta)
				if rest_age>=REST:phase="slam";age=0.0
		"slam":
			age=minf(DURATION,age+maxf(0.0,delta))
			if age>=IMPACT_AT and not _landed:
				_landed=true;landed.emit()
			if age>=DURATION:
				phase="complete"
				finished.emit()
	if is_instance_valid(_surface):_surface.queue_redraw()

static func pose(seconds: float) -> Dictionary:
	var zoom:=1.0
	var offset:=Vector2.ZERO
	var alpha:=1.0
	if seconds<IMPACT_AT:
		var p:=clampf(seconds/IMPACT_AT,0.0,1.0)
		zoom=lerpf(3.0,0.94,p*p*p)
		offset.y=lerpf(-390.0,10.0,p*p)
		alpha=smoothstep(0.0,0.07,seconds)
	elif seconds<0.53:
		var p:=clampf((seconds-IMPACT_AT)/0.23,0.0,1.0)
		zoom=lerpf(0.94,1.0,1.0-pow(1.0-p,3.0))+sin(p*PI)*0.035
		offset.y=10.0*pow(1.0-p,3.0)
	var shake:=maxf(0.0,1.0-(seconds-IMPACT_AT)/0.22) if seconds>=IMPACT_AT else 0.0
	offset+=Vector2(sin(seconds*113.0)*4.0,cos(seconds*91.0)*2.5)*shake
	return {"zoom":zoom,"offset":offset,"alpha":alpha}

func _draw() -> void:
	if phase not in ["slam","complete"]:return
	var extent:=_surface.size
	var fit:=minf(extent.x/1920.0,extent.y/1080.0)
	var center:=extent*.5
	var motion:=pose(age)
	var art_size:=ART.get_size()*(1020.0/ART.get_width())*fit*float(motion.zoom)
	# Gentle ink-coloured scrim and handmade dust flecks echo the opening slam.
	_surface.draw_rect(Rect2(Vector2.ZERO,extent),Color(0.13,0.09,0.04,0.11*smoothstep(0.0,0.25,age)))
	var dust_time:=age-IMPACT_AT
	if dust_time>=0.0 and dust_time<0.62:
		var p:=dust_time/.62
		for i in 18:
			var angle:=TAU*float(i)/18.0
			var radial:=Vector2(cos(angle),sin(angle)*.40)
			var point:=center+radial*(260.0+310.0*(1.0-pow(1.0-p,2.0)))*fit
			var radius:=(16.0+float(i%4)*6.0)*(1.0-p*.65)*fit
			_surface.draw_circle(point,radius,Color(.98,.89,.67,(1.0-p)*.56))
			_surface.draw_arc(point,radius,0.25,4.6,14,Color(.65,.44,.20,(1.0-p)*.22),1.2*fit,true)
	_surface.draw_texture_rect(ART,Rect2(center+Vector2(motion.offset)*fit-art_size*.5,art_size),false,Color(1,1,1,motion.alpha))
