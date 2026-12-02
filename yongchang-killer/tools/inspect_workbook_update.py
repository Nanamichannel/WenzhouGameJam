"""Read-only OOXML inspection for the incoming balancing workbook."""
from pathlib import Path
import json
import posixpath
import sys
import zipfile
from xml.etree import ElementTree as ET

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
REL = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"


def read_book(path):
    result = {}
    with zipfile.ZipFile(path) as archive:
        shared = []
        if "xl/sharedStrings.xml" in archive.namelist():
            shared = ["".join(item.itertext()) for item in ET.fromstring(archive.read("xl/sharedStrings.xml"))]
        relationships = {item.attrib["Id"]: item.attrib["Target"] for item in ET.fromstring(archive.read("xl/_rels/workbook.xml.rels"))}
        for sheet in ET.fromstring(archive.read("xl/workbook.xml")).find("m:sheets", NS):
            target = relationships[sheet.attrib[REL]]
            target = target.lstrip("/") if target.startswith("/") else posixpath.normpath(posixpath.join("xl", target))
            xml = ET.fromstring(archive.read(target))
            cells = {}
            for cell in xml.findall(".//m:sheetData/m:row/m:c", NS):
                value = cell.find("m:v", NS)
                value = value.text if value is not None else None
                if cell.attrib.get("t") == "s" and value is not None:
                    value = shared[int(value)]
                elif cell.attrib.get("t") == "inlineStr":
                    value = "".join(cell.find("m:is", NS).itertext())
                elif value is not None and cell.attrib.get("t") not in ("str", "e"):
                    try:
                        value = float(value)
                        if value.is_integer():
                            value = int(value)
                    except ValueError:
                        pass
                if value is not None:
                    cells[cell.attrib["r"]] = value
            result[sheet.attrib["name"]] = {"cells": cells, "target": target, "formulas": len(xml.findall(".//m:f", NS))}
    return result


if __name__ == "__main__":
    source, previous, output = map(Path, sys.argv[1:])
    incoming, old = read_book(source), read_book(previous)
    changes = []
    for name, sheet in incoming.items():
        before = old.get(name, {}).get("cells", {})
        for address in sorted(set(before) | set(sheet["cells"])):
            if before.get(address) != sheet["cells"].get(address):
                changes.append({"sheet": name, "cell": address, "before": before.get(address), "after": sheet["cells"].get(address)})
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({"sheets": incoming, "changes": changes}, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"sheets": {name: {"cells": len(sheet["cells"]), "formulas": sheet["formulas"]} for name, sheet in incoming.items()},
                      "changed_cells": len(changes), "examples": changes[:15]}, ensure_ascii=False, indent=2))
    for name in ["人物数值", "关卡总表"]:
        print(name, json.dumps({key: value for key, value in incoming[name]["cells"].items() if key.rstrip("0123456789") in ["A", "B", "S", "T", "U", "V", "W"] and int(''.join(filter(str.isdigit, key))) <= 6}, ensure_ascii=False))
