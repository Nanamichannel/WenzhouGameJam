"""Export the fort terrain and route instructions from the level designer's workbook."""

import argparse
import json
import re
from pathlib import Path

from openpyxl import load_workbook
from openpyxl.utils.cell import coordinate_to_tuple


def terrain(cell):
    if cell.value == "红门":
        return "R"
    if cell.value == "蓝门":
        return "B"
    if cell.fill.patternType is None:
        return "X"
    color = cell.fill.fgColor
    if color.type == "theme" and color.theme in (5, 6):
        return "D" if color.theme == 5 else "G"
    raise ValueError(f"Unrecognized terrain fill at {cell.coordinate}")


def export(sheet):
    terrain_rows = list(sheet["D2:Q12"])
    marks = {cell.coordinate: terrain(cell) for row in terrain_rows for cell in row}
    routes = []
    for i, numeral in enumerate("一二三四五六", 1):
        instruction = str(sheet[f"R{i+1}"].value)
        match = re.fullmatch(rf"路线{numeral}[：:]\s*([A-Z]+\d+(?:、[A-Z]+\d+)+)", instruction)
        if not match:
            raise ValueError(f"Invalid route instruction: {instruction}")
        path = match[1].split("、")
        if marks[path[0]] != "R" or marks[path[-1]] != "B":
            raise ValueError(f"Route {i} must connect a gate to the base")
        points = []
        for address in path:
            row, col = coordinate_to_tuple(address)
            points.append({"cell": address, "x": col - 4, "y": row - 2})
        for a, b in zip(points, points[1:]):
            if a["x"] != b["x"] and a["y"] != b["y"]:
                raise ValueError(f"Diagonal route segment at {a['cell']}")
            for y in range(min(a["y"], b["y"]), max(a["y"], b["y"]) + 1):
                for x in range(min(a["x"], b["x"]), max(a["x"], b["x"]) + 1):
                    if marks[terrain_rows[y][x].coordinate] not in "RDB":
                        raise ValueError(f"Route {i} crosses {terrain_rows[y][x].coordinate}")
        routes.append(dict(id=f"R{i}", start=path[0], end=path[-1], path=path, pathXY=points))
    return dict(id="MAP_YONGCHANG", name="永昌堡", layout="fort", width=14, height=11, origin="D2",
                cells=["".join(marks[c.coordinate] for c in row) for row in terrain_rows],
                redDoors=[c for c in marks if marks[c] == "R"], bases=[c for c in marks if marks[c] == "B"],
                routes=routes)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    book = load_workbook(args.workbook, data_only=True)
    try:
        result = export(book.active)
    finally:
        book.close()
    if args.check:
        if json.loads(args.output.read_text(encoding="utf-8")) != result:
            parser.exit(1, "Map data differs from workbook\n")
    else:
        args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
