extends Control
## Selected A original art. Texture coordinates never scale with reveal width.
const DESIGN:=Vector2(2048,1152)
const FONT=preload("res://ui/theme/fonts/STXINGKA.TTF")
var textures:={}
var layout:={}
var open:=1.0
var sweep:=false
var extra_alpha:=1.0
var detail_alpha:=1.0
var rounds:=1
var gold:=0
var card_count:=3
var show_controls:=true

func _init() -> void:
	set_meta("responsive_ui_scaled",true)
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	layout=JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/reward_scroll/layout.json"))
	for key in layout:textures[key]=load("res://ui/art/reward_scroll/%s.png"%key)
	queue_redraw()

func rect(key: String) -> Rect2:
	var a: Array=layout[key]
	return Rect2(a[0],a[1],a[2],a[3])

func plate(key: String,alpha:=1.0,destination:=Rect2()) -> void:
	if alpha<=0:return
	draw_texture_rect(textures[key],rect(key) if destination==Rect2() else destination,false,Color(1,1,1,alpha))

func text(value: String,box: Rect2,font_size: int,alpha:=1.0) -> void:
	draw_string(FONT,box.position+Vector2(0,(box.size.y-FONT.get_height(font_size))*.5+FONT.get_ascent(font_size)),value,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,font_size,Color(.37,.20,.08,alpha))

func button_caption(key: String,caption: String,font_size: int) -> void:
	plate(key,extra_alpha)
	# Keep the authored frame and use its blank paper strip as the live label
	# surface. Captions no longer depend on words baked into the source image.
	var box:=rect(key)
	var inset:=Vector2(28,23) if key=="confirm" else Vector2(20,19)
	var blank:=Rect2(28,23,80,91) if key=="confirm" else Rect2(21,19,16,40)
	var surface:=Rect2(box.position+inset,box.size-inset*2)
	var x:=0.0
	while x<surface.size.x:
		var width:=minf(blank.size.x,surface.size.x-x)
		draw_texture_rect_region(textures[key],Rect2(surface.position+Vector2(x,0),Vector2(width,surface.size.y)),Rect2(blank.position,Vector2(width,blank.size.y)),Color(1,1,1,extra_alpha))
		x+=width
	text(caption,box,font_size,extra_alpha)

func _draw() -> void:
	if textures.is_empty():return
	var left:=110.0 if sweep else lerpf(1024.0,110.0,open)
	var right:=lerpf(110.0,1930.0,open) if sweep else lerpf(1024.0,1930.0,open)
	var area:=rect("sheet").intersection(Rect2(left,0,right-left,1152))
	if area.has_area():draw_texture_rect_region(textures.sheet,area,Rect2(area.position-rect("sheet").position,area.size))
	if open>0.001:
		plate("left",1.0,Rect2(rect("left").position+Vector2(left-110,0),rect("left").size))
		plate("right",1.0,Rect2(rect("right").position+Vector2(right-1930,0),rect("right").size))
	if detail_alpha>0:
		text("剩余 %d 轮"%rounds,Rect2(884,223,280,50),34,detail_alpha)
		for i in card_count:plate("times",detail_alpha,Rect2(428+i*496,825,168,80))
	if show_controls:
		for key in ["deck","coin"]:plate(key,extra_alpha)
		button_caption("confirm","确认",62)
		button_caption("skip","跳过",37)
		text(str(gold),Rect2(1843,25,92,64),44,extra_alpha)
