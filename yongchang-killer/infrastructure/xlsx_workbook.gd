class_name XlsxWorkbook
extends RefCounted


static func patch_cells(
	path: String,
	patches: Dictionary,
	backup_dir: String = "",
	expected_hash: String = ""
) -> Dictionary:
	var result := {
		"ok": false,
		"error": "",
		"backup": "",
		"patched_cells": 0,
	}
	if not FileAccess.file_exists(path):
		result.error = "数值表不存在：%s" % path
		return result
	if patches.is_empty():
		result.error = "没有可写入的数值"
		return result

	var original_hash := FileAccess.get_sha256(path)
	if not expected_hash.is_empty() and original_hash != expected_hash:
		result.error = "数值表已被其他程序修改，请重新打开游戏后再保存"
		return result
	var archive := ZIPReader.new()
	if archive.open(path) != OK:
		result.error = "无法打开数值表：%s" % path
		return result
	var targets := _sheet_targets(archive)
	var patched_targets: Dictionary = {}
	for sheet_name in patches:
		var sheet_patches = patches[sheet_name]
		if not sheet_patches is Dictionary or sheet_patches.is_empty():
			continue
		if not targets.has(str(sheet_name)):
			result.error = "数值表缺少工作表：%s" % str(sheet_name)
			archive.close()
			return result
		var target := str(targets[str(sheet_name)])
		var xml := _archive_text(archive, target)
		for coordinate in sheet_patches:
			var value = sheet_patches[coordinate]
			if value != null and not (value is String or value is int or value is float):
				result.error = "%s!%s 只能写入数字、文本或空值" % [str(sheet_name), str(coordinate)]
				archive.close()
				return result
			var patched := _patch_cell(xml, str(coordinate), value)
			if not patched.ok:
				result.error = "%s!%s 写入失败：%s" % [
					str(sheet_name), str(coordinate), str(patched.error),
				]
				archive.close()
				return result
			xml = str(patched.xml)
			result.patched_cells += 1
		patched_targets[target] = _expand_dimension(xml, sheet_patches.keys()).to_utf8_buffer()

	var files := archive.get_files()
	var suffix := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var temp_path := path + "." + suffix + ".tmp"
	var packer := ZIPPacker.new()
	if packer.open(temp_path, ZIPPacker.APPEND_CREATE) != OK:
		archive.close()
		result.error = "无法创建临时数值表：%s" % temp_path
		return result
	packer.set_compression_level(ZIPPacker.COMPRESSION_FAST)
	for file_name in files:
		if packer.start_file(str(file_name)) != OK:
			packer.close()
			archive.close()
			DirAccess.remove_absolute(temp_path)
			result.error = "无法复制数值表条目：%s" % str(file_name)
			return result
		var data: PackedByteArray = patched_targets.get(
			str(file_name), archive.read_file(str(file_name))
		)
		var write_error := packer.write_file(data)
		var close_error := packer.close_file()
		if write_error != OK or close_error != OK:
			packer.close()
			archive.close()
			DirAccess.remove_absolute(temp_path)
			result.error = "无法保存数值表条目：%s" % str(file_name)
			return result
	archive.close()
	if packer.close() != OK:
		DirAccess.remove_absolute(temp_path)
		result.error = "数值表临时文件封装失败"
		return result

	var verify := read(temp_path)
	if not verify.ok:
		DirAccess.remove_absolute(temp_path)
		result.error = "写入后的数值表无法读取：%s" % str(verify.error)
		return result
	for sheet_name in patches:
		var sheet_patches = patches[sheet_name]
		if not sheet_patches is Dictionary:
			continue
		for coordinate in sheet_patches:
			var actual = verify.sheets.get(str(sheet_name), {}).get("cells", {}).get(str(coordinate), null)
			var expected = sheet_patches[coordinate]
			var matches: bool = actual == expected
			if (expected is int or expected is float) and (actual is int or actual is float):
				matches = is_equal_approx(float(actual), float(expected))
			if not matches:
				DirAccess.remove_absolute(temp_path)
				result.error = "%s!%s 回读校验失败，原表未替换" % [
					str(sheet_name), str(coordinate),
				]
				return result

	if backup_dir != "":
		DirAccess.make_dir_recursive_absolute(backup_dir)
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		var backup := backup_dir.path_join(
			"%s_%s_%s.xlsx" % [
				path.get_file().get_basename(), stamp, suffix,
			]
		)
		if not _copy_file(path, backup):
			DirAccess.remove_absolute(temp_path)
			result.error = "无法创建数值表备份：%s" % backup
			return result
		result.backup = backup

	if original_hash.is_empty() or FileAccess.get_sha256(path) != original_hash:
		DirAccess.remove_absolute(temp_path)
		result.error = "数值表在保存过程中已被修改，请重新读取后再保存"
		return result
	if DirAccess.rename_absolute(temp_path, path) != OK:
		DirAccess.remove_absolute(temp_path)
		result.error = "无法替换数值表，请关闭 Excel 中的同名文件后重试"
		return result
	result.ok = true
	return result


static func read(path: String) -> Dictionary:
	var result := {"ok": false, "sheets": {}, "error": ""}
	var archive := ZIPReader.new()
	if archive.open(path) != OK:
		result.error = "无法打开 XLSX：%s" % path
		return result

	var shared: Array[String] = []
	if archive.file_exists("xl/sharedStrings.xml"):
		shared = _read_shared_strings(_archive_text(archive, "xl/sharedStrings.xml"))

	var workbook_xml := _archive_text(archive, "xl/workbook.xml")
	var rels_xml := _archive_text(archive, "xl/_rels/workbook.xml.rels")
	var targets := _relationship_targets(rels_xml)
	var sheets: Dictionary = {}
	for definition in _sheet_definitions(workbook_xml):
		var relation_id := str(definition.get("relationId", ""))
		if not targets.has(relation_id):
			continue
		var target := str(targets[relation_id]).trim_prefix("/")
		if not target.begins_with("xl/"):
			target = "xl/" + target.trim_prefix("/")
		if not archive.file_exists(target):
			continue
		var parsed := _read_sheet(_archive_text(archive, target), shared)
		sheets[str(definition.name)] = {"cells": parsed}
	archive.close()

	if sheets.is_empty():
		result.error = "XLSX 中没有可读取的工作表：%s" % path
		return result
	result.ok = true
	result.sheets = sheets
	return result


static func _sheet_targets(archive: ZIPReader) -> Dictionary:
	var workbook_xml := _archive_text(archive, "xl/workbook.xml")
	var rels_xml := _archive_text(archive, "xl/_rels/workbook.xml.rels")
	var relationships := _relationship_targets(rels_xml)
	var targets: Dictionary = {}
	for definition in _sheet_definitions(workbook_xml):
		var relation_id := str(definition.get("relationId", ""))
		if not relationships.has(relation_id):
			continue
		var target := str(relationships[relation_id]).trim_prefix("/")
		if not target.begins_with("xl/"):
			target = "xl/" + target.trim_prefix("/")
		targets[str(definition.name)] = target
	return targets


static func _archive_text(archive: ZIPReader, path: String) -> String:
	if not archive.file_exists(path):
		return ""
	return archive.read_file(path).get_string_from_utf8()


static func _sheet_definitions(xml: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pattern := RegEx.new()
	if pattern.compile("(?s)<sheet\\b([^>]*)/>") != OK:
		return out
	for match in pattern.search_all(xml):
		var attributes := match.get_string(1)
		out.append({
			"name": _attribute(attributes, "name"),
			"relationId": _attribute(attributes, "r:id"),
		})
	return out


static func _relationship_targets(xml: String) -> Dictionary:
	var out: Dictionary = {}
	var pattern := RegEx.new()
	if pattern.compile("(?s)<Relationship\\b([^>]*)/>") != OK:
		return out
	for match in pattern.search_all(xml):
		var attributes := match.get_string(1)
		var id := _attribute(attributes, "Id")
		var target := _attribute(attributes, "Target")
		if id != "" and target != "":
			out[id] = target
	return out


static func _attribute(source: String, name: String) -> String:
	var pattern := RegEx.new()
	if pattern.compile("%s\\s*=\\s*\"([^\"]*)\"" % name.replace(":", "\\s*:\\s*")) != OK:
		return ""
	var match := pattern.search(source)
	return _xml_decode(match.get_string(1)) if match != null else ""


static func _read_shared_strings(xml: String) -> Array[String]:
	var out: Array[String] = []
	var item_pattern := RegEx.new()
	var text_pattern := RegEx.new()
	if item_pattern.compile("(?s)<si\\b[^>]*>(.*?)</si>") != OK \
			or text_pattern.compile("(?s)<t\\b[^>]*>(.*?)</t>") != OK:
		return out
	for item in item_pattern.search_all(xml):
		var text := ""
		for part in text_pattern.search_all(item.get_string(1)):
			text += _xml_decode(part.get_string(1))
		out.append(text)
	return out


static func _read_sheet(xml: String, shared: Array[String]) -> Dictionary:
	var cells: Dictionary = {}
	var cell_pattern := RegEx.new()
	if cell_pattern.compile("(?s)<c\\b([^>]*?)(?:/>|>(.*?)</c>)") != OK:
		return cells
	for cell in cell_pattern.search_all(xml):
		var attributes := cell.get_string(1)
		var coordinate := _attribute(attributes, "r")
		if coordinate == "":
			continue
		var body := cell.get_string(2)
		var type := _attribute(attributes, "t")
		var raw := _tag_text(body, "v")
		var value = null
		match type:
			"s":
				var index := int(raw)
				if index >= 0 and index < shared.size():
					value = shared[index]
			"inlineStr":
				value = _xml_decode(_tag_text(body, "t"))
			"str":
				value = _xml_decode(raw)
			"b":
				value = raw == "1"
			"", "n":
				value = _number(raw) if raw != "" else null
			_:
				value = _xml_decode(raw) if raw != "" else null
		if value != null:
			cells[coordinate] = value
	return cells


static func _tag_text(xml: String, tag: String) -> String:
	var pattern := RegEx.new()
	if pattern.compile("(?s)<%s\\b[^>]*>(.*?)</%s>" % [tag, tag]) != OK:
		return ""
	var match := pattern.search(xml)
	return match.get_string(1) if match != null else ""


static func _number(raw: String) -> Variant:
	var text := raw.strip_edges()
	if "." in text or "e" in text.to_lower():
		return text.to_float()
	return text.to_int()


static func _patch_cell(xml: String, coordinate: String, value: Variant) -> Dictionary:
	var escaped := coordinate.replace("\\", "\\\\").replace("\"", "\\\"")
	var existing := RegEx.new()
	if existing.compile(
		"(?s)<c\\b([^>]*\\br=\"%s\"[^>]*?)(?:/>|>(.*?)</c>)" % escaped
	) != OK:
		return {"ok": false, "xml": xml, "error": "单元格匹配表达式无效"}
	var match := existing.search(xml)
	if match != null:
		var attributes := match.get_string(1)
		var type_attribute := RegEx.new()
		if type_attribute.compile("\\s+t\\s*=\\s*\"[^\"]*\"") != OK:
			return {"ok": false, "xml": xml, "error": "单元格类型表达式无效"}
		attributes = type_attribute.sub(attributes, "", true)
		var replacement := _cell_xml(attributes, value)
		return {
			"ok": true,
			"xml": xml.substr(0, match.get_start()) + replacement
				+ xml.substr(match.get_end()),
			"error": "",
		}

	var row_match := RegEx.new()
	if row_match.compile("(\\d+)$") != OK:
		return {"ok": false, "xml": xml, "error": "单元格坐标无效"}
	var row_number_match := row_match.search(coordinate)
	if row_number_match == null:
		return {"ok": false, "xml": xml, "error": "单元格坐标无效"}
	var row_number := row_number_match.get_string(1)
	var row_pattern := RegEx.new()
	if row_pattern.compile(
		"(?s)(<row\\b[^>]*\\br=\"%s\"[^>]*>)(.*?)(</row>)" % row_number
	) != OK:
		return {"ok": false, "xml": xml, "error": "行匹配表达式无效"}
	var row := row_pattern.search(xml)
	if row == null:
		return {"ok": false, "xml": xml, "error": "目标行不存在"}
	var cell_xml := _cell_xml(' r="%s"' % coordinate, value)
	var row_end := row.get_start(3)
	var cell_pattern := RegEx.create_from_string('(?s)<c\\b[^>]*\\br="([A-Z]+)\\d+"')
	var column := coordinate.trim_suffix(row_number)
	for cell in cell_pattern.search_all(row.get_string(2)):
		var other := cell.get_string(1)
		if other.length() > column.length() or (other.length() == column.length() and other > column):
			row_end = row.get_start(2) + cell.get_start()
			break
	return {
		"ok": true,
		"xml": xml.substr(0, row_end) + cell_xml + xml.substr(row_end),
		"error": "",
	}


static func _expand_dimension(xml: String, coordinates: Array) -> String:
	var pattern := RegEx.create_from_string('<dimension\\b[^>]*\\bref="([A-Z]+[0-9]+)(?::([A-Z]+)([0-9]+))?"')
	var dimension := pattern.search(xml)
	if dimension == null:
		return xml
	var cell_pattern := RegEx.create_from_string("^([A-Z]+)([0-9]+)$")
	var start := dimension.get_string(1)
	var end_column := dimension.get_string(2)
	var end_row := dimension.get_string(3).to_int()
	if end_column.is_empty():
		var point := cell_pattern.search(start)
		end_column = point.get_string(1)
		end_row = point.get_string(2).to_int()
	var original_end := "%s%d" % [end_column, end_row]
	for coordinate in coordinates:
		var point := cell_pattern.search(str(coordinate))
		if point == null:
			continue
		var column := point.get_string(1)
		if column.length() > end_column.length() or (column.length() == end_column.length() and column > end_column):
			end_column = column
		end_row = maxi(end_row, point.get_string(2).to_int())
	var updated_end := "%s%d" % [end_column, end_row]
	if original_end == updated_end:
		return xml
	var final := dimension.get_end(3) if dimension.get_start(3) >= 0 else dimension.get_end(1)
	return xml.substr(0, dimension.get_start(1)) + "%s:%s" % [start, updated_end] + xml.substr(final)


static func _cell_xml(attributes: String, value: Variant) -> String:
	if value == null:
		return "<c%s/>" % attributes
	if value is String:
		return '<c%s t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>' % [attributes, value.xml_escape()]
	return "<c%s><v>%s</v></c>" % [attributes, _number_text(float(value))]


static func _number_text(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return String.num(value, 6).trim_suffix("0").trim_suffix(".")


static func _copy_file(source: String, destination: String) -> bool:
	var input := FileAccess.open(source, FileAccess.READ)
	if input == null:
		return false
	var bytes := input.get_buffer(input.get_length())
	input.close()
	var output := FileAccess.open(destination, FileAccess.WRITE)
	if output == null:
		return false
	output.store_buffer(bytes)
	output.close()
	return true


static func _xml_decode(text: String) -> String:
	return text.replace("&lt;", "<").replace("&gt;", ">") \
		.replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")
