extends RefCounted

const FILE := "user://character_motion.json"
const PACKAGED := "res://content/tuning/character_motion.json"
const Paths = preload("res://infrastructure/runtime_paths.gd")
const HIGH_IDS = preload("res://domain/battle/skill_projectiles.gd").HIGH_ACTORS
const EnemyArt = preload("res://ui/actors/enemy_art.gd")
const EVENTS := ["deploy", "attack", "empowered_attack", "skill_start", "skill_attack", "pulse", "reflect", "skill_end", "heal", "summon"]
const EVENT_NAMES := ["部署", "普通攻击", "强化普攻", "技能开启", "技能期间攻击", "技能脉冲", "反伤／反击", "技能结束", "治疗", "召唤"]
const PRESETS := ["fade", "jab", "dash", "orbit", "lift", "summon", "brace", "blink", "recoil", "pulse", "aim_shot", "tower_arrive", "tower_shot"]
const PRESET_NAMES := ["原地淡入", "快速前探", "近战突进", "环绕群攻", "上提施法", "后撤前送", "站稳蓄势", "闪身全屏", "红闪反击", "原地脉冲", "蓄势发射", "小塔落地成形", "小塔蓄势发射"]
const FIELDS := [
	["height", "立绘高度", 68.0, 35.0, 130.0, 1.0, "px"],
	["out", "出手时间", 0.08, 0.02, 0.8, 0.01, "s"],
	["hold", "命中停留", 0.025, 0.0, 0.3, 0.005, "s"],
	["back", "返回时间", 0.10, 0.02, 0.8, 0.01, "s"],
	["distance", "前探／升降距离", 0.20, 0.0, 2.0, 0.05, "身位"],
	["stop", "目标前停距", 0.75, 0.2, 1.5, 0.05, "身位"],
	["radius", "环绕半径", 0.55, 0.1, 2.0, 0.05, "身位"],
	["scale", "动作最大缩放", 1.0, 1.0, 1.5, 0.025, "倍"],
	["red", "红闪强度", 0.0, 0.0, 1.0, 0.05, ""],
	["shadow_delay", "金色投影延迟", 0.065, 0.0, 0.20, 0.005, "s"],
	["shadow_opacity", "金色投影强度", 0.95, 0.0, 1.0, 0.05, ""],
	["breath", "呼吸浮动幅度", 0.0, 0.0, 5.0, 0.1, "px"],
	["breath_period", "呼吸周期", 3.8, 2.0, 7.0, 0.1, "s"],
	["lean", "蓄势后仰角度", 3.5, 0.0, 10.0, 0.25, "°"],
	["release", "发射前倾角度", 2.0, 0.0, 8.0, 0.25, "°"],
	["sway_angle", "行进左右摇角", 3.0, 0.0, 9.0, 0.25, "°"],
	["sway_period", "行进摇摆周期", 0.48, 0.20, 1.2, 0.02, "s"],
	["sway_shift", "行进左右摆幅", 0.7, 0.0, 3.0, 0.1, "px"],
	["turn_time", "攻击翻转时间", 0.065, 0.0, 0.20, 0.005, "s"],
]
static var _shared: RefCounted
var edits := {}

static func shared() -> RefCounted:
	if _shared == null:
		_shared = load("res://ui/actors/character_motion.gd").new()
		_shared.reload()
	return _shared

func reload(user_path: String = FILE) -> void:
	edits = {}
	user_path = storage_path() if user_path == FILE else user_path
	for path in [PACKAGED, user_path]:
		if not FileAccess.file_exists(path):
			continue
		var decoded = JSON.parse_string(FileAccess.get_file_as_string(path))
		if decoded is Dictionary:
			for id in decoded:
				if decoded[id] is Dictionary:
					if not edits.has(id): edits[id] = {}
					edits[id].merge(decoded[id], true)

func options(id: String, event: String, melee := false) -> Dictionary:
	var result := defaults(id, event, melee)
	var changed: Dictionary = edits.get(id, {}).get(event, {})
	if PRESETS.has(str(changed.get("preset", ""))): result.preset = changed.preset
	for row in FIELDS:
		var value = changed.get(row[0], result[row[0]])
		if (value is float or value is int) and is_finite(float(value)):
			result[row[0]] = clampf(float(value), row[3], row[4])
	return result

func set_options(id: String, event: String, values: Dictionary) -> void:
	if not edits.has(id): edits[id] = {}
	edits[id][event] = values.duplicate(true)

func save(path: String = FILE) -> Error:
	path = storage_path() if path == FILE else path
	var output := FileAccess.open(path, FileAccess.WRITE)
	if output == null: return FileAccess.get_open_error()
	output.store_string(JSON.stringify(edits, "\t"))
	return OK

static func storage_path() -> String:
	if OS.has_feature("standalone_test"):
		var folder := Paths.data_root().path_join("设置")
		DirAccess.make_dir_recursive_absolute(folder)
		return folder.path_join("character_motion.json")
	return FILE

static func defaults(id: String, event: String, melee := false) -> Dictionary:
	var values := {"preset":"jab"}
	for row in FIELDS: values[row[0]] = row[2]
	if id.begins_with("B") and id.length()==3 and int(id.substr(1)) in range(1,33):
		values.breath = 3.8
		values.breath_period = 3.6+float(int(id.substr(1))%4)*0.2
	match event:
		"deploy": values.merge({"preset":"fade", "out":0.20, "hold":0.0, "back":0.02}, true)
		"attack": values.preset = "dash" if melee else "jab"
		"empowered_attack": values.merge({"preset":"dash" if melee else "jab", "distance":0.32, "scale":1.10}, true)
		"skill_attack": values.preset = "dash" if melee else "jab"
		"skill_start": values.merge({"preset":"lift", "out":0.10, "back":0.13}, true)
		"pulse", "heal": values.merge({"preset":"pulse", "distance":0.08, "out":0.05, "back":0.08}, true)
		"reflect": values.merge({"preset":"recoil", "red":0.75, "scale":1.20, "out":0.035, "back":0.10}, true)
		"skill_end": values.merge({"preset":"pulse", "distance":0.06}, true)
		"summon": values.merge({"preset":"brace", "distance":0.12, "scale":1.10}, true)
	if event == "skill_start":
		match id:
			"B04": values.merge({"preset":"brace", "distance":0.25}, true)
			"B07", "B06", "B22", "B24": values.merge({"preset":"orbit", "out":0.24, "hold":0.0, "back":0.08}, true)
			"B08": values.merge({"preset":"blink", "out":0.04, "hold":0.13, "back":0.10}, true)
			"B02": values.merge({"preset":"summon", "distance":0.25, "out":0.12}, true)
			"B03", "B12", "B13", "B16", "B18", "B20", "B23", "B31": values.merge({"preset":"brace", "scale":1.10, "distance":0.10}, true)
	if event == "skill_attack" and id in ["B04", "B06", "B22", "B24"]:
		values.merge({"preset":"orbit", "out":0.19, "back":0.06, "hold":0.0, "radius":0.38 if id == "B04" else 0.75}, true)
	# Gold-specific ground motions and delayed projections; all high actors are refined below.
	if id in ["B01","B02","B03","B04","B05","B06","B07","B08"]:
		values["natural"] = true
		values.breath = 3.8
		values.breath_period = 3.6 + float(int(id.substr(1)) % 4)*0.2
		values.shadow_delay = 0.030
		values.shadow_opacity = 0.80
		if event in ["attack","skill_attack","empowered_attack"]:
			values.merge({"out":0.11,"hold":0.015,"back":0.16,"scale":1.0,"distance":0.14},true)
		if event in ["pulse","heal","skill_end","summon","skill_start"]:
			values.merge({"distance":0.035,"out":0.18,"hold":0.0,"back":0.22,"scale":1.015},true)
		if id in HIGH_IDS:
			if event in ["attack","skill_attack","empowered_attack","skill_start"]:
				values.merge({"preset":"aim_shot","out":0.24,"hold":0.12,"back":0.24,"scale":1.0},true)
			if event in ["summon","pulse","heal","skill_end"]:
				values.merge({"preset":"pulse","distance":0.012},true)
		if id == "B06" and event == "skill_start":
			values.merge({"radius":0.30,"out":0.30,"back":0.18},true)
		if id in ["B04","B06"] and event == "skill_attack":
			values.merge({"radius":0.24 if id == "B04" else 0.34,"out":0.26,"hold":0.0,"back":0.16},true)
		if id == "B08" and event == "skill_start":
			values.merge({"out":0.08,"hold":0.09,"back":0.17,"scale":1.0},true)
		if event == "reflect":
			values.merge({"scale":1.12,"red":0.52,"out":0.055,"hold":0.0,"back":0.18},true)
	if id in HIGH_IDS:
		values["natural"]=true
		if event in ["attack","skill_attack","empowered_attack","skill_start","heal"]:
			values.merge({"preset":"aim_shot","out":0.30,"hold":0.18,"back":0.28,"distance":0.0,"scale":1.0},true)
		if event in ["summon","pulse","skill_end"]:
			values.merge({"preset":"pulse","out":0.18,"hold":0.0,"back":0.28,"distance":0.0,"scale":1.0},true)
	if id == "B02_TOWER":
		values.merge({"natural":true,"height":62.0,"breath":0.65,"breath_period":3.2,
			"preset":"tower_shot","out":0.14,"hold":0.06,"back":0.20,
			"distance":0.0,"scale":1.0,"lean":1.6,"release":1.0},true)
		if event == "deploy":
			values.merge({"preset":"tower_arrive","out":0.36,"hold":0.0,"back":0.02},true)
	if event=="attack" and melee and id.length()==3 and id not in HIGH_IDS:
		values.merge({"natural":true,"preset":"jab","out":0.08,"hold":0.0,"back":0.12,"distance":0.16,"scale":1.0},true)
	if id=="B02" and event=="skill_start":
		values.merge({"preset":"summon","out":0.18,"hold":0.0,"back":0.22,"distance":0.12},true)
	if EnemyArt.supported(id):
		values.merge({"natural":true,"breath":0.0,"height":62.0,"distance":0.13,"scale":1.0},true)
		if id=="ASSASSIN":values.merge({"sway_angle":1.9,"sway_period":0.30,"sway_shift":0.45},true)
		elif id=="TANK":values.merge({"height":68.0,"sway_angle":4.4,"sway_period":0.72,"sway_shift":1.0},true)
		elif id=="SUPPORT":values.merge({"sway_angle":2.8,"sway_period":0.46,"sway_shift":0.6},true)
		elif id=="ARCHER":values.merge({"sway_angle":2.5,"sway_period":0.42,"sway_shift":0.6},true)
		elif id.begins_with("BOSS_"):values.merge({"height":92.0,"sway_angle":2.6,"sway_period":0.60},true)
		elif id=="SUPPORT_DECOY":values.height=40.0
		if event in ["attack","skill_attack","empowered_attack"]:
			values.merge({"preset":"aim_shot" if id in EnemyArt.RANGED else "jab",
				"out":0.18 if id in EnemyArt.RANGED else 0.09,"hold":0.08 if id in EnemyArt.RANGED else 0.015,
				"back":0.18 if id in EnemyArt.RANGED else 0.13,"lean":4.0,"release":2.8},true)
		if event in ["skill_start","summon","pulse"]:
			values.merge({"preset":"brace","out":0.14,"hold":0.06,"back":0.18,"distance":0.025},true)
	return values

static func idle(options: Dictionary, time: float) -> Dictionary:
	var wave := 0.5 - 0.5*cos(TAU*time/float(options.get("breath_period",3.8)))
	var amount := float(options.get("breath",0.0))
	return {"lift":wave*amount,"scale":1.0+wave*amount*0.0025,
		"shadow_scale":1.0-wave*amount*0.025,"shadow_alpha":1.0-wave*amount*0.045}

static func sample(options: Dictionary, age: float, direction: Vector2, distance: float) -> Dictionary:
	var out_time: float = options.out
	var hold: float = options.hold
	var back: float = options.back
	var total := out_time + hold + back
	var t := clampf(age, 0.0, total)
	var weight := minf(t / maxf(out_time, 0.001), 1.0) if t < out_time + hold else 1.0 - (t-out_time-hold)/maxf(back, 0.001)
	weight = smoothstep(0.0, 1.0, weight)
	var vector := Vector2.RIGHT if direction.length_squared() < 0.0001 else direction.normalized()
	var size: float = options.height
	var offset := vector * size * float(options.distance) * weight
	var alpha := 1.0
	var angle := 0.0
	var stretch := Vector2.ONE
	match str(options.preset):
		"fade": offset = Vector2.ZERO; alpha = smoothstep(0.0, out_time, maxf(0.0, age))
		"dash":
			var advance := distance-size*float(options.stop)
			if advance <= 0.0: advance = minf(size*float(options.distance),distance*0.35)
			offset = vector*advance*weight
			if options.get("natural",false):
				offset.y -= size*0.015*pow(sin(PI*t/maxf(total,0.001)),2.0)
				angle = deg_to_rad(0.9)*vector.x*weight
		"orbit":
			var progress := clampf(t / maxf(total, 0.001), 0.0, 1.0)
			var envelope := smoothstep(0.0,0.12,progress)*(1.0-smoothstep(0.88,1.0,progress))
			var turn := clampf((progress-0.12)/0.76,0.0,1.0)
			if options.get("natural",false): turn = smoothstep(0.0,1.0,turn)
			offset = Vector2.from_angle(vector.angle() + TAU*turn) * size*float(options.radius)*envelope
		"lift": offset = Vector2.UP * size*float(options.distance)*weight
		"summon": offset = vector * size*float(options.distance) * (weight if t > out_time*0.35 else -sin(PI*t/maxf(out_time*0.35,0.001))*0.5)
		"brace", "pulse": offset = Vector2.DOWN * size*float(options.distance)*weight
		"recoil": offset = -vector * size*0.04*weight
		"blink":
			offset = Vector2.ZERO
			alpha = 1.0 - smoothstep(0.0, out_time, t) if t < out_time else (0.0 if t < out_time+hold else smoothstep(out_time+hold,total,t))
		"aim_shot":
			# Rotate about the feet: a slow windup, a small forward release, then settle.
			offset = Vector2.ZERO
			var side := vector.x if absf(vector.x)>0.15 else 0.4
			if t < out_time:
				angle = -deg_to_rad(float(options.lean))*smoothstep(0.0,out_time,t)
			elif t < out_time+hold:
				angle = lerpf(-deg_to_rad(float(options.lean)),deg_to_rad(float(options.release)),smoothstep(out_time,out_time+hold,t))
			else:
				angle = deg_to_rad(float(options.release))*(1.0-smoothstep(out_time+hold,total,t))
			angle *= side
		"tower_arrive":
			offset = Vector2.ZERO
			alpha = smoothstep(0.0,0.04,maxf(age,0.0))
		"tower_shot":
			offset = Vector2.ZERO
			var side := vector.x if absf(vector.x)>0.15 else 0.4
			var compression := 0.0
			if t < out_time:
				compression = smoothstep(0.0,out_time,t)
				angle = -deg_to_rad(float(options.lean))*compression
			elif t < out_time+hold:
				var release := smoothstep(out_time,out_time+hold,t)
				compression = lerpf(1.0,-0.45,release)
				angle = lerpf(-deg_to_rad(float(options.lean)),deg_to_rad(float(options.release)),release)
			else:
				var settle := 1.0-smoothstep(out_time+hold,total,t)
				compression = -0.45*settle
				angle = deg_to_rad(float(options.release))*settle
			angle *= side
			stretch = Vector2(1.0+0.025*compression,1.0-0.025*compression)
	var tint := Color.WHITE.lerp(Color(1.0,0.18,0.12),float(options.red)*weight)
	if options.preset == "blink" and t < out_time: tint = Color(1.12,1.12,1.02) if options.get("natural",false) else Color(1.7,1.7,1.3)
	return {"offset":offset, "scale":lerpf(1.0,float(options.scale),weight), "alpha":alpha,
		"angle":angle,"stretch":stretch,"tint":tint, "done":age>=total}
