extends RefCounted

## Shared renderer for the selected B death, also used by the candidate preview.
const Death = preload("res://ui/actors/character_death_motion.gd")

static func draw_layer(canvas: Node2D, texture: Texture2D, pose: Dictionary, origin: Vector2,
		height: float, scale: Vector2, angle: float, color: Color) -> void:
	var p: Array = pose.body
	var extent := texture.get_size()*height/texture.get_height()
	var base := origin+Vector2(p[0],p[1])*height
	var rotation := angle+float(p[2])
	var stretch := scale*Vector2(p[3],p[4])
	var tint := color*Color(1.0-float(p[6])*0.48,1.0-float(p[6])*0.49,1.0-float(p[6])*0.50,float(p[5]))
	canvas.draw_set_transform(base,rotation,stretch)
	if tint.a>0.001:
		for index in Death.INK_CUT.size():
			var left := float(index)/float(Death.INK_CUT.size())
			var right := float(index+1)/float(Death.INK_CUT.size())
			var cutoff := clampf(float(p[7])+float(Death.INK_CUT[index]),0.0,1.0)
			if cutoff>=1.0: continue
			var uv := PackedVector2Array([Vector2(left,cutoff),Vector2(right,cutoff),Vector2(right,1),Vector2(left,1)])
			var vertices := PackedVector2Array()
			for point in uv: vertices.append(point*extent-Vector2(extent.x*0.5,extent.y))
			canvas.draw_polygon(vertices,PackedColorArray([tint]),uv,texture)
	for index in Death.INK_FLECKS.size():
		var fragment: Array = pose.pieces[index]
		if float(fragment[5])*color.a<0.001: continue
		var points: Array = Death.INK_FLECKS[index]
		var center := Death.polygon_center(points)*extent-Vector2(extent.x*0.5,extent.y)
		var vertices := PackedVector2Array()
		var uv := PackedVector2Array()
		for point in points:
			var value := Vector2(point[0],point[1])
			uv.append(value)
			vertices.append(value*extent-Vector2(extent.x*0.5,extent.y)-center)
		var piece_origin := base+((center+Vector2(fragment[0],fragment[1])*extent.y)*stretch).rotated(rotation)
		canvas.draw_set_transform(piece_origin,rotation+float(fragment[2]),stretch*Vector2(fragment[3],fragment[4]))
		var dim := float(fragment[6])
		var piece_tint := color*Color(1.0-dim*0.48,1.0-dim*0.49,1.0-dim*0.50,float(fragment[5]))
		canvas.draw_polygon(vertices,PackedColorArray([piece_tint]),uv,texture)
	canvas.draw_set_transform(Vector2.ZERO)
