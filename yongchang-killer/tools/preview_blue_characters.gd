extends SceneTree

const Art=preload("res://ui/actors/character_art.gd")
const Actor=preload("res://ui/actors/character_actor.gd")
const Face=preload("res://ui/card_face.gd")
const DB=preload("res://content/content_db.gd")

func _initialize() -> void:
	_go.call_deferred()

func _label(parent: Node, value: String, point: Vector2, font_size: int) -> void:
	var label:=Label.new()
	label.set_meta("responsive_ui_scaled",true)
	label.text=value
	label.position=point
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",Color("#4e3422"))
	parent.add_child(label)

func _go() -> void:
	root.size=Vector2i(1920,1080)
	var db:=DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var scene:=Control.new()
	scene.set_meta("responsive_ui_scaled",true)
	root.add_child(scene)
	current_scene=scene
	var background:=ColorRect.new()
	background.set_meta("responsive_ui_scaled",true)
	background.color=Color("#f1e3c8")
	background.size=Vector2(1920,1080)
	scene.add_child(background)
	var actors:Array[Actor]=[]
	for index in Art.BLUE_ORDER.size():
		var id:String=Art.BLUE_ORDER[index]
		var definition=db.cards[StringName(id)]
		var origin:=Vector2(float(index%5)*384.0,float(index/5 as int)*360.0)
		_label(scene,"%02d  %s"%[index+1,id],origin+Vector2(22,15),23)
		var card:=TextureRect.new()
		card.set_meta("responsive_ui_scaled",true)
		card.texture=Face._art_for(StringName(id),&"blue")
		card.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		card.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		card.position=origin+Vector2(10,50)
		card.size=Vector2(150,189)
		scene.add_child(card)
		var actor:=Actor.new()
		scene.add_child(actor)
		actor.configure(id,definition.job in ["战士","刺客","肉盾"])
		actor.options.height=110
		actor.anchor=origin+Vector2(260,225)
		actor.advance(0)
		actors.append(actor)
		_label(scene,definition.name,origin+Vector2(22,258),24)
		_label(scene,"原卡面                         新立绘",origin+Vector2(22,301),18)
	await process_frame
	await RenderingServer.frame_post_draw
	var output:=ProjectSettings.globalize_path("res://../build/blue_character_review")
	DirAccess.make_dir_recursive_absolute(output)
	root.get_texture().get_image().save_png(output.path_join("all_15_blue_characters.png"))
	for actor in actors:
		actor.play("attack",actor.anchor+Vector2(100,0))
		actor.options.height=110
		actor.advance(0.08)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join("blue_attack_poses.png"))
	print("PASS: 15 original card faces and their numbered blue portraits rendered with production actors; idle and attack")
	quit()
