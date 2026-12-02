extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Candidate=preload("res://ui/effects/card_selection_candidates.gd")
const Actor=preload("res://ui/actors/character_actor.gd")
const Flame=preload("res://ui/effects/character_flame.gd")
const Face=preload("res://ui/card_face.gd")
const FPS:=24
const FRAMES:=96
const OUT:="res://../build/card_selection_candidates_20261202"
var failures:=0
var checks:=0
var folder: String

func _initialize() -> void:_go.call_deferred()
func check(ok: bool,title: String) -> void:
	checks+=1
	if ok:print("PASS ",title)
	else:failures+=1;printerr("FAIL ",title)
func _go() -> void:
	create_timer(180).timeout.connect(func():push_error("Selection capture timed out");quit(1))
	root.size=Vector2i(1280,720)
	folder=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(folder)
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db));root.get_node("App").current_run=run
	run.state.pending_reward=true;run.state.reward_rounds_remaining=1;run.state.reward_source_battle=1
	run.state.reward_candidates=["B25","B14","B03"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK);await scene_changed
	var page=current_scene
	for tween in page._deal_tweens:
		if tween.is_valid():tween.kill()
	page.sample_deal(2.0)
	var cards: Array=page._card_buttons.values()
	var original_poses: Array=[]
	for card in cards:original_poses.append(card.get_global_transform_with_canvas())
	for style in 3:
		var group: Array=[]
		for i in 3:
			var card: Control=cards[i]
			var definition=db.cards[StringName(run.state.reward_candidates[i])]
			var effect:=Candidate.new();effect.name="CandidateSelection"
			card.add_child(effect);effect.z_index=-1;effect.position=card.size*.5
			effect.configure(style,definition.quality_id,definition.id,card.size)
			effect.set_process(false);group.append(effect)
			check(effect.quality==definition.quality_id and effect.rank==i,"%s %s卡使用独立颜色和层级"%["ABC"[style],definition.quality_id])
		var variant:=folder.path_join("ABC"[style]);DirAccess.make_dir_recursive_absolute(variant)
		for frame in FRAMES:
			var seconds:=float(frame)/FPS
			for effect in group:
				effect.apply(seconds)
				effect.modulate.a=1-smoothstep(3.65,3.96,seconds)
			await process_frame;await RenderingServer.frame_post_draw
			var image:=root.get_texture().get_image()
			if frame==30:image.save_png(folder.path_join("%s.png"%"ABC"[style]))
			image.resize(960,540,Image.INTERPOLATE_LANCZOS)
			image.save_png(variant.path_join("frame_%04d.png"%frame))
		for i in 3:
			check(cards[i].get_global_transform_with_canvas().is_equal_approx(original_poses[i]),"%s不改变卡牌位置或比例"%"ABC"[style])
			check(cards[i].mouse_filter==Control.MOUSE_FILTER_STOP,"%s不拦截卡牌选择"%"ABC"[style])
		for effect in group:effect.queue_free()
		await process_frame
		print("CAPTURED ","ABC"[style]," ",FRAMES," native frames")
	check(not run.state.reward_candidates.is_empty() and run.state.pending_reward,"候选预览不领取奖励、不改变进度")
	await _capture_flame()
	var file:=FileAccess.open(folder.path_join("capture.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"fps":FPS,"frames":FRAMES,"names":Candidate.NAMES,"flame_before":.60,"flame_after":Flame.WHITE_OPACITY}))
	print("RESULT selection candidates: %d checks, %d failures"%[checks,failures]);quit(1 if failures else 0)

func _capture_flame() -> void:
	var flame=Flame.shared()
	var previous: Dictionary=flame.edits.duplicate(true)
	var default=Flame.new()
	check(is_equal_approx(default.options("white").opacity,.86),"白卡技能火焰默认不透明度0.60提高到0.86")
	for kind in ["blue","gold","red"]:
		check(is_equal_approx(default.options(kind).opacity,.60),kind+"技能火焰不透明度不变")
	default.edits.white={"opacity":.72}
	check(is_equal_approx(default.options("white").opacity,.72),"保留用户显式保存的白焰参数")
	var page=current_scene;page.hide()
	var canvas:=Control.new();canvas.set_meta("responsive_ui_scaled",true);canvas.size=Vector2(1280,720);root.add_child(canvas)
	canvas.scale=Vector2.ONE*(root.get_visible_rect().size.x/1280.0)
	var map:=TextureRect.new();map.set_meta("responsive_ui_scaled",true)
	map.texture=preload("res://Cailiao/UI/游戏内/地图浅.png")
	map.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;map.size=canvas.size;canvas.add_child(map)
	var shade:=ColorRect.new();shade.set_meta("responsive_ui_scaled",true)
	shade.size=canvas.size;shade.color=Color(0.1,.07,.04,.10);canvas.add_child(shade)
	var actors: Array=[]
	for i in 2:
		var actor:=Actor.new();canvas.add_child(actor);actor.configure("B25",true)
		actor.anchor=Vector2(390+i*500,480);actor.options.height=120
		actor.skill_active=true;actor.flame_kind="white";actor.advance(.5)
		actors.append(actor)
		var label:=Label.new();label.set_meta("responsive_ui_scaled",true)
		label.text="原版  0.60" if i==0 else "调整后  0.86"
		label.position=Vector2(240+i*500,545);label.size=Vector2(300,60)
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font",preload("res://ui/theme/fonts/STXINGKA.TTF"))
		label.add_theme_font_size_override("font_size",34);label.add_theme_color_override("font_color",Color("#54351f"))
		canvas.add_child(label)
	# Capture each half independently with the exact same actor pose and atlas frame.
	var images: Array[Image]=[]
	for i in 2:
		flame.edits.white={"opacity":.60 if i==0 else Flame.WHITE_OPACITY}
		for actor in actors:actor.queue_redraw()
		await process_frame;await RenderingServer.frame_post_draw
		images.append(root.get_texture().get_image())
	images[0].blit_rect(images[1],Rect2i(640,0,640,720),Vector2i(640,0))
	images[0].save_png(folder.path_join("white_flame_before_after.png"))
	flame.edits=previous
	canvas.queue_free();page.show()
