extends SceneTree
var failures:=0
var checks:=0
func _initialize()->void:_go.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;printerr("FAIL ",label)
func shot(name:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("N:/apps/GamejamWenzhou/build/initial_deal_review/"+name+".png")
func _go()->void:
	create_timer(25).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	assert(change_scene_to_file("res://app/main.tscn")==OK);await scene_changed
	var menu:Node=await current_scene.wait_for_animated_menu()
	menu._start_pick_transition();menu.set_process(false)
	check(menu.has_node("InitialPick") and menu._clip_name=="start_exit","点击后当帧创建选牌界面，菜单同时退场")
	var pick=menu.get_node("InitialPick")
	pick._ae_player.pause();pick.set_process(false)
	var slots:Array=[]
	for name in pick.AE_SLOT_NAMES:slots.append(pick._ae_stage.get_node(name))
	var animation:Animation=pick._ae_player.get_animation(pick.AE_ENTRANCE)
	check(is_equal_approx(animation.length,1.4),"用户选定第1版A，两组三张含小间隔1.40秒")
	for index in 6:
		var seconds:float=pick.deal_start(index)+0.001
		pick._ae_player.seek(seconds,true);pick._process(0.0);menu._advance_clip(0.0 if index==0 else pick.DEAL_GAP)
		for i in 6:
			check(slots[i].modulate.a>0.99 if i<=index else slots[i].modulate.a<0.01,"第%d次发牌仅前%d张可见：槽%d"%[index+1,index+1,i])
		check(not pick._card_unlock_times.is_empty(),"飞行期间落位门禁仍有效")
		if index in [0,2,4]:await shot("deal_%02d"%index)
	pick._ae_player.seek(0.70,true)
	check(slots.slice(0,3).all(func(slot):return slot.modulate.a>0.99) and slots.slice(3).all(func(slot):return slot.modulate.a<0.01),"前三张落位后留出小间隔，后三张尚未发出")
	for index in 6:
		pick._ae_player.seek(pick.deal_start(index)+pick.DEAL_FLIGHT+0.001,true);pick._process(0.0)
		var track:int=pick._ae_source.find_track(NodePath(pick.AE_SLOT_NAMES[index]+":position"),Animation.TYPE_VALUE)
		var destination:Vector2=pick._ae_source.value_track_interpolate(track,pick.AE_ENTRANCE_SECONDS)
		check(slots[index].position.distance_to(destination)<0.1 and absf(slots[index].rotation)<0.001,"第%d张快速落位并回正"%index)
		var id:String=pick._slots.find_key(slots[index])
		check(not pick._buttons[id].disabled,"第%d张落位立即可以选择"%index)
	pick._on_entrance_finished(pick.AE_ENTRANCE)
	check(pick._entrance_finished and pick._card_unlock_times.is_empty(),"发牌完成无卡滞留锁定")
	menu._advance_clip(1.0);await shot("deal_complete")
	print("RESULT initial deal sequence: ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
