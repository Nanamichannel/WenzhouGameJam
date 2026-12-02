extends SceneTree

const Deal = preload("res://ui/card_deal.gd")
const Face = preload("res://ui/card_face.gd")
const Motion = preload("res://ui/effects/card_collection_motion.gd")
var _failed := false
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	_failed = _failed or not ok
	print("PASS " if ok else "FAIL ", label)


func _run() -> void:
	var extent := Vector2(180, 226.6)
	var origin := Vector2(600, 500)
	var destination := Vector2(1690, 65)
	for style in 3:
		var continuous := true
		var bounded := true
		for index in 3:
			for edge in [0.24, 0.28, 0.295, 0.35, 0.355, 0.43, 0.47, 0.488, 0.506]:
				var left := Motion.sample(style, index, edge - 0.00001, origin, extent, Vector2.ONE, 0.15, destination)
				var right := Motion.sample(style, index, edge + 0.00001, origin, extent, Vector2.ONE, 0.15, destination)
				continuous = continuous and left.center.distance_to(right.center) < 0.2 \
					and absf(angle_difference(left.rotation, right.rotation)) < 0.005 \
					and left.scale.distance_to(right.scale) < 0.005
			for frame in 151:
				var pose := Motion.sample(style, index, frame / 120.0, origin, extent, Vector2.ONE, 0.15, destination)
				bounded = bounded and pose.center.is_finite() and pose.scale.is_finite() \
					and pose.scale.x > 0.0 and pose.scale.y > 0.0 and pose.alpha >= 0.0 and pose.alpha <= 1.0
			var start := Motion.sample(style, index, 0.0, origin, extent, Vector2.ONE, 0.15, destination)
			var end := Motion.sample(style, index, Motion.duration(style), origin, extent, Vector2.ONE, 0.15, destination)
			_check(start.center.is_equal_approx(origin) and is_equal_approx(start.rotation, 0.15)
				and start.scale.is_equal_approx(Vector2.ONE), "%s：副本从原卡姿态开始 %d" % [Motion.NAMES[style], index])
			_check(end.center.distance_to(destination) < 0.01 and end.alpha == 0.0,
				"%s：每张都到牌组并结束 %d" % [Motion.NAMES[style], index])
		_check(continuous, Motion.NAMES[style] + "：展开、等待、飞行衔接不跳位")
		_check(bounded, Motion.NAMES[style] + "：所有帧的姿态、缩放和透明度有效")
	var app := root.get_node("App")
	var definition = app.content.cards[&"B03"]
	var owner := Control.new()
	owner.set_meta("responsive_ui_scaled", true)
	root.add_child(owner)
	for style in 3:
		var source := Face.make_button(definition.id, definition.quality_id, extent, true)
		source.position = origin - extent * 0.5
		owner.add_child(source)
		var other := Face.make_button(&"B04", &"gold", extent, true)
		other.position = Vector2(900, 400)
		owner.add_child(other)
		var other_transform := other.get_global_transform_with_canvas()
		var tween := Deal.collect_from(owner, definition, source, style)
		var layer := owner.get_children().filter(func(child): return String(child.name).contains("CardBundle"))[0] as Control
		_check(source.modulate.a == 0.0 and layer.get_child_count() == 3, Motion.NAMES[style] + "：隐藏原卡且只生成三张")
		tween.pause()
		tween.custom_step(Motion.duration(style) - 0.05)
		_check(is_instance_valid(layer) and tween.is_valid(), Motion.NAMES[style] + "：最后一张完成前保持等待")
		_check(other.modulate.a == 1.0 and other.get_global_transform_with_canvas().is_equal_approx(other_transform),
			Motion.NAMES[style] + "：未选卡保持原位")
		tween.custom_step(0.06)
		await process_frame
		_check(not is_instance_valid(layer), Motion.NAMES[style] + "：完成后清理全部副本")
		source.free()
		other.free()
	# Production callers omit the style argument; verify they receive the chosen B.
	var source := Face.make_button(definition.id, definition.quality_id, extent, true)
	source.position = origin - extent * 0.5
	owner.add_child(source)
	var collection := Deal.collect_from(owner, definition, source)
	collection.pause()
	collection.custom_step(0.45)
	var bundle := owner.get_children().filter(func(child): return String(child.name).contains("CardBundle"))[0] as Control
	var matches_flutter := true
	for index in 3:
		var expected := Motion.sample(Motion.Style.FLUTTER, index, 0.45, origin, extent,
			Vector2.ONE, 0.0, owner.get_viewport_rect().size * Vector2(0.88, 0.06), Motion.DEFAULT_TEMPO)
		var card := bundle.get_child(index) as Control
		matches_flutter = matches_flutter and (card.position + extent * 0.5).distance_to(expected.center) < 0.01 \
			and card.scale.distance_to(expected.scale) < 0.001 and absf(card.rotation - expected.rotation) < 0.001
	_check(matches_flutter, "选卡默认采用轻弹翻飞的 A 节奏，飞行与展开均为 0.34 秒")
	collection.custom_step(1.0)
	await process_frame
	source.free()
	for tempo in range(1, 4):
		var timing: Vector4 = Motion.FLUTTER_TIMINGS[tempo]
		var holds_all_cards := true
		var ends_at_deck := true
		var continuous := true
		for index in 3:
			var unfolded := Motion.sample(Motion.Style.FLUTTER, index, timing.x, origin, extent,
				Vector2.ONE, 0.0, destination, tempo)
			var hold_end := Motion.sample(Motion.Style.FLUTTER, index, timing.x + timing.y - 0.001,
				origin, extent, Vector2.ONE, 0.0, destination, tempo)
			holds_all_cards = holds_all_cards and unfolded.center.distance_to(hold_end.center) < 0.01 \
				and hold_end.scale.is_equal_approx(Vector2.ONE) and hold_end.alpha == 1.0
			var launch := timing.x + timing.y + (2 - index) * timing.z
			var before := Motion.sample(Motion.Style.FLUTTER, index, launch - 0.00001,
				origin, extent, Vector2.ONE, 0.0, destination, tempo)
			var after := Motion.sample(Motion.Style.FLUTTER, index, launch + 0.00001,
				origin, extent, Vector2.ONE, 0.0, destination, tempo)
			continuous = continuous and before.center.distance_to(after.center) < 0.01 \
				and absf(before.rotation - after.rotation) < 0.001
			var end := Motion.sample(Motion.Style.FLUTTER, index, Motion.duration(Motion.Style.FLUTTER, tempo),
				origin, extent, Vector2.ONE, 0.0, destination, tempo)
			ends_at_deck = ends_at_deck and end.center.distance_to(destination) < 0.01 and end.alpha < 0.00001
		_check(holds_all_cards, Motion.TEMPO_NAMES[tempo] + "：三张牌完整展示后才出发")
		_check(continuous, Motion.TEMPO_NAMES[tempo] + "：展示与飞行之间不跳位")
		_check(ends_at_deck, Motion.TEMPO_NAMES[tempo] + "：全部三张完成后才结束")
		var source_card := Face.make_button(definition.id, definition.quality_id, extent, true)
		source_card.position = origin - extent * 0.5
		owner.add_child(source_card)
		var playback := Deal.collect_from(owner, definition, source_card, Motion.Style.FLUTTER, tempo)
		playback.pause()
		playback.custom_step(Motion.duration(Motion.Style.FLUTTER, tempo) - 0.05)
		_check(playback.is_valid(), Motion.TEMPO_NAMES[tempo] + "：实际收牌等待最后一张")
		playback.custom_step(0.06)
		await process_frame
		_check(owner.get_children().filter(func(child): return String(child.name).contains("CardBundle")).is_empty(),
			Motion.TEMPO_NAMES[tempo] + "：实际收牌完成清理")
		source_card.free()
	owner.free()
	print("Collection variants: %d checks, failed=%s" % [_checks, _failed])
	quit(1 if _failed else 0)
