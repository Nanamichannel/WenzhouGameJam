extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
func _initialize()->void:_go.call_deferred()
func _go()->void:
	create_timer(25).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db))
	run.state.action_points=100;run.state.deploy_slots=100
	var white:int=run.add_card_to_hand(&"B28")
	var blue:int=run.add_card_to_hand(&"B20")
	assert(run.deploy(white,Vector2i(9,7)).ok)
	assert(run.deploy(blue,Vector2i(10,7)).ok)
	root.get_node("App").current_run=run
	assert(change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")==OK)
	await scene_changed
	var prep=current_scene
	if prep.hand_bar.is_entering():await prep.hand_bar.entrance_finished
	prep.set_process(false);prep._map_aim=0.0;prep._apply_map_motion()
	var board=prep.board;board._process(1.0)
	var a=board.characters.actors[white];var b=board.characters.actors[blue]
	assert(a.texture_facing()==1.0 and b.texture_facing()==1.0,"准备页面白蓝射手均使用默认原画，不能再额外镜像")
	for actor in [a,b]:
		actor.play("attack",actor.anchor+Vector2(-100,0),0.18);actor.advance(0.07)
		assert(actor.texture_facing()==-1.0,"攻击左侧时明确镜像")
	board._process(1.0);board._process(0.08)
	assert(a.texture_facing()==1.0 and b.texture_facing()==1.0,"无目标回到我方默认右侧")
	for control in prep.get_children():
		if control is CanvasItem and control!=prep._map_backdrop and control!=board:control.hide()
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("N:/apps/GamejamWenzhou/build/initial_deal_review/preparation_bow_default.png")
	print("PASS actual preparation: white B28 and blue B20 use original default; mirror to attack left; return to default right")
	quit()
