extends SceneTree
const Actor=preload("res://ui/actors/character_actor.gd")
const Enemy=preload("res://ui/actors/enemy_actor.gd")
const Art=preload("res://ui/actors/enemy_art.gd")
const DB=preload("res://content/content_db.gd")
# Verified against the original enemy sprites, not inferred from faction.
const SOURCE_LEFT := ["WARRIOR","ARCHER","TANK","ASSASSIN","BOSS_C"]
var failures:=0
var checks:=0
func _initialize()->void:_go.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;printerr("FAIL ",label)
func _go()->void:
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var canvas:=Control.new();canvas.set_meta("responsive_ui_scaled",true);root.add_child(canvas)
	root.size=Vector2i(1920,1080)
	var bg:=ColorRect.new();bg.size=Vector2(1920,1080);bg.color=Color("#e3cfa9");bg.set_meta("responsive_ui_scaled",true);canvas.add_child(bg)
	var ids:Array=Art.IDS.duplicate()
	for id in db.cards:
		if db.cards[id].range_cells>0.5:ids.append(str(id))
	for index in ids.size():
		var id:String=ids[index]
		var enemy:bool=Art.supported(id)
		var actor:Actor=Enemy.new() if enemy else Actor.new();canvas.add_child(actor)
		actor.configure(id,id not in (Art.RANGED if enemy else Actor.Motion.HIGH_IDS))
		check(actor._facing==(-1.0 if enemy else 1.0),id+" 敌方默认向左，我方默认向右")
		var native:float=-1.0 if id in SOURCE_LEFT else 1.0
		var expected_texture:float=(-1.0 if enemy else 1.0)*native
		check(actor.texture_facing()==expected_texture,id+" 按原画原生朝向换算默认镜像")
		if actor is Enemy:actor.moving=false
		actor.anchor=Vector2(140+(index%8)*235,220+(index/8 as int)*220)
		actor.advance(0.0)
		actor.aim_at(actor.anchor+Vector2(150,0),0.0)
		actor.play("attack",actor.anchor+Vector2(-150,0),0.18)
		check(actor._facing==1.0 and actor._turn_to==-1.0,id+" 左侧目标触发翻转，开始姿态连续")
		actor.advance(0.02)
		check(actor._facing<1.0 and actor._facing> -1.0,id+" 翻转有中间动画")
		actor.advance(0.05)
		check(is_equal_approx(actor._facing,-1.0) and actor.age<0.18,id+" 出手前完成镜像")
		check(is_equal_approx(actor.texture_facing(),-native),id+" 左侧攻击的素材方向正确")
		actor.advance(1.0)
		check(actor._facing==-1.0 and actor.motion_pose().offset.length()<0.001,id+" 攻击结束保留朝向并归位")
		actor.play("attack",actor.anchor+Vector2(150,0),0.18);actor.advance(0.07)
		check(actor._facing==1.0,id+" 切回右侧完成反向翻转")
		check(is_equal_approx(actor.texture_facing(),native),id+" 右侧攻击的素材方向正确")
		actor.advance(1.0);actor.play("attack",actor.anchor+Vector2(-150,0),0.0)
		check(actor._facing==-1.0,id+" 无预告即时攻击也在出手前完成翻转")
		actor.advance(1.0);var face:float=actor._facing
		actor.play("attack",actor.anchor+Vector2(0,150),0.18)
		check(actor._facing==face and actor._turn_to==-1.0,id+" 正上正下不抖动翻面")
		actor.advance(1.0)
		var before:Vector2=actor.visual_center()
		actor.play("attack",actor.anchor+Vector2(150,0),0.0);actor.advance(1.0)
		var right:Vector2=actor.visual_center()
		check(absf((before.x-actor.anchor.x)+(right.x-actor.anchor.x))<0.05,id+" 受击／背焰中心随立绘镜像")
		actor.play("attack",actor.anchor+Vector2(-150,0),0.18);actor.advance(0.07);actor.die()
		check(actor._death_facing==actor.texture_facing(),id+" 阵亡保留当时镜像方向")
		actor.configure(id,id not in Actor.Motion.HIGH_IDS)
		actor.play("attack",actor.anchor+Vector2(-actor.default_facing()*150,0),0.18)
		actor.advance(0.07);actor.clear_attack_target();actor.advance(0.01)
		check(actor._facing==-actor.default_facing(),id+" 目标消失不打断当前攻击朝向")
		actor.advance(1.0);actor.advance(0.08)
		check(actor._facing==actor.default_facing(),id+" 攻击收尾后无目标回默认方向")
		actor.aim_at(actor.anchor+Vector2(-actor.default_facing()*150,0),0.18);actor.advance(0.07)
		check(actor._facing==-actor.default_facing() and not actor._return_to_default,id+" 新目标打断回默认方向")
		# Render clean left-facing portraits for review.
		actor.configure(id,id not in Actor.Motion.HIGH_IDS);actor.advance(0.0)
		if actor is Enemy:actor.moving=false
		actor.play("attack",actor.anchor+Vector2(-150,0),0.18);actor.advance(0.12)
		var label:=Label.new();label.set_meta("responsive_ui_scaled",true);label.text=id+" ←";label.position=actor.anchor+Vector2(-45,18);label.add_theme_color_override("font_color",Color("#50331c"));canvas.add_child(label)
	var projected:=Actor.new();canvas.add_child(projected);projected.configure("B05",false)
	projected.project_point=func(point:Vector2)->Vector2:return Vector2(point.x-point.y*0.7,point.y)
	projected.play("attack",Vector2(20,100),0.18);projected.advance(0.07)
	check(projected._facing==-1.0,"透视后目标在画面左侧，按画面方向翻转")
	projected.configure("B05",false);projected.play("attack",Vector2(-120,0),0.18);projected.advance(0.01)
	projected.play("attack",Vector2(-120,0),0.0)
	check(projected._facing==-1.0,"翻转途中遇到立即出手，先完成目标侧翻转")
	projected.free()
	var busy:=Actor.new();canvas.add_child(busy);busy.configure("B04",true)
	busy.play("reflect",Vector2(120,0));busy.advance(0.01)
	busy.play("attack",Vector2(-120,0),0.12);busy.advance(0.07)
	check(busy._facing==-1.0 and busy._last_event=="reflect","反击动作优先级不再阻止攻击转向")
	busy.aim_at(Vector2(120,0),0.12);busy.advance(0.02)
	busy.aim_at(Vector2(-120,0),0.10);busy.advance(0.07)
	check(busy._facing==-1.0,"前摇中目标换边独立更新转向")
	busy.configure("B05",false);check(busy._facing==1.0 and busy.texture_facing()==1.0,"我方持弓人物默认朝右，保留原画方向")
	busy.configure("ARCHER",false);check(busy._facing==-1.0 and busy.texture_facing()==1.0,"敌方射手默认朝左，保留左向原画")
	busy.aim_at(Vector2(120,0),0.1);busy.advance(0.07)
	check(busy.texture_facing()==-1.0,"敌方射手攻击右侧时才镜像左向原画")
	busy.free()
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("N:/apps/GamejamWenzhou/build/initial_deal_review/left_facing.png")
		for child in canvas.get_children():
			if child!=bg:child.hide()
		for index in 3:
			var id:String=["B05","B20","ARCHER"][index]
			var actor:Actor=Enemy.new() if id=="ARCHER" else Actor.new()
			canvas.add_child(actor);actor.configure(id,false);actor.options.height=160
			if actor is Enemy:actor.moving=false
			actor.anchor=Vector2(400+index*550,550);actor.advance(0.0)
			var label:=Label.new();label.set_meta("responsive_ui_scaled",true);label.text=id+(" 敌方默认 ←" if id=="ARCHER" else " 我方默认 →");label.position=actor.anchor+Vector2(-100,30);label.add_theme_color_override("font_color",Color("#50331c"));canvas.add_child(label)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("N:/apps/GamejamWenzhou/build/initial_deal_review/default_bow_facing.png")
	print("RESULT attack facing: ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
