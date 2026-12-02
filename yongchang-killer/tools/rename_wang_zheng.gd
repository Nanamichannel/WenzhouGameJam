extends SceneTree

const Workbook = preload("res://infrastructure/xlsx_workbook.gd")

func _initialize() -> void:
	var path := ProjectSettings.globalize_path("res://../策划案/数值表和关卡数据.xlsx")
	var read := Workbook.read(path)
	assert(read.ok, str(read.get("error")))
	var cells: Dictionary = read.sheets["人物数值"].cells
	var patches := {}
	for coordinate in cells:
		if str(cells[coordinate]) == "破阵·王德":
			patches[coordinate] = "破阵·王诤"
	if not patches.is_empty():
		var result := Workbook.patch_cells(path, {"人物数值": patches}, ProjectSettings.globalize_path("res://../build/workbook_backups"), FileAccess.get_sha256(path))
		assert(result.ok, str(result.error))
		print("Renamed B26 in live workbook: ", result)
	else:
		print("B26 name already current")
	quit()
