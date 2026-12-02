# -*- coding: utf-8 -*-
"""把工作版工作簿的出怪改成扁平时间轴，并保留其余数值表。

数据源只读：策划案/关卡设计.xlsx（用户原始版本）
输出：策划案/关卡设计_工作版.xlsx（可编辑工作版）
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from openpyxl import load_workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.worksheet.datavalidation import DataValidation

ROOT = Path(__file__).resolve().parents[1]
LEGACY = ROOT / "策划案" / "关卡设计.xlsx"
TARGET = ROOT / "策划案" / "关卡设计_工作版.xlsx"

TYPE_MAP = {
    "肉盾": "TANK",
    "刺客": "ASSASSIN",
    "射手": "ARCHER",
    "战士": "WARRIOR",
    "辅助": "SUPPORT",
    "Boss": "BOSS",
}
ROUTE_MAP = {"一": "R1", "二": "R2", "三": "R3", "四": "R4", "五": "R5", "六": "R6"}
ROUTE_IDS = {"R1", "R2", "R3", "R4", "R5", "R6"}
ENEMY_IDS = {"TANK", "ASSASSIN", "ARCHER", "WARRIOR", "SUPPORT", "BOSS"}

MAP_GRID = [
    "RXXXXRXXXXXXX",
    "DGXXDDXXXXXXX",
    "DGXXDGXXDDDDR",
    "DGGGDGXXDXXXX",
    "DDDDDGXXDGXXX",
    "GGGDDGXXDGXXX",
    "XXGDDGXXDGXXX",
    "XXGDDDGGDGGGX",
    "XXGDDDDDDDDDR",
    "XXXGBDGGDDDDR",
    "XXXXBDDDDDDDR",
]
ROUTES = [
    ("R1", "I2", "I2 → I3 → H3 → H9 → H11", "H11", "上路；I2 红门进，H11 大本营"),
    ("R2", "D6", "D6 → G6 → G10 → H10 → H11", "H11", "左路；D6 红门进，H11 大本营"),
    ("R3", "P4", "P4 → L4 → L12 → H12", "H12", "右上；P4 红门进，H12 大本营"),
    ("R4", "P10", "P10 → I10 → I11 → H11", "H11", "右中；P10 红门进，H11 大本营"),
    ("R5", "P11", "P11 → M11 → M10 → H10 → H11", "H11", "右下；P11 红门进，H11 大本营"),
    ("R6", "P12", "P12 → H12", "H12", "最下横路；P12 红门进，H12 大本营"),
]

GREEN = "2F6B4F"
GOLD = "C9A227"
CREAM = "FFFDF6"
RED = "C00000"
BLUE = "4472C4"
HIGH = "70AD47"
GROUND = "F4B183"
WHITE = "FFFFFF"
GREY = "D9E2DC"

THIN = Side(style="thin", color="B7C6BE")
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)


def parse_legacy(ws):
    """从用户的 5 行/关布局读取：时间 路线 数量 [间隔]。"""
    events = []
    bad = []
    for level in range(1, 10):
        base = 13 + 6 * (level - 1)
        for off in range(1, 6):
            row = base + off
            label = ws.cell(row, 1).value
            enemy = TYPE_MAP.get(str(label).strip()) if label is not None else None
            if not enemy:
                continue
            for col in range(2, 18):
                value = ws.cell(row, col).value
                if value is None or str(value).strip() == "":
                    continue
                text = str(value).strip()
                parts = text.split()
                try:
                    if len(parts) < 3:
                        raise ValueError("需要 时间 路线 数量 [间隔] 四段")
                    time = float(parts[0])
                    route = ROUTE_MAP.get(parts[1], parts[1].upper())
                    count = int(float(parts[2]))
                    interval = float(parts[3]) if len(parts) > 3 else 0.0
                    if time < 0:
                        raise ValueError("时间不能为负")
                    if route not in ROUTE_IDS:
                        raise ValueError(f"路线必须是 R1-R6，读到 {parts[1]}")
                    if count <= 0:
                        raise ValueError("数量必须 >0")
                    if interval < 0:
                        raise ValueError("间隔不能为负")
                    events.append({
                        "battle": level,
                        "time": time,
                        "enemyId": enemy,
                        "count": count,
                        "routeId": route,
                        "interval": interval,
                        "source": ws.cell(row, col).coordinate,
                    })
                except Exception as exc:
                    bad.append((ws.cell(row, col).coordinate, text, str(exc)))
    events.sort(key=lambda e: (e["battle"], e["time"], e["source"]))
    return events, bad


def style_header(cell):
    cell.font = Font(bold=True, color=WHITE, size=10)
    cell.fill = PatternFill("solid", fgColor=GREEN)
    cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    cell.border = BORDER


def section(ws, row, text, end_col):
    ws.cell(row, 1, text)
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    c = ws.cell(row, 1)
    c.font = Font(bold=True, color=WHITE, size=11)
    c.fill = PatternFill("solid", fgColor=GOLD)
    c.alignment = Alignment(vertical="center")
    ws.row_dimensions[row].height = 24


def build_instructions(wb, bad):
    if "说明" in wb.sheetnames:
        del wb["说明"]
    ws = wb.create_sheet("说明", 0)
    ws.sheet_view.showGridLines = False
    widths = {"A": 4, "B": 10, "C": 26, "D": 88, "E": 30}
    for col, width in widths.items():
        ws.column_dimensions[col].width = width

    ws["A1"] = "永昌堡 · 关卡与数值工作版"
    ws.merge_cells("A1:E1")
    ws["A1"].font = Font(bold=True, size=20, color="1F3A2D")
    ws.row_dimensions[1].height = 34

    ws["A2"] = "出怪已改成扁平时间轴：一行就是一次“什么时间、出什么怪、几个、走哪条路”。不再有波次。"
    ws.merge_cells("A2:E2")
    ws["A2"].font = Font(size=10, color="4A5A52")
    ws["A2"].alignment = Alignment(wrap_text=True, vertical="center")
    ws.row_dimensions[2].height = 30

    section(ws, 4, "一、出怪怎么填（只改「出怪时间轴」）", 5)
    lines = [
        ("1", "一行 = 一个出怪指令。只填有数量的行；整行空着就忽略。"),
        ("2", "关卡：1–9。第 9 场是 Boss。"),
        ("3", "时间：从本场战斗开始算的秒数，0 = 开战立刻。"),
        ("4", "敌人ID：TANK / ASSASSIN / ARCHER / WARRIOR / SUPPORT / BOSS 六种。"),
        ("5", "数量：这一条出几个；必须是正整数。"),
        ("6", "路线ID：R1–R6；路线坐标见「地图」右侧。"),
        ("7", "间隔：数量 >1 时，两个敌人之间隔几秒；填 0 = 同时出。"),
        ("8", "同一时间可以有多行；出怪器按时间排序后依次处理。"),
        ("9", "BOSS 只能出现在第 9 场。普通场填 BOSS 会报错。"),
        ("10", "旧表 B18 的 `-1 O11` 无法解析（负时间、O11 不是路线），没有导入；需要的话请在新表重填。"),
    ]
    row = 5
    for num, text in lines:
        ws.cell(row, 1, num).alignment = Alignment(horizontal="center", vertical="top")
        ws.cell(row, 1).font = Font(bold=True, color=GOLD)
        ws.merge_cells(start_row=row, start_column=3, end_row=row, end_column=5)
        c = ws.cell(row, 3, text)
        c.alignment = Alignment(wrap_text=True, vertical="center")
        c.font = Font(size=10)
        ws.row_dimensions[row].height = 26
        row += 1

    section(ws, 17, "二、导出与校验", 5)
    cmds = [
        ("只校验", "python tools/export_design.py --xlsx 策划案/关卡设计_工作版.xlsx --out yongchang-killer/content/generated --check"),
        ("生成 JSON", "python tools/export_design.py --xlsx 策划案/关卡设计_工作版.xlsx --out yongchang-killer/content/generated"),
    ]
    row = 18
    for label, cmd in cmds:
        ws.cell(row, 1, label).font = Font(bold=True, size=9)
        ws.merge_cells(start_row=row, start_column=3, end_row=row, end_column=5)
        c = ws.cell(row, 3, cmd)
        c.font = Font(name="Consolas", size=9, color="1F3A2D")
        c.fill = PatternFill("solid", fgColor="F2F5F0")
        c.alignment = Alignment(wrap_text=True, vertical="center")
        ws.row_dimensions[row].height = 28
        row += 1

    section(ws, 22, "三、文件和边界", 5)
    notes = [
        "`策划案/关卡设计.xlsx` 是你的原始版本，保持不动，只作参考。",
        "`策划案/关卡设计_工作版.xlsx` 是本工作版；出怪和数值都改这个文件。",
        "`tools/export_design.py` 读工作版，生成 `content/generated/design.json`；Godot 只读 JSON。",
        "不要直接改 `design.json`；下次导出会覆盖。",
        "旧的 `build_design_workbook.py` 会重建整本工作簿并覆盖填写内容，不要日常运行。",
    ]
    row = 23
    for text in notes:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=5)
        c = ws.cell(row, 1, "· " + text)
        c.font = Font(size=10)
        c.alignment = Alignment(wrap_text=True, vertical="center")
        ws.row_dimensions[row].height = 24
        row += 1

    section(ws, 30, "四、工作表索引", 5)
    headers = ["工作表", "用途", "运行时数据", "备注"]
    for col, text in enumerate(headers, 1):
        style_header(ws.cell(31, col, text))
    ws.row_dimensions[31].height = 24
    rows = [
        ("关卡总表", "9 场战斗的补牌/行动点/部署位/商店/奖励", "是", ""),
        ("节点编排", "12 节点示例与公式校验", "否", "运行时按规则随机事件位置"),
        ("出怪时间轴", "扁平出怪：时间、敌人、数量、路线、间隔", "是", "本次重做的重点"),
        ("地图", "13×11 地形、红门、大本营、6 条路线", "是", "代码 R/B/G/D/X"),
        ("敌人数值", "5 种普通敌人 + 3 个 Boss 的基础数值", "是", "加号/减号已拆成基础/附加"),
        ("Boss数值", "Boss 技能、冷却、半血阶段、抽取权重", "是", "基础数值不重复"),
        ("人物数值", "32 张人物卡的基础数值、价格、盟约", "是", ""),
        ("经济与概率", "金币、行动点、价格、品质权重、奖励", "是", ""),
        ("盟约数值", "8 个盟约的每层效果与成员额外", "是", ""),
        ("事件", "8 个事件的代价、收益、可重复性", "是", ""),
        ("道具", "6 种道具的价格、时长、半径、效果", "是", ""),
        ("待补字段", "尚未确定的字段与影响", "否", "对应待补充内容清单"),
        ("字典", "下拉选项", "否", "隐藏表，勿删"),
    ]
    row = 32
    for values in rows:
        for col, value in enumerate(values, 1):
            c = ws.cell(row, col, value)
            c.font = Font(size=9)
            c.alignment = Alignment(wrap_text=True, vertical="center")
            c.border = BORDER
        ws.row_dimensions[row].height = 28
        row += 1

    section(ws, 47, "五、颜色", 5)
    legend = [
        ("墨绿", GREEN, "表头"),
        ("米白", CREAM, "可编辑输入区"),
        ("黄", "FCE8A6", "待定/需要确认"),
        ("红", "F4C7C3", "校验错误/必填缺失"),
        ("金", GOLD, "分组标题"),
    ]
    row = 48
    for label, color, meaning in legend:
        ws.cell(row, 1, "").fill = PatternFill("solid", fgColor=color)
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        ws.cell(row, 1).border = BORDER
        ws.cell(row, 3, label).font = Font(size=9)
        ws.cell(row, 4, meaning).font = Font(size=9)
        row += 1

    ws["A55"] = "2026-11-24 · 按用户原始框架重做：扁平时间轴，无波次。"
    ws.merge_cells("A55:E55")
    ws["A55"].font = Font(size=9, italic=True, color="6B7A72")
    return ws


def build_timeline(wb, events, bad):
    if "出怪时间轴" in wb.sheetnames:
        del wb["出怪时间轴"]
    ws = wb.create_sheet("出怪时间轴", 3)
    ws.sheet_view.showGridLines = False
    ws.sheet_properties.tabColor = GOLD

    widths = {"A": 8, "B": 10, "C": 15, "D": 8, "E": 9, "F": 10, "G": 46}
    for col, width in widths.items():
        ws.column_dimensions[col].width = width

    ws["A1"] = "出怪时间轴（无波次）"
    ws.merge_cells("A1:G1")
    ws["A1"].font = Font(bold=True, size=18, color="1F3A2D")
    ws.row_dimensions[1].height = 30
    ws["A2"] = "一行 = 一次出怪指令：到了「时间」，出「数量」个「敌人」，走「路线」。数量>1 时用「间隔」控制每个之间隔几秒。"
    ws.merge_cells("A2:G2")
    ws["A2"].font = Font(size=9, color="4A5A52")
    ws["A2"].alignment = Alignment(wrap_text=True, vertical="center")
    ws.row_dimensions[2].height = 30

    headers = ["关卡", "时间(s)", "敌人ID", "数量", "路线ID", "间隔(s)", "备注"]
    for col, text in enumerate(headers, 1):
        style_header(ws.cell(4, col, text))
    ws.row_dimensions[4].height = 30

    row = 5
    for event in events:
        values = [
            event["battle"], event["time"], event["enemyId"], event["count"],
            event["routeId"], event["interval"], f"旧表 {event['source']}",
        ]
        for col, value in enumerate(values, 1):
            c = ws.cell(row, col, value)
            c.font = Font(size=9)
            c.fill = PatternFill("solid", fgColor=CREAM)
            c.border = BORDER
            c.alignment = Alignment(horizontal="center" if col != 7 else "left", vertical="center")
        row += 1

    # 留足空行，方便继续加；不要合并单元格。
    for r in range(row, 305):
        for col in range(1, 8):
            c = ws.cell(r, col)
            c.border = BORDER
            c.fill = PatternFill("solid", fgColor=CREAM)
            c.font = Font(size=9)
            c.alignment = Alignment(horizontal="center" if col != 7 else "left", vertical="center")
        ws.row_dimensions[r].height = 20

    ws.freeze_panes = "A5"
    ws.auto_filter.ref = "A4:G304"

    dv_level = DataValidation(type="whole", operator="between", formula1="1", formula2="9", allow_blank=True)
    dv_level.error = "关卡必须是 1–9"
    dv_level.errorTitle = "关卡"
    ws.add_data_validation(dv_level)
    dv_level.add("A5:A304")

    dv_enemy = DataValidation(type="list", formula1='"TANK,ASSASSIN,ARCHER,WARRIOR,SUPPORT,BOSS"', allow_blank=True)
    dv_enemy.error = "敌人只能是 TANK/ASSASSIN/ARCHER/WARRIOR/SUPPORT/BOSS"
    dv_enemy.errorTitle = "敌人ID"
    ws.add_data_validation(dv_enemy)
    dv_enemy.add("C5:C304")

    dv_route = DataValidation(type="list", formula1='"R1,R2,R3,R4,R5,R6"', allow_blank=True)
    dv_route.error = "路线只能是 R1–R6"
    dv_route.errorTitle = "路线ID"
    ws.add_data_validation(dv_route)
    dv_route.add("E5:E304")

    dv_count = DataValidation(type="whole", operator="greaterThan", formula1="0", allow_blank=True)
    dv_count.error = "数量必须 >0"
    dv_count.errorTitle = "数量"
    ws.add_data_validation(dv_count)
    dv_count.add("D5:D304")

    # 备注列加宽，并把旧表无法解析的项提示在第一行空白处。
    note_row = 306
    ws.cell(note_row, 1, "旧表无法解析的项：")
    ws.cell(note_row, 1).font = Font(bold=True, size=9, color=RED)
    if bad:
        for i, (coord, text, reason) in enumerate(bad):
            ws.cell(note_row + 1 + i, 1, f"{coord}: {text} — {reason}")
            ws.merge_cells(start_row=note_row + 1 + i, start_column=1, end_row=note_row + 1 + i, end_column=7)
            ws.cell(note_row + 1 + i, 1).font = Font(size=9, color=RED)
    else:
        ws.cell(note_row + 1, 1, "无")
        ws.cell(note_row + 1, 1).font = Font(size=9, color="6B7A72")
    return ws


def update_map(wb):
    ws = wb["地图"]
    fills = {"R": RED, "B": BLUE, "G": HIGH, "D": GROUND, "X": WHITE}
    for r, line in enumerate(MAP_GRID, 2):
        for c, code in enumerate(line, 4):
            cell = ws.cell(r, c, code)
            cell.fill = PatternFill("solid", fgColor=fills[code])
            cell.font = Font(
                bold=code in ("R", "B"), size=10,
                color=WHITE if code in ("R", "B") else "1F3A2D",
            )
            cell.alignment = Alignment(horizontal="center", vertical="center")
            cell.border = BORDER
    ws["B4"] = "MAP_YONGCHANG"
    ws["B5"] = "永昌堡"
    ws["B6"] = 13
    ws["B7"] = 11
    ws["B8"] = "D2"
    ws["B9"] = "H11,H12"

    # 路线表：表头 R2:V2，数据 R3:V8。
    for r in range(3, 9):
        for c in range(18, 23):
            ws.cell(r, c).value = None
    for i, (rid, start, path, end, note) in enumerate(ROUTES, 3):
        ws.cell(i, 18, rid).font = Font(bold=True, size=9)
        ws.cell(i, 19, start).font = Font(size=9)
        ws.cell(i, 20, path).font = Font(size=9)
        ws.cell(i, 21, end).font = Font(size=9)
        ws.cell(i, 22, note).font = Font(size=9)
        for c in range(18, 23):
            ws.cell(i, c).border = BORDER
            ws.cell(i, c).alignment = Alignment(vertical="center", wrap_text=(c == 22))
    ws["A20"] = "改格子的字母即可改地形；不要合并地图格。路线表在右侧，以这里为准。"
    ws.merge_cells("A20:F22")
    ws["A20"].font = Font(size=9, color="6B7A72")
    ws["A20"].alignment = Alignment(wrap_text=True, vertical="top")


def update_progression(wb):
    ws = wb["关卡总表"]
    ws["O3"] = "出怪事件数"
    ws["P3"] = "敌人总数"
    for r in range(4, 13):
        ws.cell(r, 15, f"=COUNTIFS('出怪时间轴'!$A:$A,$A{r})")
        ws.cell(r, 16, f"=SUMIFS('出怪时间轴'!$D:$D,'出怪时间轴'!$A:$A,$A{r})")
        for c in (15, 16):
            ws.cell(r, c).number_format = "0"


def main():
    if "--force" not in sys.argv:
        raise SystemExit(
            "已停用：这是一次性迁移脚本，会从用户原版重建工作版并覆盖已填内容。\n"
            "日常请只编辑 `策划案/关卡设计_工作版.xlsx` 的 `出怪时间轴`，再运行 export_design.py。\n"
            "确需重做迁移，加 --force。"
        )
    if not LEGACY.exists():
        raise SystemExit(f"缺少用户原始版本: {LEGACY}")
    source = load_workbook(LEGACY, data_only=False)
    events, bad = parse_legacy(source["Sheet1"])
    print(f"legacy events: {len(events)}, invalid: {len(bad)}")
    for item in bad:
        print("  invalid", item)

    wb = load_workbook(TARGET, data_only=False)
    for name in ("出怪", "波次候选"):
        if name in wb.sheetnames:
            del wb[name]
    build_instructions(wb, bad)
    build_timeline(wb, events, bad)
    update_map(wb)
    update_progression(wb)
    wb.save(TARGET)
    print(f"saved: {TARGET}")


if __name__ == "__main__":
    main()
