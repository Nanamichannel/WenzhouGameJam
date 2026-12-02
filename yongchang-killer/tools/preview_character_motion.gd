extends SceneTree

const Actor = preload("res://ui/actors/character_actor.gd")
const Motion = preload("res://ui/actors/character_motion.gd")
const Art = preload("res://ui/actors/character_art.gd")
const DB = preload("res://content/content_db.gd")
var actors: Array = []
var elapsed := 0.0

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	root.size=Vector2i(1600,900)
	var scene:=Control.new()
	root.add_child(scene)
	current_scene=scene
	var paper:=ColorRect.new(); paper.color=Color("#f1e3c8"); paper.size=Vector2(1600,900); scene.add_child(paper)
	var db:=DB.new(); db.load_campaign(DB.MAIN_CAMPAIGN)
	var index:=0
	for id in Art.ORDER:
		var x:=float(index%4)*400.0
		var y:=float(index/4 as int)*420.0
		var label:=Label.new(); label.position=Vector2(x+30,y+20); label.text=id+"  "+str(db.cards[StringName(id)].name); label.add_theme_font_size_override("font_size",27); label.add_theme_color_override("font_color",Color("#49321f")); scene.add_child(label)
		var action_label:=Label.new(); action_label.position=Vector2(x+30,y+64); action_label.text=Motion.PRESET_NAMES[Motion.PRESETS.find(Motion.shared().options(id,"skill_start",true).preset)]; action_label.add_theme_color_override("font_color",Color("#70583e")); scene.add_child(action_label)
		var actor:=Actor.new(); scene.add_child(actor); actor.configure(id,db.cards[StringName(id)].job in ["战士","刺客","肉盾"]); actor.options.height=125; actor.anchor=Vector2(x+120,y+285); actor.advance(0); actors.append(actor)
		var neutral:=Actor.new(); scene.add_child(neutral)
		var variants:={"B04":"B15","B07":"B14","B08":"B16","B01":"B29","B05":"B28","B02":"B24","B06":"B27","B03":"B25"}
		neutral.configure(variants[id],true); neutral.options.height=125; neutral.anchor=Vector2(x+285,y+285); neutral.advance(0)
		var note:=Label.new(); note.position=Vector2(x+50,y+320); note.text="金卡与投影                 同人物蓝／白变体"; note.add_theme_color_override("font_color",Color("#70583e")); scene.add_child(note)
		index+=1
	for control in scene.find_children("*","Control",true,false): control.set_meta("responsive_ui_scaled",true)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var output:=ProjectSettings.globalize_path("res://../build/character_review")
	DirAccess.make_dir_recursive_absolute(output)
	root.get_texture().get_image().save_png(output.path_join("characters.png"))
	for actor in actors:
		actor.play("skill_start",actor.anchor+Vector2(180,0))
		actor.options.height=125
		actor.advance(0.08)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join("gold_skill_poses.png"))
	quit()
