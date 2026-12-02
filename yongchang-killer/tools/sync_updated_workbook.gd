extends SceneTree

const Workbook = preload("res://infrastructure/xlsx_workbook.gd")
const Design = preload("res://infrastructure/workbook_design.gd")
const DB = preload("res://content/content_db.gd")
const Validator = preload("res://content/content_validator.gd")

func _initialize() -> void:
	var source := "N:/Download/数值表和关卡数据 (2).xlsx"
	var target := ProjectSettings.globalize_path("res://../策划案/数值表和关卡数据.xlsx")
	var already_synced := FileAccess.get_sha256(source) == FileAccess.get_sha256(target)
	var previous_path := target
	var backup_dir := ProjectSettings.globalize_path("res://../build/workbook_backups")
	if already_synced:
		var backups := DirAccess.get_files_at(backup_dir)
		backups.sort()
		for name in backups:
			if "before_sync_" in name:
				previous_path = backup_dir.path_join(name)
	var incoming := Workbook.read(source)
	var existing := Workbook.read(previous_path)
	assert(incoming.ok and existing.ok, "Unable to read workbooks")
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/generated/design.json"))
	var overlay := Design.load_overlay(source, base)
	assert(overlay.ok, str(overlay.get("error", "")))
	var changes: Array = []
	var counts := {}
	for sheet in incoming.sheets:
		var old_cells: Dictionary = existing.sheets.get(sheet, {}).get("cells", {})
		var new_cells: Dictionary = incoming.sheets[sheet].cells
		var coordinates := old_cells.keys()
		for coordinate in new_cells:
			if not coordinates.has(coordinate):
				coordinates.append(coordinate)
		for coordinate in coordinates:
			var before = old_cells.get(coordinate, "")
			var after = new_cells.get(coordinate, "")
			if str(before) != str(after):
				changes.append({"sheet": sheet, "cell": coordinate, "before": before, "after": after})
				counts[sheet] = int(counts.get(sheet, 0)) + 1
	DirAccess.make_dir_recursive_absolute(backup_dir)
	var backup := backup_dir.path_join("数值表和关卡数据_before_sync_%s.xlsx" % Time.get_datetime_string_from_system().replace(":", "-"))
	if not already_synced:
		assert(DirAccess.copy_absolute(target, backup) == OK)
		assert(DirAccess.copy_absolute(source, target) == OK)
	else:
		backup = previous_path
	assert(FileAccess.get_sha256(source) == FileAccess.get_sha256(target))
	var db := DB.new()
	db.load_all()
	db.load_campaign(DB.MAIN_CAMPAIGN)
	assert(db.live_workbook and db.errors.is_empty(), str(db.errors))
	var validation: Dictionary = Validator.new().validate(db)
	assert(validation.get("errors", []).is_empty(), str(validation.get("errors", [])))
	var report := {"source": source, "target": target, "backup": backup, "changedCells": changes.size(), "sheets": counts, "changes": changes, "sha256": FileAccess.get_sha256(target)}
	var file := FileAccess.open("res://../build/workbook_sync_report.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("SYNC PASS changed cells=", changes.size(), " sheets=", counts, " cards=", db.cards.size(), " spawns=", db.spawns.size(), " B26=", db.cards[&"B26"].name)
	print("Backup: ", backup)
	quit()
