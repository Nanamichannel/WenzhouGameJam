extends SceneTree
const DB=preload("res://content/content_db.gd")
const Run=preload("res://domain/run/run_service.gd")
var checks:=0
var failed:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failed+=1;printerr("FAIL ",label)
func _initialize()->void:
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	check(db.errors.is_empty(),"实时正式内容加载")
	var expanded:Array=[]
	for id in db.cards:
		for ability in db.cards[id].abilities:
			if ability.trigger=="post_battle":
				check(ability.scope!="hand",str(id)+" 无遗留仅手牌的战后效果")
				if ability.scope=="hand_or_field":expanded.append(str(id))
	expanded.sort();check(expanded==["B13","B14","B28"],"三个手牌战后效果扩展，原有仅站场效果保留")
	for id in ["B13","B14","B28"]:
		for zone in ["hand","field","deck","dead","both","lose"]:_case(db,id,zone)
	print("RESULT post battle scope: ",checks," checks, ",failed," failures")
	quit(1 if failed else 0)
func _case(db,id:String,zone:String)->void:
	var run:=Run.new();assert(run.setup_demo(db))
	var uid:int=run.add_card_to_hand(StringName(id))
	if zone in ["field","dead","both","lose"]:
		var cells:Array=run.available_deploy_cells(run.card(uid))
		check(not cells.is_empty() and run.deploy(uid,cells[0]).ok,id+" "+zone+" 实际部署")
	if zone=="both":run.add_card_to_hand(StringName(id))
	if zone=="deck":
		run.state.hand.erase(uid);run.state.deck.append(uid);run.card(uid).zone=&"deck"
	run.state.pacts={"A05":30} if id=="B13" else {}
	var report:={"result":"lose" if zone=="lose" else "win","battle_index":run.state.battle_index,"base_hp":run.state.base_hp,
		"damage_to_base":0,"damage_taken_by_ally":{},"allies":[]}
	for card in run.field_cards():
		report.allies.append({"run_uid":card.uid,"hp":card.hp,"max_hp":card.max_hp,"alive":zone!="dead"})
	check(run.apply_battle_report(report).ok,id+" "+zone+" 实际结算成功")
	var count:=2 if zone=="both" else (1 if zone in ["hand","field"] else 0)
	var records:Array=run.ability_engine.log.filter(func(row):return row.card==id and row.trigger=="post_battle")
	check(records.size()==count,id+" "+zone+" 每实例恰好结算一次")
	if count==2:check(records[0].zone=="field" and records[1].zone=="hand",id+" 场上先于手牌结算")
	if id=="B13":check(run.state.pacts.A05==30+10*count,id+" "+zone+" 最高盟约实际增加")
	elif id=="B14":
		check(int(run.state.pacts.get("A03",0))==5*count,id+" "+zone+" 回合实际增加")
		check(run.state.next_draw_bonus==2*count,id+" "+zone+" 下场补牌目标实际增加")
	else:check(int(run.state.pacts.get("A06",0))==3*count,id+" "+zone+" 攻速盟约实际增加")
	check(run.invariants().ok,id+" "+zone+" 结算后区域保持有效")
