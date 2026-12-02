extends SceneTree

const Face = preload("res://ui/card_face.gd")
const DB = preload("res://content/content_db.gd")

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	root.size = Vector2i(1920, 1080)
	var db = DB.new()
	db.load_all()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	assert(Face.AUTHORED_IDS.size()==32)
	var canvas := Control.new()
	canvas.set_meta("responsive_ui_scaled", true)
	root.add_child(canvas)
	var background := ColorRect.new()
	background.color = Color("#e9dfcb")
	background.size = Vector2(1920, 1080)
	background.set_meta("responsive_ui_scaled", true)
	canvas.add_child(background)
	var manifest := {}
	var textures := {}
	for index in Face.AUTHORED_IDS.size():
		var id: StringName = StringName(Face.AUTHORED_IDS[index])
		var def = db.cards[id]
		var texture: Texture2D = Face._art_for(id, def.quality_id)
		assert(texture != null and not textures.has(texture.resource_path))
		textures[texture.resource_path] = true
		var image := texture.get_image()
		assert(image.get_size() == Vector2i(672, 846) and image.get_pixel(0, 0).a == 0.0)
		var button := Face.make_button(id, def.quality_id, Vector2(180, 226.6), true)
		canvas.add_child(button)
		button.position = Vector2(24 + (index % 8) * 236, 12 + (index / 8) * 263)
		Face.set_text(button, def.name, "一星", "")
		var label := Label.new()
		label.set_meta("responsive_ui_scaled", true)
		label.position = button.position + Vector2(0, 225)
		label.size = Vector2(220, 40)
		label.text = "%s %s\n%s" % [id, def.name, " / ".join(def.pacts)]
		label.add_theme_font_size_override("font_size", 15)
		label.add_theme_color_override("font_color", Color("#452a18"))
		canvas.add_child(label)
		manifest[str(id)] = {"name": def.name, "pacts": def.pacts, "texture": texture.resource_path}
	var file := FileAccess.open("res://Cailiao/UI/卡牌/独立卡面/mapping.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(manifest, "  "))
	file.close()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../build/card_art_review.png")
	print("PASS: 32 unique transparent card faces, live names, pact mapping and rendered UI")
	quit()
