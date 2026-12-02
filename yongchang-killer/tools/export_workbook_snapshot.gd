extends SceneTree

const Design = preload("res://infrastructure/workbook_design.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not args[0].ends_with(".xlsx") or not args[1].ends_with(".json"):
		push_error("Expected source XLSX and destination JSON")
		quit(1)
		return
	var base = JSON.parse_string(FileAccess.get_file_as_string("res://content/generated/design.json"))
	var loaded := Design.load_overlay(args[0], base)
	if not loaded.ok:
		push_error(loaded.error)
		quit(1)
		return
	var snapshot: Dictionary = loaded.design
	snapshot.erase("_liveWorkbook")
	snapshot.erase("_spawnSheet")
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	if output == null:
		push_error("Unable to write snapshot")
		quit(1)
		return
	output.store_string(JSON.stringify(snapshot, "  ", false, true) + "\n")
	output.close()
	print("SNAPSHOT: ", args[1], " cards=", snapshot.cards.size(), " skill cards=", snapshot.get("_skillTuning", {}).size())
	quit()
