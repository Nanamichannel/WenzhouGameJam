extends SceneTree
const DB=preload("res://content/content_db.gd")
const Shots=preload("res://domain/battle/skill_projectiles.gd")
func _initialize()->void:
	var db:=DB.new();db.load_campaign(DB.MAIN_CAMPAIGN)
	var rows:Array=[]
	for id in db.cards:
		var card=db.cards[id]
		rows.append({"id":str(id),"name":card.name,"terrain":str(card.deployment_terrain()),
			"declared_terrain":str(card.terrain),"ranged_visual":str(id) in Shots.HIGH_ACTORS,
			"diameter":card.range_cells*2.0,"skill_kind":str(card.skill.get("kind","none"))})
	print("ROLE_AUDIT ",JSON.stringify(rows))
	quit()
