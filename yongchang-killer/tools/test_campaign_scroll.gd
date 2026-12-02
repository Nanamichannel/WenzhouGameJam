extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
const OUT:="res://../build/campaign_scroll_review"
var passed:=0
var failed:=0
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func shot(name: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(folder)
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))
func green_marks(image: Image,rect: Rect2i) -> int:
	var count:=0
	for y in range(rect.position.y,rect.end.y):
		for x in range(rect.position.x,rect.end.x):
			var color:=image.get_pixel(x,y)
			if color.g>color.r*1.02 and color.g>color.b*1.15 and color.g<.65:count+=1
	return count
func _go() -> void:
	create_timer(45).timeout.connect(func():push_error("Campaign scroll timed out");quit(1))
	root.size=Vector2i(1920,1080)
	var app:=root.get_node("App")
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db));app.current_run=run
	var old_values:=Motion.load_saved()
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	var page=current_scene
	check(page._age<1.95,"每次进入选关页启动双轴铺卷")
	page.set_process(false)
	for time in [.15,.30,.50]:
		page._age=time;page._update_positions()
		check(page._map_window.position==page.MAP_RECT.position and page._map_window.rotation==0 and page._map_window.modulate.a==1,"信息栏地图固定卷面，不滑动或淡入 %.2f"%time)
		check(page._detail_clip.clip_contents and page._detail_clip.get_rect().is_equal_approx(page.scroll_visible_rect()),"信息栏显示区域严格跟随卷轴边缘 %.2f"%time)
		check(page._enter_button.position==page.ENTER_RECT.position and page._enter_button.rotation==0,"进入按钮固定在卷面 %.2f"%time)
	page._age=0;page._update_positions();page.set_process(true)
	await create_timer(.30).timeout;await shot("01_opening")
	await create_timer(1.8).timeout
	check(page._age==1.95 and page._map_window.visible,"各图层落位且地图预览可见")
	check(page._deployment_snapshot!=null and page._map_window.texture==page._deployment_snapshot and page._map_window.self_modulate==Color.WHITE,"左侧预览提前生成当前部署浅色快照，不继承战斗明暗")
	check(page._service.state.run_nodes.size()==12,"当前本局12节点均可检查")
	check(page.node_title(0)=="1:城外初战","节点序号与第一场战斗名称")
	for index in run.state.run_nodes.size():
		check(not page.node_title(index).contains("守城迎敌") and not page.node_title(index).contains("旅途奇遇"),"节点%d使用实际名称"%(index+1))
	check(page._deck_cards.size()==9,"九张初始牌保留实际副本，底部不因去重只剩三张")
	var first_ids: Array=[]
	for i in mini(5,page._deck_cards.size()):
		var definition=page._deck_cards[i]
		var rect: Rect2=page.deck_card_rect(i)
		var texture: Texture2D=page._card_textures[definition.id]
		check(is_equal_approx(rect.size.x/rect.size.y,texture.get_width()/float(texture.get_height())),"底部第%d张卡牌保持原始宽高比"%(i+1))
		check(page._rect("deck").encloses(rect),"底部第%d张卡牌完整位于原版牌托内"%(i+1))
		first_ids.append(definition.id)
	check(first_ids.has(page._deck_cards[2].id) and first_ids[0]!=first_ids[1] and first_ids[1]!=first_ids[2],"前排先呈现三种实际选牌，再呈现真实副本")
	for key in ["title","back","route","battleIcon","eventIcon","bossIcon","check"]:
		check(page._textures.has(key),"原版装饰图层已接入："+key)
	await shot("02_settled")
	var map_pixels:=0
	var preview_pixels:=Rect2i(page._map_window.get_global_rect())
	if DisplayServer.get_name()!="headless":map_pixels=green_marks(root.get_texture().get_image(),preview_pixels)
	var button_image: Image=page._textures.enter.get_image()
	var old_ink:=0
	for y in range(17,78):
		for x in range(65,306):
			var color:=button_image.get_pixel(x,y)
			if color.r<.7 and color.g<.5:old_ink+=1
	check(old_ink==0,"进入按钮底图彻底清除旧字，不与实时行楷文字重叠")
	page._set_tab("enemies")
	check(not page._enter_button.visible and not page._map_window.visible and page._enemy_scroll.visible,"敌人页只显示数据，隐藏进入按钮与地图")
	check(page._enemy_rows.get_child_count()>0 and page._enemy_rows.get_child(0).get_theme_font("font")==page.FONT,"敌人数据使用内置华文行楷")
	await shot("03_enemy_data")
	if DisplayServer.get_name()!="headless":
		var enemy_pixels:=green_marks(root.get_texture().get_image(),preview_pixels)
		check(map_pixels>5 and enemy_pixels<map_pixels*.1,"实渲染敌人页无地图树木残影（地图%d像素，敌人%d像素）"%[map_pixels,enemy_pixels])
	page._set_tab("map");await shot("03_map_restored")
	check(page._map_window.visible and page._enter_button.visible,"切回地图页恢复浅色地图与进入按钮")
	page._set_tab("enemies")
	page._on_enter();check(app.map_entry==null,"敌人页禁止快捷进入战斗")
	page._set_tab("map")
	page._select_node(4)
	check(page._enter_button.disabled and page.node_title(4).begins_with("5:"),"未解锁节点可预览但不能跳关")
	page._on_enter();check(app.map_entry==null,"锁定节点不能通过直接调用跳关")
	var event_index:=0
	for index in run.state.run_nodes.size():
		if run.state.run_nodes[index].get("kind","")=="event":event_index=index;break
	page._select_node(event_index)
	var event_id: String=run.state.run_nodes[event_index].get("eventId","")
	check(page.node_title(event_index)=="%d:"%(event_index+1)+str(page._names.events.get(event_id,"旅途奇遇")),"事件名称随实际随机事件匹配")
	await shot("04_event_preview")
	page._select_node(0)
	page._show_deck();check(is_instance_valid(page._deck_window) and page._deck_window.visible,"牌组可打开查看本局人物")
	page._deck_window.queue_free();await process_frame
	var source_rect: Rect2=page.map_window_rect()
	page._on_enter()
	var entry=app.map_entry
	check(is_instance_valid(entry),"地图页从真实窗口创建转场")
	var origin: Vector4=entry._material.get_shader_parameter("window_origin")
	check(is_equal_approx(origin.x,source_rect.position.x/1920) and is_equal_approx(origin.z,source_rect.size.x/1920),"转场起点与地图预览位置尺寸完全一致")
	await scene_changed
	while entry.age<.45:await process_frame
	await shot("05_window_expanding")
	while entry.age<.73:await process_frame
	check(entry._hud_started and not entry._hand_started,"地图铺满前启动HUD，手牌稍后接入")
	await shot("06_ui_joins")
	while entry.age<1.16:await process_frame
	check(not entry._cover.visible and entry._hand_started,"窗口铺满后移除覆盖并完整发牌")
	await shot("07_hand_joins")
	await entry.finished;await process_frame
	check(Motion.load_saved()==old_values,"全部流程保持F4透视与特效保存数据")
	await shot("08_ready")
	assert(change_scene_to_file("res://ui/screens/map/run_map.tscn")==OK)
	await scene_changed
	check(current_scene._age<.1,"从地图回到选关页重新展开卷轴")
	root.size=Vector2i(1280,720);await process_frame
	check(is_equal_approx(current_scene._fit_scale,minf(current_scene.size.x/2048.0,current_scene.size.y/1152.0)),"1280窗口尺寸保持逻辑画布同一布局比例")
	print("RESULT campaign scroll: %d passed, %d failed"%[passed,failed]);quit(1 if failed else 0)

