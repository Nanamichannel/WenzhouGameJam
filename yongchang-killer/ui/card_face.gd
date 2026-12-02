extends RefCounted

const CardInfo = preload("res://ui/card_info.gd")
const SHI_JI = preload("res://Cailiao/UI/卡牌/金史际.png")
const TANG_HE = preload("res://Cailiao/UI/卡牌/金汤和.png")
const WANG_DE = preload("res://Cailiao/UI/卡牌/金王德.png")
const RIBBON_SHADER = preload("res://ui/hand_card_ribbon.gdshader")

const CARD_SIZE := Vector2(224, 282)
const CARD_ART_DIR := "res://Cailiao/UI/卡牌/独立卡面/"
const AUTHORED_IDS := ["B01", "B02", "B03", "B04", "B05", "B06", "B07", "B08",
	"B09", "B10", "B11", "B12", "B13", "B14", "B15", "B16", "B17", "B18", "B19", "B20", "B21", "B22", "B23",
	"B24", "B25", "B26", "B27", "B28", "B29", "B30", "B31", "B32"]


static func make_button(def_id: StringName, quality: StringName, extent: Vector2 = CARD_SIZE, ribbon := false) -> Button:
	var button := Button.new()
	button.set_meta("responsive_ui_scaled", true)
	button.custom_minimum_size = extent
	button.size = extent
	button.flat = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	CardInfo.color_button(button, quality)
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, empty)

	var art := TextureRect.new()
	art.texture = _art_for(def_id, quality)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_meta("responsive_ui_scaled", true)
	button.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if has_authored_art(def_id):
		var tag := Label.new()
		button.add_child(tag)
		tag.hide()
		button.set_meta("name_tag", tag)
		button.set_meta("status_tag", _ribbon_label(button,
			Rect2(extent * Vector2(0.62, 0.10), extent * Vector2(0.25, 0.075)), Color("#452a18"), 11))
	elif ribbon:
		var material := ShaderMaterial.new()
		material.shader = RIBBON_SHADER
		art.material = material
		var name_color := Color("#284756") if quality == &"blue" else Color("#452a18")
		var tag := _ribbon_label(button, Rect2(extent * Vector2(0.20, 0.638), extent * Vector2(0.60, 0.129)), name_color, 20)
		tag.rotation_degrees = 7.0
		button.set_meta("name_tag", tag)
		button.set_meta("status_tag", _ribbon_label(button,
			Rect2(extent * Vector2(0.20, 0.804), extent * Vector2(0.60, 0.09)), name_color, 15))
	else:
		button.set_meta("name_tag", mount_name(button, extent, quality, extent.x / 324.0))
	return button


static func set_text(button: Button, title: String, status: String, details: String) -> void:
	var tag := button.get_meta("name_tag") as Label
	var status_tag := button.get_meta("status_tag", null) as Label if button.has_meta("status_tag") else null
	if status_tag != null:
		tag.text = title
		tag.add_theme_font_size_override("font_size", mini(20, floori((tag.size.x - 5.0) / maxf(1.0, title.length()))))
		status_tag.text = status
	else:
		tag.text = "%s\n%s" % [title, status]
	button.accessibility_name = title
	button.accessibility_description = details


static func _ribbon_label(parent: Control, rect: Rect2, color: Color, font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	_place(label, parent, rect)
	label.pivot_offset = rect.size * 0.5
	return label


static func mount_name(parent: Control, extent: Vector2, quality: StringName, text_scale: float = 1.0) -> Label:
	var plaque := Panel.new()
	var finish := StyleBoxFlat.new()
	finish.bg_color = Color("#f5eede")
	finish.border_color = Color("#3076aa") if quality == &"blue" else Color("#a18563")
	if quality == &"white" and text_scale < 1.0:
		finish.border_color = Color("#8e8070")
	finish.set_border_width_all(maxi(1, roundi(3.0 * text_scale)))
	finish.set_corner_radius_all(maxi(2, roundi(6.0 * text_scale)))
	plaque.add_theme_stylebox_override("panel", finish)
	plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(plaque, parent, Rect2(extent * Vector2(0.17, 0.29), Vector2(extent.x * 0.66, 88.0 * text_scale)))

	var tag := Label.new()
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.add_theme_color_override("font_color", Color("#173b59") if quality == &"blue" else Color("#443121"))
	tag.add_theme_font_size_override("font_size", maxi(10, roundi(24.0 * text_scale)))
	var margin := Vector2(8, 4) * text_scale
	_place(tag, plaque, Rect2(margin, plaque.size - margin * 2.0))
	return tag


static func _art_for(def_id: StringName, quality: StringName) -> Texture2D:
	if has_authored_art(def_id):
		return load(CARD_ART_DIR + str(def_id) + ".png") as Texture2D
	match def_id:
		&"B02": return WANG_DE
		&"B03": return SHI_JI
		&"B04": return TANG_HE
	match quality:
		&"blue": return WANG_DE
		&"gold": return SHI_JI
		_: return TANG_HE


static func has_authored_art(def_id: StringName) -> bool:
	return str(def_id) in AUTHORED_IDS


static func _place(control: Control, parent: Control, bounds: Rect2) -> void:
	control.set_meta("responsive_ui_scaled", true)
	parent.add_child(control)
	control.position = bounds.position
	control.size = bounds.size
