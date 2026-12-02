extends RefCounted

const SOURCE = preload("res://ui/art/card_deal_source.res")
const SLOTS := ["金汤和 拷贝", "金王德 拷贝", "金史际 拷贝", "金王德", "金汤和", "金史际"]
const START := 0.267
const END := 2.6
const PLAYBACK_SPEED := 4.0
const CardFace = preload("res://ui/card_face.gd")
const CollectionMotion = preload("res://ui/effects/card_collection_motion.gd")
const DealMotion = preload("res://ui/effects/initial_deal_candidates.gd")

## The selected initial-pick A motion, also used for each battle-reward round.
static func play_selected(owner: Node,card: Control,index: int,landing: Vector2) -> Tween:
	var parent:=card.get_parent() as CanvasItem
	var to_view:=parent.get_global_transform_with_canvas()
	var from_view:=to_view.affine_inverse()
	var target:=to_view*(landing+card.size*.5)
	var was_disabled:bool=card.disabled if card is BaseButton else false
	if card is BaseButton:card.disabled=true
	card.pivot_offset=card.size*.5
	var apply:=func(time: float):
		var pose:=DealMotion.sample(DealMotion.DEFAULT_STYLE,index,time,target)
		card.position=from_view*pose.position-card.size*.5
		card.rotation=pose.rotation
		card.scale=Vector2.ONE*pose.scale
		card.modulate.a=1.0 if pose.visible else 0.0
	apply.call(0.0)
	var tween:=owner.create_tween()
	card.tree_exiting.connect(tween.kill,CONNECT_ONE_SHOT)
	var end:=DealMotion.start_time(DealMotion.DEFAULT_STYLE,index)+float(DealMotion.FLIGHT[DealMotion.DEFAULT_STYLE])
	tween.tween_method(apply,0.0,end,end)
	tween.tween_callback(func():
		card.position=landing;card.rotation=0;card.scale=Vector2.ONE;card.modulate.a=1
		if card is BaseButton:card.disabled=was_disabled)
	return tween


## 同一套三张展开、缩小飞入卡组的获得动画，供商店和选卡页面共用。
static func collect_bundle(owner: Control, definition, row_offset: Vector2 = Vector2.ZERO) -> Tween:
	var layer := Control.new()
	layer.name = "CardBundle"
	layer.set_meta("responsive_ui_scaled", true)
	layer.z_index = 30
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(layer, true)
	var last: Tween
	for index in 3:
		var button := CardFace.make_button(definition.id, definition.quality_id, Vector2(213, 268.5), true)
		CardFace.set_text(button, definition.name, "", "")
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(button)
		last = play(layer, button, index, Vector2(660 + 195 * index, 540) + row_offset)
		last.tween_property(button, "position", Vector2(1620, 30), 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		last.parallel().tween_property(button, "scale", Vector2.ONE * 0.3, 0.38)
		last.parallel().tween_property(button, "modulate:a", 0.0, 0.38)
	last.finished.connect(layer.queue_free)
	return last


## Replace only the chosen card, in its exact on-screen pose, with three collected copies.
static func collect_from(owner: Control, definition, source: Control,
		motion_style: int = CollectionMotion.Style.FLUTTER,
		tempo: int = CollectionMotion.DEFAULT_TEMPO) -> Tween:
	var transform := owner.get_global_transform_with_canvas().affine_inverse() * source.get_global_transform_with_canvas()
	var center := transform * (source.size * 0.5)
	var original_scale := transform.get_scale()
	var original_rotation := transform.get_rotation()
	var extent := source.size
	# The standalone fallback uses wide text buttons; keep collected card art proportional.
	if extent.x/extent.y > 1.1:
		extent.x = extent.y * CardFace.CARD_SIZE.x/CardFace.CARD_SIZE.y
	# Alpha preserves container layout for the non-AE initial-pick page.
	source.modulate.a = 0.0
	source.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := Control.new()
	layer.name = "CardBundle"
	layer.set_meta("responsive_ui_scaled", true)
	layer.set_meta("source_center", center)
	layer.z_index = 30
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(layer, true)
	var cards: Array[Control] = []
	for index in 3:
		var card := CardFace.make_button(definition.id, definition.quality_id, extent, true)
		CardFace.set_text(card, definition.name, "", "")
		card.pivot_offset = extent * 0.5
		card.position = center - extent * 0.5
		card.scale = original_scale
		card.rotation = original_rotation
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(card)
		cards.append(card)
	var collection := layer.create_tween()
	# B: spring open, then follow curved paths with a small wrist-like turn.
	var destination := owner.get_viewport_rect().size * Vector2(0.88, 0.06)
	var duration := CollectionMotion.duration(motion_style, tempo)
	collection.tween_method(func(seconds: float):
		CollectionMotion.apply(cards, motion_style, seconds, center, extent,
			original_scale, original_rotation, destination, tempo)
	, 0.0, duration, duration)
	collection.finished.connect(layer.queue_free)
	return collection


static func wait_for_collections(owner: Node, collections: Array[Tween]) -> void:
	# Every group starts together; a slower/paused group must also finish before changing scenes.
	while collections.any(func(tween: Tween): return tween.is_valid()):
		await owner.get_tree().process_frame


static func play(owner: Node, card: Control, index: int, landing: Vector2) -> Tween:
	var slot: String = SLOTS[index % SLOTS.size()]
	var position_track: int = SOURCE.find_track(NodePath(slot + ":position"), Animation.TYPE_VALUE)
	var alpha_track: int = SOURCE.find_track(NodePath(slot + ":self_modulate:a"), Animation.TYPE_VALUE)
	var end: Vector2 = SOURCE.value_track_interpolate(position_track, END)
	var ratio := card.size.y / 408.0
	var apply := func(time: float):
		var point: Vector2 = SOURCE.value_track_interpolate(position_track, time)
		card.position = landing + (point - end) * ratio
		card.modulate.a = float(SOURCE.value_track_interpolate(alpha_track, time))
	var was_disabled: bool = card.disabled if card is BaseButton else false
	if card is BaseButton:
		card.disabled = true
	apply.call(START)
	var tween := owner.create_tween()
	card.tree_exiting.connect(tween.kill, CONNECT_ONE_SHOT)
	tween.tween_method(apply, START, END, (END - START) / PLAYBACK_SPEED)
	tween.tween_callback(func():
		card.position = landing
		card.modulate.a = 1.0
		if card is BaseButton:
			card.disabled = was_disabled)
	return tween
