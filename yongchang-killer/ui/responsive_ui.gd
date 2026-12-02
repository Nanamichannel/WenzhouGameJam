extends Node

const SCALE := 1.5
const SKIP_SCRIPTS := [
	"res://ui/map_board.gd",
	"res://ui/screens/preparation/prep_board.gd",
	"res://ui/screens/battle/battle_board.gd",
	"res://ui/battle_table.gd",
]

var _queued := {}


func install(tree: SceneTree) -> void:
	tree.node_added.connect(_on_node_added)
	call_deferred("_scan_existing")


func _scan_existing() -> void:
	for child in get_tree().root.get_children():
		if child is Control:
			queue(child)


func _on_node_added(node: Node) -> void:
	if node is Control:
		queue(node)


func queue(control: Control) -> void:
	if control.has_meta("responsive_ui_scaled") or _queued.has(control.get_instance_id()):
		return
	_queued[control.get_instance_id()] = true
	call_deferred("_scale_control", control)


func _scale_control(node) -> void:
	if not is_instance_valid(node) or not node is Control:
		return
	var control := node as Control
	_queued.erase(control.get_instance_id())
	if control.has_meta("responsive_ui_scaled"):
		return
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path.ends_with("app/main.tscn"):
		return
	control.set_meta("responsive_ui_scaled", true)
	var script := control.get_script() as Script
	if script != null and script.resource_path in SKIP_SCRIPTS:
		return

	if not _is_full_rect(control):
		control.offset_left *= SCALE
		control.offset_top *= SCALE
		control.offset_right *= SCALE
		control.offset_bottom *= SCALE
		control.custom_minimum_size *= SCALE
		_scale_theme(control)

	for child in control.get_children():
		if child is Control:
			queue(child)


func _is_full_rect(control: Control) -> bool:
	return is_zero_approx(control.anchor_left) and is_zero_approx(control.anchor_top) \
		and is_equal_approx(control.anchor_right, 1.0) and is_equal_approx(control.anchor_bottom, 1.0) \
		and is_zero_approx(control.offset_left) and is_zero_approx(control.offset_top) \
		and is_zero_approx(control.offset_right) and is_zero_approx(control.offset_bottom)


func _scale_theme(control: Control) -> void:
	var font_size := control.get_theme_font_size("font_size")
	if font_size > 0:
		control.add_theme_font_size_override("font_size", roundi(font_size * SCALE))
	for rich_font in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		if control is RichTextLabel:
			var size := control.get_theme_font_size(rich_font)
			if size > 0:
				control.add_theme_font_size_override(rich_font, roundi(size * SCALE))
	for constant_name in ["h_separation", "v_separation"]:
		var value := control.get_theme_constant(constant_name)
		if value > 0:
			control.add_theme_constant_override(constant_name, roundi(value * SCALE))
