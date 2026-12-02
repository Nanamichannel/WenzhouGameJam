@tool
extends Node2D
## AE 合成是固定像素尺寸（一般是 1920×1080）。工程画布/窗口多大，都按等比缩放 + 居中显示，
## 保证整张合成可见、不被裁掉。
##
## 为什么要逐个 CanvasLayer 设 transform：导入的场景把 2D 层放在 CanvasLayer 里
## （为了和 3D 视口的层级正确），而 CanvasLayer **不吃父节点的变换**，
## 所以套一个缩放父节点没用，只能给每个 CanvasLayer 设 transform。

@export var comp_size := Vector2(1920.0, 1080.0)


func _ready() -> void:
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_fit):
		vp.size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var vp_size := get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0 or comp_size.x <= 0.0 or comp_size.y <= 0.0:
		return
	var k := minf(vp_size.x / comp_size.x, vp_size.y / comp_size.y)
	var off := (vp_size - comp_size * k) * 0.5
	var xf := Transform2D(0.0, Vector2(k, k), 0.0, off)
	for c in get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).transform = xf
		elif c is Node2D:
			(c as Node2D).transform = xf
