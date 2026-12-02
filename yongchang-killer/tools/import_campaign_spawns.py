"""从关卡设计工作簿读取候选出怪组，并导出游戏使用的 JSON。"""

from __future__ import annotations

import argparse
import json
import re
from bisect import bisect_right
from pathlib import Path

from openpyxl import load_workbook


ENEMIES = {"肉盾": "TANK", "刺客": "ASSASSIN", "射手": "ARCHER", "战士": "WARRIOR", "辅助": "SUPPORT"}
DIGITS = "〇一二三四五六七八九"
ORDINAL = r"[一二三四五六七八九十]+|[1-9][0-9]*"
BATTLE = re.compile(rf"第({ORDINAL})关")
GROUP = re.compile(rf"第({ORDINAL})组")
SPAWN = re.compile(r"(\d+(?:\.\d+)?)(?:\s*[/／]\s*|\s+)([一二三四五六]|R[1-9]\d*)\s*(\d+)(?:\s+(\d+(?:\.\d+)?))?", re.IGNORECASE)


def ordinal(text: str) -> int:
    if text.isdecimal():
        return int(text)
    if "十" not in text:
        return DIGITS.index(text)
    tens, units = text.split("十")
    return (DIGITS.index(tens) if tens else 1) * 10 + (DIGITS.index(units) if units else 0)


def parse_spawn(battle: int, group: int, enemy_id: str, cell) -> dict:
    match = SPAWN.fullmatch(str(cell.value).strip())
    if match is None:
        raise ValueError(f"{cell.coordinate} 应为「时间/路线 数量 [间隔]」，实际为 {cell.value!r}")
    time, route, count, interval = match.groups()
    if int(count) < 1:
        raise ValueError(f"{cell.coordinate} 出怪数量必须为正整数")
    if route in DIGITS:
        route = f"R{DIGITS.index(route)}"
    return {
        "battle": battle, "group": group, "time": float(time), "enemyId": enemy_id,
        "count": int(count), "routeId": route.upper(), "interval": float(interval or 0),
    }


def read_spawns(sheet) -> list[dict]:
    spawns = []
    declared = set()
    battle = 0
    columns: list[int] = []
    groups: list[int] = []
    for row in sheet.iter_rows():
        label = str(row[0].value or "").strip()
        header = BATTLE.fullmatch(label)
        if header:
            battle_number = ordinal(header[1])
            if battle_number <= battle:
                raise ValueError(f"{row[0].coordinate} 关卡编号须递增且唯一")
            battle = battle_number
            columns, groups = [], []
            for col, cell in enumerate(row[1:], 1):
                group = GROUP.fullmatch(str(cell.value or "").strip())
                if group:
                    columns.append(col)
                    groups.append(ordinal(group[1]))
            if len(set(groups)) != len(groups):
                raise ValueError(f"第 {battle} 场的候选组编号重复")
            declared.update((battle, group) for group in groups)
        elif battle and label in ENEMIES:
            for col, cell in enumerate(row[1:], 1):
                if cell.value is None or not str(cell.value).strip():
                    continue
                group_index = bisect_right(columns, col) - 1
                if group_index < 0:
                    raise ValueError(f"{cell.coordinate} 有出怪数据，缺少候选组标题")
                spawns.append(parse_spawn(battle, groups[group_index], ENEMIES[label], cell))
    populated = {(row["battle"], row["group"]) for row in spawns}
    if not populated or populated != declared:
        raise ValueError(f"出怪表存在空候选组：{sorted(declared - populated)}")
    return sorted(spawns, key=lambda row: (row["battle"], row["group"], row["time"]))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check", action="store_true", help="只校对现有 JSON，不写入")
    args = parser.parse_args()
    book = load_workbook(args.workbook, read_only=True, data_only=True)
    try:
        spawns = read_spawns(book.active)
    finally:
        book.close()
    data = ",\n".join("    " + json.dumps(row, ensure_ascii=False) for row in spawns)
    filename = json.dumps(args.workbook.name, ensure_ascii=False)
    rendered = f'{{\n  "schemaVersion": 1,\n  "source": {filename},\n  "spawns": [\n{data}\n  ]\n}}\n'
    if args.check:
        if args.output.read_text(encoding="utf-8") != rendered:
            parser.exit(1, "出怪 JSON 与工作簿不一致\n")
    else:
        args.output.write_text(rendered, encoding="utf-8", newline="\n")
    print(f"{len(spawns)} 条出怪指令，{len(set(row['battle'] for row in spawns))} 场战斗")


if __name__ == "__main__":
    main()
