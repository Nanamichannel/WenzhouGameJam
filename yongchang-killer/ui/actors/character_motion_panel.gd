extends PanelContainer

const Motion = preload("res://ui/actors/character_motion.gd")
const Art = preload("res://ui/actors/character_art.gd")
const Actor = preload("res://ui/actors/character_actor.gd")
const EnemyActor = preload("res://ui/actors/enemy_actor.gd")
const EnemyArt = preload("res://ui/actors/enemy_art.gd")
const Flame = preload("res://ui/effects/character_flame.gd")
var _card: OptionButton
var _event: OptionButton
var _preset: OptionButton
var _fields := {}
var _names := {}
var _melee := {}
var _status: Label
var _preview: Control
var _actor: Actor
var _distance: SpinBox
var _targets: SpinBox
var _repeat: CheckButton
var _repeat_age := 0.0
var _refreshing := false
var _ids: Array[String] = []
var storage_path := Motion.FILE
var _flame_kind: OptionButton
var _flame_fields := {}
var _flame_preview: CheckButton
var _walk_preview: CheckButton
var _left_target: CheckButton

func _ready() -> void:
	set_meta("responsive_ui_scaled",true)
	z_index = 300
	custom_minimum_size = Vector2(850,600)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := MarginContainer.new()
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,16)
	add_child(margin)
	var box := VBoxContainer.new()
	margin.add_child(box)
	var title := HBoxContainer.new()
	box.add_child(title)
	var caption := Label.new()
	caption.text = "人物／敌军动作 · 共用攻击预设与四色背焰"
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_child(caption)
	_button(title,"关闭",hide)
	var selectors := HBoxContainer.new()
	box.add_child(selectors)
	_card = OptionButton.new()
	_card.custom_minimum_size.x = 220
	selectors.add_child(_card)
	_event = OptionButton.new()
	selectors.add_child(_event)
	_preset = OptionButton.new()
	selectors.add_child(_preset)
	for value in Motion.EVENT_NAMES: _event.add_item(value)
	for value in Motion.PRESET_NAMES: _preset.add_item(value)
	_left_target=CheckButton.new();_left_target.text="目标在左";selectors.add_child(_left_target)
	_left_target.toggled.connect(func(_value):play_preview())
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://content/generated/design.json"))
	for row in data.cards:
		var id := str(row.id)
		_ids.append(id)
		_names[id] = row.name
		_melee[id] = id not in Motion.HIGH_IDS
		_card.add_item(id+"  "+str(row.name))
	_ids.append("B02_TOWER")
	_names["B02_TOWER"] = "王德召唤小塔"
	_melee["B02_TOWER"] = false
	_card.add_item("王德 · 召唤小塔")
	for index in EnemyArt.IDS.size():
		var id: String=EnemyArt.IDS[index]
		_ids.append(id);_names[id]=EnemyArt.NAMES[index];_melee[id]=id not in EnemyArt.RANGED
		_card.add_item("敌军 · "+EnemyArt.NAMES[index])
	_card.item_selected.connect(func(_index): _load_selection())
	_event.item_selected.connect(func(_index): _load_selection())
	_preset.item_selected.connect(func(_index): _changed(0.0))
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(columns)
	_preview = Control.new()
	_preview.custom_minimum_size = Vector2(380,360)
	_preview.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(_preview)
	_preview.draw.connect(_draw_preview)
	_actor = Actor.new()
	_preview.add_child(_actor)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("v_separation",5)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(350,360)
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	columns.add_child(scroll)
	scroll.add_child(grid)
	for row in Motion.FIELDS:
		var label := Label.new()
		label.text = row[1]
		grid.add_child(label)
		var input := SpinBox.new()
		input.min_value = row[3]; input.max_value = row[4]; input.step = row[5]; input.suffix = row[6]
		input.custom_minimum_size.x = 140
		grid.add_child(input)
		_fields[row[0]] = input
		input.value_changed.connect(_changed)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	_button(actions,"播放动作",play_preview)
	_repeat = CheckButton.new(); _repeat.text = "连续预览"; actions.add_child(_repeat)
	_walk_preview=CheckButton.new();_walk_preview.text="行进";actions.add_child(_walk_preview)
	_walk_preview.toggled.connect(func(_value):play_preview())
	var target_label := Label.new(); target_label.text = "目标距离"; actions.add_child(target_label)
	_distance = SpinBox.new(); _distance.min_value = 0.5; _distance.max_value = 4.0; _distance.step = 0.25; _distance.value = 2.0; _distance.suffix = "身位"; actions.add_child(_distance)
	_distance.value_changed.connect(func(_value): play_preview())
	_targets = SpinBox.new(); _targets.min_value=1; _targets.max_value=5; _targets.value=1; _targets.suffix="目标"; actions.add_child(_targets)
	_targets.value_changed.connect(func(_value): _preview.queue_redraw())
	_button(actions,"保存人物",_save)
	_button(actions,"应用给同预设",_apply_matching)
	var flames:=HBoxContainer.new();box.add_child(flames)
	_flame_preview=CheckButton.new();_flame_preview.text="背焰预览";flames.add_child(_flame_preview)
	_flame_preview.toggled.connect(func(value):_actor.flame_preview=value)
	_flame_kind=OptionButton.new();flames.add_child(_flame_kind)
	for name in Flame.NAMES:_flame_kind.add_item(name)
	_flame_kind.select(2)
	_flame_kind.item_selected.connect(func(_index):_load_flame())
	for row in Flame.FIELDS:
		var label:=Label.new();label.text=row[1];flames.add_child(label)
		var spin:=SpinBox.new();spin.min_value=row[3];spin.max_value=row[4];spin.step=row[5];spin.suffix=row[6];spin.custom_minimum_size.x=94
		flames.add_child(spin);_flame_fields[row[0]]=spin
		spin.value_changed.connect(_change_flame)
	_button(flames,"保存背焰",func():
		var result:Error=Flame.shared().save()
		_status.text="四色背焰配置已保存。" if result==OK else "保存失败："+error_string(result))
	_status = Label.new(); box.add_child(_status)
	_status.text = ""
	_event.select(1)
	_load_flame()
	_preview.resized.connect(play_preview,CONNECT_DEFERRED)
	_load_selection()
	get_viewport().size_changed.connect(_fit)
	_fit.call_deferred()

func _fit() -> void:
	var extent := get_viewport_rect().size
	size = Vector2(minf(960,extent.x-24),minf(660,extent.y-24))
	scale = Vector2.ONE*minf(1.0,minf((extent.x-24)/850.0,(extent.y-24)/600.0))
	position = (extent-size*scale)*0.5

func _button(parent: Node,text: String,action: Callable) -> void:
	var button := Button.new(); button.text=text; button.pressed.connect(action); parent.add_child(button)

func _load_selection() -> void:
	_refreshing = true
	var values: Dictionary = Motion.shared().options(_ids[_card.selected],Motion.EVENTS[_event.selected],_melee[_ids[_card.selected]])
	_preset.select(Motion.PRESETS.find(values.preset))
	for key in _fields: _fields[key].set_value_no_signal(values[key])
	_refreshing = false
	var enemy:bool=EnemyArt.supported(_ids[_card.selected])
	if (_actor is EnemyActor)!=enemy:
		_actor.queue_free()
		_actor=EnemyActor.new() if enemy else Actor.new()
		_preview.add_child(_actor)
	_actor.configure(_ids[_card.selected],_melee[_ids[_card.selected]])
	_walk_preview.visible=enemy
	_actor.flame_preview=_flame_preview.button_pressed
	_actor.flame_kind=Flame.KINDS[_flame_kind.selected]
	play_preview()

func _load_flame() -> void:
	var kind: String=Flame.KINDS[_flame_kind.selected]
	var values:Dictionary=Flame.shared().options(kind)
	for key in _flame_fields:_flame_fields[key].set_value_no_signal(values[key])
	if _actor!=null:_actor.flame_kind=kind

func _change_flame(_value: float) -> void:
	var values:={}
	for key in _flame_fields:values[key]=_flame_fields[key].value
	Flame.shared().edits[Flame.KINDS[_flame_kind.selected]]=values
	if _actor!=null:_actor.queue_redraw()

func _values() -> Dictionary:
	var values := {"preset":Motion.PRESETS[_preset.selected]}
	for key in _fields: values[key] = _fields[key].value
	return values

func _changed(_value: float) -> void:
	if _refreshing: return
	Motion.shared().set_options(_ids[_card.selected],Motion.EVENTS[_event.selected],_values())
	play_preview()
	_status.text = "已预览，尚未保存。"

func play_preview() -> void:
	if _actor == null or _distance == null: return
	var side:float=-1.0 if _left_target.button_pressed else 1.0
	_actor.anchor = Vector2(_preview.size.x*(0.7 if side<0 else 0.3),_preview.size.y*0.64)
	_actor.age = 100.0
	_actor.play(Motion.EVENTS[_event.selected],_actor.anchor+Vector2(side*_distance.value*float(_fields.height.value),0))
	if _actor is EnemyActor:
		_actor.moving=_walk_preview.button_pressed
		if _actor.moving:_actor.age=100.0
	_actor.advance(0.0)
	_repeat_age = 0.0
	_preview.queue_redraw()

func _process(delta: float) -> void:
	if not visible or _actor == null: return
	_actor.advance(delta)
	_repeat_age += delta
	if _repeat.button_pressed and _repeat_age >= maxf(0.6,float(_actor.options.out)+float(_actor.options.hold)+float(_actor.options.back)+0.25): play_preview()

func _draw_preview() -> void:
	var side:float=-1.0 if _left_target.button_pressed else 1.0
	var center := Vector2(_preview.size.x*(0.7 if side<0 else 0.3),_preview.size.y*0.64)
	_preview.draw_line(Vector2(15,center.y+4),Vector2(_preview.size.x-15,center.y+4),Color("#86765b"),2)
	_preview.draw_arc(center,75,0,TAU,48,Color("#86765b55"),1)
	if _distance != null:
		var target := center+Vector2(side*_distance.value*float(_fields.height.value),0)
		_preview.draw_circle(target,13,Color("#b76056"))
		if _targets != null:
			for index in range(1,int(_targets.value)):
				_preview.draw_circle(center+Vector2.from_angle(-PI*0.6+float(index)*PI*0.33)*_distance.value*float(_fields.height.value),11,Color("#b76056"))
	_preview.draw_string(ThemeDB.fallback_font,Vector2(20,30),"脚底锚点 · 攻击／行进／四色背焰",HORIZONTAL_ALIGNMENT_LEFT,-1,16)

func _save() -> void:
	Motion.shared().set_options(_ids[_card.selected],Motion.EVENTS[_event.selected],_values())
	var result: Error = Motion.shared().save(storage_path)
	_status.text = "人物动作已保存。" if result == OK else "保存失败："+error_string(result)

func _apply_matching() -> void:
	var event: String = Motion.EVENTS[_event.selected]
	var preset: String = Motion.PRESETS[_preset.selected]
	var count := 0
	for id in _ids:
		if Motion.shared().options(id,event,_melee[id]).preset == preset:
			Motion.shared().set_options(id,event,_values()); count += 1
	_status.text = "已应用到 %d 名人物" % count
