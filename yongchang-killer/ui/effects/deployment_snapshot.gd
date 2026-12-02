extends Node
## Render a frozen, HUD-free copy of the actual preparation board before zoom.
const Board=preload("res://ui/screens/preparation/prep_board.gd")
const LIGHT=preload("res://Cailiao/UI/游戏内/地图浅.png")
var deployed_count:=0

func capture(service) -> Texture2D:
	if DisplayServer.get_name()=="headless":
		deployed_count=service.state.field.size()
		return LIGHT
	var viewport:=SubViewport.new()
	viewport.size=Vector2i(1280,720)
	viewport.disable_3d=true
	viewport.gui_disable_input=true
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var stage:=Control.new()
	stage.set_meta("responsive_ui_scaled",true)
	stage.size=Vector2(1280,720)
	viewport.add_child(stage)
	var map:=TextureRect.new()
	# This offscreen canvas already uses map-art pixels. Exclude its backdrop
	# from the global 1.5x UI pass, or it overflows and gets cropped on capture.
	map.set_meta("responsive_ui_scaled",true)
	map.texture=LIGHT
	map.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	map.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map.size=stage.size
	stage.add_child(map)
	var board:=Board.new()
	board.set_meta("responsive_ui_scaled",true)
	stage.add_child(board)
	board.service=service
	board.characters.initial_immediate=true
	board.configure_map(service.state.map,Board.CELL)
	board._process(0.0)
	board.set_process(false)
	deployed_count=board.characters.actors.size()
	board.queue_redraw()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var texture: Texture2D=ImageTexture.create_from_image(viewport.get_texture().get_image())
	viewport.queue_free()
	return texture
