extends Control

## M6 商店：6 个人物 + 3 个道具，购买、出售手牌/道具、免费/付费刷新。

const ContentDBScript = preload("res://content/content_db.gd")
const CardInfo = preload("res://ui/card_info.gd")
const Table = preload("res://ui/battle_table.gd")
const CardFace = preload("res://ui/card_face.gd")
const CardDeal = preload("res://ui/card_deal.gd")

var _service
var _content
var _title: Label
var _gold: Label
var _card_grid: GridContainer
var _item_box: HBoxContainer
var _sell_box: HBoxContainer
var _refresh_button: Button
var _message: Label
var _character_details: ConfirmationDialog
var _character_name: Label
var _character_pacts: Label
var _character_stats: Label
var _character_skill: Label
var _character_action: Callable
var _offer_signature := ""
var _offer_buttons := {}


func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app != null:
		_service = app.current_run
		_content = app.run_content()
	if _content == null:
		var db = ContentDBScript.new()
		db.load_all()
		_content = db

	if _service != null:
		_service.ensure_shop()

	_build_ui()
	_refresh()
	if _service != null:
		_service.choice_changed.connect(_refresh)


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#0e1014")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_title = Label.new()
	_title.position = Vector2(0, 10)
	_title.custom_minimum_size = Vector2(1280, 34)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 28)
	_title.add_theme_color_override("font_color", Color(0.92, 0.94, 0.97))
	add_child(_title)

	_gold = Label.new()
	_gold.position = Vector2(40, 49)
	_gold.add_theme_font_size_override("font_size", 18)
	_gold.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	add_child(_gold)
	var deck_button := Button.new()
	deck_button.text = "查看卡组"
	deck_button.position = Vector2(1120, 46)
	deck_button.custom_minimum_size = Vector2(120, 38)
	deck_button.pressed.connect(_show_deck)
	add_child(deck_button)

	_card_grid = GridContainer.new()
	_card_grid.position = Vector2(40, 79)
	_card_grid.columns = 3
	_card_grid.add_theme_constant_override("h_separation", 12)
	_card_grid.add_theme_constant_override("v_separation", 10)
	add_child(_card_grid)

	_section("道具", Vector2(40, 499))
	_item_box = HBoxContainer.new()
	_item_box.position = Vector2(40, 523)
	_item_box.add_theme_constant_override("separation", 12)
	add_child(_item_box)

	_section("出售手牌 / 道具", Vector2(40, 587))
	var sell_scroll := ScrollContainer.new()
	sell_scroll.position = Vector2(40, 611)
	sell_scroll.size = Vector2(1200, 54)
	sell_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sell_scroll)
	_sell_box = HBoxContainer.new()
	_sell_box.add_theme_constant_override("separation", 8)
	sell_scroll.add_child(_sell_box)

	_refresh_button = Button.new()
	_refresh_button.position = Vector2(40, 672)
	_refresh_button.custom_minimum_size = Vector2(240, 36)
	_refresh_button.pressed.connect(_on_refresh)
	add_child(_refresh_button)

	var close := Button.new()
	close.text = "返回准备"
	close.position = Vector2(296, 672)
	close.custom_minimum_size = Vector2(160, 36)
	close.pressed.connect(_on_close)
	add_child(close)

	_message = Label.new()
	_message.position = Vector2(476, 676)
	_message.custom_minimum_size = Vector2(760, 24)
	_message.add_theme_font_size_override("font_size", 13)
	_message.add_theme_color_override("font_color", Color(0.95, 0.65, 0.45))
	add_child(_message)
	_build_character_details()


func _build_character_details() -> void:
	_character_details = ConfirmationDialog.new()
	_character_details.title = "人物详情"
	_character_details.hide()
	_character_details.transient = true
	_character_details.exclusive = true
	_character_details.get_cancel_button().text = "关闭"
	_character_details.confirmed.connect(_confirm_character_action)
	_character_details.canceled.connect(func(): _character_action = Callable())
	add_child(_character_details)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(430, 270)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_character_details.add_child(scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 9)
	scroll.add_child(details)
	_character_name = CardInfo.add_label(details, "", 22, Color.WHITE)
	_character_pacts = CardInfo.add_label(details, "", 15, Color("#dec287"))
	_character_stats = CardInfo.add_label(details, "", 15, Color("#b5c3d8"))
	_character_skill = CardInfo.add_label(details, "", 16, Color("#e1e5ee"))


func _section(text: String, position: Vector2) -> void:
	var label := Label.new()
	label.text = text
	label.position = position
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
	add_child(label)


func _refresh() -> void:
	var signature := ""
	if _service != null and _service.state != null:
		for offer in _service.state.shop_offers:
			if str(offer.get("kind", "")) == "card":
				signature += str(offer.get("defId", "")) + ":" + str(offer.get("price", 0)) + ";"
	var redeal := signature != _offer_signature
	_offer_signature = signature
	if redeal:
		for child in _card_grid.get_children():
			_card_grid.remove_child(child)
			child.queue_free()
		_offer_buttons.clear()
	for child in _item_box.get_children():
		_item_box.remove_child(child)
		child.queue_free()
	for child in _sell_box.get_children():
		_sell_box.remove_child(child)
		child.queue_free()

	if _service == null or _service.state == null or not _service.state.shop_active:
		_title.text = "商店"
		_gold.text = ""
		_refresh_button.text = "刷新"
		_refresh_button.disabled = true
		_message.text = "本场不开放商店"
		return

	_title.text = "商店 — 第 %d 场" % int(_service.state.battle_index)
	_gold.text = "金币 %d" % int(_service.state.gold)
	_refresh_button.disabled = false
	_refresh_button.text = _refresh_text()
	_message.text = ""

	for index in range(_service.state.shop_offers.size()):
		var offer: Dictionary = _service.state.shop_offers[index]
		if str(offer.get("kind", "")) == "card":
			if not redeal and _offer_buttons.has(index):
				var existing: Button = _offer_buttons[index]
				existing.disabled = bool(offer.get("sold", false))
				existing.modulate = Color(0.5, 0.5, 0.5) if existing.disabled else Color.WHITE
				var caption: Label = existing.get_meta("offer_caption")
				caption.text = "%s\n%d 金 · 三张%s" % [str(offer.get("name", "")), int(offer.get("price", 0)), " · 已售出" if existing.disabled else ""]
				continue
			var slot := Control.new()
			slot.custom_minimum_size = Vector2(392, 204)
			_card_grid.add_child(slot)
			var sold := bool(offer.get("sold", false))
			var card = _content.cards.get(StringName(offer.get("defId", "")))
			var button := CardFace.make_button(StringName(offer.get("defId", "")), card.quality_id if card != null else &"white", Vector2(213, 268.5), true)
			var price := "%d 金 · 三张" % int(offer.get("price", 0))
			if sold:
				price += " · 已售出"
			if card != null:
				CardFace.set_text(button, card.name, "", CardInfo.preview_text(card, _content))
				CardInfo.attach_hover(button,card,_content)
			else:
				button.text = "%s\n%s" % [offer.get("name", ""), price]
			button.pressed.connect(_inspect_offer.bind(index))
			slot.add_child(button)
			button.disabled = sold
			_offer_buttons[index] = button
			var caption := Label.new()
			caption.text = "%s\n%s" % [card.name if card != null else str(offer.get("name", "")), price]
			caption.position = Vector2(160, 70)
			caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(caption)
			button.set_meta("offer_caption", caption)
			CardDeal.play(self, button, _offer_buttons.size() - 1, Vector2(12, 12))
		else:
			var button := Button.new()
			button.custom_minimum_size = Vector2(260, 62)
			var sold := bool(offer.get("sold", false))
			var item = _content.items.get(StringName(str(offer.get("defId", ""))), null)
			var effect := str(item.effect) if item != null else ""
			button.text = "%s\n%d 金  3 张%s\n%s" % [
				str(offer.get("name", "")),
				int(offer.get("price", 0)),
				"  [已售出]" if sold else "",
				effect,
			]
			button.disabled = sold
			button.pressed.connect(_on_buy.bind(index))
			if item!=null: CardInfo.attach_hover(button,item,_content)
			_item_box.add_child(button)

	for card in _service.hand_cards():
		var def = _service.def_of(card)
		if def == null:
			continue
		var label := "道具" if card.kind == &"item" else ("二星" if card.star >= 2 else "一星")
		var button := Button.new()
		button.custom_minimum_size = Vector2(170, 42)
		button.text = "卖 %s %s\n%d 金" % [
			def.name,
			label,
			_service.card_sell_price(card),
		]
		if card.kind == &"character":
			CardInfo.color_button(button, def.quality_id)
			button.pressed.connect(_inspect_hand_card.bind(card.uid))
		else:
			button.pressed.connect(_on_sell_card.bind(card.uid))
		CardInfo.attach_hover(button,def,_content,card.is_retinue)
		_sell_box.add_child(button)


func _inspect_offer(index: int) -> void:
	var offer: Dictionary = _service.state.shop_offers[index]
	var card = _content.cards.get(StringName(offer.get("defId", "")))
	if card == null:
		return
	var price := int(offer.get("price", 0))
	var sold := bool(offer.get("sold", false))
	var affordable: bool = _service.state.gold >= price
	var action_text := "购买三张 · %d 金" % price
	if sold:
		action_text = "已售出"
	elif not affordable:
		action_text = "金币不足 · %d 金" % price
	_show_character_details(card, CardInfo.base_attributes(card, _service.state.stat_scale), CardInfo.skill_text(card),
		action_text, _on_buy.bind(index) if not sold and affordable else Callable())


func _inspect_hand_card(uid: int) -> void:
	var card = _service.card(uid)
	var definition = _service.def_of(card)
	if definition == null or card.kind != &"character":
		return
	var action_text := "出售 · 获得 %d 金" % _service.card_sell_price(card)
	_show_character_details(definition, CardInfo.waiting_attributes(_service.battle_unit_row(card)),
		CardInfo.skill_text(definition, card.is_retinue), action_text, _on_sell_card.bind(uid))


func _show_character_details(card, attributes: String, skill: String, action_text: String, action: Callable) -> void:
	_character_name.text = card.name
	_character_name.add_theme_color_override("font_color", CardInfo.name_color(card.quality_id))
	_character_pacts.text = CardInfo.pacts_text(card, _content)
	_character_stats.text = attributes
	_character_skill.text = skill
	_character_action = action
	_character_details.ok_button_text = action_text
	_character_details.get_ok_button().disabled = not action.is_valid()
	_character_details.popup_centered()


func _confirm_character_action() -> void:
	var action := _character_action
	_character_action = Callable()
	if action.is_valid():
		action.call()


func _refresh_text() -> String:
	if int(_service.state.free_rerolls) > 0:
		return "刷新（免费 ×%d）" % int(_service.state.free_rerolls)
	var cost: int = 5 * (int(_service.state.paid_rerolls) + 1)
	return "刷新（%d 金）" % cost


func _on_buy(index: int) -> void:
	if _service == null:
		return
	var offer: Dictionary = _service.state.shop_offers[index].duplicate()
	var result = _service.buy_offer(index)
	_refresh()
	_message.text = "购买成功" if bool(result.get("ok", false)) else str(result.get("reason", "购买失败"))
	if bool(result.get("ok", false)) and str(offer.get("kind", "")) == "card":
		_animate_purchase(offer)


func _animate_purchase(offer: Dictionary) -> void:
	var card = _content.cards.get(StringName(offer.get("defId", "")))
	if card == null:
		return
	CardDeal.collect_bundle(self, card)


func _on_sell_card(uid: int) -> void:
	if _service == null:
		return
	var result = _service.sell_card(uid)
	_refresh()
	if bool(result.get("ok", false)):
		_message.text = "出售获得 %d 金" % int(result.get("price", 0))
	else:
		_message.text = str(result.get("reason", "出售失败"))


func _on_refresh() -> void:
	if _service == null:
		return
	var result = _service.refresh_shop()
	if bool(result.get("ok", false)):
		_offer_signature = ""
	_refresh()
	if bool(result.get("ok", false)):
		_message.text = "已刷新"
	else:
		_message.text = str(result.get("reason", "刷新失败"))


func _on_close() -> void:
	get_tree().change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")


func _show_deck() -> void:
	Table.show_run_deck(self, _service)
