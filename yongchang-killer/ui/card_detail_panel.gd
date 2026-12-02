extends PanelContainer
## A fixed screen-space inspector shared by preparation and battle.

signal close_requested

const Face = preload("res://ui/card_face.gd")
const Info = preload("res://ui/card_info.gd")
const ICON_ROOT := "res://Cailiao/UI/数字与符号/"
const PACT_ICONS := {"A01":"ic_sac", "A02":"ic_bookx", "A03":"ic_round", "A04":"ic_shop",
	"A05":"ic_atk", "A06":"ic_spd", "A07":"ic_loop", "A08":"ic_life"}
const POINTER_OPACITY := 0.12
const POINTER_FADE_SPEED := 10.0
var active := false
var title_label: Label
var star_label: Label
var stats_label: Label
var art: TextureRect
var pacts_label: Label
var pacts_row: HBoxContainer
var skill_label: Label
var battle_label: Label
var footer_label: Label
var _reveal := 0.0
var _has_content := false
var _pact_ids: Array = []
var _pointer_opacity := 1.0
var _viewport_pointer := Vector2.ZERO
var _scroll: ScrollContainer


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	_viewport_pointer = get_viewport().get_mouse_position()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 14
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("#30251fe8")
	surface.border_color = Color("#a88b5b")
	surface.border_width_right = 2
	surface.set_content_margin_all(18)
	surface.set_corner_radius_all(5)
	add_theme_stylebox_override("panel", surface)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 9)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	star_label = _label(header, "", 42, Color("#fff6dc"))
	star_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label = _label(body, "", 26, Color.WHITE)
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)
	var portrait := HBoxContainer.new()
	portrait.add_theme_constant_override("separation", 12)
	content.add_child(portrait)
	stats_label = _label(portrait, "", 21, Color("#eee1ca"))
	stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_label.custom_minimum_size.x = 218
	art = TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(192,242)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.add_child(art)
	var divider := HSeparator.new()
	content.add_child(divider)
	pacts_row = HBoxContainer.new()
	pacts_row.add_theme_constant_override("separation", 10)
	content.add_child(pacts_row)
	pacts_label = _label(content, "", 20, Color("#dec287"))
	pacts_label.hide()
	_label(content, "卡牌专属技能", 22, Color("#e8c88e"))
	skill_label = _label(content, "", 21, Color("#f3e9d9"))
	content.add_child(HSeparator.new())
	_label(content, "战斗技能", 22, Color("#e8c88e"))
	battle_label = _label(content, "", 21, Color("#f3e9d9"))
	footer_label = _label(content, "", 18, Color("#c6b8a4"))
	_mark_native(self)
	get_viewport().size_changed.connect(_fit)
	_fit()
	modulate.a = 0.0
	hide()
	set_process(false)


func _process(delta: float) -> void:
	# Geometry works even when every child ignores GUI hit testing.
	var local_pointer := get_global_transform_with_canvas().affine_inverse() * _viewport_pointer
	var hovering := Rect2(Vector2.ZERO, size).has_point(local_pointer)
	var target := POINTER_OPACITY if hovering else 1.0
	_pointer_opacity = move_toward(_pointer_opacity, target, delta * POINTER_FADE_SPEED)
	modulate.a = _reveal * _pointer_opacity


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_viewport_pointer = event.position
	if active and is_visible_in_tree() and event is InputEventMouseButton and event.pressed \
			and get_global_rect().has_point(event.position):
		# Read long descriptions with the wheel while left/right clicks keep going to the map.
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll.scroll_vertical += 72
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll.scroll_vertical -= 72


func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _mark_native(node: Node) -> void:
	if node is Control:
		node.set_meta("responsive_ui_scaled", true)
		# Containers, scrollbars and newly created pact badges must also pass clicks through.
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_mark_native(child)


func _fit() -> void:
	var extent := get_viewport_rect().size
	var factor := extent.y / 1080.0
	scale = Vector2.ONE * factor
	position = Vector2(24.0 - (1.0-_reveal)*20.0, 112.0) * factor
	size = Vector2(510.0, extent.y/factor-136.0)


func present() -> void:
	active = true
	_has_content = true
	show()
	set_process(true)


func dismiss() -> void:
	active = false


func set_reveal(amount: float) -> void:
	_reveal = clampf(amount, 0.0, 1.0)
	modulate.a = _reveal * _pointer_opacity
	visible = _has_content and _reveal > 0.001
	set_process(visible)
	_fit()


func show_character(def, db, stars: int, attributes: String, retinue: bool = false,
	footer: String = "", battle_status: String = "") -> void:
	title_label.text = def.name + (" · 召集单位" if retinue else "")
	title_label.add_theme_color_override("font_color", Info.name_color(def.quality_id))
	star_label.text = "★".repeat(maxi(1, stars))
	stats_label.text = attributes.replace(" · ", "\n")
	art.texture = Face._art_for(def.id, def.quality_id)
	art.show()
	var sections := Info.skill_sections(def, retinue)
	skill_label.text = sections.card
	battle_label.text = sections.battle
	if not battle_status.is_empty():
		battle_label.text += "\n" + battle_status
	footer_label.text = footer
	_set_pacts(def, db)
	present()


func show_other(title: String, attributes: String, skill: String, category: String = "单位") -> void:
	title_label.text = title
	title_label.add_theme_color_override("font_color", Color("#fff6dc"))
	star_label.text = category
	stats_label.text = attributes.replace(" · ", "\n")
	art.texture = null
	art.hide()
	_clear_pacts()
	skill_label.text = skill
	battle_label.text = "自动行动"
	footer_label.text = ""
	present()


func _clear_pacts() -> void:
	_pact_ids = []
	for child in pacts_row.get_children():
		pacts_row.remove_child(child)
		child.queue_free()


func _set_pacts(def, db) -> void:
	if _pact_ids == Array(def.pacts) and pacts_row.get_child_count() > 0:
		return
	_clear_pacts()
	_pact_ids = Array(def.pacts).duplicate()
	pacts_label.text = Info.pacts_text(def, db)
	if def.pacts.is_empty():
		_label(pacts_row, "无盟约", 20, Color("#c6b8a4"))
	for id in def.pacts:
		var badge := HBoxContainer.new()
		badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pacts_row.add_child(badge)
		var icon := TextureRect.new()
		icon.texture = load(ICON_ROOT + str(PACT_ICONS.get(str(id), "ic_flag")) + ".png")
		icon.custom_minimum_size = Vector2(38,38)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var paper := StyleBoxFlat.new()
		paper.bg_color = Color("#ead6af")
		paper.set_content_margin_all(4)
		paper.set_corner_radius_all(4)
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", paper)
		frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.add_child(frame)
		frame.add_child(icon)
		var name := _label(badge, str(db.pacts.get(StringName(id), {}).get("name", id)), 21, Color("#f1dfbd"))
		name.custom_minimum_size.x = 70
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mark_native(pacts_row)
