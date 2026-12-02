extends RefCounted

## Selected by the user: C「敕印开阵」. Shared by starter and reward picks.
const Effect=preload("res://ui/effects/card_selection_candidates.gd")
const SELECTED_STYLE:=2
const INSTANCE_NAME:=&"SelectionEffect"
const TEMPLATE_NAMES:=["白选中特效_[00000-00117]","蓝选中特效_[00000-00117]","金选中特效_[00002-00119]"]

static func hide_templates(stage: Node2D) -> void:
	for name in TEMPLATE_NAMES:
		var sprite:=stage.get_node_or_null(NodePath(name)) as CanvasItem
		if sprite!=null:sprite.hide()

static func play(_stage: Node2D,_source: Animation,quality: StringName,target: Node2D,
		id: StringName,extent: Vector2,center:=Vector2.ZERO) -> void:
	clear(target)
	if quality not in [&"white",&"blue",&"gold"]:return
	var effect:=Effect.new()
	effect.name=INSTANCE_NAME
	effect.position=center
	effect.z_index=-1
	target.add_child(effect)
	effect.configure(SELECTED_STYLE,quality,id,extent)

static func clear(target: Node2D) -> void:
	var effect:=target.get_node_or_null(NodePath(INSTANCE_NAME))
	if effect!=null:
		target.remove_child(effect)
		effect.queue_free()
