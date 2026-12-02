extends SceneTree

const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Face=preload("res://ui/card_face.gd")
const HoverPopup=preload("res://ui/card_hover_popup.gd")
const Text=preload("res://ui/card_hover_text.gd")
const Motion=preload("res://ui/actors/character_motion.gd")
const Actor=preload("res://ui/actors/character_actor.gd")
const OUTPUT="res://../build/card_hover_review"
var passed:=0
var failed:=0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool,label: String) -> void:
	if ok: passed+=1;print("PASS ",label)
	else: failed+=1;printerr("FAIL ",label)

func _shot(filename: String) -> void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var output:=ProjectSettings.globalize_path(OUTPUT)
	DirAccess.make_dir_recursive_absolute(output)
	root.get_texture().get_image().save_png(output.path_join(filename))

func _go() -> void:
	create_timer(65).timeout.connect(func():quit(1))
	root.size=Vector2i(1920,1080)
	var db=DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var all_faces:=true
	var paths:={}
	for index in range(24,33):
		var id:=StringName("B%02d"%index)
		var art:Texture2D=Face._art_for(id,&"white")
		all_faces=all_faces and Face.has_authored_art(id) and art!=null and not paths.has(art.resource_path)
		paths[art.resource_path]=true
	check(all_faces,"九张白卡全部使用独立手绘卡面")
	var white_map=JSON.parse_string(FileAccess.get_file_as_string("res://Cailiao/UI/卡牌/独立卡面/white_mapping.json"))
	check(white_map.B27.pacts==["A07"] and white_map.B28.pacts==["A06"] and white_map.B30.pacts==["A01"]
		and white_map.B31.pacts==["A08"] and white_map.B32.pacts==["A05"],"白卡按姓名和回转、攻速、献祭、生命、攻击图标对应")
	var breathing:=true
	for id in db.cards:
		var actor:=Actor.new()
		root.add_child(actor)
		actor.configure(str(id),false)
		var before:Dictionary=actor.idle_pose()
		actor.advance(0.8)
		breathing=breathing and actor.options.breath>3.0 and before.lift!=actor.idle_pose().lift and actor._ground_shadow!=null
		actor.queue_free()
	check(breathing,"32张人物卡全部有加强呼吸，身体和脚底阴影独立变化")
	var run=Run.new()
	assert(run.setup_demo(db))
	var app=root.get_node("App")
	app.current_run=run
	assert(change_scene_to_file("res://ui/screens/initial_pick/initial_pick.tscn")==OK)
	await scene_changed
	var pick=current_scene
	var source:Button=pick._buttons.values()[0]
	source.mouse_entered.emit()
	var popup=HoverPopup.shared(source.get_viewport())
	check(not popup.visible,"只悬浮不按右键时不显示详情")
	var held:=InputEventMouseButton.new()
	held.button_index=MOUSE_BUTTON_RIGHT
	held.pressed=true
	held.position=source.get_global_rect().get_center()
	Input.parse_input_event(held)
	await process_frame
	check(popup.visible and not popup.title_label.text.is_empty() and source.tooltip_text.is_empty(),"悬浮并按住右键立即显示详情")
	check(popup.mouse_filter==Control.MOUSE_FILTER_IGNORE and popup.get_parent().layer>=100,"详情层显示在卡牌上方并穿透点击")
	await _shot("initial_pick_hover.png")
	var click:=InputEventMouseButton.new()
	click.pressed=true
	click.button_index=MOUSE_BUTTON_LEFT
	popup._input(click)
	source.toggled.emit(true)
	check(not popup.visible and pick._selected.size()==1,"点击仍选中卡牌，详情框及时收起")
	source.mouse_entered.emit()
	source.mouse_exited.emit()
	check(not popup.visible,"指针离开卡牌立即隐藏")
	var test_card=db.cards[&"B02"]
	var longest:=0
	var overflow:=false
	for id in db.cards:
		popup.present(source,db.cards[id],db)
		var font:Font=popup.skill_label.get_theme_font("font")
		var font_size:int=popup.skill_label.get_theme_font_size("font_size")
		var measured:=font.get_multiline_string_size(popup.skill_label.text,HORIZONTAL_ALIGNMENT_LEFT,790,font_size,-1,
			TextServer.BREAK_MANDATORY|TextServer.BREAK_WORD_BOUND|TextServer.BREAK_ADAPTIVE).y
		overflow=overflow or measured>popup.skill_label.size.y+1
		longest=maxi(longest,popup.skill_label.text.length())
	check(not overflow,"全部32张卡技能介绍在详情纸面内完整排版")
	popup.present(source,test_card,db)
	check(popup.skill_label.text.contains("22") and popup.skill_label.text.contains("80%") and popup.skill_label.text.contains("0.75")
		and popup.skill_label.text.contains("0.1"),"王德介绍保留技力、伤害、小塔圆区及眩晕数值")
	await _shot("gold_skill_hover.png")
	popup.present(source,db.cards[&"B06"],db)
	check(popup.pact_rows.get_child_count()==2 and popup.pact_rows.get_child(0).get_child_count()==2,
		"多盟约按图标加名称一行一个显示")
	await _shot("two_pacts_hover.png")
	var old_value:float=test_card.skill.damageBonus
	test_card.skill.damageBonus=0.93
	check(Text.describe(test_card).contains("93%"),"介绍数字实时读取技能数据，跟随表格调整")
	test_card.skill.damageBonus=old_value
	run.state.pending_reward=true
	run.state.reward_rounds_remaining=1
	run.state.reward_source_battle=1
	run.state.reward_candidates=["B27","B29","B30"]
	assert(change_scene_to_file("res://ui/screens/reward/reward_screen.tscn")==OK)
	await scene_changed
	await create_timer(1.0).timeout
	var reward=current_scene
	source=reward._card_buttons["B27"]
	source.mouse_entered.emit()
	check(popup.visible and popup.title_label.text==db.cards[&"B27"].name,"战后奖励选卡使用相同悬浮详情")
	await _shot("reward_white_hover.png")
	for row in db.progression:row["shop"]=true
	run.state.pending_reward=false
	run.state.shop_active=true
	run.state.gold=9999
	run.ensure_shop()
	assert(change_scene_to_file("res://ui/screens/shop/shop_screen.tscn")==OK)
	await scene_changed
	await create_timer(1.0).timeout
	var shop=current_scene
	source=shop._offer_buttons.values()[0]
	var motion:=InputEventMouseMotion.new()
	motion.position=source.get_global_transform_with_canvas()*source.size*0.5
	root.push_input(motion,true)
	await process_frame
	check(popup.visible and source.has_meta("card_hover_id"),"商店售卖卡牌支持即时详情")
	var original_position:Vector2=popup.position
	var original_size:Vector2=popup.size
	var original_title:String=popup.title_label.text
	var pointer_delta:=Vector2(18,12)
	motion=motion.duplicate()
	motion.position+=pointer_delta
	root.push_input(motion,true)
	await process_frame
	check(popup.visible and popup.position.is_equal_approx(original_position+pointer_delta)
		and popup.size==original_size and popup.title_label.text==original_title,"同张卡牌内移动鼠标时详情框同步跟随，内容与尺寸保持稳定")
	var edge:=InputEventMouseMotion.new()
	for point in [Vector2(1,1),Vector2(1919,1),Vector2(1,1079),Vector2(1919,1079)]:
		edge.position=point
		popup._input(edge)
		var bounds:Rect2=popup.get_global_rect()
		check(bounds.position.x>=15.9 and bounds.position.y>=15.9 and bounds.end.x<=1904.1 and bounds.end.y<=1064.1,
			"跟随到屏幕角落%s时详情框仍完整可见"%point)
	var extent:Vector2=popup.size*popup.scale
	var edge_x:=1920.0-16.0-extent.x
	var continuous:=true
	var previous_point:=Vector2.ZERO
	for x in range(900,1201):
		edge.position=Vector2(float(x),300)
		popup._input(edge)
		if x>900:continuous=continuous and popup.position.distance_to(previous_point)<=1.01
		previous_point=popup.position
	check(continuous and is_equal_approx(popup.position.x,edge_x),"面板连续抵住右边界，无换边跳跃")
	var pinned:Vector2=popup.position
	edge.position=Vector2(1300,320)
	popup._input(edge)
	check(is_equal_approx(popup.position.x,pinned.x) and is_equal_approx(popup.position.y,pinned.y+20),"右边界只限制横向，纵向继续跟鼠标移动")
	edge.position=Vector2(600,1000)
	popup._input(edge)
	pinned=popup.position
	edge.position=Vector2(620,1040)
	popup._input(edge)
	check(is_equal_approx(popup.position.y,pinned.y) and is_equal_approx(popup.position.x,pinned.x+20),"底边界只限制纵向，横向继续跟鼠标移动")
	popup._input(motion)
	await _shot("shop_hover.png")
	click.position=motion.position
	root.push_input(click,true)
	var release:InputEventMouseButton=click.duplicate()
	release.pressed=false
	root.push_input(release,true)
	await process_frame
	check(shop._character_details.visible,"详情悬浮不会阻挡原有购买确认")
	shop._character_details.hide()
	popup.dismiss()
	# Use an actual modal choice viewport; it cannot share the main-window canvas.
	var choice_db=DB.new()
	choice_db.load_campaign("res://content/campaigns/choice_trial.json")
	var choices=Run.new()
	assert(choices.setup_demo(choice_db))
	choices.state.preferred_draw_uid=choices.add_card_to_deck(&"B09")
	choices.draw_one()
	app.current_run=choices
	app._choice_overlay.sync(choices)
	await process_frame
	var window=app._choice_overlay
	check(window.visible and window._options.get_child_count()>0,"真实剔除选牌弹窗可以打开")
	var option:Button=window._options.get_child(0)
	option.mouse_entered.emit()
	var modal_popup=HoverPopup.shared(window)
	check(modal_popup.visible and modal_popup!=popup,"模态选牌窗口拥有自己的悬浮层")
	check(modal_popup.position.x>=0 and modal_popup.position.y>=0
		and modal_popup.get_global_rect().end.x<=window.size.x+1 and modal_popup.get_global_rect().end.y<=window.size.y+1,
		"窄选牌窗口内详情框完整可见")
	modal_popup.dismiss()
	window.hide()
	var deck_window=preload("res://ui/battle_table.gd").show_deck(shop,["鸣钟·王名世"],[Color.WHITE],[db.cards[&"B27"]],db)
	await process_frame
	var list:ItemList=deck_window.get_child(0)
	var hover:=InputEventMouseMotion.new()
	hover.position=list.get_item_rect(0).get_center()
	list.gui_input.emit(hover)
	var deck_popup=HoverPopup.shared(deck_window)
	check(deck_popup.visible and deck_popup.title_label.text==db.cards[&"B27"].name,"查看卡组列表也能悬浮读取详情")
	deck_popup.dismiss()
	held.pressed=false
	Input.parse_input_event(held)
	await process_frame
	check(not popup.visible,"松开右键立即隐藏详情")
	deck_window.queue_free()
	print("RESULT: %d passed, %d failed; longest description %d characters"%[passed,failed,longest])
	quit(1 if failed else 0)

