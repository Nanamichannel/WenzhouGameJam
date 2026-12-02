extends TextureRect

const Appearance = preload("res://ui/map_appearance.gd")
const Art = preload("res://ui/art/game_art.gd")
const CLEAN_HEADER = preload("res://ui/art/battle_layout_light.png")

func configure_projection(projection: ShaderMaterial) -> void:
	material = projection
	# The supplied straight-road image includes static HUD art. Reuse the old
	# HUD-free map header beneath the animated UI, without touching roads or art files.
	projection.set_shader_parameter("clean_header",CLEAN_HEADER)
	projection.set_shader_parameter("erase_baked_header",true)


func _ready() -> void:
	Appearance.shared().changed.connect(_apply_palette)
	_apply_palette()


func _apply_palette() -> void:
	texture = Art.map_texture()
	self_modulate = Color.WHITE if Appearance.shared().light_mode else Color(0.69,0.66,0.64)
