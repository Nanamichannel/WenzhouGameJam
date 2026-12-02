extends SceneTree
const OUT:="res://../build/pick_campaign_video"
func _initialize() -> void:_go.call_deferred()
func _go() -> void:
	create_timer(60).timeout.connect(func():push_error("Bridge video timeout");quit(1))
	root.size=Vector2i(1920,1080)
	var folder:=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(folder)
	assert(change_scene_to_file("res://app/main.tscn")==OK);await scene_changed
	var menu: Node=await current_scene.wait_for_animated_menu()
	menu._start_pick_transition();menu.set_process(false);menu._advance_clip(2.0)
	var pick=menu.get_node("InitialPick")
	pick._ae_player.pause();pick._ae_player.seek(1.4,true);pick._on_entrance_finished(pick.AE_ENTRANCE)
	var ids: Array=pick._buttons.keys()
	for index in [0,2,4]:pick._toggle_card(true,ids[index])
	await process_frame
	pick._confirm_selection()
	var bridge=root.get_node("App").pick_campaign_entry
	bridge.set_process(false)
	# Freeze ambient animation; only the actual transition clock advances.
	if menu._bgp!=null:menu._bgp.pause()
	var frame_count:=ceili((bridge.DURATION+.25)*60)
	for frame in frame_count:
		var seconds:=maxf(0,float(frame)/60-.25)
		bridge._apply(minf(seconds,bridge.DURATION))
		await process_frame;await RenderingServer.frame_post_draw
		var image:=root.get_texture().get_image();image.resize(960,540,Image.INTERPOLATE_LANCZOS)
		image.save_png(folder.path_join("frame_%04d.png"%frame))
	var metadata:=FileAccess.open(folder.path_join("capture.json"),FileAccess.WRITE)
	metadata.store_string(JSON.stringify({"fps":60,"frames":frame_count}))
	print("PASS captured %d actual Godot bridge frames, 60fps"%frame_count)
	quit()
