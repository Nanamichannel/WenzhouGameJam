extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
const Loadout=preload("res://domain/battle/battle_loadout.gd")
const Sim=preload("res://domain/battle/battle_sim.gd")
const Geometry=preload("res://domain/battle/geometry.gd")
const Shots=preload("res://domain/battle/skill_projectiles.gd")
const Slashes=preload("res://domain/battle/skill_melee.gd")
const Art=preload("res://ui/actors/character_art.gd")
const Actor=preload("res://ui/actors/character_actor.gd")
const Motion=preload("res://ui/actors/character_motion.gd")
# Independent expected groups transcribed from the circled portrait sheet.
const GROUND=["B02","B03","B04","B06","B08","B11","B12","B13","B15","B16","B17","B19","B21","B22","B23","B24","B25","B27","B31"]
const TANKS=["B03","B12","B13","B16","B23","B25","B31"]
var failed:=0
var checks:=0
func _initialize()->void:_go.call_deferred()
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failed+=1;printerr("FAIL ",label)
func _go()->void:
	create_timer(45).timeout.connect(func():quit(1))
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	check(db.errors.is_empty(),"正式数据载入")
	check(preload("res://content/content_validator.gd").new().validate(db).errors.is_empty(),"内容校验")
	var canvas:=Control.new();canvas.set_meta("responsive_ui_scaled",true);root.add_child(canvas)
	root.size=Vector2i(1920,1080)
	var bg:=ColorRect.new();bg.size=Vector2(1920,1080);bg.color=Color("#eddfc7");bg.set_meta("responsive_ui_scaled",true);canvas.add_child(bg)
	var index:=0
	for key in db.cards:
		var id:=str(key);var card=db.cards[key]
		var ground:bool=id in GROUND
		var terrain:=&"ground" if ground else &"high"
		var radius:=0.5 if id in TANKS else (1.5 if ground else 3.0)
		check(card.deployment_terrain()==terrain,id+" 部署地形")
		check(is_equal_approx(card.range_cells,radius),id+" 基础范围")
		check((id in Shots.HIGH_ACTORS)==not ground,id+" 近远程表现")
		check((card.job=="肉盾")== (id in TANKS),id+" 肉盾职业")
		var run:=Run.new();assert(run.setup_demo(db))
		var uid:int=run.add_card_to_hand(key)
		var instance=run.card(uid)
		var valid:Array=run.available_deploy_cells(instance)
		check(not valid.is_empty() and valid.all(func(c):return Geometry.cell_mark(run.state.map,c)==("D" if ground else "G")),id+" 实际准备高亮")
		check(not run.deploy(uid,Vector2i(9,7) if ground else Vector2i(5,8)).ok,id+" 错误地形拒绝")
		check(run.deploy(uid,valid[0]).ok,id+" 正确地形部署")
		var carry=Loadout.from_dict({"battle":1,"allies":[],"spawns":[{"battle":1,"time":10,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}]},db)
		carry.allies.append(run.battle_unit_row(instance))
		var carried:=Sim.new();check(carried.setup(carry),id+" 准备转战斗")
		var loadout=Loadout.from_dict({"battle":1,"baseHp":100,"allies":[{"cardId":id,"cell":[5,8] if ground else [9,7]}],
			"spawns":[{"battle":1,"time":0,"enemyId":"WARRIOR","routeId":"R4","count":1,"interval":0}],
			"enemyOverrides":{"WARRIOR":{"hp":99999,"atk":0}}},db)
		var sim:=Sim.new();assert(sim.setup(loadout),str(sim.errors));sim.step(1.0/30.0)
		var unit=sim.state.get_unit(sim.state.ally_uids()[0]);var enemy=sim.state.get_unit(sim.state.enemy_uids()[0])
		for active in [false,true]:
			unit.skill_until=sim.state.time+10.0 if active and unit.skill_kind!=&"enhanced" else 0.0
			unit.energy=unit.energy_required if active else 0.0
			enemy.pos=unit.pos+Vector2((radius-0.01)*56,0)
			check(sim._in_attack_range(unit,enemy),id+" 范围内，技能="+str(active))
			enemy.pos=unit.pos+Vector2((radius+0.01)*56,0)
			check(not sim._in_attack_range(unit,enemy),id+" 范围外，技能="+str(active))
		var options:Dictionary=Motion.shared().options(id,"attack",ground)
		check((options.preset=="aim_shot")==not ground,id+" 实际普通攻击动作")
		if id in TANKS:
			check(unit.block_range<=radius,id+" 阻挡距离在射程内")
			enemy.pos=unit.pos+Vector2(radius*56-0.1,0)
			check(sim._find_blocker(enemy)==unit,id+" 可在攻击范围内阻挡")
			sim._link_block(unit,enemy);unit.skill_until=0.0;unit.energy=0.0
			sim._target_allies();check(unit.target_uid==enemy.uid,id+" 阻挡后能选择目标")
			var hp:float=enemy.hp;unit.attack_progress=1.0;sim._attack(0.0)
			for hit in sim._pending_skill_projectiles:sim.state.time=maxf(sim.state.time,float(hit.at)+0.001)
			sim._resolve_skill_projectiles()
			check(enemy.hp<hp,id+" 阻挡后实际普攻伤害")
		var actor:=Actor.new();canvas.add_child(actor);actor.configure(id,ground)
		actor.anchor=Vector2(120+(index%8)*238,190+(index/8 as int)*265);actor.options.height=82;actor.advance(0.0)
		var label:=Label.new();label.set_meta("responsive_ui_scaled",true);label.text="%s %s\n%s · 直径%s"%[id,card.name,"地面近战" if ground else "高台远程",radius*2]
		label.add_theme_color_override("font_color",Color("#50361e"));label.add_theme_font_size_override("font_size",15)
		label.position=actor.anchor+Vector2(-110,14);canvas.add_child(label)
		index+=1
	check(db.cards[&"B26"].name=="破阵·王诤" and Art.BASE.B26=="B07","破阵姓名与人物对应")
	check(Art.character_layer("B26","body").resource_path.ends_with("neutral_body_B07.png"),"破阵实际读取王诤立绘")
	check(Shots.HIGH_ACTORS.size()==13 and GROUND.size()==19 and TANKS.size()==7,"13高台、19地面、7肉盾")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../build/character_roles_update/actual_portraits.png")
	print("RESULT character roles: ",checks," checks, ",failed," failures")
	quit(1 if failed else 0)
