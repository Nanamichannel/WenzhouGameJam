extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Selection=preload("res://scripts/ui/card_selection_fx.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
const Flame=preload("res://ui/effects/character_flame.gd")
var checks:=0
var failed:=0
var folder: String
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	checks+=1
	if ok:print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))
func _go() -> void:
	create_timer(50).timeout.connect(func():push_error("Selection seal timed out");quit(1))
	root.size=Vector2i(1920,1080)
	folder=ProjectSettings.globalize_path("res://../build/selection_C_installed");DirAccess.make_dir_recursive_absolute(folder)
	var app=root.get_node("App")
	var config:=Motion.load_saved()
	var flame_config: Dictionary=Flame.shared().edits.duplicate(true)
	assert(change_scene_to_file("res://app/main.tscn")==OK);await scene_changed
	var menu: Node=await current_scene.wait_for_animated_menu()
	menu._start_pick_transition();await create_timer(2.0).timeout
	var pick=menu.get_node("InitialPick")
	var ids: Array=pick._buttons.keys()
	for index in 3:
		var id: String=ids[index]
		var button: Control=pick._buttons[id]
		var pose:=button.get_global_transform_with_canvas()
		pick._toggle_card(true,id)
		var target: Node2D=pick._slots[id]
		var effect=target.get_node_or_null("SelectionEffect")
		check(effect!=null and effect.style==2,"初选第%d张接入正式第三版"%(index+1))
		if effect==null:quit(1);return
		check(effect.extent==button.size and effect.position.is_equal_approx(button.position+button.size*.5),"初选敕印贴合实际卡面中心与比例")
		check(button.get_global_transform_with_canvas().is_equal_approx(pose),"选中不改变卡牌布局")
		pick._toggle_card(false,id)
		check(not target.has_node("SelectionEffect"),"初选取消立即移除敕印")
		pick._toggle_card(true,id)
	await create_timer(.4).timeout;await shot("01_initial_selected")
	pick._confirm_selection()
	check(pick._slots.values().all(func(slot):return not slot.has_node("SelectionEffect")),"初选确认收牌时清除全部敕印")
	await scene_changed
	var run=app.current_run
	assert(change_scene_to_file("res://ui/screens/initial_pick/initial_pick.tscn")==OK);await scene_changed
	var standalone=current_scene
	var standalone_id: String=standalone._buttons.keys()[0]
	await process_frame
	standalone._toggle_card(true,standalone_id)
	var anchor: Node2D=standalone._buttons[standalone_id].get_node("SelectionAnchor")
	check(anchor.has_node("SelectionEffect") and anchor.get_node("SelectionEffect").style==2,"独立初选网格也使用第三版敕印")
	standalone._toggle_card(false,standalone_id)
	check(not anchor.has_node("SelectionEffect"),"独立初选取消完整移除敕印")
	for i in 3:standalone._toggle_card(true,standalone._buttons.keys()[i])
	standalone._confirm_selection()
	check(standalone._buttons.values().all(func(button):return button.get_node_or_null("SelectionAnchor")==null or not button.get_node("SelectionAnchor").has_node("SelectionEffect")),"独立初选确认移除全部选中特效")
	await scene_changed
	app.current_run=run
	run.state.pending_reward=true;run.state.reward_source_battle=1;run.state.reward_rounds_remaining=1
	run.state.reward_candidates=["B25","B14","B03"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK);await scene_changed
	var reward=current_scene
	await create_timer(.8).timeout
	var before: int=run.state.cards.size()
	for i in 3:
		var id: String=["B25","B14","B03"][i]
		reward._select_card(id)
		var effect=reward._selection_targets[id].get_node("SelectionEffect")
		check(effect.style==2 and effect.rank==i and effect.extent==reward._card_buttons[id].size,"战后%s卡使用C版对应品质与实际尺寸"%["白","蓝","金"][i])
		check(reward._selection_targets.values().filter(func(t):return t.has_node("SelectionEffect")).size()==1,"奖励切换只保留当前选中敕印")
		check(run.state.cards.size()==before and run.state.pending_reward,"选择不提前领取奖励")
		await create_timer(.4).timeout;await shot("02_reward_%s"%id)
		reward._select_card(id)
		check(not reward._selection_targets[id].has_node("SelectionEffect") and reward._confirm.disabled,"奖励再次点击取消敕印与确认")
	# Production and the chosen preview use the exact same renderer and style.
	reward._select_card("B03")
	var effect=reward._selection_targets.B03.get_node("SelectionEffect")
	effect.set_process(false);effect.apply(1.25)
	check(effect._material.get_shader_parameter("rank")==2 and effect._material.get_shader_parameter("style")==2,"金卡日轮、冠纹、落金与C预览同实现")
	var target=reward._selection_targets.B03
	reward._confirm_selection()
	check(not target.has_node("SelectionEffect") and app.pick_campaign_entry!=null,"战后收牌前立即移除敕印，无残影")
	await scene_changed
	check(current_scene.scene_file_path.ends_with("run_map.tscn") and app.pick_campaign_entry==null,"C敕印不影响同实例收牌移交")
	check(Motion.load_saved()==config and Flame.shared().edits==flame_config,"选中/取消/收牌不改F4或背焰配置")
	print("RESULT selected C: %d checks, %d failures"%[checks,failed]);quit(1 if failed else 0)
