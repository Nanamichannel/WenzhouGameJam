extends Control

const Deal = preload("res://ui/card_deal.gd")
const Face = preload("res://ui/card_face.gd")
const Motion = preload("res://ui/effects/card_collection_motion.gd")
const EXTENT := Vector2(140, 176.25)
const ORIGIN := Vector2(280, 370)
const STAGE_SIZE := Vector2i(640, 600)
const NOTES := ["错拍跟随 · 弧线加速 · 轻微倾斜", "轻弹展开 · 弯曲上扬 · 单次翻转", "扇开合拢 · 短促蓄力 · 整叠甩收"]
@export var compare_tempos := false

var _stages: Array[Control] = []
var _sources: Array[Control] = []
var _definitions: Array = []
var _canvas: Control


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	var background := ColorRect.new()
	background.color = Color("#151920")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas = Control.new()
	_canvas.set_meta("responsive_ui_scaled", true)
	_canvas.size = Vector2(1920, 1080)
	add_child(_canvas)
	resized.connect(_fit)
	_fit()
	_label(_canvas, "轻弹翻飞 · 三种节奏" if compare_tempos else "收牌动效 · 三种候选",
		Vector2(60, 28), Vector2(1800, 65), 36)
	_label(_canvas, "选中原卡隐藏 → 原位变三张 → 收入右上牌组。其余卡始终保留。",
		Vector2(60, 104), Vector2(1800, 45), 23)
	var db = get_node("/root/App").draft_content()
	for index in 3:
		var x := 20.0 + index * 635.0
		var name: String = Motion.TEMPO_NAMES[index + 1] if compare_tempos else Motion.NAMES[index]
		var note: String = "展开后留 %.2f 秒 · 总时长 %.2f 秒" % [
			Motion.FLUTTER_TIMINGS[index + 1].y, Motion.duration(Motion.Style.FLUTTER, index + 1)] if compare_tempos else NOTES[index]
		_label(_canvas, "%s · %s" % [char(65 + index), name],
			Vector2(x + 20, 174), Vector2(600, 50), 29)
		_label(_canvas, note, Vector2(x + 20, 227), Vector2(600, 36), 20)
		var container := SubViewportContainer.new()
		container.set_meta("responsive_ui_scaled", true)
		container.position = Vector2(x, 290)
		container.size = STAGE_SIZE
		container.scale = Vector2.ONE * 0.96
		_canvas.add_child(container)
		var viewport := SubViewport.new()
		viewport.size = STAGE_SIZE
		viewport.disable_3d = true
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		container.add_child(viewport)
		var stage := Control.new()
		stage.set_meta("responsive_ui_scaled", true)
		stage.size = STAGE_SIZE
		viewport.add_child(stage)
		_stages.append(stage)
		var deck := Panel.new()
		deck.set_meta("responsive_ui_scaled", true)
		deck.position = Vector2(531, 12)
		deck.size = Vector2(64, 75)
		stage.add_child(deck)
		_label(stage, "牌组", Vector2(523, 89), Vector2(80, 30), 20)
		for card_index in 3:
			var definition = db.cards[[&"B02", &"B03", &"B04"][card_index]]
			var card := Face.make_button(definition.id, definition.quality_id, EXTENT, true)
			Face.set_text(card, definition.name, "", "")
			card.position = Vector2(96 + card_index * 184, 370) - EXTENT * 0.5
			card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			stage.add_child(card)
			if card_index == 1:
				_sources.append(card)
				_definitions.append(definition)
		var button := Button.new()
		button.set_meta("responsive_ui_scaled", true)
		button.text = "播放 " + char(65 + index)
		button.position = Vector2(x + 175, 908)
		button.size = Vector2(230, 55)
		button.add_theme_font_size_override("font_size", 22)
		button.pressed.connect(_play.bind(index))
		_canvas.add_child(button)
	var all := Button.new()
	all.set_meta("responsive_ui_scaled", true)
	all.text = "同时重播 · 空格"
	all.position = Vector2(790, 1000)
	all.size = Vector2(340, 54)
	all.add_theme_font_size_override("font_size", 23)
	all.pressed.connect(_play_all)
	_canvas.add_child(all)
	if "--capture-collection" in OS.get_cmdline_user_args():
		_capture.call_deferred()


func _fit() -> void:
	_canvas.scale = Vector2.ONE * minf(size.x / 1920.0, size.y / 1080.0)


func _label(parent: Node, text: String, at: Vector2, extent: Vector2, font_size: int) -> void:
	var label := Label.new()
	label.set_meta("responsive_ui_scaled", true)
	label.text = text
	label.position = at
	label.size = extent
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)


func _clear(index: int) -> void:
	for child in _stages[index].get_children():
		if String(child.name).contains("CardBundle"):
			child.free()
	_sources[index].modulate.a = 1.0


func _play(index: int) -> void:
	_clear(index)
	Deal.collect_from(_stages[index], _definitions[index], _sources[index],
		Motion.Style.FLUTTER if compare_tempos else index, index + 1 if compare_tempos else 0)


func _play_all() -> void:
	for index in 3:
		_play(index)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_play_all()
		get_viewport().set_input_as_handled()


## Export sampled poses, not a second implementation, for the conversation comparison.
func _capture() -> void:
	var output := "res://build/collection_tempos/" if compare_tempos else "res://build/collection_variants/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	FileAccess.open(output + ".gdignore", FileAccess.WRITE).close()
	var samples: Array = []
	var last_frame := ceili(Motion.duration(Motion.Style.FLUTTER, 3) * 60.0) if compare_tempos else 68
	for style in 3:
		var frames: Array = []
		for frame in last_frame + 1:
			var poses: Array = []
			for index in 3:
				var pose := Motion.sample(Motion.Style.FLUTTER if compare_tempos else style,
					index, float(frame) / 60.0, ORIGIN, EXTENT, Vector2.ONE, 0.0,
					Vector2(STAGE_SIZE) * Vector2(0.88, 0.06), style + 1 if compare_tempos else 0)
				poses.append([snappedf(pose.center.x, 0.001), snappedf(pose.center.y, 0.001),
					snappedf(pose.scale.x, 0.00001), snappedf(pose.scale.y, 0.00001),
					snappedf(pose.rotation, 0.00001), snappedf(pose.alpha, 0.00001)])
			frames.append(poses)
		samples.append(frames)
	FileAccess.open(output + "poses.json", FileAccess.WRITE).store_string(JSON.stringify(samples))
	var capture_times := [0.0, 0.35, 0.65, 1.0, 1.45, 2.1] if compare_tempos else [0.0, 0.25, 0.45, 0.65, 0.85, 1.14]
	for time in capture_times:
		for style in 3:
			_clear(style)
			var playback := Deal.collect_from(_stages[style], _definitions[style], _sources[style],
				Motion.Style.FLUTTER if compare_tempos else style, style + 1 if compare_tempos else 0)
			playback.pause()
			playback.custom_step(time)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(output + "comparison_%03d.png" % roundi(time * 100))
	print("Collection alternatives captured: ", ProjectSettings.globalize_path(output))
	get_tree().quit()
