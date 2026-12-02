extends RefCounted

const IDS := ["WARRIOR","ARCHER","TANK","SUPPORT","ASSASSIN","BOSS_A","BOSS_B","BOSS_C"]
const NAMES := ["战士","射手","肉盾","辅助","刺客","Boss 1","Boss 2","Boss 3"]
const RANGED := ["ARCHER","SUPPORT","BOSS_A","BOSS_B","BOSS_C"]
## Authored weapon/shield side, independent of the desired world direction.
## Frontal SUPPORT/BOSS_B keep their established +1 reference orientation.
const NATIVE_FACING := {
	"WARRIOR": -1.0, "ARCHER": -1.0, "TANK": -1.0, "ASSASSIN": -1.0,
	"SUPPORT": 1.0, "BOSS_A": 1.0, "BOSS_B": 1.0, "BOSS_C": -1.0,
}
static var _textures := {}

static func supported(id: String) -> bool:
	return id in IDS or id=="SUPPORT_DECOY"

static func native_facing(id: String) -> float:
	return NATIVE_FACING.get("SUPPORT" if id=="SUPPORT_DECOY" else id, 1.0)

static func texture(id: String) -> Texture2D:
	if not supported(id): return null
	var key := "SUPPORT" if id=="SUPPORT_DECOY" else id
	if not _textures.has(key): _textures[key]=load("res://ui/art/enemies/%s.png"%key)
	return _textures[key]
