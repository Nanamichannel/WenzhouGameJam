extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Motion=preload("res://ui/screens/preparation/motion_values.gd")
const Victory=preload("res://ui/effects/battle_victory_sequence.gd")
var passed:=0
var failed:=0
var impacts:=0
var endings:=0
func _initialize() -> void:_go.call_deferred()
func check(ok: bool,label: String) -> void:
	if ok:passed+=1;print("PASS ",label)
	else:failed+=1;printerr("FAIL ",label)
func shot(name: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=ProjectSettings.globalize_path("res://../build/battle_victory_review")
	DirAccess.make_dir_recursive_absolute(folder)
	root.get_texture().get_image().save_png(folder.path_join(name+".png"))
func _go() -> void:
	create_timer(40).timeout.connect(func():push_error("Victory test timed out");quit(1))
	root.size=Vector2i(1920,1080)
	var old_config:=Motion.load_saved()
	var app:=root.get_node("App")
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var run:=Run.new();assert(run.setup_demo(db));app.current_run=run
	var loadout=run.build_battle_loadout()
	loadout.spawn_rows=[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}]
	app.pending_battle=loadout
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK)
	await scene_changed
	var battle=current_scene
	battle.set_process(false);battle.board.set_process(false)
	check(battle._run_mode and battle.sim.errors.is_empty(),"实际战斗场景使用本局数据")
	battle.sim.step(1.0/30.0)
	battle.board.update_positions(1,true);battle.board.push_fx(battle.sim.drain_fx());battle.board._process(.01)
	var enemy=battle.sim.state.get_unit(battle.sim.state.enemy_uids()[0])
	var uid: int=enemy.uid
	var actor=battle.board.characters.actors[uid]
	battle.sim._kill(enemy)
	battle.board.push_fx(battle.sim.drain_fx())
	battle.sim.step(1.0/30.0)
	check(str(battle.sim.state.result)=="win" and actor._dying,"最后敌人真实死亡，启动原消散动画")
	battle.clock.paused=true;battle.clock.speed=.2
	battle._update_hud()
	var sequence=battle._victory_sequence
	sequence.set_process(false)
	sequence.landed.connect(func():impacts+=1)
	sequence.finished.connect(func():endings+=1)
	check(is_instance_valid(sequence) and not battle._end_panel.visible,"胜利自动创建演出，不提前弹出旧结算框")
	check(not battle.clock.paused and battle.clock.speed==1.0,"消散按正常速度完成，不残留暂停或瞄准慢放")
	battle._update_hud()
	check(battle._victory_sequence==sequence,"重复刷新不重播胜利")
	battle._on_settle()
	check(not run.state.pending_reward and not battle._settlement_started,"消散和胜利动画结束前禁止提前结算")
	sequence.advance(2)
	check(sequence.phase=="deaths" and sequence.rest_age==0,"敌人尚未消失时不开始一秒休息")
	battle.board._process(.70);sequence.advance(.1)
	check(sequence.phase=="deaths" and actor._death_age>.69,"消散尾段完整保留，不因模拟已结束跳过")
	await shot("01_last_enemy_dissolves")
	battle.board._process(.4);sequence.advance(0)
	check(not battle.board.characters.actors.has(uid) and sequence.phase=="rest","最后敌人视觉清理后才开始计时")
	sequence.advance(.99)
	check(sequence.phase=="rest" and sequence.age==0,"消失后完整安静休息一秒")
	await shot("02_quiet_beat")
	sequence.advance(.011)
	check(sequence.phase=="slam" and sequence.age==0,"一秒后才出现胜利字样")
	sequence.advance(.16);await shot("03_slam_incoming")
	sequence.advance(.15);await shot("04_impact")
	check(impacts==1 and not run.state.pending_reward,"胜利砸下时只触发一次落地反馈，未提前离场")
	sequence.advance(.40);await shot("05_victory_settled")
	check(current_scene==battle and sequence.phase=="slam","字样砸下后保留阅读时间")
	var before: int=run.state.metrics.get("battlesCompleted",0)
	sequence.advance(2)
	battle._on_settle();sequence.advance(2)
	check(endings==1 and battle._settlement_started,"自动结算一次，重复回调不重复奖励")
	var entry=battle._reward_transition
	check(is_instance_valid(entry) and entry.style==2 and entry.age>=entry.ENTRY_AT,"实际胜利后进入用户选定C托卷升幕，不重播胜利和休息")
	check(not sequence.visible and entry.page._transitioning,"旧胜利标题同时移交，过渡中锁住选牌")
	entry.set_process(false)
	var prepared=entry.page
	entry.apply(2.65);await shot("06_C_scroll_rising")
	check(entry.page._paper_root.position.y>0 and entry.page._art.open==1,"C以整幅纸卷上升，保持纸面宽高比例")
	entry.page._select_card(entry.page._card_buttons.keys()[0])
	check(entry.page._selected_id=="","过渡中点击不提前选牌")
	entry.apply(entry.DURATIONS[2])
	var card_rects: Array=[]
	for button in prepared._card_buttons.values():card_rects.append(button.get_global_rect())
	entry._finish_live.call_deferred()
	await scene_changed
	check(current_scene.scene_file_path.ends_with("reward_screen.tscn") and run.state.pending_reward,"胜利演出后自动进入实际战后选牌页")
	check(current_scene==prepared and not current_scene._transitioning,"保留已入场的实际奖励页，不重建或重播发牌")
	var landed_rects: Array=[]
	for button in current_scene._card_buttons.values():landed_rects.append(button.get_global_rect())
	var same_rects:=true
	for i in card_rects.size():
		if not card_rects[i].is_equal_approx(landed_rects[i]):
			same_rects=false;printerr("CARD RECT ",card_rects[i]," -> ",landed_rects[i])
	check(same_rects,"C结束交接前后卡牌矩形相同，无跳位和拉伸")
	check(current_scene._card_buttons.values().all(func(button):return not button.disabled),"交接后候选立即可以选")
	var index:=0
	for button in current_scene._card_buttons.values():
		check(button.size.is_equal_approx(Vector2(400,503.57143)) and absf((button.position+button.size*.5).y-550)<.01,"重排第%d张卡面放大并上移，原始宽高比保持"%(index+1))
		index+=1
	check(int(run.state.metrics.get("battlesCompleted",0))==before+1,"战斗报告只结算一次")
	check(Motion.load_saved()==old_config,"胜利演出保持F4所有保存参数")
	await create_timer(.8).timeout;await shot("06_existing_reward_route")
	var texture:=Victory.ART.get_image()
	check(texture.get_pixel(0,0).a==0 and texture.get_pixel(texture.get_width()-1,texture.get_height()-1).a==0,"生图胜利素材已去底为透明PNG")
	# The sandbox and defeat retain their existing manual settlement controls.
	app.current_run=null
	assert(change_scene_to_file("res://ui/screens/battle/battle_sandbox.tscn")==OK);await scene_changed
	battle=current_scene;battle.set_process(false)
	battle.sim.state.result=&"win";battle._update_end_panel()
	check(not battle._run_mode and battle._end_panel.visible and not battle._victory_started,"非正式战斗沙盒保留重开和手动结算")
	battle._run_mode=true;battle.sim.state.result=&"lose";battle._update_end_panel()
	check(battle._end_panel.visible and not battle._victory_started,"失败不播放胜利，不自动领取奖励")
	print("RESULT victory: %d passed, %d failed"%[passed,failed]);quit(1 if failed else 0)
