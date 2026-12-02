class_name RunState
extends RefCounted

## 本局聚合根。M3 只承载准备阶段需要的字段。

var cards: Dictionary = {}          # uid -> CardInstance
var deck: Array[int] = []
var hand: Array[int] = []
var field: Dictionary = {}          # Vector2i -> uid

var next_uid: int = 1
var next_deploy_order: int = 1
var revision: int = 0

var node_index: int = 0
var run_nodes: Array = []
var spawn_rows_by_battle: Dictionary = {}
var battle_index: int = 1
var victories: int = 0
var stat_scale: float = 1.0
var result: StringName = &""

## 战后奖励。
var pending_reward: bool = false
var reward_rounds_remaining: int = 0
var reward_candidates: Array = []
var reward_source_battle: int = 0

var action_points: int = 8
var max_action_points: int = 8
var hand_capacity: int = 10
var draw_target: int = 4
var deploy_slots: int = 5
var freeze_limit: int = 4
var additional_merge_enabled: bool = false

var base_hp: int = 10
var base_max_hp: int = 10
var gold: int = 40
var pacts: Dictionary = {}
var pact_log: Array = []
var metrics: Dictionary = {}
var next_draw_bonus: int = 0
var preferred_draw_uid := 0
var purged_cards := 0
var wang_pei_seals: int = 0
var wang_pei_main_uid: int = 0
var spent_items: Dictionary = {}
var item_recovery_used := false
var event_rng := RandomNumberGenerator.new()

## 商店。
var shop_active: bool = false
var shop_offers: Array = []
var shop_version: int = 0
var free_rerolls: int = 1
var paid_rerolls: int = 0
var shop_spent: int = 0
var shop_rng := RandomNumberGenerator.new()

var map: Dictionary = {}
var seed: int = 0
var rng := RandomNumberGenerator.new()

var log: Array[String] = []
