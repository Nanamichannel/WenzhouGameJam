extends SceneTree

const Art = preload("res://ui/actors/character_art.gd")
const Actor = preload("res://ui/actors/character_actor.gd")
const Roles = preload("res://domain/battle/character_roles.gd")
const OUT := "N:/apps/GamejamWenzhou/build/all_character_shadow_review"
var checks := 0
var failures := 0
var actors: Array = []

func _initialize() -> void: _run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; printerr("FAIL ",label)

func shot(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name+".png"))

func _run() -> void:
	create_timer(35).timeout.connect(func():quit(1))
	root.size = Vector2i(1920,1080)
	DirAccess.make_dir_recursive_absolute(OUT)
	var stage := Control.new()
	stage.set_meta("responsive_ui_scaled",true)
	stage.size = Vector2(1920,1080)
	root.add_child(stage)
	current_scene = stage
	var backdrop := ColorRect.new()
	backdrop.color = Color("#d4bea1")
	backdrop.size = stage.size
	stage.add_child(backdrop)
	for index in 32:
		var id := "B%02d" % (index+1)
		var body: Texture2D = Art.character_layer(id,"body")
		var shadow: Texture2D = Art.character_layer(id,"shadow")
		var source: Texture2D = Art.texture(id)
		check(body.get_size()==source.get_size() and shadow.get_size()==source.get_size(),id+" 同画布同锚点")
		var b := body.get_image()
		var s := shadow.get_image()
		var original := source.get_image()
		if b.is_compressed(): b.decompress()
		if s.is_compressed(): s.decompress()
		if original.is_compressed(): original.decompress()
		var opaque_preserved := true
		var neutral := true
		var floor_pixels := 0
		var lowest_opaque := 0
		for y in b.get_height():
			for x in b.get_width():
				var o := original.get_pixel(x,y)
				var pixel := b.get_pixel(x,y)
				var floor := s.get_pixel(x,y)
				if o.a >= 1.0: opaque_preserved = opaque_preserved and pixel.is_equal_approx(o)
				if pixel.a >= 1.0: lowest_opaque = maxi(lowest_opaque,y)
				if floor.a>0.04:
					floor_pixels += 1
					neutral = neutral and maxf(floor.r,maxf(floor.g,floor.b))-minf(floor.r,minf(floor.g,floor.b))<0.02
		check(opaque_preserved,id+" 完整保留不透明原画、鞋子和描边")
		check(neutral and floor_pixels>50,id+" 只保留人物灰色地面阴影")
		var residual := 0
		for y in range(lowest_opaque+3,b.get_height()):
			for x in b.get_width():
				if b.get_pixel(x,y).a>0.04: residual+=1
		# Two isolated antialias pixels below the short B02 shoes are retained.
		check(residual<=2,id+" 脚下无椭圆或成片粘连")
		var actor := Actor.new()
		stage.add_child(actor)
		actor.configure(id,Roles.ground(id))
		actor.anchor = Vector2(120+(index%8)*240,235+(index/8)*255)
		actor.options.height = 155.0
		actor.options.breath = 3.8
		actor._idle_age = 0.0
		actor.advance(0.0)
		actors.append(actor)
		var label := Label.new()
		label.set_meta("responsive_ui_scaled",true)
		label.text = id
		label.position = actor.anchor+Vector2(-20,12)
		label.add_theme_color_override("font_color",Color("#533c2a"))
		stage.add_child(label)
	await shot("01_idle_low")
	for actor in actors:
		actor._idle_age = float(actor.options.breath_period)*0.5
		actor.advance(0.0)
	await shot("02_idle_raised")
	for actor in actors:
		actor.play("attack",actor.anchor+Vector2(-180,0),0.18)
		actor.options.height = 155.0
		actor.advance(0.08)
	await shot("03_attack_left")
	for actor in actors:
		actor.die()
		actor.advance(0.16)
	await shot("04_death")
	print("RESULT character ground layers: %d checks, %d failures" % [checks,failures])
	stage.free()
	quit(1 if failures else 0)
