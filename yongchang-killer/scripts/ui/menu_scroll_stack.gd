extends Node2D

signal switched

const SettingsPanel = preload("res://ui/menu_settings_panel.gd")
const BLEND_SHADER = preload("res://scripts/ui/menu_scroll_blend.gdshader")
const GUIDE_ROLLER = preload("res://Cailiao/UI/开始页面/水墨主菜单/卷柄将领.png")
const SETTINGS_ROLLER = preload("res://Cailiao/UI/开始页面/水墨主菜单/卷柄设置.png")
const GUIDES: Array[StringName] = [&"generals", &"enemies", &"map"]
const SETTINGS: Array[StringName] = [&"settings", &"effects"]
const ART := {
	&"generals": preload("res://Cailiao/UI/开始页面/水墨主菜单/卷轴将士.png"),
	&"enemies": preload("res://Cailiao/UI/开始页面/水墨主菜单/卷轴敌军.png"),
	&"map": preload("res://Cailiao/UI/开始页面/水墨主菜单/卷轴地图.png"),
	&"settings": preload("res://Cailiao/UI/开始页面/水墨主菜单/卷轴设置.png"),
	&"effects": preload("res://Cailiao/UI/开始页面/水墨主菜单/卷轴特效.png"),
}
const PAPER_RECT := Rect2(145, 204, 946, 709)
const CONTENT_RECT := Rect2(330, 285, 635, 555)
const PULL := Vector2(-40, 0)
const SWITCH_SECONDS := 0.28
const PULL_PHASE := 0.09 / SWITCH_SECONDS

var _slots: Array[Sprite2D] = []
var _order: Array[StringName] = []
var _positions: Array[Vector2] = []
var _alphas: Array[float] = []
var _opening_mask: ShaderMaterial
var _opening_roller: Sprite2D
var _blend_rect: ColorRect
var _blend: ShaderMaterial
var _swap: Tween
var _panel: SettingsPanel
var _has_settings := false


func configure(imported_paper: Node) -> void:
	for name in ["卷轴1", "卷轴2", "卷轴3"]:
		var slot := imported_paper.get_node_or_null(name) as Sprite2D
		if slot == null:
			_slots.clear()
			return
		_slots.append(slot)
	_opening_mask = _slots[0].material as ShaderMaterial
	_opening_roller = imported_paper.get_node_or_null("卷柄") as Sprite2D
	_blend = ShaderMaterial.new()
	_blend.shader = BLEND_SHADER
	_blend_rect = ColorRect.new()
	_blend_rect.size = Vector2(1920, 1080)
	_blend_rect.z_index = _slots[0].z_index + 1
	_blend_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blend_rect.material = _blend
	_blend_rect.hide()
	imported_paper.add_child(_blend_rect)


func open(pages: Array[StringName]) -> bool:
	if _slots.size() != 3:
		return false
	_order.assign(pages)
	_has_settings = &"settings" in _order
	if _opening_roller != null:
		_opening_roller.texture = SETTINGS_ROLLER if _has_settings else GUIDE_ROLLER
	_slots[0].material = _opening_mask
	_apply_covers()
	if _has_settings:
		if _panel == null:
			_panel = SettingsPanel.new()
			add_child(_panel)
		_panel.open()
	_update_mask_knob()
	return true


func update_visibility(opening_or_open: bool) -> void:
	for index in _slots.size():
		var visible_slot := opening_or_open and index < _order.size()
		_slots[index].visible = visible_slot
		_slots[index].modulate.a = 1.0 if visible_slot else 0.0


func settle() -> void:
	_positions.clear()
	_alphas.clear()
	for slot in _slots:
		_positions.append(slot.position)
		_alphas.append(slot.self_modulate.a)
	# The opening mask is already fully open here. Slots can move freely until the AE close.
	_slots[0].material = null
	if _opening_roller != null:
		_opening_roller.hide()
	_show_front()


func is_switching() -> bool:
	return _swap != null and _swap.is_running()


func close() -> void:
	if _panel != null:
		_panel.flush()
		_panel.hide_pages()
	_update_mask_knob()
	_slots[0].material = _opening_mask


func _update_mask_knob() -> void:
	if _opening_mask == null:
		return
	var show_knob := _panel != null and _order[0] == &"settings"
	_opening_mask.set_shader_parameter("overlay_visible", show_knob)
	if not show_knob:
		return
	var bounds := _panel.volume_knob_rect()
	var atlas_size := SettingsPanel.KNOB_ART.get_size()
	var region := SettingsPanel.KNOB_REGION
	var uv_origin := region.position / atlas_size
	var uv_size := region.size / atlas_size
	_opening_mask.set_shader_parameter("overlay_tex", SettingsPanel.KNOB_ART)
	_opening_mask.set_shader_parameter("overlay_bounds", Vector4(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y))
	_opening_mask.set_shader_parameter("overlay_region", Vector4(uv_origin.x, uv_origin.y, uv_size.x, uv_size.y))


func has_page_at(point: Vector2) -> bool:
	if is_switching():
		return false
	for index in _order.size():
		var sprite := _slots[index]
		var local := sprite.get_global_transform_with_canvas().affine_inverse() * point
		if PAPER_RECT.has_point(local - sprite.offset):
			if index == 0:
				return false
			_switch(index)
			return true
	return false


func _apply_covers() -> void:
	for index in _order.size():
		_slots[index].texture = ART[_order[index]]


func _show_front() -> void:
	if not _has_settings or _panel == null:
		return
	var front := _slots[0]
	var transform := get_global_transform_with_canvas().affine_inverse() * front.get_global_transform_with_canvas()
	_panel.show_page(_order[0], transform.translated_local(front.offset), CONTENT_RECT)


func _switch(index: int) -> void:
	if _panel != null:
		_panel.hide_pages()
	_blend.set_shader_parameter("has_third", _order.size() == 3)
	_blend.set_shader_parameter("bring_third", index == 2)
	_blend.set_shader_parameter("front_art", _slots[0].texture)
	_blend.set_shader_parameter("second_art", _slots[1].texture)
	_blend.set_shader_parameter("third_art", _slots[2].texture)
	_render_swap(0.0, index)
	for slot_index in _order.size():
		_slots[slot_index].hide()
	_blend_rect.show()
	_swap = create_tween()
	_swap.tween_method(_render_swap.bind(index), 0.0, 1.0, SWITCH_SECONDS).set_trans(Tween.TRANS_LINEAR)
	_swap.finished.connect(_finish_switch.bind(index))


func _render_swap(progress: float, index: int) -> void:
	var arriving := _slots[index]
	var outgoing := _slots[0]
	var pulled := _positions[index] + PULL
	var cross_progress := smoothstep(PULL_PHASE, 1.0, progress)
	if progress < PULL_PHASE:
		arriving.position = _positions[index].lerp(pulled, smoothstep(0.0, PULL_PHASE, progress))
	else:
		arriving.position = pulled.lerp(_positions[0], cross_progress)
	outgoing.position = _positions[0].lerp(_positions[index], cross_progress)
	arriving.self_modulate.a = lerpf(_alphas[index], _alphas[0], progress)
	outgoing.self_modulate.a = lerpf(_alphas[0], _alphas[index], progress)
	# Crossfade the two compositing orders as the same physical pages travel.
	_blend.set_shader_parameter("transition", progress)
	_blend.set_shader_parameter("front_rect", _paper_bounds(_slots[0]))
	_blend.set_shader_parameter("second_rect", _paper_bounds(_slots[1]))
	_blend.set_shader_parameter("third_rect", _paper_bounds(_slots[2]))
	_blend.set_shader_parameter("paper_opacity", Vector3(
		_slots[0].self_modulate.a, _slots[1].self_modulate.a, _slots[2].self_modulate.a))


func _paper_bounds(sprite: Sprite2D) -> Vector4:
	var rect := sprite.get_rect()
	var origin := sprite.position + rect.position * sprite.scale
	var extent := rect.size * sprite.scale
	return Vector4(origin.x, origin.y, extent.x, extent.y)


func _finish_switch(index: int) -> void:
	var prior_front := _order[0]
	_order[0] = _order[index]
	_order[index] = prior_front
	for slot_index in _order.size():
		var slot := _slots[slot_index]
		slot.position = _positions[slot_index]
		slot.self_modulate.a = _alphas[slot_index]
	_apply_covers()
	update_visibility(true)
	_blend_rect.hide()
	_show_front()
	switched.emit()
