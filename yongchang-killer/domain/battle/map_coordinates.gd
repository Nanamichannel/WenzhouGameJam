extends RefCounted
## Pure map-art coordinates, shared by combat distances and board rendering.
## Perspective and window scaling are presentation only and never enter combat.
const Fort=preload("res://ui/art/fort_layout.gd")
const Platforms=preload("res://ui/art/fort_platforms.gd")
const HALF_CELL:=Vector2(.5,.5)

static func grid_to_art(grid: Vector2,fort: bool,step: float=56.0,local_platform_centers: bool=true) -> Vector2:
	if not fort:return (grid+HALF_CELL)*step
	var last:=Vector2i(Fort.ROWS[0].size()-1,Fort.ROWS.size()-1)
	var clipped:=grid.clamp(Vector2.ZERO,Vector2(last))
	var top:=Vector2i(clipped.floor()).min(last-Vector2i.ONE)
	var t:=clipped-Vector2(top)
	var a: Vector2=_center(top,local_platform_centers).lerp(_center(top+Vector2i.RIGHT,local_platform_centers),t.x)
	var b: Vector2=_center(top+Vector2i.DOWN,local_platform_centers).lerp(_center(top+Vector2i.ONE,local_platform_centers),t.x)
	return a.lerp(b,t.y)+(grid-clipped)*Vector2(82,55)

static func _center(cell: Vector2i,local_platform: bool) -> Vector2:
	var original: Vector2=Fort.ROWS[cell.y][cell.x]
	return Platforms.center(cell,original) if local_platform else original

static func world_to_art(world: Vector2,map: Dictionary,step: float=56.0) -> Vector2:
	return grid_to_art(world/step-HALF_CELL,map.get("layout","")=="fort",step)
