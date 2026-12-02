# -*- coding: utf-8 -*-
"""把《关卡设计_工作版.xlsx》导出为 Godot 可读的 design.json，并做一致性校验。

出怪是扁平时间轴：一行 = 关卡/时间/敌人/数量/路线/间隔，没有波次。

用法：
  python tools/export_design.py --xlsx 策划案/关卡设计_工作版.xlsx --out yongchang-killer/content/generated
  python tools/export_design.py --xlsx 策划案/关卡设计_工作版.xlsx --out yongchang-killer/content/generated --check
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import OrderedDict
from datetime import datetime
from pathlib import Path

from openpyxl import load_workbook

SCHEMA_VERSION = 2
ALLOWED_GRID = {"R", "B", "G", "D", "X"}
SPAWN_ENEMY_IDS = {"TANK", "ASSASSIN", "ARCHER", "WARRIOR", "SUPPORT", "BOSS"}
NODE_IDS = {"普通": "battle", "战斗": "battle", "事件": "event", "Boss": "boss"}
QUALITY_IDS = {"白": "white", "蓝": "blue", "金": "gold"}


def s(value) -> str:
    if value is None:
        return ""
    return str(value).strip()


def as_float(value, default: float = 0.0) -> float:
    if value is None or value == "":
        return default
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def as_int(value, default: int = 0) -> int:
    if value is None or value == "":
        return default
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def as_bool(value) -> bool:
    return s(value) in ("是", "TRUE", "True", "true", "1")


def split_list(value) -> list[str]:
    text = s(value)
    if not text:
        return []
    return [p for p in re.split(r"[,，、;；\s]+", text) if p]


def cell(ws, row: int, col: int):
    return ws.cell(row=row, column=col).value


def parse_cell_coord(text: str):
    """'I2' -> (x, y)，以地图 D2 为 (0,0)。"""
    m = re.fullmatch(r"([A-Za-z]+)([0-9]+)", text.strip())
    if not m:
        return None
    letters, row_text = m.group(1).upper(), int(m.group(2))
    col = 0
    for ch in letters:
        col = col * 26 + (ord(ch) - ord("A") + 1)
    return col - 4, row_text - 2


def read_map(ws, errors, warnings):
    map_id = s(cell(ws, 4, 2)) or "MAP_YONGCHANG"
    map_name = s(cell(ws, 5, 2)) or "永昌堡"
    grid = []
    for r in range(2, 13):
        line = ""
        for c in range(4, 17):
            code = s(cell(ws, r, c)).upper()
            if code not in ALLOWED_GRID:
                errors.append(f"地图!{ws.cell(row=r, column=c).coordinate}: 非法地形代码 {code!r}，允许 R/B/G/D/X")
                code = "X"
            line += code
        if len(line) != 13:
            errors.append(f"地图!第 {r} 行: 需要 13 格，实际 {len(line)} 格")
        grid.append(line)

    red_doors = []
    bases = []
    for y, line in enumerate(grid):
        for x, code in enumerate(line):
            coord = f"{chr(ord('A') + x + 3)}{y + 2}"
            if code == "R":
                red_doors.append(coord)
            elif code == "B":
                bases.append(coord)
    if not red_doors:
        errors.append("地图: 没有红门（R）")
    if not bases:
        errors.append("地图: 没有大本营（B）")

    routes = []
    for r in range(3, 9):
        rid = s(cell(ws, r, 18))
        if not rid:
            continue
        path_text = s(cell(ws, r, 20))
        path = [p for p in re.split(r"\s*(?:→|->|,|，|、)\s*", path_text) if p]
        path_xy = []
        for coord in path:
            xy = parse_cell_coord(coord)
            if xy is None:
                warnings.append(f"地图!{cell(ws, r, 20)}: 路线 {rid} 的坐标 {coord!r} 无法解析")
                continue
            x, y = xy
            if not (0 <= x < 13 and 0 <= y < 11):
                warnings.append(f"地图!{ws.cell(row=r, column=20).coordinate}: 路线 {rid} 的坐标 {coord} 超出 13×11 地图")
            elif grid[y][x] == "X":
                warnings.append(f"地图!{ws.cell(row=r, column=20).coordinate}: 路线 {rid} 的坐标 {coord} 落在不可通行格 X")
            path_xy.append({"cell": coord, "x": x, "y": y})
        if not path:
            errors.append(f"地图!第 {r} 行: 路线 {rid} 没有路径")
        routes.append({
            "id": rid,
            "start": s(cell(ws, r, 19)),
            "path": path,
            "pathXY": path_xy,
            "end": s(cell(ws, r, 21)),
            "note": s(cell(ws, r, 22)),
        })
    if not routes:
        errors.append("地图: 没有路线（R3:V8）")

    return {
        "id": map_id,
        "name": map_name,
        "width": 13,
        "height": 11,
        "origin": "D2",
        "cells": grid,
        "redDoors": red_doors,
        "bases": bases,
        "routes": routes,
    }


def read_progression(ws, errors):
    rows = []
    for r in range(4, 13):
        battle = as_int(cell(ws, r, 1), -1)
        if battle < 1:
            continue
        rows.append({
            "battle": battle,
            "nodeType": s(cell(ws, r, 2)),
            "nodeTypeId": NODE_IDS.get(s(cell(ws, r, 2)), "unknown"),
            "drawTarget": as_int(cell(ws, r, 3)),
            "actionPoints": as_int(cell(ws, r, 4)),
            "deploySlots": as_int(cell(ws, r, 5)),
            "shop": as_bool(cell(ws, r, 6)),
            "postBattlePicks": as_int(cell(ws, r, 7)),
            "rewards": {
                "baseGold": as_int(cell(ws, r, 8)),
                "baseNoDamage": as_int(cell(ws, r, 9)),
                "towerNoDamage": as_int(cell(ws, r, 10)),
                "cap": as_int(cell(ws, r, 11)),
            },
            "mapId": s(cell(ws, r, 12)),
            "encounterId": s(cell(ws, r, 13)),
            "enemyCap": as_int(cell(ws, r, 14)),
            "note": s(cell(ws, r, 17)),
            "spawnEventCount": 0,
            "enemyCount": 0,
        })
    if len(rows) != 9:
        errors.append(f"关卡总表: 需要 9 场战斗，读到 {len(rows)} 场")
    for row in rows:
        if row["nodeTypeId"] == "unknown":
            errors.append(f"关卡总表!第 {row['battle']} 场: 未知节点类型 {row['nodeType']!r}")
    return rows


def read_nodes(ws, errors):
    nodes = []
    for r in range(4, 16):
        idx = as_int(cell(ws, r, 1), 0)
        if idx < 1:
            continue
        nodes.append({
            "index": idx,
            "type": s(cell(ws, r, 2)),
            "typeId": NODE_IDS.get(s(cell(ws, r, 2)), "unknown"),
            "battle": as_int(cell(ws, r, 3), 0),
            "eventId": s(cell(ws, r, 4)),
            "note": s(cell(ws, r, 5)),
        })
    if len(nodes) != 12:
        errors.append(f"节点编排: 需要 12 个节点，读到 {len(nodes)} 个")
    return nodes


def read_spawns(ws, errors, warnings):
    """读取扁平出怪时间轴。

    一行 = 一个出怪指令：关卡、时间、敌人、数量、路线、间隔。
    没有波次、触发条件、最大存活、倍率等概念。
    """
    events = []
    for r in range(5, ws.max_row + 1):
        battle = as_int(cell(ws, r, 1), 0)
        enemy = s(cell(ws, r, 3))
        qty_raw = cell(ws, r, 4)
        route = s(cell(ws, r, 5))
        time_raw = cell(ws, r, 2)

        entirely_empty = (
            battle == 0
            and not enemy
            and qty_raw in (None, "")
            and not route
            and time_raw in (None, "")
        )
        if entirely_empty:
            continue

        coord = ws.cell(row=r, column=1).coordinate
        if battle < 1 or battle > 9:
            errors.append(f"出怪时间轴!{coord}: 关卡必须是 1-9，读到 {battle}")
            continue
        if enemy not in SPAWN_ENEMY_IDS:
            errors.append(f"出怪时间轴!{coord}: 敌人ID 必须是 {sorted(SPAWN_ENEMY_IDS)} 之一，读到 {enemy!r}")
            continue
        if qty_raw in (None, ""):
            errors.append(f"出怪时间轴!{coord}: 数量不能为空")
            continue
        count_value = as_float(qty_raw, -1)
        if count_value <= 0:
            errors.append(f"出怪时间轴!{coord}: 数量必须 >0，读到 {count_value}")
            continue
        if abs(count_value - round(count_value)) > 1e-6:
            errors.append(f"出怪时间轴!{coord}: 数量必须是整数，读到 {count_value}")
            continue

        if time_raw in (None, ""):
            errors.append(f"出怪时间轴!{coord}: 时间不能为空（0 也要显式填）")
            continue
        time_value = as_float(time_raw, -1.0)
        if time_value < 0:
            errors.append(f"出怪时间轴!{coord}: 时间不能为负，读到 {time_value}")
            continue

        if route not in ("R1", "R2", "R3", "R4", "R5", "R6"):
            errors.append(f"出怪时间轴!{coord}: 路线ID 必须是 R1-R6，读到 {route!r}")
            continue

        interval = as_float(cell(ws, r, 6), 0.0)
        if interval < 0:
            errors.append(f"出怪时间轴!{coord}: 间隔不能为负，读到 {interval}")
            continue

        events.append({
            "battle": battle,
            "time": time_value,
            "enemyId": enemy,
            "count": int(round(count_value)),
            "routeId": route,
            "interval": interval,
            "note": s(cell(ws, r, 7)),
            "source": coord,
            "row": r,
        })

    events.sort(key=lambda e: (e["battle"], e["time"], e["row"]))
    return events


def read_enemies(ws, errors):
    rows = []
    for r in range(4, 12):
        eid = s(cell(ws, r, 1))
        if not eid:
            continue
        rows.append({
            "id": eid,
            "name": s(cell(ws, r, 2)),
            "kind": s(cell(ws, r, 3)),
            "hpBase": as_float(cell(ws, r, 4)),
            "hpAdd": as_float(cell(ws, r, 5)),
            "atkBase": as_float(cell(ws, r, 6)),
            "atkAdd": as_float(cell(ws, r, 7)),
            "speed": as_float(cell(ws, r, 8)),
            "intervalBase": as_float(cell(ws, r, 9)),
            "intervalAdd": as_float(cell(ws, r, 10)),
            "rangeType": s(cell(ws, r, 11)),
            "rangeParam": as_float(cell(ws, r, 12)),
            "block": as_int(cell(ws, r, 13)),
            "tags": split_list(cell(ws, r, 14)),
            "skill1": s(cell(ws, r, 15)),
            "skill1Param": s(cell(ws, r, 16)),
            "skill2": s(cell(ws, r, 17)),
            "skill2Param": s(cell(ws, r, 18)),
            "plusMinusNote": s(cell(ws, r, 19)),
            "note": s(cell(ws, r, 20)),
        })
    if len(rows) != 8:
        errors.append(f"敌人数值: 需要 8 行（5 普通 + 3 Boss），读到 {len(rows)} 行")
    return rows


def read_bosses(ws, errors):
    rows = []
    for r in range(4, 7):
        bid = s(cell(ws, r, 1))
        if not bid:
            continue
        rows.append({
            "id": bid,
            "name": s(cell(ws, r, 2)),
            "skill1": s(cell(ws, r, 3)),
            "cd1": as_float(cell(ws, r, 4)),
            "param1": s(cell(ws, r, 5)),
            "skill2": s(cell(ws, r, 6)),
            "cd2": as_float(cell(ws, r, 7)),
            "param2": s(cell(ws, r, 8)),
            "halfThreshold": as_float(cell(ws, r, 9), 0.5),
            "invuln": as_float(cell(ws, r, 10)),
            "afterHalf": s(cell(ws, r, 11)),
            "detail": s(cell(ws, r, 12)),
            "weight": as_int(cell(ws, r, 13), 1),
            "note": s(cell(ws, r, 14)),
        })
    if len(rows) != 3:
        errors.append(f"Boss数值: 需要 3 个 Boss，读到 {len(rows)} 个")
    return rows


def read_cards(ws, errors):
    rows = []
    for r in range(4, 36):
        cid = s(cell(ws, r, 1))
        if not cid:
            continue
        quality = s(cell(ws, r, 3))
        rows.append({
            "id": cid,
            "name": s(cell(ws, r, 2)),
            "quality": quality,
            "qualityId": QUALITY_IDS.get(quality, "unknown"),
            "class": s(cell(ws, r, 4)),
            "hp1": as_int(cell(ws, r, 5)),
            "hp2": as_int(cell(ws, r, 6)),
            "atk1": as_int(cell(ws, r, 7)),
            "atk2": as_int(cell(ws, r, 8)),
            "interval": as_float(cell(ws, r, 9), 1.0),
            "block": as_int(cell(ws, r, 10)),
            "pacts": split_list(cell(ws, r, 11)),
            "deployCost": as_int(cell(ws, r, 12)),
            "mergeCost": as_int(cell(ws, r, 13)),
            "priceThree": as_int(cell(ws, r, 14)),
            "priceSingle": as_int(cell(ws, r, 15)),
            "sellFull": as_int(cell(ws, r, 16)),
            "sellZero": as_int(cell(ws, r, 17)),
            "skillId": s(cell(ws, r, 18)),
            "note": s(cell(ws, r, 19)),
        })
    if len(rows) != 32:
        errors.append(f"人物数值: 需要 32 张卡，读到 {len(rows)} 张")
    for row in rows:
        if row["qualityId"] == "unknown":
            errors.append(f"人物数值!{row['id']}: 未知品质 {row['quality']!r}")
    return rows


def read_pacts(ws):
    rows = []
    for r in range(4, 12):
        pid = s(cell(ws, r, 1))
        if not pid:
            continue
        rows.append({
            "id": pid,
            "name": s(cell(ws, r, 2)),
            "type": s(cell(ws, r, 3)),
            "teamPerStack": s(cell(ws, r, 4)),
            "memberExtra": s(cell(ws, r, 5)),
            "source": s(cell(ws, r, 6)),
            "cap": as_int(cell(ws, r, 7)),
            "note": s(cell(ws, r, 8)),
        })
    return rows


def read_events(ws):
    rows = []
    for r in range(4, 12):
        eid = s(cell(ws, r, 1))
        if not eid:
            continue
        rows.append({
            "id": eid,
            "name": s(cell(ws, r, 2)),
            "condition": s(cell(ws, r, 3)),
            "cost": s(cell(ws, r, 4)),
            "gain": s(cell(ws, r, 5)),
            "amount": s(cell(ws, r, 6)),
            "repeatable": s(cell(ws, r, 7)),
            "note": s(cell(ws, r, 8)),
        })
    return rows


def read_items(ws):
    rows = []
    for r in range(4, 10):
        iid = s(cell(ws, r, 1))
        if not iid:
            continue
        rows.append({
            "id": iid,
            "name": s(cell(ws, r, 2)),
            "price": as_int(cell(ws, r, 3)),
            "sell": as_int(cell(ws, r, 4)),
            "duration": as_float(cell(ws, r, 5)),
            "radius": as_float(cell(ws, r, 6)),
            "target": s(cell(ws, r, 7)),
            "effect": s(cell(ws, r, 8)),
            "note": s(cell(ws, r, 9)),
        })
    return rows


def section_map(ws):
    names = ["全局参数", "行动点消耗", "人物价格", "品质权重（%）", "胜利奖励"]
    found = {}
    for r in range(1, ws.max_row + 1):
        value = s(cell(ws, r, 1))
        if value in names:
            found[value] = r
    return found


def read_economy(ws, errors):
    sections = section_map(ws)
    for name in ["全局参数", "行动点消耗", "人物价格", "品质权重（%）", "胜利奖励"]:
        if name not in sections:
            errors.append(f"经济与概率: 找不到分区 {name!r}")

    ordered = sorted(sections.values())

    def end_of(name):
        start = sections.get(name)
        if start is None:
            return start
        for row in ordered:
            if row > start:
                return row
        return ws.max_row + 1

    params = {}
    if "全局参数" in sections:
        start, end = sections["全局参数"], end_of("全局参数")
        for r in range(start + 2, end):
            label = s(cell(ws, r, 1))
            if not label:
                continue
            value = cell(ws, r, 2)
            if isinstance(value, (int, float)):
                params[label] = value
            else:
                params[label] = s(value)

    action_costs = {}
    if "行动点消耗" in sections:
        start, end = sections["行动点消耗"], end_of("行动点消耗")
        for r in range(start + 2, end):
            label = s(cell(ws, r, 1))
            if not label:
                continue
            action_costs[label] = as_int(cell(ws, r, 2))

    prices = []
    if "人物价格" in sections:
        start, end = sections["人物价格"], end_of("人物价格")
        for r in range(start + 2, end):
            quality = s(cell(ws, r, 1))
            if not quality:
                continue
            prices.append({
                "quality": quality,
                "qualityId": QUALITY_IDS.get(quality, "unknown"),
                "buyThree": as_int(cell(ws, r, 2)),
                "singleBase": as_int(cell(ws, r, 3)),
                "sellFull": as_int(cell(ws, r, 4)),
                "sellZero": as_int(cell(ws, r, 5)),
            })

    quality_weights = []
    if "品质权重（%）" in sections:
        start, end = sections["品质权重（%）"], end_of("品质权重（%）")
        for r in range(start + 2, end):
            label = s(cell(ws, r, 1))
            if not label:
                continue
            white, blue, gold = as_int(cell(ws, r, 2)), as_int(cell(ws, r, 3)), as_int(cell(ws, r, 4))
            total = white + blue + gold
            quality_weights.append({
                "afterWins": label,
                "white": white,
                "blue": blue,
                "gold": gold,
                "total": total,
            })
            if total != 100:
                errors.append(f"经济与概率!{ws.cell(row=r, column=1).coordinate}: 品质权重合计 {total}，应为 100")

    rewards = {}
    if "胜利奖励" in sections:
        start, end = sections["胜利奖励"], end_of("胜利奖励")
        for r in range(start + 2, end):
            label = s(cell(ws, r, 1))
            if not label:
                continue
            value = cell(ws, r, 2)
            rewards[label] = value if isinstance(value, (int, float)) else s(value)

    return {
        "params": params,
        "actionCosts": action_costs,
        "prices": prices,
        "qualityWeights": quality_weights,
        "rewards": rewards,
    }


def validate(doc, errors, warnings):
    level_rows = {row["battle"]: row for row in doc["progression"]}
    cards = {row["id"]: row for row in doc["cards"]}
    enemies = {row["id"]: row for row in doc["enemies"]}
    routes = {row["id"]: row for row in doc["map"]["routes"]}
    red_doors = set(doc["map"]["redDoors"])

    for card in doc["cards"]:
        if card["class"] not in ("射手", "战士", "肉盾", "刺客", "辅助"):
            errors.append(f"人物数值!{card['id']}: 未知职业 {card['class']!r}")
        if card["hp2"] != round(card["hp1"] * 1.4):
            warnings.append(f"人物数值!{card['id']}: 二星生命 {card['hp2']} != 一星 {card['hp1']}×1.4")
        if card["atk2"] != round(card["atk1"] * 1.4):
            warnings.append(f"人物数值!{card['id']}: 二星攻击 {card['atk2']} != 一星 {card['atk1']}×1.4")

    if level_rows.get(9, {}).get("nodeTypeId") != "boss":
        errors.append("关卡总表: 第 9 场必须是 Boss")
    for battle, row in level_rows.items():
        if row.get("nodeTypeId") == "boss" and battle != 9:
            errors.append(f"关卡总表!第 {battle} 场: Boss 只能出现在第 9 场")

    spawns_by_battle = {battle: [] for battle in range(1, 10)}
    for event in doc["spawns"]:
        battle = event["battle"]
        if battle not in level_rows:
            errors.append(f"出怪时间轴!{event['source']}: 关卡总表里没有第 {battle} 场")
            continue
        if event["enemyId"] not in enemies and event["enemyId"] != "BOSS":
            errors.append(f"出怪时间轴!{event['source']}: 未知敌人 {event['enemyId']!r}")
        if event["routeId"] not in routes:
            errors.append(f"出怪时间轴!{event['source']}: 未知路线 {event['routeId']!r}")
        if event["enemyId"] == "BOSS" and battle != 9:
            errors.append(f"出怪时间轴!{event['source']}: BOSS 只能放在第 9 场")
        spawns_by_battle[battle].append(event)

    for battle in range(1, 10):
        battle_spawns = spawns_by_battle[battle]
        if not battle_spawns:
            warnings.append(f"关卡 {battle}: 还没有出怪数据")
            continue
        level_rows[battle]["spawnEventCount"] = len(battle_spawns)
        level_rows[battle]["enemyCount"] = sum(event["count"] for event in battle_spawns)

    if not any(event["enemyId"] == "BOSS" for event in spawns_by_battle[9]):
        warnings.append("第 9 场: 还没有 BOSS 出怪行")


def build(xlsx: Path, out_dir: Path, check_only: bool) -> int:
    errors: list[str] = []
    warnings: list[str] = []

    if not xlsx.exists():
        print(f"找不到工作簿: {xlsx}")
        return 2
    wb = load_workbook(xlsx, data_only=False)

    required = ["关卡总表", "节点编排", "地图", "出怪时间轴", "敌人数值", "Boss数值",
                "人物数值", "经济与概率", "盟约数值", "事件", "道具"]
    for name in required:
        if name not in wb.sheetnames:
            errors.append(f"缺少工作表 {name!r}")

    def sheet(name):
        if name not in wb.sheetnames:
            return None
        return wb[name]

    map_doc = read_map(sheet("地图"), errors, warnings) if sheet("地图") else {}
    progression = read_progression(sheet("关卡总表"), errors) if sheet("关卡总表") else []
    nodes = read_nodes(sheet("节点编排"), errors) if sheet("节点编排") else []
    spawns = read_spawns(sheet("出怪时间轴"), errors, warnings) if sheet("出怪时间轴") else []
    enemies = read_enemies(sheet("敌人数值"), errors) if sheet("敌人数值") else []
    bosses = read_bosses(sheet("Boss数值"), errors) if sheet("Boss数值") else []
    cards = read_cards(sheet("人物数值"), errors) if sheet("人物数值") else []
    economy = read_economy(sheet("经济与概率"), errors) if sheet("经济与概率") else {}
    pacts = read_pacts(sheet("盟约数值")) if sheet("盟约数值") else []
    events = read_events(sheet("事件")) if sheet("事件") else []
    items = read_items(sheet("道具")) if sheet("道具") else []

    doc = {
        "schemaVersion": SCHEMA_VERSION,
        "generatedAt": datetime.now().astimezone().isoformat(timespec="seconds"),
        "source": xlsx.name,
        "map": map_doc,
        "progression": progression,
        "nodeLayout": nodes,
        "spawns": spawns,
        "enemies": enemies,
        "bosses": bosses,
        "cards": cards,
        "economy": economy,
        "pacts": pacts,
        "events": events,
        "items": items,
    }
    validate(doc, errors, warnings)

    out_dir.mkdir(parents=True, exist_ok=True)
    report_path = out_dir / "validation_report.txt"
    lines = [
        f"source: {xlsx}",
        f"generated: {doc['generatedAt']}",
        f"schemaVersion: {SCHEMA_VERSION}",
        "",
        f"ERRORS: {len(errors)}",
        *[f"[ERROR] {e}" for e in errors],
        "",
        f"WARNINGS: {len(warnings)}",
        *[f"[WARN] {w}" for w in warnings],
        "",
        f"map: {len(map_doc.get('routes', []))} routes, {len(map_doc.get('redDoors', []))} red doors",
        f"spawns: {len(spawns)} events, {sum(e['count'] for e in spawns)} enemies",
        f"enemies: {len(enemies)}, bosses: {len(bosses)}, cards: {len(cards)}",
    ]
    report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(f"ERRORS: {len(errors)}  WARNINGS: {len(warnings)}")
    for e in errors:
        print(f"  [ERROR] {e}")
    for w in warnings:
        print(f"  [WARN] {w}")
    print(f"report: {report_path}")

    if errors:
        return 1
    if check_only:
        print("check only: design.json not written")
        return 0

    json_path = out_dir / "design.json"
    json_path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"design: {json_path}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Export design workbook to Godot JSON")
    parser.add_argument("--xlsx", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--check", action="store_true", help="only validate, do not write design.json")
    args = parser.parse_args()
    return build(args.xlsx, args.out, args.check)


if __name__ == "__main__":
    sys.exit(main())
