extends SceneTree

func _initialize() -> void:
	var packed := load("res://generated/背景.tscn") as PackedScene
	var state := packed.get_state()
	for index in state.get_node_count():
		if not str(state.get_node_path(index)).ends_with("总页面/AnimationPlayer"):
			continue
		for property in state.get_node_property_count(index):
			if str(state.get_node_property_name(index, property)) != "libraries/":
				continue
			var library: AnimationLibrary = state.get_node_property_value(index, property)
			var source := library.get_animation(&"seg")
			ResourceSaver.save(source, "res://ui/art/card_selection_source.res")
			var templates := Node2D.new()
			templates.name = "SelectionTemplates"
			var needed := ["白选中特效_[00000-00117]", "蓝选中特效_[00000-00117]", "金选中特效_[00002-00119]", "金史际", "金王德 拷贝", "金汤和 拷贝"]
			for node_index in state.get_node_count():
				var node_name := str(state.get_node_name(node_index))
				if node_name not in needed:
					continue
				var node := AnimatedSprite2D.new() if "选中特效" in node_name else Node2D.new()
				node.name = node_name
				for prop in state.get_node_property_count(node_index):
					var prop_name := str(state.get_node_property_name(node_index, prop))
					if prop_name in ["position", "scale", "rotation", "sprite_frames", "animation", "centered", "offset", "z_index"]:
						if node is AnimatedSprite2D or prop_name in ["position", "scale", "rotation"]:
							node.set(prop_name, state.get_node_property_value(node_index, prop))
				templates.add_child(node)
				node.owner = templates
			var template_scene := PackedScene.new()
			template_scene.pack(templates)
			ResourceSaver.save(template_scene, "res://ui/art/card_selection_templates.tscn")
			templates.free()
			var copy := source.duplicate() as Animation
			for track in range(copy.get_track_count() - 1, -1, -1):
				var path := str(copy.track_get_path(track))
				if not path.ends_with(":position") and not path.ends_with(":self_modulate:a"):
					copy.remove_track(track)
			copy.length = 2.6
			for track in copy.get_track_count():
				if str(copy.track_get_path(track)).ends_with(":position"):
					print(copy.track_get_path(track), " landing=", copy.value_track_interpolate(track, 2.6))
			assert(ResourceSaver.save(copy, "res://ui/art/card_deal_source.res") == OK)
			print("Exported original AE deal tracks")
			quit()
			return
	push_error("Card deal animation not found")
	quit(1)
