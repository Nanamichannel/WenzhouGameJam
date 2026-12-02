extends CanvasLayer

signal finished(success: bool)

const Motion = preload("res://ui/effects/map_entry_motion.gd")
const SCROLL = preload("res://ui/effects/map_entry_window.gdshader")
const DESTINATION := "res://ui/screens/preparation/preparation_sandbox.tscn"
const LOAD_HOLD := 0.10
var age := 0.0
var blocks_choices := true
var _app: Node
var _source: Control
var _target: Control
var _cover: ColorRect
var _blocker: Control
var _material: ShaderMaterial
var _hidden: Array[CanvasItem] = []
var _original_alpha := {}
var _hand_dock: Control
var _loading := false
var _switched := false
var _hud_started := false
var _hand_started := false
var _released_choices := false
var _complete := false
var _load_elapsed := 0.0

func _ready() -> void:
	layer=120
	_blocker=Control.new()
	_blocker.set_meta("responsive_ui_scaled",true)
	_blocker.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(_blocker)
	_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover=ColorRect.new()
	_cover.set_meta("responsive_ui_scaled",true)
	_cover.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_material=ShaderMaterial.new()
	_material.shader=SCROLL
	_cover.material=_material
	_blocker.add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.hide()
	set_process(false)

func start(app: Node, source: Control, path: String = DESTINATION) -> void:
	_app=app
	_source=source
	var image: Image
	if DisplayServer.get_name()=="headless":
		image=Image.create(2,2,false,Image.FORMAT_RGBA8)
		image.fill(Color("#0e1014"))
	else:
		image=get_viewport().get_texture().get_image()
	_material.set_shader_parameter("previous_page",ImageTexture.create_from_image(image))
	var window_rect: Rect2=source.map_window_rect() if source.has_method("map_window_rect") else source._enter_button.get_global_rect()
	var viewport_extent:=get_viewport().get_visible_rect().size
	_material.set_shader_parameter("window_origin",Vector4(window_rect.position.x/viewport_extent.x,window_rect.position.y/viewport_extent.y,window_rect.size.x/viewport_extent.x,window_rect.size.y/viewport_extent.y))
	var rect: Rect2=source._enter_button.get_global_rect()
	var extent:=get_viewport().get_visible_rect().size
	_material.set_shader_parameter("button_rect",Vector4(rect.position.x/extent.x,rect.position.y/extent.y,rect.size.x/extent.x,rect.size.y/extent.y))
	_cover.show()
	if not path.get_extension() in ["tscn","scn"] or not ResourceLoader.exists(path,"PackedScene"):
		_fail("地图场景无效")
		return
	var error:=ResourceLoader.load_threaded_request(path,"PackedScene")
	if error!=OK:
		_fail("地图加载失败")
		return
	set_meta("destination",path)
	_loading=true
	_update_cover()
	set_process(true)

func accept_preparation(scene: Control) -> bool:
	if not _switched or _complete: return false
	_target=scene
	_material.set_shader_parameter("scene_ready",true)
	_hand_dock=scene.hand_bar.get_parent()
	for child in scene.get_children():
		if child is CanvasItem and child.visible and child!=scene._map_backdrop and child!=scene.board:
			_hidden.append(child)
			child.hide()
	scene.hand_bar.set_process(false)
	return true

func _input(event: InputEvent) -> void:
	if _complete: return
	if event is InputEventKey or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _complete: return
	if not _switched and (not is_instance_valid(_source) or get_tree().current_scene!=_source):
		_finish(false)
		return
	_load_elapsed+=delta
	if _loading:
		var path: String=get_meta("destination")
		var status:=ResourceLoader.load_threaded_get_status(path)
		if status in [ResourceLoader.THREAD_LOAD_FAILED,ResourceLoader.THREAD_LOAD_INVALID_RESOURCE]:
			_fail("地图加载失败")
			return
		if status==ResourceLoader.THREAD_LOAD_LOADED and age>=0.08:
			var packed=ResourceLoader.load_threaded_get(path)
			_loading=false
			if not packed is PackedScene:
				_fail("地图场景无效")
				return
			_switched=true
			if get_tree().change_scene_to_packed(packed)!=OK:
				_switched=false
				_fail("无法进入地图")
				return
	if not is_instance_valid(_target):
		if _switched and get_tree().current_scene!=null and get_tree().current_scene!=_source:
			_finish(false)
			return
		age=minf(age+delta,LOAD_HOLD)
		if _load_elapsed>30.0:_fail("地图加载超时")
		_update_cover()
		return
	if get_tree().current_scene!=_target:
		_finish(false)
		return
	age+=delta
	if age>=float(Motion.HUD_START[0]) and not _hud_started:
		_hud_started=true
		for control in _hidden:
			if not is_instance_valid(control) or control==_hand_dock:continue
			control.show()
			if control!=_target._map_hud:
				_original_alpha[control]=control.modulate.a
				control.modulate.a=0.0
		_target._map_hud.play_entrance()
	if age>=0.88 and not _released_choices:
		_released_choices=true
		blocks_choices=false
		_cover.hide()
		_app._sync_choice()
	if age>=float(Motion.HAND_START[0]) and not _hand_started and not _target.service.has_pending_choice():
		_hand_started=true
		_target._map_entry_waiting=false
		_hand_dock.show()
		_target._play_initial_hand_entrance()
	_update_cover()
	if _hand_started and not _target.hand_bar.is_entering() and age>=float(Motion.DURATIONS[0]):
		_finish(true)

func _update_cover() -> void:
	for control in _original_alpha:
		if is_instance_valid(control):control.modulate.a=float(_original_alpha[control])*smoothstep(0.85,1.25,age-float(Motion.HUD_START[0]))
	_material.set_shader_parameter("age",age)

func _fail(message: String) -> void:
	if is_instance_valid(_source):
		_source._entering=false
		_source._enter_button.disabled=false
		_source._message.text=message
	_finish(false)

func _finish(success: bool) -> void:
	if _complete:return
	_complete=true
	blocks_choices=false
	if is_instance_valid(_target):
		_target._map_entry_waiting=false
		_target._map_entry_active=false
		for control in _original_alpha:
			if is_instance_valid(control):control.modulate.a=_original_alpha[control]
	finished.emit(success)
	queue_free()
