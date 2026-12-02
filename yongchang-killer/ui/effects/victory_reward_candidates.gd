extends CanvasLayer
## Three reviewable proposals. All use the real selected A page and native deal.
signal finished
const Reward=preload("res://ui/screens/reward/reward_screen.tscn")
const Victory=preload("res://ui/effects/battle_victory_sequence.gd")
const NAMES:=["双轴承胜","扫卷换景","托卷升幕"]
const DURATIONS:=[4.55,4.65,4.75]
const ENTRY_AT:=2.10 # 1s quiet beat, then 1.10s of the existing victory slam.
const DEAL_AT:=[3.15,3.25,3.35]
const SELECTED_STYLE:=2 # User selected C 托卷升幕.
var style:=0
var age:=0.0
var playing:=false
var _surface: Control
var _battle: TextureRect
var page: Control
var _victory_surface: Control
var battle_texture: Texture2D
var _live_source: Control
var _complete:=false

func _ready() -> void:
	layer=110
	_surface=Control.new();_surface.set_meta("responsive_ui_scaled",true)
	add_child(_surface);_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_surface.mouse_filter=Control.MOUSE_FILTER_STOP
	_surface.clip_contents=true
	_battle=TextureRect.new();_battle.set_meta("responsive_ui_scaled",true)
	_battle.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_battle.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	_battle.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_battle.texture=battle_texture
	_surface.add_child(_battle);_battle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page=Reward.instantiate();page._defer_deal=true
	_surface.add_child(page);page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page._transitioning=true
	_victory_surface=Control.new();_victory_surface.set_meta("responsive_ui_scaled",true)
	_victory_surface.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_surface.add_child(_victory_surface);_victory_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_victory_surface.draw.connect(_draw_victory)
	apply(0)

func _process(delta: float) -> void:
	if playing:
		if _live_source!=null and (not is_instance_valid(_live_source) or get_tree().current_scene!=_live_source):
			queue_free();return
		age=minf(age+delta,DURATIONS[style]);apply(age)
		if age>=DURATIONS[style]:
			playing=false
			if is_instance_valid(_live_source):_finish_live.call_deferred()

func start_live(source: Control) -> void:
	_live_source=source
	style=SELECTED_STYLE
	# The existing sequence already played the death wait, quiet beat and slam.
	# Continue at the selected transition's first frame without replaying them.
	_battle.hide()
	apply(ENTRY_AT)
	playing=true

func _finish_live() -> void:
	if _complete:return
	_complete=true
	apply(DURATIONS[style])
	var transform: Transform2D=page._canvas.get_global_transform_with_canvas()
	_surface.remove_child(page)
	get_tree().root.add_child(page)
	get_tree().current_scene=page
	page._defer_deal=false
	page._transitioning=false
	# Unlock the already-landed cards without recalculating their coordinates.
	for button in page._card_buttons.values():button.disabled=false
	# The very same scene and cards transfer to the tree, with no texture swap.
	assert(page._canvas.get_global_transform_with_canvas().is_equal_approx(transform))
	page._message.show()
	if is_instance_valid(_live_source):_live_source.queue_free()
	get_tree().scene_changed.emit()
	finished.emit()
	queue_free()

static func sample(which: int,seconds: float) -> Dictionary:
	var t:=seconds-ENTRY_AT
	var p:=clampf(t/.96,0,1)
	var ease:=1-pow(1-p,3)
	var paper_offset:=Vector2.ZERO
	var open:=ease
	var angle:=0.0
	var victory_offset:=Vector2.ZERO
	var victory_zoom:=1.0
	var victory_alpha:=1.0
	match which:
		0:
			# Compact closed roll rises from the victory stroke, then unrolls.
			paper_offset.y=80*(1-ease)
			victory_offset.y=-270*smoothstep(0,.70,t)
			victory_zoom=lerpf(1,.45,smoothstep(0,.70,t))
			victory_alpha=1-smoothstep(.10,.60,t)
		1:
			# Constant-scale pen-and-paper wipe, never stretches the paper texture.
			open=smoothstep(0,1.08,t)
			victory_offset.x=480*pow(clampf(t/.66,0,1),2)
			victory_offset.y=-45*smoothstep(0,.66,t)
			victory_alpha=1-smoothstep(.08,.66,t)
		2:
			# Entire open sheet lifts as a paper stage; it never grows vertically.
			open=1.0
			var lift:=1-pow(1-clampf(t/1.10,0,1),3)
			paper_offset=Vector2(0,1180*(1-lift))
			angle=deg_to_rad(-1.6)*(1-lift)
			victory_offset.y=-80*smoothstep(0,.65,t)
			victory_zoom=lerpf(1,.84,smoothstep(0,.65,t))
			victory_alpha=1-smoothstep(.12,.68,t)
	var extra:=smoothstep(.70,1.10,t)
	return {"paper_offset":paper_offset,"open":open,"angle":angle,
		"victory_offset":victory_offset,"victory_zoom":victory_zoom,"victory_alpha":victory_alpha,
		"table_alpha":smoothstep(.38,.98,t),"extra":extra,"details":smoothstep(.72,1.04,t),
		"deal_time":seconds-float(DEAL_AT[which]),"show_page":t>=0,"sweep":which==1}

func apply(seconds: float) -> void:
	age=clampf(seconds,0,DURATIONS[style])
	var pose:=sample(style,age)
	page.visible=pose.show_page
	page._table_background.modulate.a=pose.table_alpha
	page._paper_root.position=pose.paper_offset
	page._paper_root.pivot_offset=Vector2(1024,576)
	page._paper_root.rotation=pose.angle
	page._art.open=pose.open;page._art.sweep=pose.sweep
	page._art.extra_alpha=pose.extra;page._art.detail_alpha=pose.details
	page._art.queue_redraw()
	page.sample_deal(pose.deal_time)
	page._message.hide()
	# The slate is still visible until paper covers the center; no final swap.
	_victory_surface.queue_redraw()

func _draw_victory() -> void:
	if age<1.0:return
	var fit:=minf(_surface.size.x/1920.0,_surface.size.y/1080.0)
	var v:=Victory.pose(age-1.0)
	var pose:=sample(style,age)
	var alpha: float=float(v.alpha)*float(pose.victory_alpha)
	if alpha<=0:return
	var center:=_surface.size*.5+(Vector2(v.offset)+Vector2(pose.victory_offset))*fit
	var extent:=Victory.ART.get_size()*(1020.0/Victory.ART.get_width())*float(v.zoom)*float(pose.victory_zoom)*fit
	_victory_surface.draw_texture_rect(Victory.ART,Rect2(center-extent*.5,extent),false,Color(1,1,1,alpha))
