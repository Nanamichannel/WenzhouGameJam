extends Control

## M5 战后奖励：3 个不同名候选，领取 3 张同名进牌组，或跳过。
## 第 2 场有两轮；全部处理完后回准备或菜单。

const ContentDBScript = preload("res://content/content_db.gd")
const CardInfo = preload("res://ui/card_info.gd")
const Table = preload("res://ui/battle_table.gd")
const CardFace = preload("res://ui/card_face.gd")
const CardDeal = preload("res://ui/card_deal.gd")
const SelectionFx = preload("res://scripts/ui/card_selection_fx.gd")
const SELECTION_SOURCE = preload("res://ui/art/card_selection_source.res")
const SELECTION_TEMPLATES = preload("res://ui/art/card_selection_templates.tscn")
const ScrollArt=preload("res://ui/screens/reward/reward_scroll_art.gd")
const DealMotion=preload("res://ui/effects/initial_deal_candidates.gd")
const DESIGN:=Vector2(2048,1152)
const FONT=preload("res://ui/theme/fonts/STXINGKA.TTF")
var _canvas: Control
var _paper_root: Control
var _art: Control
var _table_background: TextureRect
var _defer_deal:=false
var _transitioning:=false
var _deal_tweens: Array[Tween]=[]
var _card_landings:={}
var _skip: Button
var _deck_button: Button
var _leaving := false

func _init() -> void:
	set_meta("responsive_ui_scaled",true)

var _service
var _content
var _title: Label
var _subtitle: Label
var _cards_box: Control
var _message: Label
var _confirm: Button
var _selected_id := ""
var _card_buttons := {}
var _selection_targets := {}
var _selection_stage: Node2D


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		_service = app.current_run
		_content = app.run_content()
	if _content == null:
		var db = ContentDBScript.new()
		db.load_all()
		_content = db

	_build_ui()
	_refresh()
	resized.connect(_fit)
	_fit()


func _build_ui() -> void:
	_canvas=Control.new();_native(_canvas);add_child(_canvas);_canvas.size=DESIGN
	_table_background=TextureRect.new();_native(_table_background)
	_table_background.texture=preload("res://ui/art/reward_scroll/table.png")
	_table_background.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	_table_background.size=DESIGN;_canvas.add_child(_table_background)
	_paper_root=Control.new();_native(_paper_root);_paper_root.size=DESIGN;_canvas.add_child(_paper_root)
	_art=ScrollArt.new();_art.size=DESIGN;_paper_root.add_child(_art)
	# A scroll keeps only the compact round count above the enlarged cards.
	_title=Label.new();_native(_title);_paper_root.add_child(_title);_title.hide()
	_subtitle=Label.new();_native(_subtitle);_paper_root.add_child(_subtitle);_subtitle.hide()
	_cards_box=Control.new();_native(_cards_box);_cards_box.size=DESIGN;_paper_root.add_child(_cards_box)
	_selection_stage=SELECTION_TEMPLATES.instantiate();_paper_root.add_child(_selection_stage);_selection_stage.hide()
	_confirm=_art_button(Rect2(780,952,470,122),"确认",_confirm_selection)
	_confirm.disabled=true
	_skip=_art_button(Rect2(181,1035,195,65),"跳过",_on_skip)
	_deck_button=_art_button(Rect2(1435,22,198,70),"查看牌组",_show_deck)
	_message=Label.new();_native(_message);_paper_root.add_child(_message)
	_message.position=Vector2(600,905);_message.size=Vector2(840,40)
	_message.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_message.add_theme_font_override("font",FONT);_message.add_theme_font_size_override("font_size",29)
	_message.add_theme_color_override("font_color",Color("#663c21"))

func _native(control: Control) -> void:
	control.set_meta("responsive_ui_scaled",true)
	control.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _art_button(rect: Rect2,label: String,callback: Callable) -> Button:
	var button:=Button.new();_native(button)
	button.position=rect.position;button.size=rect.size
	button.mouse_filter=Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	button.accessibility_name=label
	for state in ["normal","hover","pressed","disabled","focus"]:button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	button.pressed.connect(callback);_paper_root.add_child(button)
	return button

func _fit() -> void:
	var fit:=minf(size.x/DESIGN.x,size.y/DESIGN.y)
	_canvas.scale=Vector2.ONE*fit;_canvas.position=(size-DESIGN*fit)*.5

func play_deal() -> void:
	for tween in _deal_tweens:
		if tween.is_valid():tween.kill()
	_deal_tweens.clear()
	for i in _card_buttons.size():
		var id: String=_card_buttons.keys()[i]
		_deal_tweens.append(CardDeal.play_selected(self,_card_buttons[id],i,_card_landings[id]))

func sample_deal(seconds: float) -> void:
	var transform:=_cards_box.get_global_transform_with_canvas()
	for i in _card_buttons.size():
		var id: String=_card_buttons.keys()[i]
		var button: Button=_card_buttons[id]
		var target:=transform*(Vector2(_card_landings[id])+button.size*.5)
		var pose:=DealMotion.sample(DealMotion.DEFAULT_STYLE,i,seconds,target)
		button.pivot_offset=button.size*.5
		button.position=transform.affine_inverse()*pose.position-button.size*.5
		button.rotation=pose.rotation;button.scale=Vector2.ONE*pose.scale
		button.modulate.a=1.0 if pose.visible else 0.0
		button.disabled=seconds<DealMotion.start_time(0,i)+float(DealMotion.FLIGHT[0]) or _transitioning


func _refresh() -> void:
	_selected_id = ""
	_card_landings.clear()
	_card_buttons.clear()
	_selection_targets.clear()
	_confirm.disabled = true
	for child in _cards_box.get_children():
		_cards_box.remove_child(child)
		child.queue_free()

	if _service == null or _service.state == null or not _service.state.pending_reward:
		_title.text = "战后奖励"
		_subtitle.text = ""
		_message.text = "当前没有待领奖励"
		return

	_title.text = "第 %d 场 · 战后奖励" % int(_service.state.reward_source_battle)
	_subtitle.text = ""
	_message.text = ""
	_art.rounds=int(_service.state.reward_rounds_remaining)
	_art.gold=int(_service.state.gold)
	_art.card_count=_service.state.reward_candidates.size()
	_art.queue_redraw()

	var index := 0
	for raw_id in _service.state.reward_candidates:
		var card_id := str(raw_id)
		var card = _content.cards.get(StringName(card_id), null)
		if card == null:
			continue

		var button := CardFace.make_button(card.id, card.quality_id, Vector2(400, 503.57143), true)
		button.z_index = 2
		CardFace.set_text(button, card.name, "", CardInfo.preview_text(card, _content))
		CardInfo.attach_hover(button,card,_content)
		button.toggle_mode = true
		button.pressed.connect(_select_card.bind(card_id))
		_cards_box.add_child(button)
		_card_buttons[card_id] = button
		var target := Node2D.new()
		target.position = button.size * 0.5
		target.z_index = -1
		button.add_child(target)
		_selection_targets[card_id] = target
		_card_landings[card_id]=Vector2(512+496*index,550)-button.size*.5
		button.position=_card_landings[card_id]
		index += 1
	_fit()
	if _defer_deal:sample_deal(-1.0)
	else:play_deal()


func _select_card(card_id: String) -> void:
	if _leaving or _transitioning:
		return
	_selected_id = "" if _selected_id == card_id else card_id
	for id in _card_buttons:
		_card_buttons[id].set_pressed_no_signal(id == _selected_id)
		SelectionFx.clear(_selection_targets[id])
	if not _selected_id.is_empty():
		var card = _content.cards[StringName(_selected_id)]
		var target: Node2D = _selection_targets[_selected_id]
		SelectionFx.play(_selection_stage, SELECTION_SOURCE, card.quality_id, target,card.id,_card_buttons[_selected_id].size)
		var effect := target.get_node_or_null("SelectionEffect") as CanvasItem
		if effect != null:
			effect.z_as_relative = true
			effect.z_index = 0
	_confirm.disabled = _selected_id.is_empty()
	_message.text = ""


func _confirm_selection() -> void:
	if not _selected_id.is_empty():
		_on_claim(_selected_id)


func _on_claim(card_id: String) -> void:
	if _service == null or _leaving or _transitioning:
		return
	var hand: Array = _service.hand_cards()
	var result: Dictionary = _service.claim_reward(StringName(card_id))
	if bool(result.get("ok", false)):
		_leaving = true
		_confirm.disabled = true
		for button in _card_buttons.values():
			button.disabled = true
		SelectionFx.clear(_selection_targets[card_id])
		_selected_id = ""
		if not bool(result.get("more",false)) and not bool(result.get("complete",false)) and str(_service.state.result)!="win":
			# Domain settlement (including washing the old hand) has already run.
			# Reuse the initial-pick bridge for the last claimed bundle; earlier
			# reward rounds stay here and deal their next three candidates.
			get_node("/root/App").collect_into_campaign(self,[_content.cards[StringName(card_id)]],[_card_buttons[card_id]])
			return
		var collection := CardDeal.collect_from(self, _content.cards[StringName(card_id)], _card_buttons[card_id])
		await collection.finished
		_leaving = false
	_after(result, hand)


func _on_skip() -> void:
	if _service == null or _leaving or _transitioning:
		return
	var hand: Array = _service.hand_cards()
	_after(_service.skip_reward(), hand)


func _after(result: Dictionary, previous_hand: Array) -> void:
	if bool(result.get("more", false)):
		_refresh()
		return

	if bool(result.get("ok", false)) and (bool(result.get("done", false)) or bool(result.get("complete", false)) or bool(result.get("next", false))):
		_leaving = true
		await _animate_wash(previous_hand)
		if bool(result.get("complete", false)) or str(_service.state.result) == "win":
			get_tree().change_scene_to_file("res://ui/screens/summary/run_summary.tscn")
		else:
			get_tree().change_scene_to_file("res://ui/screens/map/run_map.tscn")
		return

	_message.text = str(result.get("reason", "操作失败"))


func _animate_wash(previous_hand: Array) -> void:
	var table := Table.new()
	add_child(table)
	var flight: Tween
	var index := 0
	for card in previous_hand:
		if card.zone != &"deck":
			continue
		var def = _service.def_of(card)
		var quality: String = str(def.quality_id) if card.kind == &"character" else "white"
		var source := Vector2(380 + 41 * index, 594)
		flight = table.fly_card(def.name, quality, source, Table.PILE, 0.045 * index, true)
		index += 1
	if flight != null:
		await flight.finished


func _on_menu() -> void:
	if _leaving or _transitioning:
		return
	get_tree().change_scene_to_file("res://app/main.tscn")


func _show_deck() -> void:
	if _leaving or _transitioning:
		return
	Table.show_run_deck(self, _service)
