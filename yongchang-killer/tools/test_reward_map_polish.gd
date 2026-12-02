extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
var checks:=0
var failures:=0
var folder: String
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;printerr("FAIL ",label)
func shot(name: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))
func tray_image(page) -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_region(Rect2i(page._fit_origin+Vector2(600,840)*page._fit_scale,Vector2(960,295)*page._fit_scale))
func _go() -> void:
	create_timer(45).timeout.connect(func():push_error("Reward map polish timed out");quit(1))
	folder=ProjectSettings.globalize_path("res://../build/reward_map_polish");DirAccess.make_dir_recursive_absolute(folder)
	root.size=Vector2i(1920,1080)
	var app=root.get_node("App")
	var db=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run=Run.new();assert(run.setup_demo(db));app.current_run=run
	var saved:=Motion.load_saved()
	check(run.deploy(run.add_card_to_hand(&"B07"),Vector2i(9,7)).get("ok",false),"部署地面角色作为快照样本")
	check(run.deploy(run.add_card_to_hand(&"B06"),Vector2i(8,7)).get("ok",false),"部署高台角色作为快照样本")
	var field_before: Dictionary=run.state.field.duplicate()
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK);await scene_changed
	var page=current_scene
	await create_timer(.8).timeout
	check(page._deployment_snapshot!=null and page._map_window.texture==page._deployment_snapshot,"点击之前已有当前部署快照并放入左侧地图")
	check(page._snapshot_renderer.deployed_count==field_before.size(),"快照创建全部场上角色，直接使用实际棋盘坐标")
	check(page._hits.all(func(hit):return hit.button.tooltip_text.is_empty()),"选关页按钮、节点和地图不再弹出黑底悬浮提示")
	check(page._map_window.stretch_mode==TextureRect.STRETCH_KEEP_ASPECT_CENTERED and page._zoom_map.stretch_mode==TextureRect.STRETCH_KEEP_ASPECT_CENTERED,"缩略图与查看窗口均完整按比例显示地图")
	if DisplayServer.get_name()!="headless":
		var source: Image=page._snapshot_renderer.LIGHT.get_image()
		var captured: Image=page._deployment_snapshot.get_image()
		check(captured.get_size()==source.get_size(),"快照画布与地图原图尺寸一致")
		for point in [Vector2i(20,20),Vector2i(1260,20),Vector2i(1260,700),Vector2i(20,700),Vector2i(1100,660),Vector2i(900,50)]:
			var actual: Color=captured.get_pixelv(point)
			var expected: Color=source.get_pixelv(point)
			check(Vector3(actual.r,actual.g,actual.b).distance_to(Vector3(expected.r,expected.g,expected.b))<.025,"地图边缘像素与原图对齐，不被二次放大裁切 %s"%point)
	await shot("01_thumbnail_deployed")
	var left:=InputEventMouseButton.new();left.button_index=MOUSE_BUTTON_LEFT;left.pressed=true
	left.position=page._map_window.get_global_rect().get_center()
	Input.parse_input_event(left);Input.flush_buffered_events()
	var release: InputEventMouseButton=left.duplicate();release.pressed=false
	Input.parse_input_event(release);Input.flush_buffered_events()
	check(page._zoom_open,"真实左键命中左侧地图并打开预览")
	if not page._zoom_open:quit(1);return
	page._zoom_tween.pause();page._zoom_tween.custom_step(.12)
	check(page._zoom_layer.visible and page._zoom_layer.modulate.a>0 and page._zoom_layer.modulate.a<1 and page._zoom_map.get_rect().is_equal_approx(Rect2(224,126,1600,900)) and page._zoom_map.scale==Vector2.ONE and page._map_window.visible,"点击后地图在固定位置淡入，无缩放或位移，缩略图保持可见")
	await shot("02_zoom_opening")
	page._zoom_tween.play();await create_timer(.4).timeout
	check(is_equal_approx(page._zoom_amount,1) and page._zoom_map.texture==page._map_window.texture,"放大使用同一张部署快照，画面无切换")
	check(page._zoom_map.get_rect().is_equal_approx(Rect2(224,126,1600,900)),"放大后保持地图16比9比例")
	var index: int=page._selected_node
	page._select_node(index+1);page._on_enter()
	check(page._selected_node==index and app.map_entry==null,"查看期间阻止底层节点与进入战斗操作")
	await shot("03_zoom_deployed")
	var right:=InputEventMouseButton.new();right.button_index=MOUSE_BUTTON_RIGHT;right.pressed=true
	Input.parse_input_event(right);Input.flush_buffered_events()
	page._zoom_tween.pause();page._zoom_tween.custom_step(.10)
	check(not page._zoom_open and page._zoom_layer.visible and page._zoom_layer.modulate.a>0 and page._zoom_layer.modulate.a<1 and page._zoom_map.get_rect().is_equal_approx(Rect2(224,126,1600,900)) and page._zoom_map.scale==Vector2.ONE,"真实右键触发固定位置淡出，无缩放或位移")
	await shot("04_zoom_closing")
	page._zoom_tween.play();await create_timer(.3).timeout
	check(not page._zoom_layer.visible and page._map_window.visible,"淡出完成恢复页面操作，左侧地图持续可见")
	for i in run.state.run_nodes.size():
		page._select_node(i)
		if page._is_event():
			page._open_map_zoom();check(not page._map_hit.visible and not page._zoom_layer.visible,"事件节点保留事件详情")
		else:
			page._open_map_zoom();check(page._zoom_layer.visible,"关卡%d可查看当前部署"%(i+1))
			page._close_map_zoom();await create_timer(.27).timeout
	check(run.state.field==field_before and Motion.load_saved()==saved,"查看全部关卡不改变部署与F4保存参数")
	# Claim a kind outside the original three kinds to exercise target-slot mapping.
	run.state.pending_reward=true;run.state.reward_rounds_remaining=1;run.state.reward_source_battle=1
	run.state.reward_candidates=["B03","B14","B24"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK);await scene_changed
	var reward=current_scene
	await create_timer(.8).timeout
	reward._select_card("B03")
	check(reward._message.text.is_empty() and reward._confirm.accessibility_name=="确认" and reward._skip.accessibility_name=="跳过","去掉已选提示，确认与跳过仅保留两个字")
	await shot("05_reward_selected")
	reward._confirm_selection()
	var bridge=app.pick_campaign_entry;bridge.set_process(false)
	var target=bridge._target
	check(target._deck_cards[bridge._groups[0].slot].id==&"B03","新增奖励拥有同名且可见的真实落点")
	for seconds in [1.54,1.58,1.62,1.68]:
		bridge._apply(seconds)
		if seconds>=1.58:
			var group: Dictionary=bridge._groups[0]
			var destination: Vector2=target._fit_origin+target.deck_card_rect(group.slot).get_center()*target._fit_scale
			check(group.cards.all(func(c):return (c.position+c.size*.5).distance_to(destination)<.01 and is_zero_approx(c.rotation)),"交接时三张副本与底栏落点完全一致 %.2f"%seconds)
		await shot("06_landing_%d"%int(seconds*100))
	bridge._apply(bridge.DURATION)
	var before: Image
	if DisplayServer.get_name()!="headless":before=await tray_image(target)
	bridge._finish(true);await process_frame
	if DisplayServer.get_name()!="headless":
		var after: Image=await tray_image(target)
		check(before.get_data()==after.get_data(),"真实渲染底部五张牌交接前后像素完全一致，无闪烁或二次跳动")
	check(target._collection_landed and not target._collection_incoming,"完成收牌后保持落位状态，不重播普通卡牌入场")
	await shot("07_handoff_complete")
	root.size=Vector2i(1280,720);await process_frame
	target._open_map_zoom();await create_timer(.4).timeout
	check(target._zoom_layer.visible and is_equal_approx(target._zoom_map.get_global_rect().size.x,1600*target._fit_scale),"1280窗口地图放大随画布缩放")
	await shot("08_zoom_1280")
	check(Motion.load_saved()==saved,"奖励收牌与地图查看不修改保存参数")
	print("RESULT reward map polish: %d checks, %d failures"%[checks,failures]);quit(1 if failures else 0)
