extends SceneTree

## Capture actual level page, map, independent UI parts and existing entrance poses.
## Review-only: no production timing or saved configuration is changed.
const DB = preload("res://content/content_db.gd")
const Run = preload("res://domain/run/run_service.gd")
const OUTPUT := "res://../build/map_entry_options"
const Entry = preload("res://ui/effects/map_entry_motion.gd")
var folder := ""

func _initialize() -> void:
	_go.call_deferred()

func _capture(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))

func _go() -> void:
	create_timer(60.0).timeout.connect(func():push_error("Map entry capture timed out");quit(1))
	root.size=Vector2i(1920,1080)
	folder=ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(folder)
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var run := Run.new()
	assert(run.setup_demo(db))
	run.state.metrics["starterPicks"]=["B25","B32","B24"]
	root.get_node("App").current_run=run
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	await create_timer(0.25).timeout
	var levels=current_scene
	var button: Rect2=levels._enter_button.get_global_rect()
	var selected: Rect2=levels._nodes_box.get_child(run.state.node_index).get_global_rect()
	await _capture("level_page")
	levels._on_enter()
	await scene_changed
	var app=root.get_node("App")
	while is_instance_valid(app.map_entry) and app.map_entry.blocks_choices:await process_frame
	while run.has_pending_choice():
		var overlay=app._choice_overlay
		overlay._options.get_child(0).pressed.emit()
		overlay._confirm.pressed.emit()
		await process_frame
	while is_instance_valid(app.map_entry):await process_frame
	var prep=current_scene
	if prep.hand_bar.is_entering():await prep.hand_bar.entrance_finished
	await create_timer(2.0).timeout
	prep._map_hud._reset_entrance()
	prep._map_hud._stop_breathing()
	prep.hand_bar.set_motion(prep._motion,0)
	for frame in 90:prep.hand_bar._process(1.0/60.0)
	await _capture("map_complete")
	var extra_nodes: Array=[]
	for control in prep._floating_controls:
		if control.get_parent()==prep and control.visible:extra_nodes.append(control)
	for child in prep.get_children():
		if child is CanvasItem: child.hide()
	prep._map_backdrop.show()
	prep.board.show()
	await _capture("map_only")
	prep._map_backdrop.hide()
	prep.board.hide()
	root.transparent_bg=true
	var hud=prep._map_hud
	hud.show()
	var parts: Array=[]
	var nodes: Array=[]
	for child in hud.get_children():
		if child is Control and child.visible:
			nodes.append(child)
			child.hide()
	nodes.append_array(extra_nodes)
	for index in nodes.size():
		var node: Control=nodes[index]
		node.show()
		await _capture("hud_%02d"%index)
		var home: Transform2D=node.get_global_transform_with_canvas()
		parts.append({"file":"hud_%02d.png"%index,"home":[home.x.x,home.x.y,home.y.x,home.y.y,home.origin.x,home.origin.y]})
		node.hide()
	for node in nodes:node.show()
	hud.play_entrance()
	for tween in hud._entrance_tweens:tween.pause()
	hud.set_process(false)
	var frames: Array=[]
	for frame in 145:
		var poses: Array=[]
		for index in nodes.size():
			var node: Control=nodes[index]
			var current: Transform2D=node.get_global_transform_with_canvas()
			var h: Array=parts[index].home
			var home:=Transform2D(Vector2(h[0],h[1]),Vector2(h[2],h[3]),Vector2(h[4],h[5]))
			var delta: Transform2D=current*home.affine_inverse()
			var opacity: float=node.modulate.a
			if extra_nodes.has(node):opacity*=smoothstep(0.85,1.25,float(frame)/60.0)
			poses.append([delta.x.x,delta.x.y,delta.y.x,delta.y.y,delta.origin.x,delta.origin.y,opacity])
		frames.append(poses)
		for tween in hud._entrance_tweens:
			if tween.is_valid():tween.custom_step(1.0/60.0)
	hud._reset_entrance()
	hud.hide()
	for node in extra_nodes:node.hide()
	prep.hand_bar.get_parent().show()
	var hand=prep.hand_bar
	hand.play_left_entrance()
	hand.set_process(false)
	var hand_nodes: Array=[]
	var hand_frames: Array=[]
	for key in hand._order:hand_nodes.append(hand._cards[key])
	for frame in 145:
		var poses: Array=[]
		for node in hand_nodes:
			var transform: Transform2D=node.get_global_transform_with_canvas()
			poses.append([transform.x.x,transform.x.y,transform.y.x,transform.y.y,transform.origin.x,transform.origin.y,1.0 if node.visible else 0.0])
		hand_frames.append(poses)
		if hand._entrance_style>=0:hand._update_left_entrance(1.0/60.0)
	for node in hand_nodes:node.hide()
	var cards: Array=[]
	for index in hand_nodes.size():
		var node: Control=hand_nodes[index]
		node.rotation=0.0
		node.scale=Vector2.ONE
		node.global_position=Vector2(200,200)
		node.show()
		await _capture("card_%02d"%index)
		var transform: Transform2D=node.get_global_transform_with_canvas()
		cards.append({"file":"card_%02d.png"%index,"origin":[200,200],"size":[node.size.x,node.size.y],
			"home":[transform.x.x,transform.x.y,transform.y.x,transform.y.y,transform.origin.x,transform.origin.y]})
		node.hide()
	var entry_frames: Array=[]
	for style in 3:
		var trace: Array=[]
		for frame in 217:trace.append(Entry.sample(style,float(frame)/60.0))
		entry_frames.append(trace)
	var out := FileAccess.open(folder.path_join("capture.json"),FileAccess.WRITE)
	out.store_string(JSON.stringify({"button":[button.position.x,button.position.y,button.size.x,button.size.y],
		"selected":[selected.position.x,selected.position.y,selected.size.x,selected.size.y],
		"hud":parts,"hud_frames":frames,"cards":cards,"card_frames":hand_frames,"fps":60,
		"entry_frames":entry_frames,"durations":Entry.DURATIONS,"hud_start":Entry.HUD_START,"hand_start":Entry.HAND_START}))
	print("PASS map entrance sources: actual level page, map, %d UI parts, %d cards; original HUD and hand animation poses captured"%[parts.size(),cards.size()])
	quit()
