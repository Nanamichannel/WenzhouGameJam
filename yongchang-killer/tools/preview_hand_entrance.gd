extends Control

const Hand = preload("res://ui/screens/preparation/preparation_hand.gd")
const Motion = preload("res://ui/effects/hand_entrance_motion.gd")
const ROW_IDS := [&"B02", &"B03", &"B04", &"B05", &"B06", &"B07"]
const OUTPUT := "res://build/hand_entrance_review/"
var _hands: Array[Control] = []
var _canvas: Control


func _ready() -> void:
	set_meta("responsive_ui_scaled", true)
	_canvas = Control.new()
	_canvas.set_meta("responsive_ui_scaled", true)
	_canvas.size = Vector2(1920, 1080)
	add_child(_canvas)
	resized.connect(_fit)
	_fit()
	var background := ColorRect.new()
	background.set_meta("responsive_ui_scaled", true)
	background.color = Color("#151920")
	background.size = Vector2(1920, 1080)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(background)
	var db = get_node("/root/App").draft_content()
	var rows: Array = []
	for index in ROW_IDS.size():
		var definition = db.cards[ROW_IDS[index]]
		rows.append({"uid": index + 1, "def_id": definition.id, "quality": definition.quality_id,
			"name": definition.name, "status": "一星", "details": ""})
	_label("手牌从左侧逐张飞入 · 三种版本", Vector2(100, 15), Vector2(1720, 65), 34)
	for style in 3:
		var x := 20.0 + style * 635.0
		_label("%s · %s" % [char(65 + style), Motion.NAMES[style]], Vector2(x, 115), Vector2(610, 50), 29)
		var container := SubViewportContainer.new()
		container.set_meta("responsive_ui_scaled", true)
		container.position = Vector2(x, 205)
		container.scale = Vector2.ONE * (610.0 / 1920.0)
		container.size = Vector2(1920, 1080)
		_canvas.add_child(container)
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1920, 1080)
		viewport.transparent_bg = true
		viewport.disable_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		container.add_child(viewport)
		var dock := Control.new()
		dock.set_meta("responsive_ui_scaled", true)
		dock.position = Vector2(960, 1080)
		viewport.add_child(dock)
		var hand := Hand.new()
		hand.set_meta("responsive_ui_scaled", true)
		dock.add_child(hand)
		hand.sync_rows(rows, 0)
		hand.set_process(false)
		_hands.append(hand)
		var button := Button.new()
		button.set_meta("responsive_ui_scaled", true)
		button.text = "播放 " + char(65 + style)
		button.position = Vector2(x + 180, 625)
		button.size = Vector2(240, 60)
		button.pressed.connect(_play.bind(style))
		_canvas.add_child(button)
	var all := Button.new()
	all.set_meta("responsive_ui_scaled", true)
	all.text = "同步重播 · 空格"
	all.position = Vector2(790, 760)
	all.size = Vector2(340, 65)
	all.pressed.connect(_play_all)
	_canvas.add_child(all)
	if "--capture-hand-entrance" in OS.get_cmdline_user_args():
		_capture.call_deferred()


func _fit() -> void:
	_canvas.scale = Vector2.ONE * minf(size.x / 1920.0, size.y / 1080.0)


func _label(text: String, at: Vector2, extent: Vector2, font_size: int) -> void:
	var label := Label.new()
	label.set_meta("responsive_ui_scaled", true)
	label.text = text
	label.position = at
	label.size = extent
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	_canvas.add_child(label)


func _play(style: int) -> void:
	_hands[style].play_left_entrance(style)


func _play_all() -> void:
	for style in 3:
		_play(style)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_play_all()


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	FileAccess.open(OUTPUT + ".gdignore", FileAccess.WRITE).close()
	var samples: Array = []
	for style in 3:
		var hand = _hands[style]
		hand.play_left_entrance(style)
		hand.set_process(false)
		var frames: Array = []
		for frame in 148:
			hand._entrance_time = frame / 60.0
			if hand._entrance_style < 0:
				hand._entrance_style = style
			hand._update_left_entrance(0.0)
			var poses: Array = []
			for uid in hand._order:
				var button: Button = hand._cards[uid]
				var pivot := button.get_global_transform_with_canvas() * button.pivot_offset
				poses.append([snappedf(pivot.x, 0.001), snappedf(pivot.y, 0.001),
					snappedf(button.scale.x, 0.00001), snappedf(button.scale.y, 0.00001),
					snappedf(button.rotation, 0.00001), snappedf(button.modulate.a if button.visible else 0.0, 0.00001)])
			frames.append(poses)
		samples.append(frames)
	FileAccess.open(OUTPUT + "poses.json", FileAccess.WRITE).store_string(JSON.stringify(samples))
	FileAccess.open(OUTPUT + "metadata.json", FileAccess.WRITE).store_string(JSON.stringify({
		"names": Motion.NAMES, "cards": ROW_IDS, "size": [1920, 1080], "crop_top": 380,
		"durations": [Motion.duration(0, 6), Motion.duration(1, 6), Motion.duration(2, 6)]}))
	for time in [0.0, 0.25, 0.55, 0.95, 1.45, 1.75, 2.4]:
		for style in 3:
			var hand = _hands[style]
			hand._entrance_style = style
			hand._entrance_time = time
			hand._update_left_entrance(0.0)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		for style in 3:
			_hands[style].get_viewport().get_texture().get_image().save_png(OUTPUT + "%s_%03d.png" % [char(65 + style), roundi(time * 100)])
	print("Hand entrance alternatives captured: ", ProjectSettings.globalize_path(OUTPUT))
	get_tree().quit()
