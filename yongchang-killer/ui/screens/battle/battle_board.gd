extends "res://ui/map_board.gd"

signal unit_clicked(uid)
signal empty_clicked
signal targeted_effect(kind: StringName, cell: Vector2i)
signal skill_projectile(event: Dictionary)
signal skill_melee(event: Dictionary)

const CardInfo = preload("res://ui/card_info.gd")
const Motion = preload("res://ui/screens/preparation/motion_values.gd")
const CharacterLayer = preload("res://ui/actors/character_layer.gd")
var characters: CharacterLayer
var clock

## 战场：单位、血条、阻挡连线与攻击范围。只读 sim 状态，不发命令。

const CELL := 56.0
const STATUS_LABELS := {
	&"slow": "慢", &"vulnerability": "易", &"stun": "晕", &"root": "缚",
	&"time_stop": "时停", &"burn": "灼", &"poison": "毒", &"attack_down": "弱",
	&"arrow_wound": "箭伤",
	&"flat_attack_up": "鼓舞", &"flat_attack_down": "削弱",
}

var sim
var _position_weight := 0.0
var _hovered_ally := 0
var item_target := Vector2i(-1, -1)
var item_radius := 0.0
var item_targeting := false
var item_preview_locked := false
var item_color := Color("#ffe08c")
var floaters: Array = []
var flash: Dictionary = {}
var _name_font: FontVariation
var _perspective := Motion.MapPerspective.new()
var _projection_origin := Vector2.ZERO
var _projection_half_extent := Vector2.ONE


func configure_map(data: Dictionary, step: float) -> void:
	var pose := _perspective
	_perspective = Motion.MapPerspective.new()
	super.configure_map(data, step)
	set_perspective(pose)


func set_perspective(pose: Motion.MapPerspective) -> void:
	var parent := get_parent_control()
	if parent == null:
		return
	_projection_origin = (parent.size * 0.5 - position) / scale
	_projection_half_extent = (parent.size / (2.0 * scale)).max(Vector2.ONE)
	_perspective = pose
	queue_redraw()


func _present_point(point: Vector2) -> Vector2:
	return _perspective.project(point, _projection_origin, _projection_half_extent)


func cell_at_pointer(local: Vector2) -> Vector2i:
	return super.cell_at_pointer(_perspective.unproject(local, _projection_origin, _projection_half_extent))


func _ready() -> void:
	_name_font = FontVariation.new()
	_name_font.base_font = ThemeDB.fallback_font
	_name_font.variation_embolden = 0.65
	configure_map({}, CELL)
	mouse_filter = Control.MOUSE_FILTER_STOP
	characters = CharacterLayer.new()
	characters.board = self
	characters.initial_immediate = true
	add_child(characters)


func _gui_input(event: InputEvent) -> void:
	if item_targeting:
		if event is InputEventMouseMotion and not item_preview_locked:
			update_item_preview(event.position)
		return
	if not (event is InputEventMouseButton) or not event.pressed \
			or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var uid := ally_at_position(event.position)
	if uid == 0 and sim != null and sim.state != null:
		uid = _unit_at_position(event.position, sim.state.enemy_uids())
	if uid > 0:
		unit_clicked.emit(uid)
		accept_event()
	else:
		empty_clicked.emit()


func ally_at_position(local_position: Vector2) -> int:
	if sim == null or sim.state == null:
		return 0
	return _unit_at_position(local_position, sim.state.ally_uids())


func _unit_at_position(local_position: Vector2, uids: Array) -> int:
	var portrait_uid := characters.unit_at(local_position) if characters != null else 0
	if portrait_uid > 0 and uids.has(portrait_uid): return portrait_uid
	for uid in uids:
		var unit = sim.state.get_unit(uid)
		if unit != null and unit.alive and project_world(display_position(unit)).distance_to(local_position) <= 23.0:
			return uid
	return 0


func set_simulation(new_sim, sync_visuals: bool = true) -> void:
	sim = new_sim
	configure_map(sim.loadout.map if sim != null and sim.loadout != null else {}, CELL)
	_position_weight = 0.0
	_hovered_ally = 0
	floaters.clear()
	flash.clear()
	characters.clear()
	if sync_visuals:
		_sync_characters(0.0)
	queue_redraw()


func retain_preparation_characters(layer: CharacterLayer) -> void:
	characters.queue_free()
	characters = layer
	characters.reparent(self, false)
	characters.z_index = 0
	characters.initial_immediate = true
	var uid_map := {}
	for uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(uid)
		if unit.run_uid > 0:
			uid_map[unit.run_uid] = uid
	characters.handoff(self, uid_map)
	_sync_characters(0.0)


func update_positions(weight: float, stepped: bool) -> void:
	if stepped or _position_weight != weight:
		_position_weight = weight
		queue_redraw()


func display_position(unit) -> Vector2:
	return unit.previous_pos.lerp(unit.pos, _position_weight)


func _process(delta: float) -> void:
	_sync_characters(delta*(0.0 if clock != null and clock.paused else (clock.speed if clock != null else 1.0)))
	_update_hovered_ally()
	if item_targeting and not item_preview_locked:
		update_item_preview(get_local_mouse_position())
	var dirty := false
	for index in range(floaters.size() - 1, -1, -1):
		var floater: Dictionary = floaters[index]
		floater["life"] = float(floater.get("life", 0.0)) - delta
		floater["pos"] = Vector2(floater.get("pos", Vector2.ZERO)) + Vector2(0, -26.0 * delta)
		if float(floater["life"]) <= 0.0:
			floaters.remove_at(index)
		dirty = true
	for uid in flash.keys():
		var left: float = float(flash[uid]) - delta
		if left <= 0.0:
			flash.erase(uid)
		else:
			flash[uid] = left
		dirty = true
	if dirty:
		queue_redraw()


func _sync_characters(delta: float) -> void:
	if characters == null or sim == null or sim.state == null: return
	var rows: Array = []
	for uid in sim.state.ally_uids():
		var unit = sim.state.get_unit(uid)
		if unit.alive:
			rows.append({"uid":uid,"id":str(unit.card_id) if unit.card_id!=&"" else str(unit.def_id),"melee":not (str(unit.card_id) in preload("res://domain/battle/skill_projectiles.gd").HIGH_ACTORS),
				"position":world_to_art(display_position(unit)),
				"face_target":sim.effective_range(unit)>0.5,
				"idle_facing":default_ally_facing(unit.cell),
				"skill_active":unit.skill_kind in [&"timed",&"area_attack",&"heal",&"first_attack_buff"] and sim._skill_is_active(unit),
				"charged":unit.skill_kind==&"enhanced" and sim._energy_ready(unit)})
	for uid in sim.state.enemy_uids():
		var unit=sim.state.get_unit(uid)
		if unit.alive:
			rows.append({"uid":uid,"id":str(unit.def_id),"melee":unit.attack_kind!=&"ranged",
				"position":world_to_art(display_position(unit)),"motion_state":unit.motion_state,
				"disabled":sim._cannot_act(unit),"skill_active":unit.mutated or unit.is_boss})
	for row in rows:
		var unit=sim.state.get_unit(int(row.uid))
		var target=sim.state.get_unit(unit.target_uid)
		if target!=null and target.alive:
			row.attack_target=world_to_art(display_position(target))
			row.attack_in=maxf(0.0,(1.0-unit.attack_progress)*sim.effective_interval(unit))
	characters.sync(rows,delta)


## Visual center in board coordinates; markers are centered on their world point.
func effect_center(uid: int, fallback_art: Vector2) -> Vector2:
	var actor = characters.actors.get(uid) if characters != null else null
	if actor != null:
		return actor.visual_center()
	return project_art(fallback_art)


func push_fx(events: Array) -> void:
	if sim == null or sim.state == null:
		return
	# Preserve the last visible pose before queued attacks/reflections in the same batch.
	for event in events:
		if event is Dictionary and str(event.get("kind","")) in ["ally_died","enemy_died"]:
			characters.die(int(event.get("uid",0)))
	for event in events:
		if not (event is Dictionary):
			continue
		var kind := str(event.get("kind", ""))
		if kind == "actor_action":
			_sync_characters(0.0)
			characters.push(event)
		match kind:
			"skill_melee":
				skill_melee.emit(event)
			"skill_projectile":
				skill_projectile.emit(event)
			"soul_tower_created":
				targeted_effect.emit(&"tower", event.cell)
			"hit":
				var pos: Array = event.get("pos", [0, 0]) if event.get("pos", [0, 0]) is Array else [0, 0]
				var amount := int(round(float(event.get("amount", 0))))
				flash[int(event.get("to", 0))] = 0.14
				if amount > 0:
					_add_floater(Vector2(float(pos[0]), float(pos[1])), "-%d" % amount, Color(1.0, 0.86, 0.4))
			"self_damage":
				var pos: Array = event.pos
				_add_floater(Vector2(float(pos[0]), float(pos[1])), "-%d" % int(round(float(event.amount))), Color(0.95, 0.55, 0.45))
			"damage_redirected":
				var protected_unit = sim.state.get_unit(int(event.from))
				if protected_unit != null:
					_add_floater(protected_unit.pos, "伤害转移", Color("#a8e2ff"))
			"damage_guard_end":
				characters.push({"uid":int(event.uid),"event":"reflect"})
				var pos: Array = event.pos
				var text := "承伤 %d · 转移 %d" % [int(round(float(event.taken))), int(round(float(event.redirected)))]
				_add_floater(Vector2(pos[0], pos[1]) + Vector2(0, -32), text, Color("#a8e2ff"), 1.6)
			"watchtower_blast":
				var pos: Array = event.pos
				_add_floater(Vector2(pos[0], pos[1]) + Vector2(0, -16), "引爆", Color("#ffc879"))
			"soul_tower_exploded":
				_add_floater(event.pos + Vector2(0, -30), "塔魔自爆", Color("#ffc879"))
			"soul_tower_restored":
				_add_floater(event.pos, "原塔复位", Color("#83efab"))
			"enemy_support_summon":
				_add_floater(event.pos, "召唤", Color("#ffc879"))
			"heal":
				var pos: Array = event.get("pos", [0, 0])
				var amount := int(round(float(event.get("amount", 0))))
				_add_floater(Vector2(float(pos[0]), float(pos[1])), "+%d" % amount, Color("#83efab"))
			"immune":
				var target = sim.state.get_unit(int(event.get("to", 0)))
				if target != null:
					_add_floater(target.pos, "免疫", Color(0.55, 0.8, 1.0))
			"blink":
				var target = sim.state.get_unit(int(event.get("uid", 0)))
				if target != null:
					_add_floater(target.pos, "闪现", Color("#c9afff"))
			"enhanced":
				var attacker = sim.state.get_unit(int(event.get("uid", 0)))
				if attacker != null:
					_add_floater(attacker.pos + Vector2(0, -18), "强化", Color(1.0, 0.72, 0.3))
			"enemy_died", "ally_died":
				flash[int(event.get("uid", 0))] = 0.2
			"boss":
				var boss_unit = null
				for uid in sim.state.units.keys():
					var candidate = sim.state.units[uid]
					if candidate.alive and candidate.is_boss:
						boss_unit = candidate
						break
				if boss_unit != null:
					_add_floater(boss_unit.pos + Vector2(0, -30), str(event.get("text", "")), Color(1.0, 0.5, 0.4), 1.2)
	if not events.is_empty():
		queue_redraw()


func _add_floater(pos: Vector2, text: String, color: Color, life: float = 0.8) -> void:
	if text == "":
		return
	floaters.append({"pos": project_world(pos), "text": text, "color": color, "life": life, "max_life": life})
	if floaters.size() > 40:
		floaters.pop_front()


func _draw() -> void:
	if sim == null or sim.state == null:
		return

	var state = sim.state
	_draw_attack_range()
	_draw_item_zones()
	var watchtower_zone: Dictionary = sim.watchtowers.zone
	if not watchtower_zone.is_empty():
		_draw_area(watchtower_zone.center, watchtower_zone.radius, Color("#ffc879"))
	_draw_links(state)
	_draw_units(state)
	_draw_floaters()


func _update_hovered_ally() -> void:
	var hovered := 0
	if sim != null and sim.state != null and item_radius == 0.0:
		var cursor := get_local_mouse_position()
		if Rect2(Vector2.ZERO, size).has_point(cursor):
			for uid in sim.state.ally_uids():
				var unit = sim.state.get_unit(uid)
				var has_range: bool = sim.effective_range(unit) > 0.0 or sim.effective_range_pattern(unit) != &""
				if unit.alive and has_range and (characters.unit_at(cursor) == uid or project_world(display_position(unit)).distance_to(cursor) <= 20.0):
					hovered = uid
					break
	if hovered != _hovered_ally:
		_hovered_ally = hovered
		queue_redraw()


func _draw_attack_range() -> void:
	if _hovered_ally == 0 or item_radius > 0.0:
		return
	var unit = sim.state.get_unit(_hovered_ally)
	if unit == null or not unit.alive:
		return
	var offsets := Geometry.range_offsets(sim.effective_range_pattern(unit))
	var color := Color("#a8e2ff")
	if offsets.is_empty():
		_draw_area(display_position(unit), sim.effective_range(unit), color)
		for area in sim.watchtowers.ranges(sim.state, unit.uid):
			_draw_area(area.center, area.radius, Color("#e2cc94"))
		return
	var bounds := Rect2i(0, 0, _board_map.get("width", 13), _board_map.get("height", 11))
	for offset in offsets:
		var cell: Vector2i = unit.cell + offset
		if bounds.has_point(cell):
			draw_colored_polygon(cell_polygon(cell), Color(color, 0.13))


func _draw_item_zones() -> void:
	for zone in sim.item_zones.zones:
		var color := Color("#66cfc1") if str(zone.effect.side) == "ally" else Color("#b39ae0")
		_draw_area(zone.center, float(zone.radius), color)
	if item_radius > 0.0 and item_target.x >= 0 and item_target.y >= 0:
		_draw_item_range(item_target, item_radius, item_color)


func update_item_preview(local_position: Vector2) -> void:
	var next := cell_at_pointer(local_position)
	if next.x < 0 or sim == null or not sim.can_target_item(next):
		next = Vector2i(-1, -1)
	if next != item_target:
		item_target = next
		queue_redraw()


func _draw_item_range(cell: Vector2i, radius: float, color: Color) -> void:
	var marker := cell_center(cell)
	var outline:=range_outline(Vector2(cell),radius)
	draw_colored_polygon(outline,Color(color,.24))
	outline.append(outline[0])
	draw_polyline(outline,Color(.16,.08,.09,.72),6,true)
	draw_polyline(outline,color,3,true)
	draw_circle(marker, 10.0, Color(color, 0.42))
	draw_arc(marker, 10.0, 0.0, TAU, 28, color, 2.0, true)


func _draw_area(center: Vector2, radius: float, color: Color) -> void:
	draw_reach(center / CELL - HALF_CELL, radius, color)


func _draw_links(state) -> void:
	for uid in state.units.keys():
		var unit = state.units[uid]
		if not unit.alive or unit.blocked_by == 0:
			continue
		var blocker = state.get_unit(unit.blocked_by)
		if blocker != null:
			draw_line(project_world(display_position(unit)), project_world(display_position(blocker)), Color(1.0, 0.85, 0.3, 0.45), 2.0)


func _draw_units(state) -> void:
	for uid in state.units:
		var unit = state.units[uid]
		if not unit.alive:
			continue

		var radius := 14.0 if unit.is_ally() else 13.0
		var body := Color("#3fbf6f") if unit.is_ally() else Color("#d9534f")
		if unit.summoner_uid > 0 or unit.is_retinue:
			radius = 11.0
			body = Color("#bdbb77")
		if unit.is_enemy() and unit.attack_kind == &"ranged":
			body = Color("#c96a3f")
		if unit.is_enemy() and unit.stopped:
			body = body.lightened(0.15)
		if unit.is_boss:
			radius = 21.0
			body = Color("#a83737")
		if float(flash.get(uid, 0.0)) > 0.0:
			body = body.lightened(0.55)

		var portrait = characters.actors.get(uid)
		var foot: Vector2 = portrait.body_point() if portrait != null else project_world(display_position(unit))
		draw_set_transform(foot)
		var pos := Vector2.ZERO
		if portrait == null and unit.is_boss:
			draw_circle(pos, radius + 4.0, Color(1.0, 0.78, 0.3, 0.25))
			draw_arc(pos, radius + 5.0, 0.0, TAU, 40, Color(1.0, 0.82, 0.35, 0.8), 2.0)
		elif portrait == null and unit.mutated:
			draw_arc(pos, radius + 3.0, 0.0, TAU, 32, Color("#d9a3ff"), 2.0)
		if portrait == null:
			draw_circle(pos, radius, body)
			draw_circle(pos, radius, Color(0, 0, 0, 0.55), false, 2.0)

		var bar_width := 34.0 if not unit.is_boss else 48.0
		var bar_height := 5.0
		var head_height: float = float(portrait.options.height)+8.0 if portrait != null else radius+11.0
		var bar_pos := pos + Vector2(-bar_width * 0.5, -head_height)
		draw_rect(Rect2(bar_pos, Vector2(bar_width, bar_height)), Color(0, 0, 0, 0.65), true)
		draw_rect(Rect2(bar_pos, Vector2(bar_width * unit.hp_ratio(), bar_height)), body.lightened(0.2), true)

		if unit.energy_required > 0.0:
			var energy_ratio: float = clampf(unit.energy / (unit.energy_required * unit.max_charges), 0.0, 1.0)
			var energy_pos: Vector2 = bar_pos + Vector2(0, bar_height + 2.0)
			var energy_color := Color(0.97, 0.82, 0.3) if unit.energy >= unit.energy_required else Color(0.4, 0.72, 1.0)
			draw_rect(Rect2(energy_pos, Vector2(bar_width, 3.0)), Color(0, 0, 0, 0.65), true)
			draw_rect(Rect2(energy_pos, Vector2(bar_width * energy_ratio, 3.0)), energy_color, true)
			for charge in range(1, unit.max_charges):
				var notch := Vector2(bar_width * float(charge) / unit.max_charges, 0)
				draw_line(energy_pos + notch, energy_pos + notch + Vector2(0, 3), Color("#101317"))

		var font := ThemeDB.fallback_font
		if font != null:
			var status_text := ""
			if unit.attack_kind == &"none" and unit.target_priority > 0:
				status_text = "嘲讽"
			if unit.skill_until > state.time or unit.heal_uses_left > 0:
				status_text = "群攻" if unit.skill_kind == &"area_attack" else "技能"
				if not unit.active_skill_overrides.is_empty():
					status_text = "蓄力群攻"
				if unit.skill_config.has("damageGuard"):
					status_text = "护卫"
			if unit.next_attack_stun > 0.0:
				status_text += " 下击晕"
			if sim.has_speed_aura_penalty(unit):
				status_text += "迟缓"
			if not unit.statuses.is_empty():
				for id in STATUS_LABELS:
					if sim.has_status(unit, id):
						status_text += STATUS_LABELS[id]
			if status_text != "":
				draw_string(
					font,
					pos + Vector2(-radius, -head_height - 5.0),
					status_text,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					12,
					Color(1.0, 0.78, 0.3)
				)
		draw_set_transform(Vector2.ZERO)


func _draw_floaters() -> void:
	var font := ThemeDB.fallback_font
	if font == null:
		return
	for floater in floaters:
		var life: float = float(floater.get("life", 0.0))
		var max_life: float = maxf(0.001, float(floater.get("max_life", 0.8)))
		var alpha: float = clampf(life / max_life, 0.0, 1.0)
		var color: Color = floater.get("color", Color.WHITE)
		color.a = alpha
		var pos: Vector2 = floater.get("pos", Vector2.ZERO)
		draw_string(
			font,
			pos + Vector2(-18, 0),
			str(floater.get("text", "")),
			HORIZONTAL_ALIGNMENT_CENTER,
			36,
			13,
			color
		)
