extends SceneTree
const Curves=preload("res://ui/effects/initial_deal_candidates.gd")
const Face=preload("res://ui/card_face.gd")
const OUT:="res://../build/initial_deal_candidates"
var folder: String
func _initialize() -> void:_go.call_deferred()
func _go() -> void:
	create_timer(35).timeout.connect(func():push_error("Initial candidate capture timed out");quit(1))
	root.size=Vector2i(1920,1080)
	folder=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(folder)
	assert(change_scene_to_file("res://app/main.tscn")==OK);await scene_changed
	var menu: Node=await current_scene.wait_for_animated_menu()
	menu._start_pick_transition();menu.set_process(false);menu._advance_clip(2.0)
	var pick=menu.get_node("InitialPick")
	pick._ae_player.pause();pick.set_process(false)
	pick._ae_player.seek(1.1,true)
	var cards: Array=[]
	for slot_name in pick.AE_SLOT_NAMES:
		var slot: Node2D=pick._ae_stage.get_node(slot_name)
		var id: String=pick._slots.find_key(slot)
		var button: Control=pick._buttons[id]
		var transform:=button.get_global_transform_with_canvas()
		var card=pick._draft.content_db.cards[StringName(id)]
		cards.append({"id":id,"name":card.name,"path":Face._art_for(card.id,card.quality_id).resource_path,
			"center":transform*(button.size*.5),"extent":button.size*transform.get_scale()})
		slot.hide()
	await process_frame;await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join("background.png"))
	var payload:={"cards":[],"fps":120,"durations":[],"frames":[],"names":Curves.NAMES}
	for c in cards:
		payload.cards.append({"id":c.id,"name":c.name,"path":c.path,"center":[c.center.x,c.center.y],"extent":[c.extent.x,c.extent.y]})
	for style in 3:
		payload.durations.append(Curves.duration(style))
		var trace: Array=[]
		for frame in ceili((Curves.duration(style)+.05)*120)+1:
			var poses: Array=[]
			for index in cards.size():
				var pose:=Curves.sample(style,index,float(frame)/120,cards[index].center)
				poses.append([snappedf(pose.position.x,.001),snappedf(pose.position.y,.001),snappedf(pose.rotation,.0001),snappedf(pose.scale,.0001),1 if pose.visible else 0])
			trace.append(poses)
		payload.frames.append(trace)
	var file:=FileAccess.open(folder.path_join("capture.json"),FileAccess.WRITE);file.store_string(JSON.stringify(payload))
	print("PASS capture: actual initial pick background and six cards; 3 native motion curves at 120fps")
	quit()
