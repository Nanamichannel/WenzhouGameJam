extends Control
## Live campaign scroll. The same textured layers are used while moving and at rest.
const INITIAL_PICK_SCENE := "res://ui/screens/initial_pick/initial_pick.tscn"
const FONT = preload("res://ui/theme/fonts/STXINGKA.TTF")
const Face = preload("res://ui/card_face.gd")
const Info = preload("res://ui/card_info.gd")
const Art = preload("res://ui/art/game_art.gd")
const EnemyArt = preload("res://ui/actors/enemy_art.gd")
const Backdrop = preload("res://ui/map_backdrop.gd")
const Snapshot = preload("res://ui/effects/deployment_snapshot.gd")
const INK := Color("#663c21")
const MUTED := Color("#987653")
const DESIGN := Vector2(2048,1152)
const MAP_RECT := Rect2(162,373,374,224)
const ENTER_RECT := Rect2(171,732,362,97)
const PACT_ICONS := ["ic_sac","ic_bookx","ic_round","ic_shop","ic_atk","ic_spd","ic_loop","ic_life"]
const CENTERS := [Vector2(798,301),Vector2(1027,301),Vector2(1252,301),Vector2(1463,301),Vector2(1663,301),
	Vector2(1660,511),Vector2(1486,511),Vector2(1299,511),Vector2(1111,511),Vector2(890,511),Vector2(999,696),Vector2(1276,696)]
var _service
var _content
var _enter_button: Button
var _message: Label
var _nodes_box: Control
var _canvas: Control
var _detail_clip: Control
var _detail_surface: Control
var _drawing_detail:=false
var _map_window: TextureRect
var _enemy_scroll: ScrollContainer
var _enemy_rows: VBoxContainer
var _entering := false
var _selected_node := 0
var _tab := "map"
var _age := 0.0
var _fit_scale := 1.0
var _fit_origin := Vector2.ZERO
var _textures := {}
var _layout := {}
var _names := {}
var _icons: Array[Texture2D] = []
var _hits: Array[Dictionary] = []
var _deck_cards: Array = []
var _card_textures: Dictionary = {}
var _deck_window: Window
var _enemy_total := ""
var _collection_incoming:=false
var _collection_landed:=false
var _collection_slots:={}
var _collection_ids: Array=[]
var _deployment_snapshot: Texture2D
var _snapshot_renderer: Node
var _map_hit: Button
var _zoom_layer: Control
var _zoom_map: TextureRect
var _zoom_shade: ColorRect
var _zoom_tween: Tween
var _zoom_amount:=0.0
var _zoom_open:=false

func _init() -> void:
	set_meta("responsive_ui_scaled",true)

func _ready() -> void:
	var app := get_node_or_null("/root/App")
	if app!=null:_service=app.current_run
	if _service==null:
		get_tree().call_deferred("change_scene_to_file",INITIAL_PICK_SCENE)
		return
	_content=_service.content_db
	_names=JSON.parse_string(FileAccess.get_file_as_string("res://content/campaigns/display_names.json"))
	_layout=JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/campaign/layout.json"))
	for key in _layout:_textures[key]=load("res://ui/art/campaign/%s.png"%key)
	_textures["items"] = preload("res://ui/art/campaign/items_empty.png")
	for icon in PACT_ICONS:_icons.append(load("res://Cailiao/UI/数字与符号/%s.png"%icon))
	_selected_node=clampi(_service.state.node_index,0,maxi(0,_service.state.run_nodes.size()-1))
	_build_ui()
	_refresh()
	resized.connect(_fit)
	_fit()
	_prepare_deployment_snapshot()

func _native(control: Control) -> void:
	control.set_meta("responsive_ui_scaled",true)
	control.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _build_ui() -> void:
	_canvas=Control.new();_native(_canvas);add_child(_canvas)
	_canvas.size=DESIGN
	_nodes_box=Control.new();_native(_nodes_box);_canvas.add_child(_nodes_box)
	_detail_clip=Control.new();_native(_detail_clip);_detail_clip.clip_contents=true
	_canvas.add_child(_detail_clip)
	_detail_surface=Control.new();_native(_detail_surface);_detail_surface.size=DESIGN
	_detail_clip.add_child(_detail_surface)
	_detail_surface.draw.connect(_draw_detail)
	_map_window=TextureRect.new();_native(_map_window)
	_map_window.texture=preload("res://Cailiao/UI/游戏内/地图浅.png")
	_map_window.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	_map_window.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# The campaign preview always uses the authored light image. Battle palette
	# and the user's saved settings remain independent.
	_detail_surface.add_child(_map_window)
	_map_window.position=MAP_RECT.position;_map_window.size=MAP_RECT.size
	_map_hit=_hit(MAP_RECT,_open_map_zoom,"点击放大地图",0,.001,"fixed",0,_detail_surface)
	_enter_button=_hit(ENTER_RECT,_on_enter,"进入当前节点",0,.001,"fixed",0,_detail_surface)
	_hit(Rect2(162,305,180,51),func():_set_tab("map"),"地图",0,.001,"fixed",0,_detail_surface)
	_hit(Rect2(350,305,185,51),func():_set_tab("enemies"),"敌人",0,.001,"fixed",0,_detail_surface)
	_hit(Rect2(1865,16,166,65),_on_menu,"返回菜单",.35,.4,"right")
	_hit(Rect2(525,828,1015,305),_show_deck,"查看全部牌组",.85,.48,"bottom")
	_hit(Rect2(91,936,321,143),_on_new_run,"重开本局",.88,.48,"left")
	for i in _service.state.run_nodes.size():
		var index: int=i
		var start: float=.68+i*.025
		_hit(Rect2(_center(i)-Vector2(76,72),Vector2(152,144)),func():_select_node(index),node_title(i),start,.3,"stamp",i,_nodes_box)
	_enemy_scroll=ScrollContainer.new();_native(_enemy_scroll)
	_enemy_scroll.mouse_filter=Control.MOUSE_FILTER_STOP
	_enemy_scroll.position=Vector2(163,375);_enemy_scroll.size=Vector2(374,437)
	_enemy_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	_detail_surface.add_child(_enemy_scroll)
	_enemy_rows=VBoxContainer.new();_native(_enemy_rows)
	_enemy_rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_enemy_rows.add_theme_constant_override("separation",16)
	_enemy_scroll.add_child(_enemy_rows)
	_message=Label.new();_native(_message);_canvas.add_child(_message)
	_message.position=Vector2(640,787);_message.size=Vector2(1080,40)
	_message.add_theme_font_override("font",FONT);_message.add_theme_font_size_override("font_size",28)
	_message.add_theme_color_override("font_color",INK)
	_build_map_zoom()

func _build_map_zoom() -> void:
	_zoom_layer=Control.new();_native(_zoom_layer);_canvas.add_child(_zoom_layer)
	_zoom_layer.size=DESIGN;_zoom_layer.mouse_filter=Control.MOUSE_FILTER_STOP
	_zoom_shade=ColorRect.new();_native(_zoom_shade);_zoom_layer.add_child(_zoom_shade)
	_zoom_shade.size=DESIGN;_zoom_shade.color=Color(0.10,0.07,0.04,.78)
	_zoom_map=TextureRect.new();_native(_zoom_map);_zoom_layer.add_child(_zoom_map)
	_zoom_map.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	_zoom_map.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_zoom_map.position=Vector2(224,126);_zoom_map.size=Vector2(1600,900)
	_set_map_zoom(0.0)
	_zoom_layer.hide()

func _prepare_deployment_snapshot() -> void:
	_snapshot_renderer=Snapshot.new();add_child(_snapshot_renderer)
	_deployment_snapshot=await _snapshot_renderer.capture(_service)
	_map_window.texture=_deployment_snapshot
	_zoom_map.texture=_deployment_snapshot
	_map_hit.accessibility_description="查看当前部署，右键收起"

func _open_map_zoom() -> void:
	if _entering or _zoom_layer.visible or _tab!="map" or _is_event() or _deployment_snapshot==null:return
	_zoom_open=true
	_zoom_layer.show()
	_tween_map_zoom(1.0)

func _close_map_zoom() -> void:
	if not _zoom_layer.visible:return
	_zoom_open=false
	_tween_map_zoom(0.0)

func _tween_map_zoom(destination: float) -> void:
	if _zoom_tween!=null and _zoom_tween.is_valid():_zoom_tween.kill()
	_zoom_tween=create_tween()
	_zoom_tween.tween_method(_set_map_zoom,_zoom_amount,destination,.32 if destination>0 else .24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if destination==0:
		_zoom_tween.tween_callback(func():_zoom_layer.hide();_update_positions())

func _set_map_zoom(amount: float) -> void:
	_zoom_amount=amount
	# The preview stays at its final rectangle; only opacity changes.
	_zoom_layer.modulate.a=amount

func _input(event: InputEvent) -> void:
	if _zoom_layer==null or not _zoom_layer.visible:return
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		_close_map_zoom()
	if event is InputEventMouseButton or event is InputEventKey:
		get_viewport().set_input_as_handled()

func _hit(rect: Rect2,callback: Callable,title: String,start: float,duration: float,kind: String,index: int=0,parent: Control=null) -> Button:
	var button:=Button.new();_native(button)
	button.mouse_filter=Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	button.accessibility_name=title
	for state in ["normal","hover","pressed","disabled","focus"]:button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	button.pressed.connect(callback)
	(parent if parent!=null else _canvas).add_child(button)
	_hits.append({"button":button,"rect":rect,"start":start,"duration":duration,"kind":kind,"index":index})
	return button

func _fit() -> void:
	_fit_scale=minf(size.x/DESIGN.x,size.y/DESIGN.y)
	_fit_origin=(size-DESIGN*_fit_scale)*.5
	_canvas.position=_fit_origin;_canvas.scale=Vector2.ONE*_fit_scale
	_update_positions();queue_redraw()

func _process(delta: float) -> void:
	if _service==null:return
	_age=minf(_age+delta,1.95)
	_update_positions()
	if _age<1.95:queue_redraw()

func _pose(rect: Rect2,start: float,duration: float,kind: String,index: int=0) -> Dictionary:
	var p:=clampf((_age-start)/duration,0,1)
	var r:=pow(1-p,3)
	var offset:=Vector2.ZERO
	var angle:=0.0
	var zoom:=1.0
	match kind:
		"left":offset=Vector2(-75,12)*r;angle=-3*r
		"right":offset=Vector2(90,10)*r;angle=2*r
		"top":offset.y=-110*r;angle=sin(p*6)*2*r
		"bottom":offset.y=112*r;angle=-2*r
		"stamp":offset.y=-35*r;zoom=1+.12*r;angle=(4 if index%2 else -4)*r
		"card":offset=Vector2(-28*r,100*r-28*sin(p*PI));angle=(index-2)*6*r
	var center:=rect.get_center()
	var transform:=Transform2D(deg_to_rad(angle),Vector2.ONE*zoom,0,center+offset)*Transform2D(0,-center)
	return {"transform":transform,"alpha":minf(1,p*5)}

func _update_positions() -> void:
	var bounds:=scroll_visible_rect()
	_detail_clip.position=bounds.position;_detail_clip.size=bounds.size
	_detail_surface.position=-bounds.position
	for item in _hits:
		var button: Button=item.button
		var p:=_pose(item.rect,item.start,item.duration,item.kind,item.index)
		button.position=p.transform*item.rect.position
		button.size=item.rect.size
		button.rotation=p.transform.get_rotation();button.scale=p.transform.get_scale()
		button.mouse_filter=Control.MOUSE_FILTER_IGNORE if p.alpha<.8 or _entering else Control.MOUSE_FILTER_STOP
	_map_window.position=MAP_RECT.position
	_map_window.rotation=0
	_map_window.modulate.a=1
	_map_window.visible=_tab=="map" and not _is_event()
	_map_hit.visible=_tab=="map" and not _is_event()
	_enemy_scroll.visible=_tab=="enemies"
	_enemy_scroll.modulate.a=1
	_message.modulate.a=clampf((_age-1.0)/.3,0,1)
	_detail_surface.queue_redraw()

func scroll_visible_rect() -> Rect2:
	var open:=1-pow(1-clampf((_age-.03)/.72,0,1),3)
	return Rect2(1024-953*open,105,1888*open,831)

func _begin(rect: Rect2,start: float=0,duration: float=.001,kind: String="",index: int=0) -> float:
	var pose:=_pose(rect,start,duration,kind,index)
	var fitted:=Transform2D(Vector2(_fit_scale,0),Vector2(0,_fit_scale),_fit_origin)
	if _drawing_detail:_detail_surface.draw_set_transform_matrix(pose.transform)
	else:draw_set_transform_matrix(fitted*pose.transform)
	return pose.alpha

func _plate(key: String,alpha: float=1.0,rect: Rect2=Rect2()) -> void:
	if rect==Rect2():rect=_rect(key)
	if alpha>0:
		if _drawing_detail:_detail_surface.draw_texture_rect(_textures[key],rect,false,Color(1,1,1,alpha))
		else:draw_texture_rect(_textures[key],rect,false,Color(1,1,1,alpha))

func _rect(key: String) -> Rect2:
	var a: Array=_layout[key]
	return Rect2(a[0],a[1],a[2],a[3])

func _text(value: String,rect: Rect2,font_size: int=36,alpha: float=1.0,centered: bool=true,color: Color=INK) -> void:
	if value.contains("\n"):
		var lines:=value.split("\n")
		for index in lines.size():
			_text(lines[index],Rect2(rect.position+Vector2(0,rect.size.y/lines.size()*index),Vector2(rect.size.x,rect.size.y/lines.size())),font_size,alpha,centered,color)
		return
	color.a*=alpha
	var fs:=mini(font_size,maxi(16,int(rect.size.x/maxf(1,value.length())*1.5)))
	while fs>16 and FONT.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>rect.size.x:fs-=1
	var baseline:=rect.position+Vector2(0,(rect.size.y-FONT.get_height(fs))*.5+FONT.get_ascent(fs))
	if _drawing_detail:_detail_surface.draw_string(FONT,baseline,value,HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,fs,color)
	else:draw_string(FONT,baseline,value,HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,fs,color)

func _draw() -> void:
	if _textures.is_empty() or _service==null:return
	_begin(Rect2());_plate("table")
	var open:=1-pow(1-clampf((_age-.03)/.72,0,1),3)
	var left:=1024-953*open
	var right:=1024+935*open
	var sheet:=_rect("sheet")
	var visible_rect:=sheet.intersection(Rect2(left,105,right-left,831))
	if visible_rect.has_area():
		var tex: Texture2D=_textures.sheet
		var ratio:=tex.get_size()/sheet.size
		draw_texture_rect_region(tex,visible_rect,Rect2((visible_rect.position-sheet.position)*ratio,visible_rect.size*ratio))
	_plate("rollLeft",1,Rect2(_rect("rollLeft").position+Vector2(left-72,0),_rect("rollLeft").size))
	_plate("rollRight",1,Rect2(_rect("rollRight").position+Vector2(right-1972,0),_rect("rollRight").size))
	var alpha:=_begin(Rect2(22,2,357,88),.16,.42,"left")
	_plate("title",alpha)
	alpha=_begin(Rect2(1860,13,176,60),.35,.4,"right")
	_plate("back",alpha)
	_draw_pacts()
	_draw_route()
	_draw_deck()
	alpha=_begin(_rect("base"),.88,.48,"left");_plate("base",alpha)
	_text("%d/%d"%[_service.state.base_hp,_service.state.base_max_hp],Rect2(276,954,104,48),36,alpha)
	_text("%d/%d"%[mini(_service.state.node_index+1,_service.state.run_nodes.size()),_service.state.run_nodes.size()],Rect2(268,1018,116,48),36,alpha)
	alpha=_begin(_rect("coin"),1.02,.44,"right");_plate("coin",alpha)
	_text(str(_service.state.gold),Rect2(1701,856,70,53),38,alpha)
	_draw_items()

func _draw_items() -> void:
	var alpha:=_begin(_rect("items"),1.1,.48,"right")
	_plate("items",alpha)
	var entries:=_item_entries()
	var rows:=ceili(entries.size()/2.0)
	var line_height:=minf(38.0,112.0/maxi(1,rows))
	var top:=973.0+(112.0-rows*line_height)*.5
	for index in entries.size():
		var entry: Dictionary=entries[index]
		var rect:=Rect2(1583+(index%2)*130,top+floori(index/2.0)*line_height,126,line_height)
		_text("%s ×%d"%[entry.name,entry.count],rect,22,alpha)

func _draw_pacts() -> void:
	var alpha:=_begin(_rect("pacts"),.38,.62,"top");_plate("pacts",alpha)
	for i in 8:
		var x: float=[590,739,887,1044,1184,1333,1468,1601][i]-23
		draw_texture_rect(_icons[i],Rect2(x,34,46,43),false,Color(1,1,1,alpha))
		_text(str(_service.state.pacts.get("A%02d"%(i+1),0)),Rect2(x+22,77,58,33),30,alpha)

func _center(index: int) -> Vector2:
	if index<CENTERS.size():return CENTERS[index]
	return Vector2(1460+(index-12)*170,696)

func _draw_route() -> void:
	var reveal:=clampf((_age-.62)/.64,0,1)
	_begin(Rect2());_plate("route",reveal)
	for i in _service.state.run_nodes.size():
		var c:=_center(i)
		var selected: bool=i==_selected_node
		var key:="node4" if selected else "node2"
		var art_center:=Vector2(1463,301) if selected else Vector2(1024,307)
		var base:=_rect(key)
		var rect:=Rect2(base.position+c-art_center,base.size)
		var alpha:=_begin(Rect2(c-Vector2(76,72),Vector2(152,144)),.68+i*.025,.3,"stamp",i)
		_plate(key,alpha,rect)
		var tint:=INK if i<=_service.state.node_index else MUTED
		_text("%02d"%(i+1),Rect2(c-Vector2(53,36),Vector2(106,48)),41,alpha,true,tint)
		var kind:=str(_service.state.run_nodes[i].get("kind","battle"))
		var icon:="eventIcon" if kind=="event" else ("bossIcon" if kind=="boss" else "battleIcon")
		var icon_size:=_rect(icon).size
		_plate(icon,alpha,Rect2(c+Vector2(-icon_size.x*.5,13),icon_size))
		if i<_service.state.node_index:_plate("check",alpha,Rect2(c+Vector2(-25,64),Vector2(49,35)))

func _draw_detail() -> void:
	_drawing_detail=true
	var alpha:=_begin(_rect("panel"));_plate("panel",alpha)
	alpha=_begin(Rect2(191,193,326,82))
	_text(node_title(_selected_node),Rect2(164,194,381,82),48,alpha)
	alpha=_begin(Rect2(160,300,383,56))
	_plate("tabs",alpha)
	if _tab=="enemies":
		_detail_surface.draw_style_box(_tab_style(false),Rect2(163,307,181,40))
		_text("地图",Rect2(163,307,181,40),36,alpha)
		_detail_surface.draw_style_box(_tab_style(true),Rect2(350,307,182,40))
		_text("敌人",Rect2(350,307,182,40),36,alpha)
	if _tab=="enemies":
		_drawing_detail=false
		return
	alpha=_begin(Rect2(157,364,385,246))
	if _is_event():
		var event: Dictionary=_content.events.get(StringName(str(_selected_data().get("eventId",""))),{})
		_text("奇遇",Rect2(170,395,365,60),48,alpha)
		_text(str(event.get("cost","")),Rect2(170,485,365,65),29,alpha)
		_text(str(event.get("gain","")),Rect2(170,562,365,80),29,alpha)
	else:
		# A paper edge remains behind the actual preview TextureRect.
		_plate("mapFrame",alpha)
		_text(_enemy_total,Rect2(171,625,360,71),28,alpha)
	alpha=_begin(ENTER_RECT);_plate("enter",alpha)
	var label:="进入事件" if _is_event() else "进入战斗"
	if _service.state.pending_reward:label="领取奖励"
	if str(_service.state.result)!="" or _service.current_node().is_empty():label="查看结算"
	if _selected_node!=_service.state.node_index and str(_service.state.result)=="" and not _service.current_node().is_empty():label="已完成" if _selected_node<_service.state.node_index else "未解锁"
	_text(label,ENTER_RECT,43,alpha,true,MUTED if _enter_button.disabled else INK)
	_drawing_detail=false

func _draw_deck() -> void:
	var collected:=_collection_incoming or _collection_landed
	var alpha:=_begin(_rect("deck"),.08 if collected else .85,.34 if collected else .48,"bottom");_plate("deck",alpha)
	if _deck_cards.is_empty():_text("牌组为空",Rect2(690,935,650,65),44,alpha)
	for i in mini(5,_deck_cards.size()):
		if _collection_incoming and _collection_slots.has(i) and not _collection_landed:continue
		var card=_deck_cards[i]
		var rect:=deck_card_rect(i)
		alpha=_begin(rect,0 if collected else .98+i*.065,.001 if collected else .48,"" if collected else "card",i)
		draw_texture_rect(_card_textures[card.id],rect,false,Color(1,1,1,alpha))

func deck_card_rect(index: int) -> Rect2:
	# Fit actual card art uniformly inside the original tray; never stretch it
	# to match the narrow illustrated placeholder cards in the concept image.
	var texture: Texture2D=_card_textures[_deck_cards[index].id]
	var extent:=texture.get_size()
	var factor:=minf(190.0/extent.x,250.0/extent.y)
	var fitted:=extent*factor
	return Rect2(Vector2(711+170*index,979)-fitted*.5,fitted)

func _tab_style(selected: bool) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=Color("#edc16b") if selected else Color("#f2ddb4")
	style.border_color=Color("#a47541");style.set_border_width_all(2);style.set_corner_radius_all(4)
	return style

func _selected_data() -> Dictionary:
	if _selected_node>=_service.state.run_nodes.size():return {}
	return _service.state.run_nodes[_selected_node]

func _is_event() -> bool:
	return str(_selected_data().get("kind",""))=="event"

func node_title(index: int) -> String:
	if index<0 or index>=_service.state.run_nodes.size():return "本局结算"
	var node: Dictionary=_service.state.run_nodes[index]
	var title: String
	if str(node.get("kind",""))=="event":title=str(_names.events.get(str(node.get("eventId","")),"旅途奇遇"))
	else:title=str(_names.battles.get(str(int(node.get("battle",1))),"守城迎敌"))
	return "%d:%s"%[index+1,title]

func _select_node(index: int) -> void:
	if _entering or _zoom_layer.visible:return
	_selected_node=index
	_refresh()

func _set_tab(tab: String) -> void:
	if _entering or _zoom_layer.visible:return
	_tab=tab
	_refresh()

func _refresh() -> void:
	_deck_cards.clear()
	for uid in _service.state.cards:
		var card=_service.state.cards[uid]
		if card.kind==&"character" and (uid in _service.state.deck or uid in _service.state.hand or uid in _service.state.field.values()):
			var definition=_service.def_of(card)
			_deck_cards.append(definition)
			_card_textures[definition.id]=Face._art_for(definition.id,definition.quality_id)
	var unique: Array=[]
	var copies: Array=[]
	for definition in _deck_cards:
		if not unique.any(func(other):return other.id==definition.id):unique.append(definition)
		else:copies.append(definition)
	_deck_cards=unique+copies
	# Incoming kinds must have a real, matching visible slot to land on.
	for i in _collection_ids.size():
		for j in range(i,_deck_cards.size()):
			if _deck_cards[j].id==_collection_ids[i]:
				var card=_deck_cards.pop_at(j);_deck_cards.insert(i,card);break
	_enter_button.visible=_tab=="map"
	_enter_button.disabled=_selected_node!=_service.state.node_index and str(_service.state.result)=="" and not _service.current_node().is_empty()
	_message.text=""
	_fill_enemy_data()
	_update_positions();queue_redraw()

func _enemy_counts() -> Dictionary:
	var result:={}
	if _is_event():return result
	for spawn in _service.spawn_rows_for_battle(int(_selected_data().get("battle",1))):
		var id:=str(spawn.get("enemyId",""))
		if not result.has(id):result[id]={"count":0,"elite":0}
		result[id].count+=int(spawn.get("count",0))
		result[id].elite+=spawn.get("mutationSlots",[]).size()
	return result

func _fill_enemy_data() -> void:
	for child in _enemy_rows.get_children():_enemy_rows.remove_child(child);child.queue_free()
	_enemy_scroll.scroll_vertical=0
	var counts:=_enemy_counts()
	var hp_multiplier:=1.0
	var atk_multiplier:=1.0
	for row in _content.progression:
		if int(row.get("battle",0))==int(_selected_data().get("battle",1)):
			hp_multiplier=float(row.get("enemyHpMultiplier",1.0))
			atk_multiplier=float(row.get("enemyAtkMultiplier",1.0))
			break
	var summary:=PackedStringArray()
	if _is_event():_enemy_label("此节点为事件，无敌军。",32)
	for id in counts:
		var enemy=_content.enemies.get(StringName(id),null)
		var boss: Dictionary=_content.bosses.get(StringName(id),{})
		var title:=str(enemy.name) if enemy!=null else str(boss.get("name","首领"))
		var n: int=counts[id].count
		var elite: int=counts[id].elite
		summary.append("%s×%d"%[title,n])
		_enemy_label("%s ×%d%s"%[title,n,"（变异%d）"%elite if elite>0 else ""],34)
		var hp: float=enemy.hp_base if enemy!=null else float(boss.get("hp",0))
		var atk: float=enemy.atk_base if enemy!=null else float(boss.get("atk",0))
		var interval: float=enemy.interval_base if enemy!=null else float(boss.get("interval",0))
		var speed: float=enemy.speed if enemy!=null else float(boss.get("speed",0))
		_enemy_label("生命 %s   攻击 %s\n间隔 %s秒   移速 %s"%[_number(hp*hp_multiplier),_number(atk*atk_multiplier),_number(interval),_number(speed)],28)
		if enemy!=null:
			_enemy_label("射程 %s %s"%[enemy.range_type,enemy.range_param],27)
			if elite>0:
				_enemy_label("变异：生命%s  攻击%s\n攻击间隔%s秒"%[_number((hp+enemy.hp_add)*hp_multiplier),_number((atk+enemy.atk_add)*atk_multiplier),_number(interval+enemy.interval_add)],26)
				if not enemy.skill1.is_empty():_enemy_label(enemy.skill1+" "+enemy.skill1_param,26)
				if not enemy.skill2.is_empty():_enemy_label(enemy.skill2+" "+enemy.skill2_param,26)
		else:
			for skill in boss.get("skills",[]):_enemy_label(str(skill.get("name",skill.get("kind","首领技能"))),26)
	_enemy_total=""
	for i in summary.size():
		if i>0:_enemy_total+="\n" if i%2==0 else "  "
		_enemy_total+=summary[i]

func _enemy_label(value: String,font_size: int) -> void:
	var label:=Label.new();_native(label)
	label.text=value;label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	label.add_theme_font_override("font",FONT);label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",INK);_enemy_rows.add_child(label)

func _number(value: float) -> String:
	return str(int(value)) if is_equal_approx(value,roundf(value)) else str(snappedf(value,.01))

func _item_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary]=[]
	var counts:={}
	var seen:={}
	for uid in _service.state.hand+_service.state.deck:
		if seen.has(uid):continue
		seen[uid]=true
		var card=_service.card(uid)
		if card==null or card.kind!=&"item" or not _content.items.has(card.def_id):continue
		if not counts.has(card.def_id):
			counts[card.def_id]=entries.size()
			entries.append({"id":card.def_id,"name":_service.name_of(card),"count":0})
		entries[counts[card.def_id]].count+=1
	return entries

func map_window_rect() -> Rect2:
	return _map_window.get_global_rect()

func _show_deck() -> void:
	if _entering or is_instance_valid(_deck_window):return
	var dialog:=AcceptDialog.new();_deck_window=dialog
	dialog.title="牌组";dialog.min_size=Vector2i(860,650)
	dialog.theme=Theme.new();dialog.theme.default_font=FONT
	dialog.theme.default_font_size=28
	var scroll:=ScrollContainer.new();_native(scroll);dialog.add_child(scroll)
	scroll.custom_minimum_size=Vector2(820,560)
	var grid:=GridContainer.new();_native(grid);grid.columns=5
	grid.add_theme_constant_override("h_separation",12);grid.add_theme_constant_override("v_separation",12)
	scroll.add_child(grid)
	for uid in _service.state.cards:
		if not (uid in _service.state.deck or uid in _service.state.hand or uid in _service.state.field.values()):continue
		var card=_service.card(uid)
		var definition=_service.def_of(card)
		if definition==null:continue
		if card.kind!=&"character":
			var label:=Label.new();_native(label);label.text=_service.name_of(card)
			label.add_theme_font_override("font",FONT);label.add_theme_font_size_override("font_size",26)
			grid.add_child(label)
			continue
		var button:=Face.make_button(definition.id,definition.quality_id,Vector2(144,182))
		grid.add_child(button);Info.attach_hover(button,definition,_content)
	add_child(dialog);dialog.confirmed.connect(dialog.queue_free);dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func _on_enter() -> void:
	if _entering or _zoom_layer.visible or _service==null or _service.has_pending_choice() or _tab!="map":return
	if str(_service.state.result)!="" or _service.current_node().is_empty():get_tree().change_scene_to_file("res://ui/screens/summary/run_summary.tscn");return
	if _selected_node!=_service.state.node_index:return
	if _service.state.pending_reward:get_tree().change_scene_to_file("res://ui/screens/reward/reward_screen.tscn");return
	var node: Dictionary=_service.current_node()
	if node.is_empty():return
	if str(node.get("kind",""))=="event":get_tree().change_scene_to_file("res://ui/screens/events/event_screen.tscn")
	else:
		_entering=true
		get_node("/root/App").enter_battle_map(self)
		if _entering:_enter_button.disabled=true

func _on_new_run() -> void:
	var confirm:=ConfirmationDialog.new();confirm.dialog_text="重新选择初始卡组，开始新的一局？";confirm.title="重开本局"
	confirm.theme=Theme.new();confirm.theme.default_font=FONT;confirm.theme.default_font_size=28
	add_child(confirm);confirm.confirmed.connect(func():get_node("/root/App").open_initial_pick(_content.campaign_path));confirm.canceled.connect(confirm.queue_free)
	confirm.popup_centered()

func _on_menu() -> void:
	if not _entering:get_tree().change_scene_to_file("res://app/main.tscn")
