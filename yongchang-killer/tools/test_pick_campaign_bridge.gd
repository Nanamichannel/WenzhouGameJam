extends SceneTree
const Motion=preload("res://ui/effects/initial_deal_candidates.gd")
const Config=preload("res://ui/screens/preparation/motion_values.gd")
const OUT:="res://../build/pick_campaign_bridge"
var failures:=0
var checks:=0
var _folder: String
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,title: String) -> void:
	checks+=1
	if not ok:failures+=1;printerr("FAIL ",title)
	else:print("PASS ",title)
func shot(name: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join(name+".png"))
func _go() -> void:
	create_timer(55).timeout.connect(func():push_error("Pick campaign bridge timed out");quit(1))
	root.size=Vector2i(1920,1080)
	_folder=ProjectSettings.globalize_path(OUT);DirAccess.make_dir_recursive_absolute(_folder)
	var old_config:=Config.load_saved()
	var app:=root.get_node("App")
	assert(change_scene_to_file("res://app/main.tscn")==OK);await scene_changed
	var menu: Node=await current_scene.wait_for_animated_menu()
	menu._start_pick_transition()
	await create_timer(1.6).timeout
	var pick=menu.get_node("InitialPick")
	var initial=current_scene
	var ids: Array=pick._buttons.keys()
	var selected: Array=[ids[0],ids[2],ids[4]]
	for id in selected:pick._toggle_card(true,id)
	var other: Control=pick._buttons[ids[1]]
	var pose:=other.get_global_transform_with_canvas()
	await shot("00_before")
	pick._confirm_selection()
	var bridge=app.pick_campaign_entry
	check(is_instance_valid(bridge) and bridge._groups.size()==3,"初选一次创建三组九张跨页面副本")
	check(selected.all(func(id):return pick._buttons[id].modulate.a==0),"只隐藏被选原卡，由原位副本接管")
	check(other.modulate.a==1 and other.get_global_transform_with_canvas().is_equal_approx(pose),"未选卡保持原位")
	pick._confirm_selection();check(app.pick_campaign_entry==bridge,"重复确认不重复发牌或创建转场")
	bridge.set_process(false)
	for group in bridge._groups:
		check(group.cards.size()==3,"每组恰好三张")
		for card in group.cards:
			check((card.position+card.size*.5).distance_to(group.origin)<.01,"三张从被选原位出现")
	bridge._apply(.30);await shot("01_spread")
	check(not bridge._page_layer.visible and is_instance_valid(pick),"展开前段保留初选页面")
	bridge._apply(1.18);await shot("02_cards_first")
	check(not bridge._page_layer.visible and is_instance_valid(pick),"飞牌前半程不显示选关UI")
	bridge._apply(1.30);await shot("02_scroll_joins")
	check(bridge._page_layer.visible and bridge._target._age>0 and is_instance_valid(pick),"牌飞近底部才开始展开新卷轴")
	check(bridge._target._collection_incoming and not bridge._target._collection_landed,"牌组底座先接住收牌，不提前重复显示新卡")
	bridge._apply(1.40);await shot("03_flight")
	check(bridge._groups[0].cards[0].modulate.a>0,"飞行中副本持续可见")
	bridge._apply(1.80);await shot("04_landed")
	check(bridge._target._collection_landed and bridge._groups.all(func(g):return g.cards.all(func(c):return c.modulate.a==0)),"九张收回后显示真实牌组")
	var prepared=bridge._target
	bridge._apply(bridge.DURATION)
	var age_before: float=prepared._age
	var preview_before: Rect2=prepared._map_window.get_global_rect()
	var canvas_before: Transform2D=prepared._canvas.get_global_transform_with_canvas()
	bridge._finish(true);await process_frame
	check(current_scene==prepared and not is_instance_valid(initial),"复用已展开的实际选关场景，旧页才退场")
	check(current_scene._age>=age_before and current_scene._age<age_before+.1 and not current_scene._entering and app.pick_campaign_entry==null,"交接保留当前动画时钟，立即解锁，无尾部跳帧")
	check(current_scene._canvas.get_global_transform_with_canvas().is_equal_approx(canvas_before) and current_scene._map_window.get_global_rect().is_equal_approx(preview_before),"交接前后画布及地图尺寸完全一致，无拉伸")
	await shot("05_complete")
	check(Config.load_saved()==old_config,"收牌接卷不改F4用户数据")
	# Every reward round uses the exact same selected motion and unlocks on landing.
	var run=app.current_run
	run.state.pending_reward=true;run.state.reward_rounds_remaining=2;run.state.reward_source_battle=2
	run.state.reward_candidates=["B03","B14","B24"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK);await scene_changed
	var reward=current_scene
	for round_index in 2:
		check(reward._card_buttons.size()==3,"第%d轮奖励发三张候选"%(round_index+1))
		check(reward._card_buttons.values().all(func(c):return c.disabled),"第%d轮飞行中候选不可点击"%(round_index+1))
		await create_timer(.72).timeout
		for i in 3:
			var card: Control=reward._card_buttons.values()[i]
			check(not card.disabled and card.rotation==0 and card.modulate.a==1,"奖励卡落位回正后立即可选")
		await shot("reward_%d"%round_index)
		if round_index==0:
			var id: String=reward._card_buttons.keys()[0]
			reward._select_card(id);reward._confirm_selection()
			await create_timer(1.10).timeout
			check(current_scene==reward and not reward._leaving and run.state.reward_rounds_remaining==1,"收牌后下一奖励轮继续沿用新发牌")
	# The last reward round shares the bridge and domain settlement runs once.
	var last_id: String=reward._card_buttons.keys()[0]
	var count_before: int=run.state.cards.size()
	var node_before: int=run.state.node_index
	var rewards_before: int=run.state.metrics.get("rewardsClaimed",0)
	reward._select_card(last_id);reward._confirm_selection()
	var reward_bridge=app.pick_campaign_entry
	check(is_instance_valid(reward_bridge) and reward_bridge._groups.size()==1 and reward_bridge._groups[0].cards.size()==3,"战后最后一轮复用同一收牌接卷，选中牌变三张")
	# Preparing the next battle can create additional cards via actual passives.
	var count_after: int=run.state.cards.size()
	check(count_after>=count_before+3 and int(run.state.metrics.get("rewardsClaimed",0))==rewards_before+1 and not run.state.pending_reward and run.state.node_index==node_before+1,"奖励入组、洗牌及推进节点只结算一次（允许角色被动加牌）")
	reward._confirm_selection();reward._on_skip();reward._on_menu()
	check(app.pick_campaign_entry==reward_bridge and run.state.cards.size()==count_after and int(run.state.metrics.get("rewardsClaimed",0))==rewards_before+1,"战后收牌期间重复点击不重复领取或跳过")
	await scene_changed
	check(current_scene.scene_file_path.ends_with("run_map.tscn") and app.pick_campaign_entry==null,"战后三张收回后沿用已展开选关页")
	check(Config.load_saved()==old_config,"初选和战后复用均不改F4数据")
	print("RESULT pick campaign bridge: %d checks, %d failures"%[checks,failures]);quit(1 if failures else 0)
