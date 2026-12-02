extends SceneTree

const Death = preload("res://ui/actors/character_death_motion.gd")
const Preview = preload("res://tools/character_death_preview_actor.gd")
const OUTPUT := "res://../build/character_death_options"

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	create_timer(35.0).timeout.connect(func():push_error("Death preview timed out");quit(1))
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_size=Vector2i(736,330)
	root.size=Vector2i(736,330)
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene=scene
	root.transparent_bg=true
	var actors: Array = []
	for index in 3:
		for scale_index in 2:
			var actor := Preview.new()
			actor.configure(["B04","B11","B27"][index])
			actor.position=Vector2(140.0+index*238.0,169.0+scale_index*125.0)
			actor.height=114.0 if scale_index==0 else 68.0
			scene.add_child(actor)
			actors.append(actor)
	var folder := ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(folder)
	var traces := []
	for style in 3:
		var frames := []
		for index in 91:
			var pose := Death.sample(style,float(index)/60.0)
			frames.append([pose.body,pose.shadow,pose.pieces])
			assert(is_finite(float(pose.body[2])))
		var end := Death.sample(style,2.0)
		assert(end.done and float(end.shadow[2])==0.0)
		if style!=2: assert(float(end.body[5])==0.0)
		else:
			for piece in end.pieces: assert(float(piece[5])==0.0)
		traces.append(frames)
		for at in [-0.3,0.08,0.28,0.48,0.70,0.92,1.20]:
			for actor in actors:
				actor.style=style
				actor.time=at
				actor.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(folder.path_join("style_%d_%03d.png"%[style,roundi((at+0.3)*100)]))
	var file := FileAccess.open(folder.path_join("curves.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"fps":60,"traces":traces,"polygons":Death.PIECES,
		"flecks":Death.INK_FLECKS,"cut":Death.INK_CUT,"durations":Death.DURATIONS,"gold_delay":Death.GOLD_DELAY}))
	print("PASS death candidates: three reusable curves, gold/blue/white native renders, finite poses, all fragments and shadows retire")
	quit()
