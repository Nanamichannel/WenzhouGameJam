extends RefCounted

const ROOT := "res://ui/art/"
const Appearance = preload("res://ui/map_appearance.gd")
const CARD_FILES := {
	"white": "card_white.png",
	"blue": "card_blue.png",
	"gold": "card_gold.png",
}


static func map_texture() -> Texture2D:
	return _texture("battle_layout_straight.png")


static func apply_card_icon(button: Button, quality: String, icon_width: int) -> void:
	if not CARD_FILES.has(quality):
		return
	button.icon = _texture(CARD_FILES[quality])
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", icon_width)


static func _texture(file_name: String) -> Texture2D:
	var path := ROOT + file_name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null
