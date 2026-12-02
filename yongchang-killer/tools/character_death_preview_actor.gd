extends Node2D

const Art = preload("res://ui/actors/character_art.gd")
const Death = preload("res://ui/actors/character_death_motion.gd")
const InkDissolve = preload("res://ui/actors/character_ink_dissolve.gd")
var id := "B04"
var style := 0
var time := -0.3
var height := 114.0
var body: Texture2D
var gold: Texture2D
var shadow: Texture2D

func configure(card_id: String) -> void:
	id=card_id
	body=Art.character_layer(id,"body")
	gold=Art.texture(id,true) if Art.is_gold(id) else null
	shadow=Art.character_layer(id,"shadow")

func _draw() -> void:
	var pose := Death.sample(style,time)
	var s: Array = pose.shadow
	if shadow != null:
		var extent := shadow.get_size()*height/shadow.get_height()
		draw_set_transform(Vector2.ZERO,0,Vector2(s[0],s[1]))
		draw_texture_rect(shadow,Rect2(Vector2(-extent.x*0.5,-extent.y),extent),false,Color(1,1,1,s[2]))
		draw_set_transform(Vector2.ZERO)
	if gold != null:
		var delayed := Death.sample(style,time-Death.GOLD_DELAY)
		_render_layer(gold,delayed,Vector2(4,-4),0.80,0.97)
	_render_layer(body,pose,Vector2.ZERO,1.0,1.0)

func _render_layer(texture: Texture2D, pose: Dictionary, offset: Vector2, opacity: float, factor: float) -> void:
	if style==1:
		InkDissolve.draw_layer(self,texture,pose,offset,height*factor,Vector2.ONE,0.0,Color(1,1,1,opacity))
		return
	var p: Array = pose.body
	var h := height*factor
	var extent := texture.get_size()*h/texture.get_height()
	var tint := Color(1.0-float(p[6])*0.48,1.0-float(p[6])*0.49,1.0-float(p[6])*0.50,float(p[5])*opacity)
	var base := Vector2(p[0],p[1])*h+offset
	draw_set_transform(base,float(p[2]),Vector2(p[3],p[4]))
	if style==2:
		for index in Death.PIECES.size():
			_draw_piece(texture,Death.PIECES[index],pose.pieces[index],extent,base,p,opacity)
	else:
		draw_texture_rect(texture,Rect2(-Vector2(extent.x*0.5,extent.y),extent),false,tint)
	draw_set_transform(Vector2.ZERO)

func _draw_piece(texture: Texture2D, points: Array, fragment: Array, extent: Vector2, base: Vector2, parent: Array, opacity: float) -> void:
	if float(fragment[5])<0.001: return
	var uv := PackedVector2Array()
	var center := Death.polygon_center(points)*extent-Vector2(extent.x*0.5,extent.y)
	var vertices := PackedVector2Array()
	for point in points:
		var value := Vector2(point[0],point[1])
		uv.append(value)
		vertices.append(value*extent-Vector2(extent.x*0.5,extent.y)-center)
	var parent_scale := Vector2(parent[3],parent[4])
	var origin := base+((center+Vector2(fragment[0],fragment[1])*extent.y)*parent_scale).rotated(float(parent[2]))
	draw_set_transform(origin,float(parent[2])+float(fragment[2]),parent_scale*Vector2(fragment[3],fragment[4]))
	var dim := float(fragment[6])
	var tint := Color(1.0-dim*0.48,1.0-dim*0.49,1.0-dim*0.50,float(fragment[5])*opacity)
	draw_polygon(vertices,PackedColorArray([tint]),uv,texture)
	draw_set_transform(base,float(parent[2]),parent_scale)
