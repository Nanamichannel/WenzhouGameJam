"""Append an Artifact Tool-authored sheet, preserving original worksheets byte for byte."""
from copy import deepcopy
from pathlib import Path
import json
import re
import sys
import zipfile
from lxml import etree as ET

M = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
P = "http://schemas.openxmlformats.org/package/2006/relationships"
C = "http://schemas.openxmlformats.org/package/2006/content-types"


def xml_bytes(element):
    return ET.tostring(element, encoding="utf-8", xml_declaration=True)


def append_sheet(source: Path, authored: Path, output: Path):
    if source.resolve() == output.resolve() or authored.resolve() == output.resolve():
        raise ValueError("Input and output paths must be different")
    with zipfile.ZipFile(source) as original, zipfile.ZipFile(authored) as donor:
        base_styles = ET.fromstring(original.read("xl/styles.xml"))
        extra_styles = ET.fromstring(donor.read("xl/styles.xml"))
        offsets = {}
        number_map = {}
        for name in ("numFmts", "fonts", "fills", "borders", "cellStyleXfs", "cellXfs", "dxfs"):
            old = base_styles.find(f"{{{M}}}{name}")
            extra = extra_styles.find(f"{{{M}}}{name}")
            if old is None:
                old = ET.Element(f"{{{M}}}{name}", {"count": "0"})
                order = ["numFmts", "fonts", "fills", "borders", "cellStyleXfs", "cellXfs",
                         "cellStyles", "dxfs", "tableStyles", "colors", "extLst"]
                index = next((i for i, child in enumerate(base_styles)
                              if order.index(ET.QName(child).localname) > order.index(name)), len(base_styles))
                base_styles.insert(index, old)
            offsets[name] = len(old)
            if extra is None:
                continue
            next_num = max([163] + [int(item.attrib["numFmtId"]) for item in old]) + 1 if name == "numFmts" else 0
            for item in extra:
                copied = deepcopy(item)
                if name == "numFmts":
                    number_map[int(copied.attrib["numFmtId"])] = next_num
                    copied.set("numFmtId", str(next_num))
                    next_num += 1
                if name in ("cellXfs", "cellStyleXfs"):
                    for attribute, group in (("fontId", "fonts"), ("fillId", "fills"), ("borderId", "borders")):
                        copied.set(attribute, str(int(copied.get(attribute, "0")) + offsets[group]))
                    num = int(copied.get("numFmtId", "0"))
                    copied.set("numFmtId", str(number_map.get(num, num)))
                    if name == "cellXfs":
                        copied.set("xfId", str(int(copied.get("xfId", "0")) + offsets["cellStyleXfs"]))
                old.append(copied)
            old.set("count", str(len(old)))

        sheet = ET.fromstring(donor.read("xl/worksheets/sheet1.xml"))
        # The runtime XLSX reader expects the spreadsheet namespace without a prefix.
        normalized = ET.Element(sheet.tag, dict(sheet.attrib), nsmap={None: M, "r": R})
        for child in list(sheet):
            normalized.append(child)
        sheet = normalized
        shared = ET.fromstring(donor.read("xl/sharedStrings.xml")) if "xl/sharedStrings.xml" in donor.namelist() else []
        for cell in sheet.iter(f"{{{M}}}c"):
            if "s" in cell.attrib:
                cell.set("s", str(int(cell.attrib["s"]) + offsets["cellXfs"]))
            if cell.get("t") == "s":
                value = cell.find(f"{{{M}}}v")
                text = shared[int(value.text)]
                cell.remove(value)
                cell.set("t", "inlineStr")
                inline = ET.SubElement(cell, f"{{{M}}}is")
                for piece in text:
                    inline.append(deepcopy(piece))

        # A regular filter provides sorting without adding table relationships to the source file.
        table_parts = sheet.find(f"{{{M}}}tableParts")
        if table_parts is not None:
            sheet.remove(table_parts)
            table = ET.fromstring(donor.read("xl/tables/table1.xml"))
            auto_filter = ET.Element(f"{{{M}}}autoFilter", {"ref": table.attrib["ref"]})
            data_index = list(sheet).index(sheet.find(f"{{{M}}}sheetData"))
            sheet.insert(data_index + 1, auto_filter)

        workbook = ET.fromstring(original.read("xl/workbook.xml"))
        sheets = workbook.find(f"{{{M}}}sheets")
        if any(item.attrib["name"] == "技能参数" for item in sheets):
            raise ValueError("Skill sheet already exists")
        sheet_id = max(int(item.attrib["sheetId"]) for item in sheets) + 1
        relationships = ET.fromstring(original.read("xl/_rels/workbook.xml.rels"))
        relation_id = "rIdSkillParameters"
        if any(item.get("Id") == relation_id for item in relationships):
            raise ValueError("Skill relationship already exists")
        ET.SubElement(sheets, f"{{{M}}}sheet", {"name": "技能参数", "sheetId": str(sheet_id), f"{{{R}}}id": relation_id})
        for view in workbook.findall(f"{{{M}}}bookViews/{{{M}}}workbookView"):
            view.set("activeTab", str(len(sheets) - 1))
        ET.SubElement(relationships, f"{{{P}}}Relationship", {"Id": relation_id, "Type": R + "/worksheet", "Target": "worksheets/skill_parameters.xml"})
        types = ET.fromstring(original.read("[Content_Types].xml"))
        ET.SubElement(types, f"{{{C}}}Override", {"PartName": "/xl/worksheets/skill_parameters.xml", "ContentType": "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"})
        replacements = {"xl/styles.xml": xml_bytes(base_styles), "xl/workbook.xml": xml_bytes(workbook),
                        "xl/_rels/workbook.xml.rels": xml_bytes(relationships), "[Content_Types].xml": xml_bytes(types)}
        additions = {"xl/worksheets/skill_parameters.xml": xml_bytes(sheet)}
        output.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as destination:
            written = set()
            for entry in original.infolist():
                if entry.filename in written and entry.is_dir():
                    continue
                destination.writestr(entry, replacements.get(entry.filename, original.read(entry.filename)))
                written.add(entry.filename)
            for name, content in additions.items():
                destination.writestr(name, content)
    with zipfile.ZipFile(source) as before, zipfile.ZipFile(output) as after:
        unchanged = [name for name in before.namelist() if name not in replacements]
        assert all(before.read(name) == after.read(name) for name in unchanged)
        print(json.dumps({"output": str(output), "preserved_zip_entries": len(unchanged), "original_sheets_byte_identical": True}, ensure_ascii=False))


if __name__ == "__main__":
    append_sheet(*map(Path, sys.argv[1:]))
