extends RefCounted

const DEFAULT_SPEED := 1.8
const HIGH_ACTORS = preload("res://domain/battle/character_roles.gd").HIGH_IDS

## Ordinary shots share each character's skill motif at a quieter scale.
const ASSETS := {
	&"B01": &"purple_orb", &"B05": &"portal", &"B09": &"purple_orb", &"B10": &"red_lance",
	&"B14": &"cyan_arrow", &"B18": &"portal", &"B20": &"cyan_arrow", &"B26": &"fire",
	&"B28": &"violet_bolt", &"B29": &"green_star", &"B30": &"purple_orb", &"B32": &"red_lance",
}
const GOLD_HIGH := {
	&"B01": &"purple_orb", &"B05": &"portal", &"B07": &"frost",
}
const ORDINARY_SIZE := {&"B01":0.40,&"B05":0.35,&"B07":0.60}
const TINTS := {"purple_orb":Color(0.75,0.42,1.0),"red_lance":Color(1.0,0.27,0.19),
	"portal":Color(1.0,0.74,0.25),"green_star":Color(0.36,1.0,0.58),"cyan_arrow":Color(0.24,0.87,1.0),
	"orange_flame":Color(1.0,0.57,0.19),"frost":Color(0.47,0.78,1.0),"violet_bolt":Color(0.73,0.43,1.0),"fire":Color(1.0,0.37,0.13)}

static func ordinary_asset(unit) -> StringName:
	if unit==null or not unit.is_ally() or unit.is_summon() or str(unit.card_id) not in HIGH_ACTORS:return &""
	return ASSETS.get(unit.card_id,GOLD_HIGH.get(unit.card_id,&""))

static func asset(unit, active: bool, empowered: bool = false) -> StringName:
	if unit == null or not unit.is_ally() or unit.attack_kind != &"ranged":
		return &""
	if is_watchtower(unit): return &"violet_bolt"
	if unit.is_summon(): return &""
	if not active and not empowered:
		return GOLD_HIGH.get(unit.card_id, &"")
	return ASSETS.get(unit.card_id, GOLD_HIGH.get(unit.card_id, &""))

static func is_watchtower(unit) -> bool:
	return unit != null and unit.is_ally() and unit.is_summon() and unit.def_id == &"B02_TOWER"

static func duration(from: Vector2, to: Vector2, speed: float = DEFAULT_SPEED) -> float:
	return clampf(0.24 + from.distance_to(to) / 850.0, 0.30, 0.62) / maxf(speed, 0.25)
