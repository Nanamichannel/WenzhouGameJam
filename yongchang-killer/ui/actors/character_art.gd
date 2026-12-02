extends RefCounted

const ORDER := ["B04", "B07", "B08", "B01", "B05", "B02", "B06", "B03"]
## Handwritten indices on the new blue portraits refer to this original card-sheet order.
const BLUE_ORDER := ["B19","B21","B12","B22","B20","B09","B17","B15","B13","B11","B18","B14","B10","B16","B23"]
const TOWER_SETTLED_FRAME := 12
const TOWER_IDLE_LAST_FRAME := 16
const BASE = preload("res://domain/battle/character_roles.gd").BASE
const EnemyArt = preload("res://ui/actors/enemy_art.gd")
static var _textures := {}
static var _tower_definition := {}

static func texture(id: String, projection := false) -> Texture2D:
	if EnemyArt.supported(id): return EnemyArt.texture(id) if not projection else null
	if id in ["B01_SOUL_TOWER","B02_TOWER"] and not projection:
		if not _textures.has(id):
			var definition := tower_definition()
			var frame: Array = definition.frames[TOWER_SETTLED_FRAME] if id=="B02_TOWER" else definition.frames[-1]
			var texture := AtlasTexture.new()
			texture.atlas = load(definition.atlas)
			texture.region = Rect2(frame[0],frame[1],frame[2],frame[3])
			_textures[id] = texture
		return _textures[id]
	if not BASE.has(id):
		return null
	var prefix := "projection" if projection else ("gold" if int(id.substr(1)) <= 8 else "white")
	if not projection and BLUE_ORDER.has(id): prefix = "blue"
	var path := "res://ui/art/characters/%s_%s.png" % [prefix, id if prefix=="blue" else BASE[id]]
	if not _textures.has(path):
		_textures[path] = load(path)
	return _textures[path]

static func supported(id: String) -> bool:
	return BASE.has(id) or EnemyArt.supported(id) or id in ["B01_SOUL_TOWER","B02_TOWER"]

static func native_facing(id: String) -> float:
	# Allied art keeps its existing right-facing baseline. Enemy sheets have
	# their own authored directions and must not inherit the allied baseline.
	return EnemyArt.native_facing(id) if EnemyArt.supported(id) else 1.0

static func is_gold(id: String) -> bool:
	return id in ORDER

static func gold_layer(id: String, layer: String) -> Texture2D:
	if not is_gold(id): return null
	var path := "res://ui/art/characters/%s_%s.png" % [layer,id]
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func character_layer(id: String, layer: String) -> Texture2D:
	if EnemyArt.supported(id): return EnemyArt.texture(id) if layer=="body" else null
	if not BASE.has(id): return null
	if is_gold(id): return gold_layer(id,layer)
	var path := "res://ui/art/characters/blue_%s_%s.png" % [layer,id] if BLUE_ORDER.has(id) \
		else "res://ui/art/characters/neutral_%s_%s.png" % [layer,BASE[id]]
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func tower_definition() -> Dictionary:
	if _tower_definition.is_empty():
		_tower_definition = JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/target_effects/manifest.json")).tower
	return _tower_definition

static func tower_atlas() -> Texture2D:
	var path: String = tower_definition().atlas
	if not _textures.has(path): _textures[path] = load(path)
	return _textures[path]

static func tower_frame(age: float, arriving: bool, arrival_time := 0.36) -> int:
	if arriving:
		return clampi(floori(age/maxf(arrival_time,0.01)*(TOWER_SETTLED_FRAME+1)),0,TOWER_SETTLED_FRAME)
	# The authored effect fades away after forming. Keep only its bright, grounded flame.
	var span := TOWER_IDLE_LAST_FRAME-TOWER_SETTLED_FRAME
	var phase := fposmod(age*6.0,float(span*2))
	return TOWER_SETTLED_FRAME+roundi(phase if phase<=span else float(span*2)-phase)
