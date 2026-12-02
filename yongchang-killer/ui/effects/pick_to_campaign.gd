extends CanvasLayer
## Shared by initial pick and the last reward round. Retains both pages until
## card collection and the useful entrance motion finish, without an idle tail.
signal finished(success: bool)
const Page=preload("res://ui/screens/map/run_map.tscn")
const Face=preload("res://ui/card_face.gd")
const Collect=preload("res://ui/effects/card_collection_motion.gd")
const OPEN_AT:=1.26
const FLIGHT_AT:=0.88
const FLIGHT_TIME:=0.56
const HANDOFF_AT:=FLIGHT_AT+.10+FLIGHT_TIME
const DURATION:=OPEN_AT+1.60
var age:=0.0
var _source: Node
var _target: Control
var _page_layer: Control
var _cards: Control
var _blocker: Control
var _groups: Array[Dictionary]=[]
var _complete:=false

func _ready() -> void:
	layer=110
	set_process(false)

func start(source: Control,definitions: Array,buttons: Array) -> void:
	_source=get_tree().current_scene
	_blocker=Control.new();_blocker.set_meta("responsive_ui_scaled",true)
	add_child(_blocker);_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_blocker.mouse_filter=Control.MOUSE_FILTER_STOP
	_page_layer=Control.new();_page_layer.set_meta("responsive_ui_scaled",true)
	_blocker.add_child(_page_layer);_page_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_target=Page.instantiate()
	_page_layer.add_child(_target)
	_target.set_process(false);_target._age=0.0
	_page_layer.hide()
	_target._entering=true
	_target._collection_incoming=true
	for definition in definitions:_target._collection_ids.append(definition.id)
	_target._refresh()
	_cards=Control.new();_cards.set_meta("responsive_ui_scaled",true)
	_cards.mouse_filter=Control.MOUSE_FILTER_IGNORE;_blocker.add_child(_cards)
	for group_index in definitions.size():
		var source_button: Control=buttons[group_index]
		var transform:=source_button.get_global_transform_with_canvas()
		var origin:=transform*(source_button.size*.5)
		var extent:=source_button.size
		if extent.x/extent.y>1.1:extent.x=extent.y*224.0/282.0
		var definition=definitions[group_index]
		var deck_index:=mini(group_index,4)
		for i in _target._deck_cards.size():
			if _target._deck_cards[i].id==definition.id:deck_index=mini(i,4);break
		var group:={"origin":origin,"extent":extent,"scale":transform.get_scale(),"angle":transform.get_rotation(),"cards":[],"slot":deck_index}
		_target._collection_slots[deck_index]=true
		for i in 3:
			var card:=Face.make_button(definition.id,definition.quality_id,extent,true)
			card.mouse_filter=Control.MOUSE_FILTER_IGNORE;card.pivot_offset=extent*.5
			_cards.add_child(card);group.cards.append(card)
		_groups.append(group)
		# Hide only the selected source, preserving every other layout slot.
		source_button.modulate.a=0.0
	_apply(0.0)
	set_process(true)

func _input(event: InputEvent) -> void:
	if not _complete and (event is InputEventMouseButton or event is InputEventKey):get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _complete:return
	if not is_instance_valid(_source) or get_tree().current_scene!=_source:
		_finish(false);return
	age=minf(age+delta,DURATION)
	_apply(age)
	if age>=DURATION:_finish(true)

func _apply(seconds: float) -> void:
	var page_time:=maxf(0,seconds-OPEN_AT)
	if seconds>=OPEN_AT:
		_page_layer.show()
		_target._age=minf(page_time,1.95)
		_target._update_positions();_target.queue_redraw()
		# The old candidates stay still. The new scroll and paper background take
		# over gradually while the card copies remain above both pages.
		_page_layer.modulate.a=smoothstep(OPEN_AT,OPEN_AT+.28,seconds)
	var viewport_size:=get_viewport().get_visible_rect().size
	var fit:=minf(viewport_size.x/2048.0,viewport_size.y/1152.0)
	var offset:=(viewport_size-Vector2(2048,1152)*fit)*.5
	for group in _groups:
		var slot_rect: Rect2=_target.deck_card_rect(int(group.slot))
		var destination:=offset+slot_rect.get_center()*fit
		for i in 3:
			var card: Control=group.cards[i]
			var start:=Collect.sample(Collect.Style.FLUTTER,i,minf(seconds,.38),group.origin,group.extent,group.scale,group.angle,group.origin,2)
			var launch:=FLIGHT_AT+float(2-i)*.05
			var p:=clampf((seconds-launch)/FLIGHT_TIME,0,1)
			var center: Vector2=start.center
			var scale_value: Vector2=start.scale
			var angle: float=start.rotation
			var alpha:=1.0
			if seconds>=launch:
				var begin: Vector2=Collect.sample(Collect.Style.FLUTTER,i,.38,group.origin,group.extent,group.scale,group.angle,group.origin,2).center
				var a:=begin+Vector2(-75,-110)*fit
				var b:=destination+Vector2(-200,-115-float(i-1)*35)*fit
				var travel:=p*p*(3-2*p)
				center=begin*pow(1-travel,3)+a*3*pow(1-travel,2)*travel+b*3*(1-travel)*travel*travel+destination*pow(travel,3)
				scale_value=group.scale.lerp(Vector2.ONE*fit*(slot_rect.size.x/group.extent.x),smoothstep(0,1,p))
				angle=lerp_angle(start.rotation,0,smoothstep(0,1,p))+.2*sin(p*PI)
				# Retire each copy exactly on landing. The last copy gives its
				# identical pose to the real tray card, without overlapping fades.
				alpha=0.0 if p>=1.0 else 1.0
			card.position=center-group.extent*.5;card.scale=scale_value;card.rotation=angle;card.modulate.a=alpha
	_target._collection_landed=seconds>=HANDOFF_AT

func _finish(success: bool) -> void:
	if _complete:return
	_complete=true
	var app:=get_node_or_null("/root/App")
	if success and is_instance_valid(_target):
		# Transfer the already-open actual scene, so it cannot replay or flash.
		_page_layer.remove_child(_target)
		get_tree().root.add_child(_target)
		get_tree().current_scene=_target
		_target._entering=false;_target._collection_incoming=false;_target._collection_landed=true
		# Keep the current pose on reparenting. Its tiny remaining settling motion
		# continues normally, rather than snapping the animation clock to its end.
		_target._update_positions();_target.queue_redraw();_target.set_process(true)
		if is_instance_valid(_source):_source.queue_free()
	if app!=null:app.pick_campaign_entry=null
	if success:get_tree().scene_changed.emit()
	finished.emit(success)
	queue_free()
