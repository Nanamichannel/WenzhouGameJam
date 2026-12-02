extends SceneTree

const DB = preload("res://content/content_db.gd")
const Tuning = preload("res://domain/run/tuning_parameters.gd")
const Validator = preload("res://content/content_validator.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[0].ends_with(".xlsx") or not args[1].ends_with(".json") \
			or not FileAccess.file_exists(args[0]):
		push_error("Expected workbook path and output JSON")
		quit(1)
		return
	OS.set_environment(DB.ENV_WORKBOOK_PATH, args[0])
	var db := DB.new()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	var validation := Validator.new().validate(db)
	if not db.errors.is_empty() or not validation.errors.is_empty():
		push_error(str(db.errors) + str(validation.errors))
		quit(1)
		return
	var records: Array = []
	var card_sources := {}
	var ids := db.cards.keys()
	ids.sort()
	for id in ids:
		var card = db.cards[id]
		var fields := Tuning.numeric_fields(Tuning.skill_source(card))
		card_sources[str(id)] = Tuning.skill_source(card)
		for key in fields:
			records.append({"id": str(id), "name": card.name, "key": str(key),
				"label": Tuning.label_for(str(key)), "value": fields[key], "description": card.description})
	var data := {"source": args[0], "hash": db.live_workbook_hash, "cards": db.cards.size(),
		"spawns": db.spawns.size(), "records": records, "cardSources": card_sources}
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	output.store_string(JSON.stringify(data, "  "))
	print("SKILL DATA: cards=%d fields=%d spawns=%d live=%s" % [db.cards.size(), records.size(), db.spawns.size(), db.live_workbook])
	quit()
