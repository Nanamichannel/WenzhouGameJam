extends Node2D
## Three native variants; production uses selected style C via card_selection_fx.gd.
const OUTLINE=preload("res://ui/effects/card_selection_candidate.gdshader")
const Face=preload("res://ui/card_face.gd")
const NAMES:=["灵焰描边","回锋流光","敕印开阵"]
const INKS:=[Color("#65717a"),Color("#167bd5"),Color("#c17b16")]
const CORES:=[Color("#f9fbff"),Color("#94edff"),Color("#fff1ad")]
const EDGES:=[Color("#cad2dc"),Color("#38baff"),Color("#ffc342")]
var style:=0
var quality: StringName=&"white"
var extent:=Vector2(400,503.57143)
var age:=0.0
var rank:=0
var _material: ShaderMaterial
var _front: Node2D

func configure(variant: int,rarity: StringName,id: StringName,card_extent: Vector2) -> void:
	style=clampi(variant,0,2);quality=rarity;extent=card_extent
	rank=maxi(0,[&"white",&"blue",&"gold"].find(quality))
	_material=ShaderMaterial.new();_material.shader=OUTLINE
	_material.set_shader_parameter("card_art",Face._art_for(id,rarity))
	_material.set_shader_parameter("card_size",extent)
	_material.set_shader_parameter("rim_color",EDGES[rank])
	_material.set_shader_parameter("core_color",CORES[rank])
	_material.set_shader_parameter("style",style)
	_material.set_shader_parameter("rank",rank)
	var rim:=ColorRect.new()
	rim.set_meta("responsive_ui_scaled",true)
	rim.mouse_filter=Control.MOUSE_FILTER_IGNORE
	rim.size=extent*1.44;rim.position=-rim.size*.5;rim.material=_material
	add_child(rim)
	_front=Node2D.new();_front.z_index=4;_front.draw.connect(_draw_front)
	add_child(_front)
	apply(0.0)

func _process(delta: float) -> void:apply(age+delta)

func apply(seconds: float) -> void:
	age=maxf(0.0,seconds)
	if _material!=null:_material.set_shader_parameter("age",age)
	queue_redraw()
	if _front!=null:_front.queue_redraw()

func _draw() -> void:
	var reveal:=smoothstep(0,.20,age)
	if reveal<=0:return
	var factor:=extent.x/400.0
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE*factor)
	match style:
		0:_flames(reveal)
		1:_flow(reveal)
		2:_seal(reveal)
	if age<.5:
		var p:=age/.5
		var ellipse:=Vector2(213,268)*(1.0+.12*p)
		_arc(ellipse,0,TAU,EDGES[rank],3.0,(1-p)*.65)

func _draw_front() -> void:
	# Restrict highlights to the perimeter; names and portraits remain unobscured.
	var k:=extent.x/400.0
	_front.draw_set_transform(Vector2.ZERO,0,Vector2.ONE*k)
	var reveal:=smoothstep(0,.24,age)
	if rank==2:
		var count:=8 if style==0 else (6 if style==1 else 12)
		for i in count:
			var phase:=fposmod(age*.22+float(i)/count,1.0)
			var a:=TAU*phase
			var point:=Vector2(cos(a)*229,sin(a)*283)
			var twinkle:=pow(maxf(0,sin(age*3.4+float(i)*2.31)),3)
			_star(_front,point,4+twinkle*8,CORES[rank],reveal*(.35+.65*twinkle))

func _stroke(points: PackedVector2Array,color: Color,width: float,alpha: float) -> void:
	if points.size()<2:return
	draw_polyline(points,Color(INKS[rank],alpha*.70),width+3,true)
	draw_polyline(points,Color(color,alpha),width,true)

func _arc(radius: Vector2,from: float,to: float,color: Color,width: float,alpha: float) -> void:
	var points:=PackedVector2Array()
	for i in 73:
		var a:=lerpf(from,to,float(i)/72)
		var rough:=1+.003*sin(a*17+float(style))
		points.append(Vector2(cos(a),sin(a))*radius*rough)
	_stroke(points,color,width,alpha)

func _star(layer: Node2D,point: Vector2,radius: float,color: Color,alpha: float) -> void:
	var polygon:=PackedVector2Array()
	for i in 8:
		var angle:=float(i)*TAU/8-PI*.5
		polygon.append(point+Vector2.from_angle(angle)*radius*(1.0 if i%2==0 else .22))
	layer.draw_colored_polygon(polygon,Color(color,alpha))

func _flames(reveal: float) -> void:
	var count:=9+rank*4
	for i in count:
		var side: float=-1.0 if i%2==0 else 1.0
		var p:=fposmod(age*.29+float(i)*.618,1)
		var strength:=sin(p*PI)*reveal
		var origin:=Vector2(side*(204+14*sin(float(i)*2)),235-p*470)
		var points:=PackedVector2Array()
		var outer:=PackedVector2Array()
		var inner:=PackedVector2Array()
		for j in 15:
			var t:=float(j)/14
			var point:=origin+Vector2(side*(sin(t*PI)*17+sin(t*4+age*3+i)*6),-t*(49+rank*13))
			points.append(point)
			outer.append(point+Vector2(side*sin(t*PI)*(6+rank*2),0))
			inner.append(point-Vector2(side*sin(t*PI)*3,0))
		inner.reverse();outer.append_array(inner)
		draw_colored_polygon(outer,Color(EDGES[rank],strength*.62))
		_stroke(points,CORES[rank],1.8,strength)
	# A heavier, stable lower crescent gives an immediate selected silhouette.
	_arc(Vector2(196,259),.14*PI,.86*PI,EDGES[rank],5,reveal*.9)
	if rank==2:
		for side in [-1,1]:
			var points:=PackedVector2Array()
			for j in 26:
				var t:=float(j)/25
				points.append(Vector2(side*(200+sin(t*PI)*33),230-t*530+sin(t*8-age*4)*8))
			_stroke(points,Color("#ffce53"),5,reveal*.85)

func _flow(reveal: float) -> void:
	var radius:=Vector2(218,258)
	_arc(radius,0,TAU,EDGES[rank],2,reveal*.46)
	var count:=2 if rank<2 else 3
	for i in count:
		var head:=age*(1.0 if i%2==0 else -.78)+i*TAU/count
		for tail in 22:
			var t:=float(tail)/22
			var begin:=head-t*.95
			_arc(radius,begin-.055,begin,CORES[rank] if tail<4 else EDGES[rank],6*(1-t)+.8,reveal*(1-t))
		_star(self,Vector2(cos(head),sin(head))*radius,8+rank*2,CORES[rank],reveal)
	if rank>=1:
		_arc(radius+Vector2(13,15),-age*.65+.4,-age*.65+2.4,EDGES[rank],2.5,reveal*.65)
		_arc(radius+Vector2(13,15),-age*.65+PI+.4,-age*.65+PI+2.4,EDGES[rank],2.5,reveal*.65)
	if rank==2:
		_arc(radius+Vector2(23,13),age*.45,age*.45+TAU,EDGES[rank],1.5,reveal*.5)
		for i in 4:
			var a: float=-age*.65+i*PI*.5
			_star(self,Vector2(cos(a),sin(a))*(radius+Vector2(13,15)),10,CORES[rank],reveal)

func _seal(reveal: float) -> void:
	var open:=1-pow(1-clampf(age/.32,0,1),3)
	var radius:=Vector2(222,244)*(1.08-.08*open)
	var ring:=PackedVector2Array()
	for i in 9:
		var a: float=PI*.125+float(i)*TAU/8
		ring.append(Vector2(cos(a),sin(a))*radius)
	_stroke(ring,EDGES[rank],3.3,reveal*.85)
	for corner in 4:
		var x: float=-1 if corner%2==0 else 1
		var y: float=-1 if corner<2 else 1
		var p:=Vector2(x*207,y*262)
		_stroke(PackedVector2Array([p-Vector2(x*38,0),p,p-Vector2(0,y*42)]),CORES[rank],5,reveal)
	var count:=16 if rank<2 else 32
	for i in count:
		var a: float=TAU*i/count
		var point:=Vector2(cos(a),sin(a))*radius
		var length:=11.0 if i%4==0 else 5.0
		_stroke(PackedVector2Array([point,point+Vector2.from_angle(a)*length]),EDGES[rank],2,reveal*.9)
	if rank>=1:
		_arc(radius+Vector2(12,14),-PI+.15,-.15,EDGES[rank],2,reveal*.7)
		_arc(radius+Vector2(12,14),.15,PI-.15,EDGES[rank],2,reveal*.7)
	if rank==2:
		# Gold alone carries the solar crown, long rays and falling gold leaves.
		_arc(radius+Vector2(27,30),0,TAU,EDGES[rank],2,reveal*.8)
		for i in 24:
			var a: float=TAU*i/24
			if sin(a)>.45:continue
			var p:=Vector2(cos(a),sin(a))*(radius+Vector2(30,34))
			var length:=19.0 if i%3==0 else 8.0
			_stroke(PackedVector2Array([p,p+Vector2.from_angle(a)*length]),EDGES[rank],2,reveal*.65)
		var crown:=PackedVector2Array([Vector2(-38,-298),Vector2(-30,-318),Vector2(-12,-306),Vector2(0,-330),Vector2(12,-306),Vector2(30,-318),Vector2(38,-298)])
		_stroke(crown,CORES[rank],3.5,reveal)
		for i in 10:
			var p:=fposmod(age*.22+float(i)*.618,1)
			var point:=Vector2((-1 if i%2==0 else 1)*(233+sin(i*3.0+p*4)*15),-275+p*575)
			_star(self,point,4,EDGES[rank],sin(p*PI)*reveal)
