extends VBoxContainer

const WorkbookSpawns = preload("res://infrastructure/workbook_spawns.gd")
const TuningParameters = preload("res://domain/run/tuning_parameters.gd")
const STAGE_LABELS := {
	"deploySlots": "部署位", "enemyHpMultiplier": "敌人生命倍率", "enemyAtkMultiplier": "敌人攻击倍率",
}

var battle := 0
var group := 0
var _context: Label
var _rate_input: LineEdit
var _original_rate := 0.0
var _stage_inputs := {}
var _original_stage := {}
var _list: VBoxContainer
var _enemy_names := {}
var _routes: Array = []
var _inputs: Array[Dictionary] = []
var _original: Array[Dictionary] = []


func _ready() -> void:
	name = "关卡出怪"
	add_theme_constant_override("separation", 8)
	_context = Label.new()
	add_child(_context)
	var rate_row := HBoxContainer.new()
	add_child(rate_row)
	var rate_label := Label.new()
	rate_label.text = "本关共用变异率（%）"
	rate_row.add_child(rate_label)
	_rate_input = _field(rate_row, "", 85)
	_rate_input.accessibility_description = "五个职业共用，0–100。保存后以相同种子重放。"
	var stage_row := HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 8)
	add_child(stage_row)
	for key in STAGE_LABELS:
		var label := Label.new()
		label.text = STAGE_LABELS[key]
		stage_row.add_child(label)
		var field := _field(stage_row, "", 75)
		field.accessibility_description = "1.0 为原值，1.2 为原值的 1.2 倍。" if key != "deploySlots" else "本关可用部署位。"
		_stage_inputs[key] = field
	var header := HBoxContainer.new()
	add_child(header)
	for item in [["敌人", 156], ["出场时间（秒）", 112], ["路线", 111], ["数量", 72], ["间隔（秒）", 108]]:
		var label := Label.new()
		label.text = item[0]
		label.custom_minimum_size.x = item[1]
		header.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list = VBoxContainer.new()
	scroll.add_child(_list)
	var add := Button.new()
	add.text = "＋ 添加出怪"
	add.size_flags_horizontal = SIZE_SHRINK_BEGIN
	add.pressed.connect(_add_wave)
	add_child(add)


func load_waves(battle_index: int, group_id: int, waves: Array, routes: Dictionary, rate: float, stage_values: Dictionary) -> void:
	battle = battle_index
	group = group_id
	_original_rate = rate
	_rate_input.text = String.num(rate, 6).trim_suffix(".0")
	_original_stage = stage_values.duplicate()
	for key in _stage_inputs:
		_stage_inputs[key].text = String.num(float(stage_values[key]), 6).trim_suffix(".0")
	var group_name := "第 %d 组" % group if group > 0 else "Boss 关"
	_context.text = "第 %d 关 · %s   |   每种敌人最多 %d 条" % [battle, group_name, WorkbookSpawns.slot_limit(group)]
	_enemy_names.clear()
	for label in WorkbookSpawns.ENEMIES:
		_enemy_names[WorkbookSpawns.ENEMIES[label]] = label
	_routes = routes.keys()
	_routes.sort()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_inputs.clear()
	_original.clear()
	for wave in waves:
		var id := str(wave.enemyId)
		var row := {
			"enemyId": WorkbookSpawns.BOSS_ID if id.begins_with("BOSS_") else id,
			"routeId": str(wave.routeId), "time": float(wave.time),
			"count": int(wave.count), "interval": float(wave.interval),
		}
		_original.append(row)
		_add_row(row)


func read_changes() -> Dictionary:
	var rate_text := _rate_input.text.strip_edges()
	var rate := rate_text.to_float()
	if not rate_text.is_valid_float() or not is_finite(rate) or rate < 0.0 or rate > 100.0:
		return {"error": "本关变异率须为 0–100"}
	var rows: Array[Dictionary] = []
	for index in range(_inputs.size()):
		var input := _inputs[index]
		var time: String = input.time.text.strip_edges()
		var count: String = input.count.text.strip_edges()
		var interval: String = input.interval.text.strip_edges()
		if not time.is_valid_float() or not count.is_valid_int() or not interval.is_valid_float():
			return {"error": "第 %d 条出怪的时间、数量或间隔格式有误" % (index + 1)}
		rows.append({"enemyId": _selection(input.enemy), "routeId": _selection(input.route),
			"time": time.to_float(), "count": count.to_int(), "interval": interval.to_float()})
	var change := {}
	if rows != _original:
		change = {"battle": battle, "group": group, "rows": rows}
	if not is_equal_approx(rate, _original_rate):
		change["battle"] = battle
		change["mutationRate"] = rate
	for key in _stage_inputs:
		var raw: String = _stage_inputs[key].text.strip_edges()
		var value := raw.to_float()
		if not raw.is_valid_float() or not TuningParameters.valid_number(str(key), value):
			return {"error": "本关%s数值无效" % STAGE_LABELS[key]}
		if not is_equal_approx(value, float(_original_stage[key])):
			change["battle"] = battle
			change[key] = value
	return {"error": "", "change": change}


func _add_wave() -> void:
	var counts := {}
	for input in _inputs:
		var id := _selection(input.enemy)
		counts[id] = int(counts.get(id, 0)) + 1
	for id in _enemy_names:
		if int(counts.get(id, 0)) < WorkbookSpawns.slot_limit(group):
			_add_row({"enemyId": id, "routeId": _routes[0], "time": 0.0, "count": 1, "interval": 0.0})
			return


func _add_row(wave: Dictionary) -> void:
	var box := HBoxContainer.new()
	_list.add_child(box)
	var is_boss: bool = wave.enemyId == WorkbookSpawns.BOSS_ID
	var types := {WorkbookSpawns.BOSS_ID: "Boss（随机）"} if is_boss else _enemy_names
	var routes := {}
	for id in _routes:
		routes[id] = "%s · 路线%s" % [id, WorkbookSpawns.ORDINALS[str(id).substr(1).to_int()]]
	var input := {
		"enemy": _option(box, types, wave.enemyId, 156),
		"time": _field(box, String.num(wave.time, 6), 112),
		"route": _option(box, routes, wave.routeId, 111),
		"count": _field(box, str(wave.count), 72),
		"interval": _field(box, String.num(wave.interval, 6), 108),
	}
	_inputs.append(input)
	input.enemy.disabled = is_boss
	input.count.editable = not is_boss
	input.interval.editable = not is_boss
	if not is_boss:
		var remove := Button.new()
		remove.text = "删除"
		box.add_child(remove)
		remove.pressed.connect(func() -> void:
			_inputs.erase(input)
			_list.remove_child(box)
			box.queue_free()
		)


func _field(parent: Control, value: String, width: float) -> LineEdit:
	var input := LineEdit.new()
	input.custom_minimum_size.x = width
	input.text = value
	input.select_all_on_focus = true
	parent.add_child(input)
	return input


func _option(parent: Control, choices: Dictionary, selected: String, width: float) -> OptionButton:
	var option := OptionButton.new()
	option.custom_minimum_size.x = width
	for id in choices:
		var index := option.item_count
		option.add_item(choices[id])
		option.set_item_metadata(index, id)
		if id == selected:
			option.select(index)
	parent.add_child(option)
	return option


func _selection(option: OptionButton) -> String:
	return str(option.get_item_metadata(option.selected))
