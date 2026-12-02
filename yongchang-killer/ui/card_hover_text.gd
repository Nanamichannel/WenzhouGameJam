extends RefCounted

const Info = preload("res://ui/card_info.gd")
const PERCENT_FIELDS := {"attackBonus":"攻击＋", "baseAttackBonus":"基础攻击＋", "speedBonus":"攻速＋",
	"healthBonus":"生命上限＋", "damageBonus":"伤害＋", "damageReduction":"减伤", "reflectRatio":"反伤",
	"rangedDamageBonus":"对远程增伤", "regenRatio":"每秒回血", "healRatio":"治疗为攻击力的",
	"selfHealRatio":"自愈最大生命的", "selfDamagePct":"自损最大生命的", "selfDamageRatio":"每秒自损最大生命的"}
const STATUS_NAMES := {"slow":"减速", "vulnerability":"易伤", "stun":"眩晕", "root":"束缚", "burn":"灼烧"}
const PACT_NAMES := {"A01":"献祭","A02":"杀人书","A03":"回合","A04":"商店","A05":"攻击","A06":"攻速","A07":"回转","A08":"生命"}
const INTRO := {
	"B01":"开战前剔除1张牌组人物。技能将其他友方塔暂换为塔魔；塔魔自爆后原塔满血归位。",
	"B02":"技能优先攻击最大生命最高的敌人。小塔命中留下减速区，王德命中可引爆。",
	"B03":"技能回满生命，替低血量友军承伤；结束或阵亡时反击并治疗。",
	"B04":"在场时道具免费、免占手牌并自动保留。技能重击全部阻挡者；每战首次发动恢复已用道具。",
	"B06":"技能攻击范围内多个目标；敌人受减速、易伤，友军获得下一击眩晕。",
	"B07":"技能停止普攻，持续削减敌人移速、攻速；低于阈值时按友军最高生命造成伤害。",
	"B08":"技能攻击全场，重复施放提高伤害、全队攻击与下次技力需求。",
	"B10":"技能持续自损生命并强化攻击。阵亡后原卡回牌组，另复制1张零价自身回手。",
	"B11":"强化普攻重击主目标并溅射，命中附加灼烧。",
	"B12":"技能停止普攻；期间敌方死亡归为自己的击杀，结束撤去临时盟约层。",
	"B13":"技能回血、减伤，并向伤害来源反弹伤害。",
	"B14":"技能扩大范围并同时攻击多个敌人。",
	"B15":"出售或阵亡后回手，满手时进入牌组。",
	"B17":"技能改为治疗范围内当前生命最低的受伤友军；无伤员时等待。",
	"B18":"承伤恢复技力。技能强化攻击并持续回血。",
	"B19":"强化普攻附加减速。",
	"B20":"技能强化攻击并提高最大生命。",
	"B21":"强化普攻同时攻击多个目标。",
	"B22":"技能攻击范围内全体；普通版减速，蓄满两段改为束缚。",
	"B23":"技能停止普攻并反伤，反伤可暴击，暴击造成200%伤害。",
	"B24":"首次升星只需{merge}张同名一星。技能同时攻击射程内全部敌人。",
	"B25":"常态阻挡＋1。优先治疗半径内当前生命最低的受伤友军，无伤员时保留充能。",
	"B26":"技能优先攻击范围内的远程敌人。",
	"B27":"强化普攻命中后恢复自身生命。",
	"B28":"强化普攻同时攻击多个目标。",
	"B29":"入手复制1张同星级、售价1的自身进牌组。技能改为治疗射程内当前生命最低的受伤友军。",
	"B30":"阵亡后原卡满血回牌组。强化普攻先自损生命，再出伤。",
	"B31":"每次出场首次接敌准备普攻时强化自身。",
	"B32":"强化普攻先叠加攻击盟约，再出伤并眩晕。",
}

static func number(value) -> String:
	return Info._number(float(value))

static func percent(value) -> String:
	return number(float(value)*100.0)+"%"

static func describe(card, retinue := false) -> String:
	if card.quality_id==&"item":
		return str(card.effect)+("\n"+str(card.note) if not str(card.note).is_empty() else "")
	if retinue: return "召集单位，继承本体基础属性。\n普通攻击，无独立主动技能。"
	var intro: String=INTRO.get(str(card.id),card.description)
	intro=intro.replace("{merge}",str(card.merge_required))
	var lines := PackedStringArray([intro])
	var passives:=_passives(card)
	if not passives.is_empty(): lines.append(passives)
	var skill: Dictionary=card.skill
	var values := PackedStringArray()
	var modes := {"natural":"自然回复", "attack":"攻击回复", "hit":"承伤回复"}
	if skill.has("required"):
		values.append("%s技力 %s"%[modes.get(str(skill.get("energyMode","")),"所需"),number(skill.required)])
	if float(skill.get("duration",0.0))>0.0: values.append("持续 %s秒"%number(skill.duration))
	if int(skill.get("charges",1))>1: values.append("最多 %s次充能"%number(skill.charges))
	if not values.is_empty(): lines.append(" · ".join(values))
	values=PackedStringArray()
	for key in PERCENT_FIELDS:
		if skill.has(key) and float(skill[key])!=0.0: values.append(PERCENT_FIELDS[key]+percent(skill[key]))
	if skill.has("multiplier"): values.append("普攻伤害 "+percent(skill.multiplier))
	if int(skill.get("targets",1))>1: values.append("同时 %s个目标"%number(skill.targets))
	if int(skill.get("blockBonus",0))>0: values.append("阻挡＋"+number(skill.blockBonus))
	if float(skill.get("rangeOverride",0.0))>0: values.append("技能半径 %s格"%number(skill.rangeOverride))
	if float(skill.get("healRange",0.0))>0: values.append("治疗半径 %s格"%number(skill.healRange))
	if skill.has("healUses"): values.append("治疗 %s次"%number(skill.healUses))
	if skill.has("attackBlockedMultiplier"): values.append("对阻挡者伤害 "+percent(skill.attackBlockedMultiplier))
	if skill.has("shopGoldPerStack"): values.append("每%s金币叠1层商店"%number(skill.shopGoldPerStack))
	if skill.has("targetsByStar"):
		values.append("一／二星目标 %s／%s"%[number(skill.targetsByStar.get("1",1)),number(skill.targetsByStar.get("2",1))])
	_append_status(values,skill.get("onHit",[]))
	var splash: Dictionary=skill.get("splash",{})
	if not splash.is_empty(): values.append("溅射半径 %s格，伤害 %s"%[number(splash.radius),percent(splash.multiplier)])
	var periodic: Dictionary=skill.get("periodicOnHit",{})
	if not periodic.is_empty(): values.append("%s每 %s秒造成 %s攻击伤害，持续 %s秒"%[
		STATUS_NAMES.get(str(periodic.status),"持续伤害"),number(periodic.interval),percent(periodic.multiplier),number(periodic.duration)])
	var charged: Dictionary=skill.get("chargedSkill",{})
	if not charged.is_empty():
		var extra:=PackedStringArray()
		if charged.has("attackBonus"): extra.append("攻击＋"+percent(charged.attackBonus))
		_append_status(extra,charged.get("onHit",[]))
		values.append("满两段："+"，".join(extra))
	if skill.has("allyStrikeStun"): values.append("友军下击眩晕 %s秒"%number(skill.allyStrikeStun))
	for bonus_key in skill.get("pactBonuses",{}):
		var bonus: Dictionary=skill.pactBonuses[bonus_key]
		var stat: String={"attack":"攻击","recharge":"回转","attackSpeed":"攻速","damage":"伤害","critChance":"暴击率"}.get(bonus_key,"属性")
		var pact_names:=PackedStringArray()
		for pact in bonus.get("pacts",[bonus.get("pact","")]): pact_names.append(PACT_NAMES.get(str(pact),str(pact)))
		values.append("每%s层%s：%s＋%s"%[number(bonus.get("every",1)),"／".join(pact_names),stat,percent(bonus.get("perStack",0))])
	if skill.has("watchtowers"):
		var towers: Dictionary=skill.watchtowers
		var tower: Dictionary=towers.tower
		var zone: Dictionary=towers.zone
		values.append("召唤%s塔：生命%s，攻击%s，间隔%s秒，半径%s格"%[
			number(towers.count),number(tower.hp),number(tower.atk),number(tower.interval),number(tower.range)])
		values.append("命中区域半径%s格，减速%s／%s秒；引爆%s×2，眩晕%s秒"%[
			number(zone.radius),percent(zone.moveSlow),number(zone.duration),percent(zone.blastMultiplier),number(zone.blastStun)])
	if skill.has("damageGuard"):
		var guard: Dictionary=skill.damageGuard
		values.append("保护生命低于%s的友军；转移伤害的%s转为治疗；按承伤量向最高生命／最高攻击敌人反击%s／%s"%[
			percent(guard.allyHpBelow),percent(guard.healPerRedirectedDamage),percent(guard.maxHpTargetMultiplier),percent(guard.maxAttackTargetMultiplier)])
	if skill.has("speedAura"):
		var aura: Dictionary=skill.speedAura
		values.append("每%s秒：移速－%s、攻速－%s；移速低于%s时，造成友军最高生命%s伤害"%[
			number(aura.interval),percent(aura.moveReduction),percent(aura.attackReduction),number(aura.moveThreshold),percent(aura.teamMaxHpDamageRatio)])
		values.append("敌方每秒恢复%s移速"%number(aura.moveRecovery))
	if skill.has("soulTowerAttackByStar"):
		values.append("一／二星每座塔魔：攻击＋%s／%s，攻速＋%s／%s"%[
			percent(skill.soulTowerAttackByStar.get("1",0)),percent(skill.soulTowerAttackByStar.get("2",0)),
			percent(skill.soulTowerSpeedByStar.get("1",0)),percent(skill.soulTowerSpeedByStar.get("2",0))])
	if not values.is_empty(): lines.append("；".join(values)+"。")
	return "\n".join(lines)

static func _passives(card) -> String:
	var rows:=PackedStringArray()
	for ability in card.abilities:
		var effects:=PackedStringArray()
		for action in ability.get("actions",[]):
			match str(action.get("kind","")):
				"add_pact_stacks":
					effects.append("%s＋%s层"%[PACT_NAMES.get(str(action.get("pact","")),"盟约"),number(action.get("amount",0))])
					if action.has("nextDrawBonus"): effects.append("下次补牌＋"+number(action.nextDrawBonus))
				"add_self_and_neighbor_pact_stacks":
					effects.append("自身与%s相邻人物各自盟约＋%s层"%["身后" if action.get("direction","")=="behind" else "身前",number(action.amount)])
				"add_to_highest_open_pact": effects.append("最高已开启盟约＋%s层"%number(action.amount))
				"draw_cards": effects.append("抽%s张"%number(action.count))
				"increase_next_draw": effects.append("下次补牌＋%s"%number(action.amount))
				"gain_free_reroll": effects.append("免费刷新＋%s"%number(action.amount))
				"boost_open_pacts": effects.append("已开启盟约各临时＋%s层"%number(action.amount))
				"add_pact_per_shop_spend": effects.append("每实付%s商店金币，回转＋1层，余数保留"%number(action.goldPerStack))
				"request_choice":
					var layers: Dictionary=action.get("layers",{})
					effects.append("剔除白／蓝／金卡：%s／%s／%s层%s"%[number(layers.get("white",0)),number(layers.get("blue",0)),number(layers.get("gold",0)),
						"目标盟约" if action.get("useTargetPacts",false) else "献祭"])
					if action.has("mergedMultiplier"): effects.append("二星×%s"%number(action.mergedMultiplier))
				"escalating_strike":
					effects.append("首次伤害%s，每次再＋%s；第n次全队攻击＋(n－1)×%s，下次技力＋%s"%[
						percent(action.baseMultiplier),percent(action.multiplierPerCast),percent(action.teamAttackPerCast),number(action.energyPerCast)])
				"soul_tower_swap":
					var demon: Dictionary=action.get("rule",{}).get("demon",{})
					if not demon.is_empty(): effects.append("塔魔入场%s伤害、眩晕%s秒；受击%s次后自爆%s，半径%s格"%[
						percent(demon.spawnMultiplier),number(demon.spawnStun),number(demon.hitLimit),percent(demon.selfBlastMultiplier),number(demon.blastRadius)])
		if not effects.is_empty():
			var triggers:={"enter_hand":"入手","destroyed":"阵亡","sell":"出售","kill":"击杀","enemy_death":"敌方死亡", "battle_start":"开战",
				"round_start":"准备开始","post_battle":"战后","skill_activate":"发动","before_battle":"战前","deploy":"部署"}
			var scope: String={"hand":"手牌·","field":"在场·","hand_or_field":"手牌／场上·"}.get(str(ability.get("scope","")),"")
			rows.append(scope+str(triggers.get(str(ability.get("trigger","")),"触发"))+"："+"，".join(effects)+"。")
	return "\n".join(rows)

static func _append_status(values: PackedStringArray, statuses: Array) -> void:
	for status in statuses:
		var text: String=STATUS_NAMES.get(str(status.get("status","")),"状态")
		if status.has("value"): text+=" "+percent(status.value)
		if status.has("duration"): text+="／%s秒"%number(status.duration)
		values.append(text)
