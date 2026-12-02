class_name BattleLoadout
extends RefCounted

## 进入战斗的只读输入。战斗不引用 RunState。
## 场景可带 cardId 的友方、手牌/牌组、盟约层数、enemyOverrides 与 statScale。

const ContentLoaderScript = preload("res://infrastructure/content_loader.gd")
const EnemyDefScript = preload("res://content/defs/enemy_def.gd")
const MutationPlan = preload("res://domain/spawn/mutation_plan.gd")
const SELF_PATH := "res://domain/battle/battle_loadout.gd"

var battle_index: int = 1
var base_hp: int = 10
var base_max_hp: int = 0
var seed: int = 0
var mutation_rate := 0.0
var deploy_slots := 5
var enemy_hp_multiplier := 1.0
var enemy_atk_multiplier := 1.0
var stat_scale: float = 1.0
var action_points: int = 0
var purged_cards := 0
var next_card_uid: int = 1
var wang_pei_seals: int = 0

var allies: Array = []                   # Array[Dictionary]
var spawn_rows: Array = []
var map: Dictionary = {}
var enemy_defs: Dictionary = {}
var boss_defs: Dictionary = {}
var card_defs: Dictionary = {}
var item_defs: Dictionary = {}
var pact_defs: Dictionary = {}

var pacts: Dictionary = {}
var hand: Array = []
var deck: Array = []
var spent_items: Dictionary = {}
var item_recovery_used := false

var errors: Array[String] = []


static func from_scenario(path: String, content_db):
	if content_db == null:
		var empty = load(SELF_PATH).new()
		empty.errors.append("ContentDB 为空")
		return empty

	var read := ContentLoaderScript.read_json(path)
	if not read.ok:
		var failed = load(SELF_PATH).new()
		failed.errors.append(read.error)
		return failed

	var scenario = from_dict(read.data, content_db)
	# Training scenarios place their targets on the original fixture board.
	if path.begins_with("res://content/demo/scenarios/"):
		scenario.map = content_db.raw_design.map
	return scenario


static func from_dict(data: Dictionary, content_db):
	var loadout = load(SELF_PATH).new()
	if content_db == null:
		loadout.errors.append("ContentDB 为空")
		return loadout

	loadout.battle_index = int(data.get("battle", 1))
	loadout.base_hp = int(data.get("baseHp", 10))
	loadout.base_max_hp = int(data.get("baseMaxHp", loadout.base_hp))
	loadout.seed = int(data.get("seed", 0))
	loadout.mutation_rate = float(data.get("mutationRate", 0))
	loadout.deploy_slots = int(data.get("deploySlots", 5))
	loadout.enemy_hp_multiplier = float(data.get("enemyHpMultiplier", 1.0))
	loadout.enemy_atk_multiplier = float(data.get("enemyAtkMultiplier", 1.0))
	loadout.stat_scale = float(data.get("statScale", 1.0))
	loadout.map = content_db.map
	loadout.enemy_defs = content_db.enemies.duplicate()
	loadout.boss_defs = content_db.bosses
	loadout.card_defs = content_db.cards
	loadout.item_defs = content_db.items
	loadout.pact_defs = content_db.pacts
	loadout.action_points = int(data.get("actionPoints", 0))
	loadout.wang_pei_seals = maxi(0, int(data.get("wangPeiSeals", 0)))

	var pacts = data.get("pacts", {})
	loadout.pacts = pacts.duplicate(true) if pacts is Dictionary else {}
	var hand = data.get("hand", [])
	loadout.hand = hand.duplicate(true) if hand is Array else []
	var deck = data.get("deck", [])
	loadout.deck = deck.duplicate(true) if deck is Array else []

	var ally_defs: Dictionary = data.get("allyDefs", {}) if data.get("allyDefs", {}) is Dictionary else {}
	var ally_rows: Array = data.get("allies", []) if data.get("allies", []) is Array else []
	for row in ally_rows:
		if not (row is Dictionary):
			continue
		var cell := Vector2i.ZERO
		var cell_row = row.get("cell", [])
		if cell_row is Array and cell_row.size() >= 2:
			cell = Vector2i(int(cell_row[0]), int(cell_row[1]))

		var card_id := str(row.get("cardId", ""))
		if card_id != "":
			var card = content_db.cards.get(StringName(card_id), null)
			if card == null:
				loadout.errors.append("场景引用未加载的卡牌 %s" % card_id)
				continue
			var scale: float = loadout.stat_scale
			loadout.allies.append({
				"cardId": card_id,
				"runUid": 0,
				"defId": card_id,
				"name": card.name,
				"cell": cell,
				"hp": maxf(1.0, card.hp1 * scale),
				"maxHp": maxf(1.0, card.hp1 * scale),
				"atk": maxf(0.0, card.atk1 * scale),
				"interval": maxf(0.05, card.interval),
				"range": card.range_cells,
				"block": card.block,
				"kind": "melee" if card.range_cells <= 0.0 else "ranged",
				"terrain": card.deployment_terrain(),
				"deploymentOverride": card.deployment_override.duplicate(),
				"skill": card.skill.duplicate(true),
				"battlePassive": card.battle_passive.duplicate(true),
				"star": 1,
			})
			continue

		var def_id := str(row.get("defId", ""))
		var base: Dictionary = ally_defs.get(def_id, {}) if ally_defs.get(def_id, {}) is Dictionary else {}
		loadout.allies.append({
			"cardId": "",
			"runUid": 0,
			"defId": def_id,
			"name": str(base.get("name", def_id)),
			"cell": cell,
			"hp": float(base.get("hp", 100.0)),
			"maxHp": float(base.get("hp", 100.0)),
			"atk": float(base.get("atk", 10.0)),
			"interval": float(base.get("interval", 1.0)),
			"range": float(base.get("range", 0.0)),
			"block": int(base.get("block", 0)),
			"kind": str(base.get("kind", "melee")),
			"terrain": "any",
			"skill": {},
		})

	var spawns = data.get("spawns", [])
	loadout.spawn_rows = spawns.duplicate(true) if spawns is Array else []

	_apply_enemy_overrides(loadout, data)
	if data.has("mutationRate"):
		if MutationPlan.valid_rate(data.mutationRate):
			MutationPlan.assign(loadout.spawn_rows, loadout.mutation_rate, loadout.enemy_defs, loadout.seed ^ 59179)
		else:
			loadout.errors.append("mutationRate 须为 0–100")
	return loadout


static func _apply_enemy_overrides(loadout, data: Dictionary) -> void:
	var overrides = data.get("enemyOverrides", {})
	if not (overrides is Dictionary):
		return

	for raw_id in overrides:
		var enemy_id := StringName(str(raw_id))
		var base_def = loadout.enemy_defs.get(enemy_id, null)
		if base_def == null:
			loadout.errors.append("enemyOverrides: 未知敌人 %s" % str(enemy_id))
			continue

		var override = overrides[raw_id]
		if not (override is Dictionary):
			continue

		var row: Dictionary = base_def.to_dict()
		if override.has("hp"):
			row["hpBase"] = float(override["hp"])
			row["hpAdd"] = 0.0
		if override.has("atk"):
			row["atkBase"] = float(override["atk"])
			row["atkAdd"] = 0.0
		if override.has("speed"):
			row["speed"] = float(override["speed"])
		if override.has("interval"):
			row["intervalBase"] = float(override["interval"])
			row["intervalAdd"] = 0.0
		if override.has("rangeParam"):
			row["rangeParam"] = str(override["rangeParam"])
		loadout.enemy_defs[enemy_id] = EnemyDefScript.new(row)
