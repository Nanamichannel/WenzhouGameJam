extends SceneTree

const DIR := "res://Cailiao/UI/特效/飞行物/"
const OUT := "res://ui/art/projectiles/"
const SOURCES := "res://../build/projectile_sources/"
const LOOP = preload("res://ui/effects/projectile_loop.gdshader")

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	var specs := {
		"red_lance": {"file": "huaban-5121382212.png", "turn": -2.64, "extent": Vector2(245, 134)},
		"cyan_arrow": {"file": "huaban-5673840534.png", "turn": PI, "extent": Vector2(232, 71)},
		"violet_bolt": {"file": "huaban-6314042413.png", "extent": Vector2(230, 230)},
		"purple_orb": {"file": "huaban-7055734030.png", "crop": Rect2(0, 0, 1024, 265), "extent": Vector2(240, 62)},
		"green_star": {"file": "huaban-7055734030.png", "crop": Rect2(0, 265, 1024, 275), "extent": Vector2(240, 64)},
		"orange_flame": {"file": "huaban-7055734030.png", "crop": Rect2(0, 540, 1024, 276), "extent": Vector2(240, 65)},
		"fire": {"count": 24, "extent": Vector2(240, 226), "turn": 0.72, "key": Vector3(65.0/255.0,66.0/255.0,74.0/255.0)},
		"portal": {"count": 10, "extent": Vector2(236, 236), "key": Vector3.ZERO},
		"frost": {"count": 6, "extent": Vector2(164, 230), "turn": -PI/2.0, "key": Vector3.ZERO}
	}
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1024, 1024)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	for key in specs:
		var spec: Dictionary = specs[key]
		for n in 16:
			var rect := TextureRect.new()
			rect.set_meta("responsive_ui_scaled", true)
			rect.position = Vector2((n%4)*256, (n/4)*256)
			rect.size = Vector2(256,256)
			rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			var texture: Texture2D
			if spec.has("file"):
				texture = load(DIR + str(spec.file))
				if spec.has("crop"):
					texture = ImageTexture.create_from_image(texture.get_image().get_region(Rect2i(spec.crop)))
			else:
				# Use the sustained part, avoiding the source GIF's built-in blank outro.
				var wave := (1.0-cos(n/16.0*TAU))*0.5
				var frame_index := 6+roundi(wave*10.0) if key == "fire" else (1+roundi(wave*4.0) if key == "portal" else roundi(wave*2.0))
				texture = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path(SOURCES+"source_%s_%02d.png" % [key, frame_index])))
			rect.texture = texture
			var ink := ShaderMaterial.new()
			ink.shader = LOOP
			ink.set_shader_parameter("phase", n/16.0)
			ink.set_shader_parameter("turn", float(spec.get("turn",0.0)))
			ink.set_shader_parameter("sprite_extent", spec.extent)
			ink.set_shader_parameter("animate", spec.has("file"))
			ink.set_shader_parameter("remove_background", spec.has("key"))
			ink.set_shader_parameter("background_key", spec.get("key",Vector3.ZERO))
			rect.material = ink
			viewport.add_child(rect)
		await process_frame
		await RenderingServer.frame_post_draw
		viewport.get_texture().get_image().save_png(OUT+str(key)+".png")
		for child in viewport.get_children():
			viewport.remove_child(child)
			child.queue_free()
		print("Baked ", key)
	quit()
