extends RefCounted

## Shared behind-character flame. Four editable palettes, shared by both armies.
const FILE := "user://character_flame.json"
const KINDS := ["white","blue","gold","red"]
const NAMES := ["白色","蓝色","金色","红色"]
const COLORS := [Color("#eeeee8"),Color("#58a9ff"),Color("#ffc450"),Color("#ff4634")]
const WHITE_OPACITY := 0.86
const FIELDS := [
	["size","火焰大小",1.28,0.5,2.4,0.05,"倍"],
	["opacity","火焰不透明度",0.60,0.1,1.0,0.05,""],
	["speed","火焰速度",1.0,0.25,3.0,0.05,"倍"],
]
const Anchors = preload("res://ui/effects/combat_anchors.gd")
static var _shared: RefCounted
var edits := {}

static func shared() -> RefCounted:
	if _shared==null:
		_shared=load("res://ui/effects/character_flame.gd").new()
		_shared.reload()
	return _shared

func options(kind: String) -> Dictionary:
	var index:=maxi(0,KINDS.find(kind))
	var result:={"color":COLORS[index]}
	for row in FIELDS:
		var baseline=WHITE_OPACITY if kind=="white" and row[0]=="opacity" else row[2]
		var value=edits.get(kind,{}).get(row[0],baseline)
		result[row[0]]=clampf(float(value),row[3],row[4]) if (value is float or value is int) and is_finite(float(value)) else row[2]
	return result

func reload(path: String=FILE) -> void:
	if path==FILE:path=storage_path()
	edits={}
	if FileAccess.file_exists(path):
		var data=JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary: edits=data

func save(path: String=FILE) -> Error:
	if path==FILE:path=storage_path()
	var file:=FileAccess.open(path,FileAccess.WRITE)
	if file==null:return FileAccess.get_open_error()
	file.store_string(JSON.stringify(edits,"\t"))
	return OK

static func storage_path() -> String:
	if OS.has_feature("standalone_test"):
		var folder:=preload("res://infrastructure/runtime_paths.gd").data_root().path_join("设置")
		DirAccess.make_dir_recursive_absolute(folder)
		return folder.path_join("character_flame.json")
	return FILE

func draw_on(layer: CanvasItem, texture: Texture2D, kind: String, center: Vector2,
		height: float, age: float, alpha: float) -> void:
	if texture==null or alpha<=0.005:return
	var config:=options(kind)
	var time:float=age*config.speed
	var frame:=int(time*18.0)%16
	var tint:Color=config.color
	tint.a=alpha*config.opacity*(0.94+sin(time*5.0)*0.06)
	var extent:=Vector2(height*1.55,height*1.70)*float(config.size)
	# A subtle continuous stretch supplements the atlas without moving its anchor.
	extent*=Vector2(1.0+sin(time*6.0)*0.025,1.0+sin(time*7.1)*0.035)
	layer.draw_texture_rect_region(texture,Rect2(center-Anchors.center("flame",frame)*extent,extent),
		Rect2((frame%4)*256,(frame/4)*256,256,256),tint)
