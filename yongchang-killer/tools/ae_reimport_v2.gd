extends SceneTree

## 用修好后的导入器重新生成 res://generated/背景.tscn（三段帧序列都要进来）
##   godot --headless --path . --script res://tools/ae_reimport.gd

const JSON_PATH := "N:/媒体/AfterEffects/AE-Motion-Export/背景.json"
const ART := "res://Cailiao/UI/开始页面"
const OUT := "res://generated/背景.tscn"


func _init() -> void:
	var builder = load("res://addons/ae_motion/ae_builder.gd").new()
	var res: Dictionary = builder.build(JSON_PATH, ART, OUT, "", "", null, true)
	print("ok =", res.get("ok"))
	for line in res.get("lines", []):
		print("  | ", line)
	# 复核：序列帧数量
	if ResourceLoader.exists(OUT):
		var root: Node = (load(OUT) as PackedScene).instantiate()
		var stack: Array[Node] = [root]
		var seq := 0
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is AnimatedSprite2D:
				seq += 1
				print("  [序列] ", n.name, " 帧=", (n as AnimatedSprite2D).sprite_frames.get_frame_count("default"))
			for c in n.get_children():
				stack.append(c)
		print("序列节点数 =", seq, "（应为 5：背景 897 / 爆炸特效 111 / 悬浮 102×3）")
	quit()
