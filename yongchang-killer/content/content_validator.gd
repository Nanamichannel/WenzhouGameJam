class_name ContentValidator
extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")

## 启动期一次性校验，错误阻止进游戏，警告写日志。
## M0 只校验结构、引用和 Demo 范围；战斗语义留给 M1/M2 的场景测试。

const EXPECTED_SCHEMA := 2

const KNOWN_TRIGGERS := [
	"enter_hand", "deploy", "withdraw", "sell", "shop_spend", "destroyed",
	"before_battle", "battle_start", "post_battle", "round_start", "kill", "enemy_death",
	"skill_activate", "attack_landed", "damage_taken", "block_established",
	"zone_enter", "periodic",
]

const KNOWN_ACTIONS := [
	"add_pact_stacks", "add_to_highest_open_pact", "add_self_and_neighbor_pact_stacks", "grant_modifier", "deal_damage", "heal", "apply_status",
	"create_cards", "move_card", "purge_cards", "draw_cards", "gain_gold",
	"gain_free_reroll", "increase_next_draw", "designate_next_draw",
	"summon_unit", "consume_action_points", "set_price_override", "boost_open_pacts",
	"grant_free_deploy", "request_choice", "restore_used_items", "custom",
	"add_pact_per_shop_spend", "escalating_strike", "summon_watchtowers",
	"copy_field_card_to_deck", "add_seal_and_summon", "clear_seals",
	"return_source_to_hand", "sell_source", "soul_tower_swap",
]

const BASIC_ENEMIES := ["WARRIOR", "ARCHER", "TANK"]


func validate(db) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []

	errors.append_array(db.errors)
	warnings.append_array(db.warnings)

	_check_schema(db, errors)
	_check_counts(db, errors)
	_check_progression(db, errors, warnings)
	_check_cards(db, errors, warnings)
	_check_enemies(db, errors, warnings)
	_check_boss_summons(db, errors)
	errors.append_array(Geometry.route_terrain_errors(db.map))
	_check_spawns(db, errors)
	_check_abilities(db, errors)
	_check_baseline(db, errors)

	if db.campaign_path != ContentDB.MAIN_CAMPAIGN:
		_add_demo_notes(db, warnings)
	return {"errors": errors, "warnings": warnings}


func _check_schema(db, errors: Array[String]) -> void:
	if int(db.schema_version) != EXPECTED_SCHEMA:
		errors.append("design.json schemaVersion=%d，代码期望 %d" % [int(db.schema_version), EXPECTED_SCHEMA])


func _check_counts(db, errors: Array[String]) -> void:
	var pairs := [
		["cards", db.cards],
		["enemies", db.enemies],
		["bosses", db.bosses],
		["pacts", db.pacts],
		["items", db.items],
		["events", db.events],
	]
	for pair in pairs:
		var section: String = pair[0]
		var loaded = pair[1]
		var expected: Array = db._manifest_ids(section)
		if not expected.is_empty() and loaded.size() != expected.size():
			errors.append("manifest.%s 列出 %d 个，实际加载 %d 个" % [section, expected.size(), loaded.size()])


func _check_progression(db, errors: Array[String], warnings: Array[String]) -> void:
	if db.progression.is_empty():
		errors.append("progression 为空，无法构建本局")
		return
	var seen := {}
	var boss_rows := 0
	for row in db.progression:
		if not (row is Dictionary):
			errors.append("progression 存在非对象行")
			continue
		var battle := int(row.get("battle", 0))
		if battle <= 0:
			errors.append("progression 战斗序号必须为正整数")
		if seen.has(battle):
			errors.append("progression 战斗序号重复：%d" % battle)
		seen[battle] = true
		for field in ["drawTarget", "actionPoints", "deploySlots"]:
			if not _integer_at_least(row.get(field), 1):
				errors.append("第 %d 场 %s 必须为正整数" % [battle, field])
		if not _integer_at_least(row.get("postBattlePicks", 0), 0):
			errors.append("第 %d 场 postBattlePicks 必须为非负整数" % battle)
		if not row.get("shop", false) is bool:
			errors.append("第 %d 场 shop 必须为布尔值" % battle)
		if bool(row.get("boss", false)) or str(row.get("nodeTypeId", "")) == "boss":
			boss_rows += 1
	if boss_rows == 0:
		warnings.append("progression 中没有 boss 行；Demo 的终局可能无法标记")


func _integer_at_least(value, minimum: int) -> bool:
	return (value is int or value is float) and value >= minimum and int(value) == value


func _check_cards(db, errors: Array[String], warnings: Array[String]) -> void:
	var valid_quality := ["white", "blue", "gold"]
	for id in db.cards:
		var card = db.cards[id]
		var cid := str(id)
		if card.name == "":
			errors.append("%s: 缺少 name" % cid)
		if not valid_quality.has(str(card.quality_id)):
			errors.append("%s: 品质 %s 非法" % [cid, str(card.quality_id)])
		if card.hp1 <= 0 or card.atk1 < 0:
			errors.append("%s: 一星生命/攻击非法（hp1=%s atk1=%s）" % [cid, card.hp1, card.atk1])
		if card.interval <= 0:
			errors.append("%s: 攻击间隔必须 > 0" % cid)
		if card.deploy_cost < 0 or card.merge_cost < 0:
			errors.append("%s: 部署/合成费用不能为负" % cid)
		if card.merge_required < 2:
			errors.append("%s: 合成材料数必须 >= 2" % cid)
		if not card.deployment_override.is_empty() and not Geometry.valid_deployment_override(card.deployment_override):
			errors.append("%s: 部署覆盖配置非法" % cid)
		if card.terrain == &"high" and card.deployment_terrain() == &"ground":
			errors.append("%s: 有阻挡能力的人物须使用地面地形" % cid)
		var job := str(card.job)
		if (job == "射手" or job == "辅助") and card.range_cells <= 0.0 and card.block <= 0:
			warnings.append("%s: %s 无射程且阻挡 0，将无法攻击（检查 range 数据）" % [cid, job])
		for pact_id in card.pacts:
			if not db.pacts.has(StringName(pact_id)):
				warnings.append("%s: 引用未加载的盟约 %s（Demo 未启用，不影响加载）" % [cid, pact_id])


func _check_enemies(db, errors: Array[String], warnings: Array[String]) -> void:
	var raw_entries = db.abilities.get("enemies", {})
	var entries: Dictionary = raw_entries if raw_entries is Dictionary else {}
	for id in db.enemies:
		var enemy = db.enemies[id]
		var eid := str(id)
		if enemy.hp <= 0:
			errors.append("%s: 生命必须 > 0（当前 %s）" % [eid, enemy.hp])
		if enemy.speed <= 0:
			errors.append("%s: 移速必须 > 0" % eid)
		if enemy.interval <= 0:
			errors.append("%s: 攻击间隔必须 > 0" % eid)
		if enemy.attack_heal_on_damage < 0.0:
			errors.append("%s: 普攻回血量不能为负数" % eid)
		var ability = entries.get(eid, {})
		if ability is Dictionary:
			var splash = ability.get("attackSplashDamage", 0.0)
			if not _is_finite_number(splash) or splash < 0.0:
				errors.append("%s: 普攻溅射伤害必须为非负数" % eid)
		if ability is Dictionary and ability.has("attackDamageOverTime"):
			var periodic = ability.attackDamageOverTime
			var damage = periodic.get("damage") if periodic is Dictionary else null
			var duration = periodic.get("duration") if periodic is Dictionary else null
			if not _is_finite_number(damage) or damage <= 0.0 or not _is_finite_number(duration) or duration < 1.0:
				errors.append("%s: 普攻持续伤害需配置正数伤害和至少 1 秒时长" % eid)
		if ability is Dictionary and ability.has("supportSkills") and not _valid_support_skills(ability.supportSkills):
			errors.append("%s: 辅助技能需配置有效的施放时点、冷却、时长、修正值与召唤参数" % eid)
		if enemy.blocker_stun_cooldown < 0.0 or enemy.blocker_stun_duration < 0.0:
			errors.append("%s: 阻挡眩晕的冷却和时长不能为负数" % eid)
		elif (enemy.blocker_stun_cooldown > 0.0) != (enemy.blocker_stun_duration > 0.0):
			errors.append("%s: 阻挡眩晕需要同时配置正数冷却和时长" % eid)
		if not enemy.abilities.is_empty():
			warnings.append("%s: 已配置技能；M1 只实现普通攻击，技能将在后续模块接入" % eid)


func _is_finite_number(value) -> bool:
	return (value is float or value is int) and is_finite(float(value))


func _valid_support_skills(config) -> bool:
	if not config is Dictionary:
		return false
	var pulse = config.get("pulse")
	var summon = config.get("summon")
	if not pulse is Dictionary or not summon is Dictionary:
		return false
	for skill in [pulse, summon]:
		var delay = skill.get("initialDelay")
		if not _is_finite_number(delay) or delay < 0.0:
			return false
		var cooldown = skill.get("cooldown")
		if not _is_finite_number(cooldown) or cooldown <= 0.0:
			return false
	for value in [pulse.get("duration"), pulse.get("radius"), pulse.get("attack"), pulse.get("moveSpeed"), summon.get("hp")]:
		if not _is_finite_number(value) or value <= 0.0:
			return false
	return _integer_at_least(summon.get("count"), 1)


func _check_boss_summons(db, errors: Array[String]) -> void:
	for id in db.bosses:
		var boss: Dictionary = db.bosses[id]
		if not boss.has("summonGroups"):
			continue
		var groups = boss["summonGroups"]
		if not groups is Array or groups.is_empty():
			errors.append("%s: summonGroups 必须是非空数组" % id)
			continue
		for index in range(groups.size()):
			var group = groups[index]
			if not group is Array or group.is_empty():
				errors.append("%s: 召唤难度 %d 缺少敌人" % [id, index + 1])
				continue
			for row in group:
				if not row is Dictionary or not _integer_at_least(row.get("count"), 1) or not db.enemies.has(StringName(str(row.get("enemyId", "")))):
					errors.append("%s: 召唤难度 %d 的敌人 ID 或数量无效" % [id, index + 1])


func _check_spawns(db, errors: Array[String]) -> void:
	var routes: Dictionary = db.route_ids()
	var battles := {}
	var boss_battles := {}
	for row in db.progression:
		if row is Dictionary:
			var b := int(row.get("battle", 0))
			battles[b] = true
			if row.has("mutationRate") and not MutationPlan.valid_rate(row.mutationRate):
				errors.append("第 %d 场变异率须为 0–100" % b)
			if bool(row.get("boss", false)) or str(row.get("nodeTypeId", "")) == "boss":
				boss_battles[b] = true

	var populated := {}
	var groups_by_battle := {}
	var boss_spawns := {}
	for row in db.spawns:
		if not (row is Dictionary):
			errors.append("出怪表存在非对象行")
			continue
		var battle := int(row.get("battle", 0))
		var time = row.get("time")
		var count = row.get("count")
		var interval = row.get("interval")
		var route_id := str(row.get("routeId", ""))
		var candidates = row.get("enemyPool", [row.get("enemyId", "")])
		var where := "出怪 第%d场 %ss %s" % [battle, str(time), str(candidates)]
		var group := 0
		if row.has("group"):
			if not _integer_at_least(row.group, 1):
				errors.append("%s: 候选组编号必须为正整数" % where)
			else:
				group = int(row.group)
				if not groups_by_battle.has(battle):
					groups_by_battle[battle] = {}
				groups_by_battle[battle][group] = true

		if not battles.has(battle):
			errors.append("%s: 战斗序号不在 progression 中" % where)
		populated[battle] = true
		if not (time is float or time is int) or time < 0:
			errors.append("%s: 时间必须为非负数值" % where)
		if not _integer_at_least(count, 1):
			errors.append("%s: 数量必须为正整数" % where)
		if not (interval is float or interval is int) or interval < 0:
			errors.append("%s: 间隔必须为非负数值" % where)
		if not routes.has(route_id):
			errors.append("%s: 路线 %s 不存在" % [where, route_id])
		if not candidates is Array or candidates.is_empty() or (row.has("enemyPool") and row.has("enemyId")):
			errors.append("%s: 必须填 enemyId 或非空 enemyPool" % where)
			continue
		var always_boss := true
		var contains_boss := false
		for enemy_id in candidates:
			var id := StringName(str(enemy_id))
			var is_boss: bool = db.bosses.has(id)
			always_boss = always_boss and is_boss
			contains_boss = contains_boss or is_boss
			if not db.enemies.has(id) and not is_boss:
				errors.append("%s: 未加载的敌人 ID %s" % [where, id])
			if is_boss and not boss_battles.has(battle):
				errors.append("%s: BOSS 只能出现在 boss 场" % where)
		if row.has("mutationSlots"):
			var event := SpawnEvent.new(row)
			if contains_boss or not event.valid_mutation_slots:
				errors.append("%s: mutationSlots 需要普通敌人的互异有效序号" % where)
		if always_boss:
			if not boss_spawns.has(battle):
				boss_spawns[battle] = {}
			boss_spawns[battle][group] = true

	for battle in battles:
		if not populated.has(battle):
			errors.append("第 %d 场缺少出怪配置" % battle)
		elif boss_battles.has(battle):
			var boss_groups: Dictionary = boss_spawns.get(battle, {})
			if boss_groups.has(0):
				continue
			var groups: Array = groups_by_battle.get(battle, {0: true}).keys()
			for group in groups:
				if not boss_groups.has(group):
					errors.append("第 %d 场第 %d 组是 boss 场，但没有 BOSS 出怪" % [battle, group])


func _check_abilities(db, errors: Array[String]) -> void:
	for section in db.abilities:
		var table = db.abilities[section]
		if not (table is Dictionary):
			errors.append("abilities/%s: 顶层必须是对象" % section)
			continue
		var target: Dictionary = _target_map(db, str(section))
		var known_ids := {}
		for row in db.raw_design.get(section, []):
			if row is Dictionary:
				known_ids[str(row.get("id", ""))] = true
		for raw_id in table:
			var item_id := str(raw_id)
			if not target.has(StringName(item_id)) and not known_ids.has(item_id):
				errors.append("abilities/%s: 未知 ID %s" % [section, item_id])
				continue
			var entry = table[raw_id]
			if not (entry is Dictionary):
				errors.append("abilities/%s/%s: 条目必须是对象" % [section, item_id])
				continue
			if str(section) == "statuses":
				continue
			var list = entry.get("abilities", [])
			if not (list is Array):
				errors.append("abilities/%s/%s: abilities 必须是数组" % [section, item_id])
				continue
			for ability in list:
				_check_ability(section, item_id, ability, errors)


func _check_ability(section: String, item_id: String, ability, errors: Array[String]) -> void:
	if not (ability is Dictionary):
		errors.append("abilities/%s/%s: 能力必须是对象" % [section, item_id])
		return
	var ability_id := str(ability.get("id", ""))
	if ability_id == "":
		errors.append("abilities/%s/%s: 能力缺少 id" % [section, item_id])
	var trigger := str(ability.get("trigger", ""))
	if not KNOWN_TRIGGERS.has(trigger):
		errors.append("abilities/%s/%s: 未知触发器 %s" % [section, item_id, trigger])
	var actions = ability.get("actions", [])
	if not (actions is Array):
		errors.append("abilities/%s/%s/%s: actions 必须是数组" % [section, item_id, ability_id])
		return
	for action in actions:
		if not (action is Dictionary):
			errors.append("abilities/%s/%s/%s: action 必须是对象" % [section, item_id, ability_id])
			continue
		var kind := str(action.get("kind", ""))
		if kind == "":
			errors.append("abilities/%s/%s/%s: action 缺少 kind" % [section, item_id, ability_id])
		elif not KNOWN_ACTIONS.has(kind) and not kind.begins_with("custom:"):
			errors.append("abilities/%s/%s/%s: 未知动作 %s" % [section, item_id, ability_id, kind])
		elif kind == "copy_field_card_to_deck" and not Geometry.valid_deployment_override(action.get("deploymentOverride", {})):
			errors.append("abilities/%s/%s/%s: 复制卡的部署地形或阻挡数无效" % [section, item_id, ability_id])
		elif kind == "request_choice":
			var where := "abilities/%s/%s/%s" % [section, item_id, ability_id]
			if actions.size() != 1 or trigger not in ["before_battle", "enter_hand"]:
				errors.append("%s: 牌组选择须作为开战前或入手触发的独立能力" % where)
			if action.get("target") not in ["card", "name"] or str(action.get("prompt", "")).is_empty():
				errors.append("%s: 牌组选择需要目标类型和提示文字" % where)
			if not action.get("layers") is Dictionary or (not action.get("useTargetPacts", false) and not action.has("pact")):
				errors.append("%s: 牌组选择缺少按品质的层数或盟约" % where)
		elif trigger == "before_battle":
			errors.append("abilities/%s/%s/%s: 开战前只处理选牌，入场效果请用 battle_start" % [section, item_id, ability_id])


func _check_baseline(db, errors: Array[String]) -> void:
	var run: Dictionary = db.baseline_run()
	if int(run.get("startGold", -1)) < 0:
		errors.append("demo_baseline.run.startGold 必须 >= 0")
	if int(run.get("baseHp", 0)) <= 0:
		errors.append("demo_baseline.run.baseHp 必须 > 0")
	if int(run.get("handCapacity", 0)) <= 0:
		errors.append("demo_baseline.run.handCapacity 必须 > 0")
	if not run.get("additionalMergeEnabled", false) is bool:
		errors.append("demo_baseline.run.additionalMergeEnabled 必须为布尔值")


func _add_demo_notes(db, warnings: Array[String]) -> void:
	for id in ["ASSASSIN", "SUPPORT"]:
		if not db.enemies.has(StringName(id)):
			warnings.append("%s 未进入当前 Demo 内容池" % id)


func _target_map(db, section: String):
	match section:
		"cards":
			return db.cards
		"enemies":
			return db.enemies
		"bosses":
			return db.bosses
		"pacts":
			return db.pacts
		"items":
			return db.items
		"events":
			return db.events
		"statuses":
			return db.statuses
		_:
			return {}
