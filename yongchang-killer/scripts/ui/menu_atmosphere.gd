extends Node
## Retain the scroll lantern and initial-pick red fill, with no menu lighting.

const PAGE_LIGHT := preload("res://scripts/ui/menu_page_light.gdshader")
const LIGHT_PAGES: Array[StringName] = [&"scroll", &"pick"]

var _light_materials: Array[ShaderMaterial] = []
var _light_tweens: Array[Tween] = []


func configure() -> void:
	var light := CanvasLayer.new()
	light.name = "页面灯光"
	light.layer = 3
	add_child(light)
	for index in LIGHT_PAGES.size():
		var glow := ColorRect.new()
		glow.name = "顶灯" if index == 0 else "选卡红光"
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material := ShaderMaterial.new()
		material.shader = PAGE_LIGHT
		material.set_shader_parameter("entrance", 0.0)
		material.set_shader_parameter("light_kind", index + 1)
		glow.material = material
		light.add_child(glow)
		_light_materials.append(material)
		_light_tweens.append(null)
		var fit_glow := func() -> void: glow.set_deferred("size", get_viewport().get_visible_rect().size)
		get_viewport().size_changed.connect(fit_glow)
		fit_glow.call()


func show_page(page: StringName, seconds: float = 0.75) -> void:
	var active := LIGHT_PAGES.find(page)
	for index in _light_materials.size():
		if _light_tweens[index] != null and _light_tweens[index].is_valid():
			_light_tweens[index].kill()
		var material := _light_materials[index]
		var target := 1.0 if index == active else 0.0
		var current := float(material.get_shader_parameter("entrance"))
		var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_method(func(value: float) -> void:
			material.set_shader_parameter("entrance", value)
		, current, target, seconds)
		_light_tweens[index] = tween
