extends RefCounted

const Geometry = preload("res://domain/battle/geometry.gd")
## Sentence membership in the authored descriptions: passive/card effects vs battle skill.
## Keep the actual text in content data; no second copy of the ability wording here.
const CARD_EFFECT_SENTENCES := {
	"B01":[3,[0]], "B02":[3,[0]], "B03":[3,[2]], "B04":[3,[0,1]],
	"B05":[3,[0,2]], "B06":[2,[0]], "B07":[3,[2]], "B08":[2,[0]],
	"B10":[3,[2]], "B11":[3,[2]], "B12":[3,[]], "B13":[2,[0]],
	"B14":[2,[0]], "B17":[2,[0]], "B18":[2,[0]], "B19":[2,[0]],
	"B20":[2,[0]], "B21":[2,[0]], "B22":[2,[0]], "B23":[2,[0]],
	"B24":[2,[0]], "B25":[2,[0]], "B26":[2,[0]], "B27":[2,[0]],
	"B28":[2,[0]], "B29":[2,[0]], "B30":[2,[0]], "B31":[2,[0]], "B32":[1,[]],
}


static func name_color(quality: StringName) -> Color:
	match quality:
		&"blue":
			return Color("#a4d8ff")
		&"gold":
			return Color("#ffd27a")
		_:
			return Color("#fffaf3")


static func color_button(button: Button, quality: StringName) -> void:
	for property in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		button.add_theme_color_override(property, name_color(quality))


static func pacts_text(card, db) -> String:
	var names := PackedStringArray()
	for id in card.pacts:
		var pact: Dictionary = db.pacts.get(StringName(id), {})
		names.append(str(pact.get("name", id)))
	return "盟约  %s" % ("无" if names.is_empty() else " / ".join(names))


static func skill_text(card, is_retinue: bool = false) -> String:
	if is_retinue:
		return "召集单位 · 普通攻击"
	return card.description


static func battle_skill_text(card, is_retinue: bool = false) -> String:
	if is_retinue:
		return "普通攻击 · 无独立主动技能"
	var skill: Dictionary = card.skill
	var kind := str(skill.get("kind", "none"))
	if kind == "none":
		return "被动生效 · 无独立主动技能"
	var labels := {"timed":"持续技能", "enhanced":"强化普攻", "instant":"瞬发技能",
		"heal":"治疗技能", "charge_heal":"充能治疗", "area_attack":"范围攻击", "first_attack_buff":"首次接敌强化"}
	var text: String = str(labels.get(kind, "自动技能"))
	var modes := {"natural":"自然回复技力", "attack":"攻击回复技力", "hit":"承伤回复技力"}
	var mode := str(skill.get("energyMode", ""))
	if modes.has(mode):
		text += " · " + str(modes[mode])
	if skill.has("required"):
		text += "\n所需技力 %s" % _number(float(skill.required))
	if float(skill.get("duration", 0.0)) > 0.0:
		text += " · 持续 %s 秒" % _number(float(skill.duration))
	return text


static func skill_sections(card, is_retinue: bool = false) -> Dictionary:
	if is_retinue:
		return {"card":"召集单位，继承本体的基础属性。", "battle":"普通攻击 · 无独立主动技能"}
	var sentences: PackedStringArray = card.description.split("。", false)
	var spec: Array = CARD_EFFECT_SENTENCES.get(str(card.id), [])
	if spec.is_empty() or sentences.size() != int(spec[0]):
		return {"card":card.description, "battle":battle_skill_text(card)}
	var card_parts := PackedStringArray()
	var battle_parts := PackedStringArray()
	for index in sentences.size():
		if index in spec[1]:
			card_parts.append(sentences[index]+"。")
		else:
			battle_parts.append(sentences[index]+"。")
	return {"card":"".join(card_parts) if not card_parts.is_empty() else "无额外卡牌专属效果。",
		"battle":"".join(battle_parts)+"\n"+battle_skill_text(card)}


static func preview_text(card, db, is_retinue: bool = false) -> String:
	return "%s\n%s" % [pacts_text(card, db), skill_text(card, is_retinue)]


static func base_attributes(card, scale: float = 1.0) -> String:
	return "一星  生命 %s · 攻击 %s\n二星  生命 %s · 攻击 %s\n%s" % [
		_number(card.hp1 * scale), _number(card.atk1 * scale),
		_number(card.hp2 * scale), _number(card.atk2 * scale),
		_attack_attributes(card.interval, card.block, card.range_cells, str(card.skill.get("baseRangePattern", ""))),
	]


static func waiting_attributes(row: Dictionary) -> String:
	var max_hp := float(row.get("carriedMaxHp", row.get("maxHp", 0.0)))
	return character_attributes(
		float(row.get("hp", max_hp)), max_hp, float(row.atk), float(row.interval),
		Geometry.deployment_block(int(row.block), row.get("deploymentOverride", {})),
		float(row.range), str(row.get("skill", {}).get("baseRangePattern", ""))
	)


static func character_attributes(
	hp: float, max_hp: float, attack: float, interval: float, block: int, range_cells: float, pattern: String
) -> String:
	return "生命 %s/%s · 攻击 %s\n%s" % [
		_number(hp), _number(max_hp), _number(attack), _attack_attributes(interval, block, range_cells, pattern),
	]


static func _attack_attributes(interval: float, block: int, range_cells: float, pattern: String) -> String:
	var attack_interval := "%s 秒" % _number(interval) if is_finite(interval) else "暂不可攻击"
	var attack_range := "圆形，直径 %s 格" % _number(range_cells * 2.0) if range_cells > 0.0 else "近战"
	if pattern == "cross":
		attack_range = "十字四格"
	elif pattern == "ring":
		attack_range = "周围八格"
	return "攻击间隔 %s · 阻挡 %d · 攻击范围 %s" % [attack_interval, block, attack_range]


static func _number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")


static func fill_button(button: Button, card, db, footer: String = "") -> void:
	button.accessibility_name = card.name
	button.accessibility_description = preview_text(card, db)
	attach_hover(button,card,db)
	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 4)
	add_label(layout, card.name, 20, name_color(card.quality_id))
	add_label(layout, pacts_text(card, db), 15, Color("#dec287"))
	add_label(layout, skill_text(card), 15, Color("#e1e5ee"))
	if footer != "":
		add_label(layout, footer, 14, Color("#b5c3d8"))

static func attach_hover(control: Control, card, db, retinue := false) -> void:
	load("res://ui/card_hover_popup.gd").attach(control,card,db,retinue)


static func add_label(parent: Control, value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label
