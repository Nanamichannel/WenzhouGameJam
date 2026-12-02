class_name BattleUnit
extends RefCounted

## 单场内的统一单位：友方、敌人、召唤物共用。M1 只有友方与敌人。

var uid: int = 0
var side: StringName = &"ally"          # ally / enemy
var def_id: StringName
var card_id: StringName                 # 友方：来源卡牌；非卡牌友方为空
var name: String = ""
var token: int = 0                       # 敌人：出怪 token
var run_uid: int = 0                     # 友方：本局 CardInstance uid
var star: int = 1
var summoner_uid: int = 0                # 战斗内的召唤来源
var is_retinue: bool = false             # 持有牌召集后以无技能单位在场
var protection_summon: bool = false      # B09 保护其他人物生成的复制品
var cell: Vector2i
var pos: Vector2
var previous_pos: Vector2

var hp: float = 1.0
var max_hp: float = 1.0
var atk: float = 0.0
var interval: float = 1.0
var attack_progress: float = 0.0
var actor_attack_anticipated := false
var ordinary_projectile_target := 0
var actor_skill_anticipated := false

## 基础值：盟约/临时修正都从这里重新计算，不改写基础值。
var base_atk: float = 0.0
var base_interval: float = 1.0
var base_max_hp: float = 1.0

## 技力与强化普攻（M2）。
var energy: float = 0.0
var energy_required: float = 0.0
var energy_mode: StringName = &"none"    # natural / attack / hit / none
var skill_kind: StringName = &"none"
var skill_cast_count: int = 0
var skill_multiplier: float = 1.0
var skill_on_hit: Array = []
var self_damage_pct: float = 0.0
var enhanced_ready: bool = false
var skill_duration := 0.0
var skill_until := 0.0
var max_charges := 1
var heal_range := 0.0
var heal_ratio := 0.0
var skill_config: Dictionary = {}
var battle_passive: Dictionary = {}
var active_skill_overrides: Dictionary = {}
var first_attack_started := false
var next_attack_stun := 0.0
var guard_damage_taken: float = 0.0
var guard_damage_redirected: float = 0.0
var heal_uses_left := 0
var next_skill_tick := 0.0
var next_regen := 0.0

var statuses: Array = []                 # Array[StatusInstance]

var range_cells: float = 0.0
var attacks_adjacent_cells := false
var attack_kind: StringName = &"melee"
var move_speed: float = 0.0              # 格/秒
var block_capacity: int = 0
var block_range: float = BattleGeometry.CONTACT_CELLS
var blocks_adjacent_road: bool = false
var block_on_link_increment: int = 0
var price_override: int = -1

var blocked_by: int = 0                  # 敌人：阻挡自己的友方 uid
var blocking: Array[int] = []            # 每个被阻挡的敌方单位占 1 个阻挡位
var target_uid: int = 0

var route_id: StringName
var route: BattleRoute
var route_distance: float = 0.0
var blink_cooldown := 0.0
var blink_distance := 0.0
var next_blink_at := 0.0
var crossed_blocker := 0
var target_priority := 0
var attack_heal_on_damage := 0.0
var attack_splash_damage := 0.0
var attack_damage_over_time: Dictionary = {}
var blocker_stun_cooldown := 0.0
var blocker_stun_duration := 0.0
var next_blocker_stun_at := 0.0

var alive: bool = true
var stopped: bool = false
var motion_state: StringName = &"walk" # walk / aim / attack / recover / blocked / disabled
var attack_recovery_until := 0.0
var is_boss: bool = false
var mutated := false

## Boss 运行态（M9）。
var boss_skills: Array = []
var boss_cooldowns: Array = []
var boss_half_threshold: float = 0.5
var boss_invuln_duration: float = 0.0
var boss_invuln_until: float = 0.0
var boss_phase_triggered: bool = false
var boss_after_half: Dictionary = {}
var boss_after_applied: bool = false
var boss_base_interval: float = 1.0
var boss_base_speed: float = 0.0
var boss_spawned_at := 0.0
var boss_summon_groups: Array = []
var boss_summon_count := 0
var boss_atk_per_enemy := 0.0
var boss_heal_per_enemy := 0.0
var poison_on_hit: Dictionary = {}

## B01 塔魔运行态。
var b01_demon := false
var b01_hit_limit := 10
var b01_damage_hits := 0


func is_ally() -> bool:
	return side == &"ally"


func is_enemy() -> bool:
	return side == &"enemy"


func is_summon() -> bool:
	return summoner_uid > 0 or is_retinue or protection_summon


func can_block() -> bool:
	return block_capacity > blocking.size()


func hp_ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return clampf(hp / max_hp, 0.0, 1.0)
