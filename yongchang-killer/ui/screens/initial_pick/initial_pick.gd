extends Control

signal back_requested

const RunServiceScript = preload("res://domain/run/run_service.gd")
const CardInfo = preload("res://ui/card_info.gd")
const CardFace = preload("res://ui/card_face.gd")
const CardDeal = preload("res://ui/card_deal.gd")
const DealMotion = preload("res://ui/effects/initial_deal_candidates.gd")
const ACTION_FONT = preload("res://ui/theme/fonts/STXINGKA.TTF")
const ENTER_BUTTON = preload("res://ui/art/initial_pick/enter_campaign.png")
const BACK_BUTTON = preload("res://ui/art/initial_pick/back_menu.png")
const MAP_SCENE := "res://ui/screens/map/run_map.tscn"
const SelectionFx = preload("res://scripts/ui/card_selection_fx.gd")
const AE_SLOT_NAMES := [
	"金汤和 拷贝", "金王德 拷贝", "金史际 拷贝",
	"金王德", "金汤和", "金史际",
]
const AE_ENTRANCE := &"starter/entrance"
const AE_ENTRANCE_SECONDS := 2.6
const DEAL_GAP := 0.095
const DEAL_FLIGHT := 0.45
const DEAL_GROUP_PAUSE := 0.12
const AE_CONFIRM_SIZE := Vector2(364, 119)

var _draft = RunServiceScript.new()
var _selected: Array[String] = []
var _collecting := false
var _buttons: Dictionary = {}
var _confirm: Button
var _message: Label
var _ae_stage: Node2D
var _ae_player: AnimationPlayer
var _ae_source: Animation
var _entrance_finished := true
var _slots: Dictionary = {}
var _card_unlock_times: Dictionary[String, float] = {}
var _names: Dictionary = {}


func use_ae_stage(stage: Node2D) -> bool:
	if stage == null or not stage.has_node("矩形 1"):
		return false
	for slot_name in AE_SLOT_NAMES:
		if not stage.has_node(slot_name):
			return false
	var player := stage.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player == null or player.get_animation_list().is_empty():
		return false
	_ae_stage = stage
	_ae_player = player
	_ae_source = player.get_animation(player.get_animation_list()[0])
	return true


func close_ae_stage() -> void:
	set_process(false)
	_ae_stage.hide()
	_ae_player.stop()
	if _ae_player.animation_finished.is_connected(_on_entrance_finished):
		_ae_player.animation_finished.disconnect(_on_entrance_finished)
	if _ae_player.has_animation_library(&"starter"):
		_ae_player.remove_animation_library(&"starter")
	for slot in _slots.values():
		SelectionFx.clear(slot)
	for button in _buttons.values():
		button.queue_free()
	_confirm.queue_free()


func _ready() -> void:
	set_process(false)
	var app := get_node_or_null("/root/App")
	if _ae_stage != null:
		_build_ae_stage(app.content)
		return
	var db = app.draft_content() if app != null else null
	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)
	var title := "初始选卡"
	if db != null and not db.campaign_title.is_empty():
		title = "%s · %s" % [db.campaign_title, title]
	_add_label(column, title, 32)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)
	_message = _add_label(column, "", 16)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	var back := Button.new()
	back.text = "返回主菜单"
	back.custom_minimum_size = Vector2(286, 88)
	_style_action(back, false)
	back.pressed.connect(func():
		if not _collecting:
			get_tree().change_scene_to_file("res://app/main.tscn"))
	actions.add_child(back)
	_confirm = Button.new()
	_confirm.text = "进入关卡选择"
	_confirm.custom_minimum_size = AE_CONFIRM_SIZE
	_style_action(_confirm, true)
	_confirm.pressed.connect(_confirm_selection)
	actions.add_child(_confirm)

	var offers: Array = _draft.setup_initial_pick(db, randi())
	_refresh_selection()
	if offers.is_empty():
		_message.text = "无法生成候选：" + "、".join(_draft.errors)
		return
	for id in offers:
		var card = _draft.content_db.cards[StringName(id)]
		var button := _offer_button(id)
		button.custom_minimum_size = Vector2(370, 180)
		CardInfo.fill_button(button, card, db)
		grid.add_child(button)


func _build_ae_stage(db) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var offers: Array = _draft.setup_initial_pick(db, randi())
	var marker := _ae_stage.get_node("矩形 1") as Sprite2D
	marker.self_modulate.a = 0.0
	_confirm = _action("进入关卡选择", _confirm_selection, marker, Rect2(marker.offset, AE_CONFIRM_SIZE), true)
	var confirm_rect := Rect2(marker.position + marker.offset, AE_CONFIRM_SIZE)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_font_size_override("font_size", 24)
	_message.add_theme_color_override("font_outline_color", Color("#26170f"))
	_message.add_theme_constant_override("outline_size", 6)
	_place(_message, self, Rect2(confirm_rect.position - Vector2(0, 45), Vector2(AE_CONFIRM_SIZE.x, 38)))
	_action("返回主菜单", func():
		if not _collecting:
			back_requested.emit(), self, Rect2(30, 972, 286, 88))

	if offers.is_empty():
		_refresh_selection()
		_message.text = "无法生成候选：" + "、".join(_draft.errors)
		_ae_stage.show()
		return
	for index in offers.size():
		var id: String = offers[index]
		var slot := _ae_stage.get_node(AE_SLOT_NAMES[index]) as Node2D
		_slots[id] = slot
		_mount_card(_offer_button(id), slot, _draft.content_db.cards[StringName(id)], db)

	_entrance_finished = false
	_play_entrance()


func _offer_button(id: String) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.toggled.connect(_toggle_card.bind(id))
	_buttons[id] = button
	return button


func _mount_card(button: Button, slot: Node2D, card, db) -> void:
	# 原动画曾采样过自身透明度。入场副本统一驱动卡面和子控件的 modulate。
	slot.self_modulate.a = 1.0
	var bounds := Rect2(-162, -204, 324, 408)
	if slot is Polygon2D:
		var polygon := slot as Polygon2D
		bounds.position = polygon.offset
		bounds.size = polygon.polygon[2]
	elif slot is Sprite2D and (slot as Sprite2D).texture != null:
		bounds = (slot as Sprite2D).get_rect()
	button.flat = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.accessibility_name = card.name
	button.accessibility_description = CardInfo.preview_text(card, db)
	CardInfo.attach_hover(button,card,db)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, empty)
	_place(button, slot, bounds)

	if CardFace.has_authored_art(card.id):
		slot.self_modulate.a = 0.0
		var art := TextureRect.new()
		art.texture = CardFace._art_for(card.id, card.quality_id)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_place(art, button, Rect2(Vector2.ZERO, bounds.size))
		var name_tag := Label.new()
		button.add_child(name_tag)
		name_tag.hide()
		_names[String(card.id)] = name_tag
	else:
		_names[String(card.id)] = CardFace.mount_name(button, bounds.size, card.quality_id)


func _action(title: String, callback: Callable, parent: Node, bounds: Rect2, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = title
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_action(button, primary)
	button.pressed.connect(callback)
	_place(button, parent, bounds)
	return button


func _style_action(button: Button, primary: bool) -> void:
	button.set_meta("responsive_ui_scaled", true)
	button.add_theme_font_override("font", ACTION_FONT)
	button.add_theme_font_size_override("font_size", 34 if primary else 32)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := StyleBoxTexture.new()
		style.texture = ENTER_BUTTON if primary else BACK_BUTTON
		style.content_margin_left = 24.0
		style.content_margin_right = 24.0
		match state:
			"hover": style.modulate_color = Color(1.06, 1.04, 0.97)
			"pressed": style.modulate_color = Color(0.88, 0.80, 0.66)
			"disabled": style.modulate_color = Color(0.75, 0.72, 0.65, 0.82)
		button.add_theme_stylebox_override(state, style)
		button.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state,
			Color("#8c765a") if state == "disabled" else Color("#63351d"))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _place(control: Control, parent: Node, bounds: Rect2) -> void:
	control.set_meta("responsive_ui_scaled", true)
	parent.add_child(control)
	control.position = bounds.position
	control.size = bounds.size


static func deal_start(index:int) -> float:
	# Finish the first three, breathe briefly, then deal the second three.
	return DealMotion.start_time(DealMotion.DEFAULT_STYLE,index)


func _play_entrance() -> void:
	SelectionFx.hide_templates(_ae_stage)
	var entrance := Animation.new()
	entrance.length=deal_start(AE_SLOT_NAMES.size()-1)+DEAL_FLIGHT
	_card_unlock_times.clear()
	for index in AE_SLOT_NAMES.size():
		var slot_name: String=AE_SLOT_NAMES[index]
		var source_track:=_ae_source.find_track(NodePath(slot_name+":position"),Animation.TYPE_VALUE)
		var landing:Vector2=_ae_source.value_track_interpolate(source_track,AE_ENTRANCE_SECONDS)
		var start:Vector2=DealMotion.sample(DealMotion.DEFAULT_STYLE,index,deal_start(index),landing).position
		var delay:=deal_start(index)
		var position_track:=entrance.add_track(Animation.TYPE_VALUE)
		entrance.track_set_path(position_track,NodePath(slot_name+":position"))
		entrance.track_insert_key(position_track,0.0,start)
		var rotation_track:=entrance.add_track(Animation.TYPE_VALUE)
		entrance.track_set_path(rotation_track,NodePath(slot_name+":rotation"))
		var angle:float=DealMotion.sample(DealMotion.DEFAULT_STYLE,index,delay,landing).rotation
		entrance.track_insert_key(rotation_track,0.0,angle)
		# Use the exact selected preview curve with 120fps samples.
		for frame in 55:
			var time:=delay+float(frame)/54.0*DEAL_FLIGHT
			var pose:=DealMotion.sample(DealMotion.DEFAULT_STYLE,index,time,landing)
			entrance.track_insert_key(position_track,time,pose.position)
			entrance.track_insert_key(rotation_track,time,pose.rotation)
		var alpha_track:=entrance.add_track(Animation.TYPE_VALUE)
		entrance.track_set_path(alpha_track,NodePath(slot_name+":modulate:a"))
		entrance.track_set_interpolation_type(alpha_track,Animation.INTERPOLATION_NEAREST)
		entrance.track_insert_key(alpha_track,0.0,1.0 if index==0 else 0.0)
		entrance.track_insert_key(alpha_track,delay,1.0)
		for id in _slots:
			if _slots[id].name==slot_name:_card_unlock_times[id]=delay+DEAL_FLIGHT
	_refresh_selection()
	var library := AnimationLibrary.new()
	library.add_animation(&"entrance", entrance)
	_ae_player.add_animation_library(&"starter", library)
	_ae_player.animation_finished.connect(_on_entrance_finished)
	_ae_player.play(AE_ENTRANCE,-1.0,1.0)
	_ae_player.seek(0.0, true)
	_ae_stage.show()
	set_process(true)


func _process(_delta: float) -> void:
	var time := _ae_player.current_animation_position
	var changed := false
	for id in _card_unlock_times.keys():
		var slot: Node2D = _slots[id]
		if time >= _card_unlock_times[id] and slot.modulate.a >= 0.95:
			_card_unlock_times.erase(id)
			changed = true
	if changed:
		_refresh_selection()
	if _card_unlock_times.is_empty():
		set_process(false)


func _on_entrance_finished(animation: StringName) -> void:
	if animation == AE_ENTRANCE:
		_entrance_finished = true
		_card_unlock_times.clear()
		set_process(false)
		_refresh_selection()


func _add_label(parent: Control, label_text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = label_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _toggle_card(pressed: bool, id: String) -> void:
	if _collecting:
		return
	if _card_unlock_times.has(id):
		_refresh_selection()
		return
	if pressed and not _selected.has(id) and _selected.size() < RunServiceScript.STARTER_PICK_COUNT:
		_selected.append(id)
		var card = _draft.content_db.cards[StringName(id)]
		var button: Button=_buttons[id]
		if _slots.has(id):
			SelectionFx.play(_ae_stage,_ae_source,card.quality_id,_slots[id],card.id,button.size,button.position+button.size*.5)
		else:
			var target:=button.get_node_or_null("SelectionAnchor") as Node2D
			if target==null:
				target=Node2D.new();target.name="SelectionAnchor";target.z_index=-1;button.add_child(target)
			target.position=button.size*.5
			SelectionFx.play(null,null,card.quality_id,target,card.id,button.size)
	elif not pressed:
		_selected.erase(id)
		if _slots.has(id):
			SelectionFx.clear(_slots[id])
		else:
			var target:=_buttons[id].get_node_or_null("SelectionAnchor") as Node2D
			if target!=null:SelectionFx.clear(target)
	_refresh_selection()


func _refresh_selection() -> void:
	var full := _selected.size() == RunServiceScript.STARTER_PICK_COUNT
	for id in _buttons:
		var button: Button = _buttons[id]
		var selected := _selected.has(id)
		button.set_pressed_no_signal(selected)
		button.disabled = _card_unlock_times.has(id) or (full and not selected)
		if _names.has(id):
			var card = _draft.content_db.cards[StringName(id)]
			_names[id].text = "%s\n%s" % [card.name, "已选" if selected else card.quality]
	_confirm.disabled = not full
	_message.text = ""


func _confirm_selection() -> void:
	if _collecting:
		return
	var app := get_node_or_null("/root/App")
	if app == null:
		return
	var outcome: Dictionary = _draft.confirm_initial_pick(_selected)
	if not outcome.ok:
		_message.text = str(outcome.reason)
		return
	app.current_run = _draft
	app.pending_battle = null
	_collecting = true
	_confirm.disabled = true
	# Retain its layout slot so the standalone grid's unused cards cannot shift.
	_message.modulate.a = 0.0
	if _ae_stage != null:
		# Freeze candidates in place; only selected slots are replaced by collection copies.
		_ae_player.pause()
		set_process(false)
	for button in _buttons.values():
		button.disabled = true
	var definitions: Array=[]
	var sources: Array=[]
	for index in _selected.size():
		var id := StringName(_selected[index])
		definitions.append(_draft.content_db.cards[id])
		sources.append(_buttons[str(id)])
		if _slots.has(str(id)):
			SelectionFx.clear(_slots[str(id)])
		else:
			var target:=_buttons[str(id)].get_node_or_null("SelectionAnchor") as Node2D
			if target!=null:SelectionFx.clear(target)
	app.collect_into_campaign(self,definitions,sources)


