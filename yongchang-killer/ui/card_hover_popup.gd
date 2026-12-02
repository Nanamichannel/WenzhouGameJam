extends Control

## One immediate, click-through card inspector per viewport, including modal choice windows.
const Text = preload("res://ui/card_hover_text.gd")
const PACT_ICONS := {"A01":"ic_sac","A02":"ic_bookx","A03":"ic_round","A04":"ic_shop",
	"A05":"ic_atk","A06":"ic_spd","A07":"ic_loop","A08":"ic_life"}
const META := &"card_hover_popup"
const FRAME_PATH := "res://ui/art/card_hover_frame.png"
var title_label: Label
var skill_label: Label
var pact_rows: VBoxContainer
var _source: WeakRef
var _pointer := Vector2.ZERO
var _text := ""
var _right_held := false

static func attach(control: Control, card, db, retinue := false) -> void:
	control.tooltip_text=""
	control.set_meta("card_hover_id",str(card.id))
	control.mouse_entered.connect(func():
		if not control.is_inside_tree(): return
		var popup = shared(control.get_viewport())
		popup.present(control,card,db,retinue))
	control.mouse_exited.connect(func():
		if not control.is_inside_tree(): return
		var popup = shared(control.get_viewport())
		popup.dismiss(control))
	control.tree_exiting.connect(func():
		if control.get_viewport()!=null and control.get_viewport().has_meta(META):
			var popup=control.get_viewport().get_meta(META).get_ref()
			if popup!=null: popup.dismiss(control))

static func shared(viewport: Viewport):
	if viewport.has_meta(META):
		var existing=viewport.get_meta(META).get_ref()
		if existing!=null: return existing
	var layer:=CanvasLayer.new()
	layer.name="CardHoverLayer"
	layer.layer=120
	viewport.add_child(layer)
	var popup=load("res://ui/card_hover_popup.gd").new()
	layer.add_child(popup)
	viewport.set_meta(META,weakref(popup))
	return popup

static func attach_list(list: ItemList, definitions: Array, db) -> void:
	list.gui_input.connect(func(event):
		if not event is InputEventMouseMotion: return
		var index:=list.get_item_at_position(event.position,true)
		var popup=shared(list.get_viewport())
		if index<0 or index>=definitions.size() or definitions[index]==null:
			popup.dismiss(list)
			return
		if popup._source==null or popup._source.get_ref()!=list or int(list.get_meta("hover_index",-1))!=index:
			list.set_meta("hover_index",index)
			popup.present(list,definitions[index],db))
	list.mouse_exited.connect(func(): shared(list.get_viewport()).dismiss(list))

func _ready() -> void:
	set_meta("responsive_ui_scaled",true)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	process_mode=Node.PROCESS_MODE_ALWAYS
	var frame:=NinePatchRect.new()
	var texture:=AtlasTexture.new()
	texture.atlas=load(FRAME_PATH)
	texture.region=Rect2(135,175,1365,605)
	frame.texture=texture
	frame.patch_margin_left=440
	frame.patch_margin_right=90
	frame.patch_margin_top=230
	frame.patch_margin_bottom=100
	frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
	frame.set_meta("responsive_ui_scaled",true)
	add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_label=_label(44)
	title_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	title_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	title_label.position=Vector2(130,70)
	title_label.size=Vector2(1125,118)
	pact_rows=VBoxContainer.new()
	pact_rows.position=Vector2(110,245)
	pact_rows.add_theme_constant_override("separation",20)
	pact_rows.mouse_filter=Control.MOUSE_FILTER_IGNORE
	pact_rows.set_meta("responsive_ui_scaled",true)
	add_child(pact_rows)
	skill_label=_label(31)
	skill_label.position=Vector2(465,245)
	skill_label.size=Vector2(790,270)
	hide()
	set_process(false)
	get_viewport().size_changed.connect(_fit)

func _label(font_size: int) -> Label:
	var label:=Label.new()
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.set_meta("responsive_ui_scaled",true)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",Color("#51341f"))
	label.add_theme_font_size_override("font_size",font_size)
	add_child(label)
	return label

func present(source: Control, card, db, retinue := false) -> void:
	_source=weakref(source)
	_pointer=get_viewport().get_mouse_position()
	title_label.text=card.name
	_text=Text.describe(card,retinue)
	skill_label.text=_text
	for child in pact_rows.get_children():
		pact_rows.remove_child(child)
		child.queue_free()
	for id in card.pacts:
		var row:=HBoxContainer.new()
		row.mouse_filter=Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation",16)
		row.set_meta("responsive_ui_scaled",true)
		pact_rows.add_child(row)
		var icon:=TextureRect.new()
		icon.texture=load("res://Cailiao/UI/数字与符号/"+str(PACT_ICONS.get(str(id),"ic_flag"))+".png")
		icon.custom_minimum_size=Vector2(54,54)
		icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
		icon.set_meta("responsive_ui_scaled",true)
		row.add_child(icon)
		var name_label:=_label(34)
		remove_child(name_label)
		row.add_child(name_label)
		name_label.custom_minimum_size=Vector2(220,54)
		name_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		name_label.text=str(db.pacts.get(StringName(id),{}).get("name",id))
	if card.pacts.is_empty():
		var empty:=_label(32)
		remove_child(empty)
		pact_rows.add_child(empty)
		empty.text="无所属盟约" if card.quality_id!=&"item" else "道具"
	_fit()
	_right_held=Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	visible=_right_held
	set_process(true)

func dismiss(source: Control=null) -> void:
	if source!=null and _source!=null and _source.get_ref()!=source: return
	hide()
	_source=null
	set_process(false)

func _process(_delta: float) -> void:
	var source=_source.get_ref() if _source!=null else null
	if source==null or not source.is_inside_tree() or not source.is_visible_in_tree() or source.modulate.a<0.1:
		dismiss()
		return

func _input(event: InputEvent) -> void:
	if _source==null: return
	if event is InputEventMouseMotion:
		_pointer=event.position
		_place_near_pointer()
	elif event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_RIGHT:
			_right_held=event.pressed
			visible=_right_held
			if visible:_pointer=event.position;_place_near_pointer()
		elif event.pressed:
			dismiss()

func _fit() -> void:
	if skill_label==null or not is_inside_tree(): return
	var viewport_size:=get_viewport_rect().size
	var factor:=minf(0.64,minf((viewport_size.x-32.0)/1365.0,(viewport_size.y-32.0)/605.0))
	scale=Vector2.ONE*factor
	var font_size:=31
	var max_height:=minf(880.0,(viewport_size.y-32.0)/maxf(factor,0.1))
	var height:=605.0
	while true:
		skill_label.add_theme_font_size_override("font_size",font_size)
		var font:=skill_label.get_theme_font("font")
		var measured:=font.get_multiline_string_size(_text,HORIZONTAL_ALIGNMENT_LEFT,790,font_size,-1,
			TextServer.BREAK_MANDATORY|TextServer.BREAK_WORD_BOUND|TextServer.BREAK_ADAPTIVE).y
		height=maxf(605.0,measured+340.0)
		if height<=max_height or font_size<=25: break
		font_size-=1
	size=Vector2(1365,minf(height,max_height))
	skill_label.size=Vector2(790,size.y-330.0)
	_place_near_pointer()

func _place_near_pointer() -> void:
	var viewport_size:=get_viewport_rect().size
	var extent:=size*scale
	var margin:=16.0
	var gap:=Vector2(24,20)
	var point:=_pointer+gap
	position=point.clamp(Vector2.ONE*margin,viewport_size-extent-Vector2.ONE*margin)
