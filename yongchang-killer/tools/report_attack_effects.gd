extends SceneTree

const DB = preload("res://content/content_db.gd")

func _initialize() -> void:
	var db := DB.new()
	db.load_all()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var ids := db.cards.keys()
	ids.sort()
	var melee := 0
	var ranged := 0
	for id in ids:
		var card = db.cards[id]
		var near: bool = card.job in ["肉盾", "战士", "刺客"]
		melee += int(near)
		ranged += int(not near)
		print("%s | %s | %s | %s | %s" % [id, card.name, card.job, "近战" if near else "远程", card.skill.get("kind", "none")])
	print("TOTAL melee=", melee, " ranged=", ranged)
	quit()
