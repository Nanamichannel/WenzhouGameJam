# -*- coding: utf-8 -*-
"""【旧版·已停用】生成波次版《关卡设计》模板。

现行出怪是扁平时间轴，不再使用本脚本生成的 `出怪`/`波次候选` 表。
本脚本默认拒绝运行，避免覆盖 `策划案/关卡设计_工作版.xlsx` 或用户原版。

仅供追溯旧结构：
  python tools/build_design_workbook.py --force-legacy
输出：
  策划案/关卡设计_模板.xlsx
"""

from __future__ import annotations

import os
import sys
from datetime import datetime

from openpyxl import Workbook
from openpyxl.comments import Comment
from openpyxl.formatting.rule import FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from design_data import (  # noqa: E402
    ACTION_COSTS,
    BOSSES,
    CARDS,
    ENEMIES,
    EVENTS,
    GAPS,
    GLOBAL_PARAMS,
    ITEMS,
    MAP_GRID,
    NODE_LAYOUT,
    PACTS,
    PRICES,
    PROGRESSION,
    QUALITY_WEIGHTS,
    REWARDS,
    ROUTES,
    WAVE_CANDIDATES,
)

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "策划案", "关卡设计_模板.xlsx")

# ---------- palette ----------
INK = "1F2A24"
PAPER = "F7F4EA"
INPUT = "FFFDF6"
JADE = "2F6B4F"
JADE_LIGHT = "DCE8DD"
VERMILION = "B23A2E"
GOLD = "C9A227"
GOLD_LIGHT = "F3E6BF"
MUTED = "6B7268"
GRID = "D8D2C4"
RED_FILL = "F4C7C3"
YELLOW_FILL = "FCE8A6"
BLUE_FILL = "D7E6F2"
GREEN_FILL = "9CCB79"
ORANGE_FILL = "F2C9A0"
BASE_BLUE = "2F6FA8"

FONT = "微软雅黑"
TITLE_FONT = Font(name=FONT, size=20, bold=True, color=INK)
SUBTITLE_FONT = Font(name=FONT, size=10, color=MUTED)
SECTION_FONT = Font(name=FONT, size=11, bold=True, color="FFFFFF")
HEADER_FONT = Font(name=FONT, size=10, bold=True, color="FFFFFF")
BODY_FONT = Font(name=FONT, size=10, color=INK)
SMALL_FONT = Font(name=FONT, size=9, color=MUTED)
BOLD_FONT = Font(name=FONT, size=10, bold=True, color=INK)

THIN = Side(style="thin", color=GRID)
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)
TOP_MEDIUM = Border(left=THIN, right=THIN, top=Side(style="medium", color=JADE), bottom=THIN)

CENTER = Alignment(horizontal="center", vertical="center", wrap_text=True)
LEFT = Alignment(horizontal="left", vertical="center", wrap_text=True)
TOP = Alignment(horizontal="left", vertical="top", wrap_text=True)


def fill(color: str) -> PatternFill:
    return PatternFill(start_color=color, end_color=color, fill_type="solid")


def setup_sheet(ws, tab_color: str, title: str, subtitle: str, end_col: int, subtitle_end_col: int | None = None):
    ws.sheet_view.showGridLines = False
    ws.sheet_properties.tabColor = tab_color
    ws.merge_cells(start_row=1, start_column=1, end_row=1, end_column=end_col)
    c = ws.cell(row=1, column=1, value=title)
    c.font = TITLE_FONT
    c.alignment = Alignment(horizontal="left", vertical="center")
    ws.row_dimensions[1].height = 32

    if subtitle_end_col is None:
        subtitle_end_col = end_col
    ws.merge_cells(start_row=2, start_column=1, end_row=2, end_column=subtitle_end_col)
    c = ws.cell(row=2, column=1, value=subtitle)
    c.font = SUBTITLE_FONT
    c.alignment = LEFT
    ws.row_dimensions[2].height = 34

    ws.page_setup.orientation = "landscape"
    ws.page_setup.fitToWidth = 1
    ws.page_setup.fitToHeight = 0
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.page_margins.left = ws.page_margins.right = 0.3
    ws.page_margins.top = ws.page_margins.bottom = 0.4


def header_row(ws, row: int, headers: list[str], height: int = 34):
    for idx, text in enumerate(headers, start=1):
        c = ws.cell(row=row, column=idx, value=text)
        c.font = HEADER_FONT
        c.fill = fill(JADE)
        c.alignment = CENTER
        c.border = BORDER
    ws.row_dimensions[row].height = height


def style_table(ws, first_row: int, last_row: int, first_col: int, last_col: int,
                number_formats: dict[int, str] | None = None, zebra: bool = True,
                top_medium_rows: set[int] | None = None):
    number_formats = number_formats or {}
    top_medium_rows = top_medium_rows or set()
    for r in range(first_row, last_row + 1):
        for c in range(first_col, last_col + 1):
            cell = ws.cell(row=r, column=c)
            cell.font = BODY_FONT
            cell.alignment = LEFT
            cell.border = TOP_MEDIUM if r in top_medium_rows else BORDER
            if c in number_formats:
                cell.number_format = number_formats[c]
            if zebra and (r - first_row) % 2 == 1:
                cell.fill = fill(INPUT)
        ws.row_dimensions[r].height = max(ws.row_dimensions[r].height or 0, 24)


def section(ws, row: int, text: str, end_col: int):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    c = ws.cell(row=row, column=1, value=text)
    c.font = SECTION_FONT
    c.fill = fill(GOLD)
    c.alignment = Alignment(horizontal="left", vertical="center")
    ws.row_dimensions[row].height = 24


def note(ws, row: int, text: str, end_col: int, height: int = 30, color: str = MUTED):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    c = ws.cell(row=row, column=1, value=text)
    c.font = Font(name=FONT, size=9, color=color)
    c.alignment = TOP
    ws.row_dimensions[row].height = height


def widths(ws, mapping: dict[int, float]):
    for col, width in mapping.items():
        ws.column_dimensions[get_column_letter(col)].width = width


def add_list_dv(ws, formula: str, ref: str, prompt: str = ""):
    dv = DataValidation(type="list", formula1=formula, allow_blank=True, showDropDown=False)
    dv.error = "请从下拉列表中选择有效值。"
    dv.errorTitle = "无效值"
    if prompt:
        dv.prompt = prompt
        dv.promptTitle = "选择"
    ws.add_data_validation(dv)
    dv.add(ref)


def add_whole_dv(ws, ref: str, minimum: int = 0, maximum: int = 9999, prompt: str = ""):
    dv = DataValidation(type="whole", operator="between", formula1=str(minimum),
                        formula2=str(maximum), allow_blank=True)
    dv.error = f"请输入 {minimum} 到 {maximum} 的整数。"
    dv.errorTitle = "无效数值"
    if prompt:
        dv.prompt = prompt
        dv.promptTitle = "输入"
    ws.add_data_validation(dv)
    dv.add(ref)


def add_decimal_dv(ws, ref: str, minimum: float = 0, maximum: float = 9999, prompt: str = ""):
    dv = DataValidation(type="decimal", operator="between", formula1=str(minimum),
                        formula2=str(maximum), allow_blank=True)
    dv.error = f"请输入 {minimum} 到 {maximum} 的数值。"
    dv.errorTitle = "无效数值"
    if prompt:
        dv.prompt = prompt
        dv.promptTitle = "输入"
    ws.add_data_validation(dv)
    dv.add(ref)


def add_comment(ws, row: int, col: int, text: str):
    c = ws.cell(row=row, column=col)
    c.comment = Comment(text, "设计表")
    c.comment.width = 320
    c.comment.height = 120


def desc_header(ws, row: int, end_col: int = 5):
    for j, text in ((1, "参数"), (2, "值")):
        c = ws.cell(row=row, column=j, value=text)
        c.font = HEADER_FONT
        c.fill = fill(JADE)
        c.alignment = CENTER
        c.border = BORDER
    ws.merge_cells(start_row=row, start_column=3, end_row=row, end_column=end_col)
    c = ws.cell(row=row, column=3, value="说明")
    c.font = HEADER_FONT
    c.fill = fill(JADE)
    c.alignment = CENTER
    c.border = BORDER
    ws.row_dimensions[row].height = 28


def desc_row(ws, row: int, label, value, desc: str, end_col: int = 5, zebra: bool = False):
    bg = INPUT if zebra else PAPER
    a = ws.cell(row=row, column=1, value=label)
    b = ws.cell(row=row, column=2, value=value)
    ws.merge_cells(start_row=row, start_column=3, end_row=row, end_column=end_col)
    c = ws.cell(row=row, column=3, value=desc)
    for cell, align in ((a, LEFT), (b, CENTER), (c, LEFT)):
        cell.font = BODY_FONT
        cell.border = BORDER
        cell.alignment = align
        cell.fill = fill(bg)
    ws.row_dimensions[row].height = 24


def build():
    wb = Workbook()
    wb.remove(wb.active)

    # ============================================================
    # 说明
    # ============================================================
    ws = wb.create_sheet("说明")
    setup_sheet(ws, GOLD, "永昌堡 · 关卡与数值设计",
                "Godot 4.7 / 单机 2D / 一局 12 节点：8 普通战斗 + 3 事件 + 1 Boss。"
                "本工作簿是关卡与数值的唯一编辑入口；Godot 只读导出的 JSON。", 4)
    widths(ws, {1: 24, 2: 34, 3: 66, 4: 26})

    section(ws, 4, "一、这份表怎么用", 4)
    lines = [
        "1. 先看 `关卡总表`，确认 9 场战斗的补牌、行动点、部署位、商店、战后选卡。",
        "2. 在 `地图` 改地形、红门/大本营、路线；坐标用 Excel 单元格地址（如 I2、H11）。",
        "3. 在 `出怪` 填每关的波次、敌人、路线、时间、数量、间隔。数量留空 = 该行不启用。",
        "4. 在 `敌人数值`、`Boss数值`、`人物数值`、`经济与概率`、`盟约数值`、`事件`、`道具` 改数值。",
        "5. 改完运行导出工具，生成 JSON；Godot 启动时加载 JSON。不要直接改 JSON。",
    ]
    for i, text in enumerate(lines, start=5):
        note(ws, i, text, 4, height=26)

    section(ws, 11, "二、工作表索引", 4)
    header_row(ws, 12, ["工作表", "用途", "运行时数据", "备注"])
    index_rows = [
        ("关卡总表", "9 场战斗的补牌/行动点/部署位/商店/奖励", "是", ""),
        ("节点编排", "12 节点示例与合法性检查", "否", "运行时可按规则随机事件位"),
        ("地图", "13×11 地形、红门、大本营、6 条路线", "是", "代码 R/B/G/D/X"),
        ("出怪", "每关波次、敌人、路线、时间、数量、间隔", "是", "本次重做的重点"),
        ("敌人数值", "5 种普通敌人 + 3 个 Boss 的基础数值", "是", ""),
        ("Boss数值", "Boss 技能、冷却、半血阶段、抽取权重", "是", "基础数值不重复"),
        ("人物数值", "32 张人物卡的基础数值、价格、盟约", "是", ""),
        ("经济与概率", "金币、行动点、价格、品质权重、奖励", "是", ""),
        ("盟约数值", "8 个盟约的每层效果与成员额外", "是", ""),
        ("事件", "8 个事件的代价、收益、可重复性", "是", ""),
        ("道具", "6 种道具的价格、时长、半径、效果", "是", ""),
        ("波次候选", "原稿 C06/C07 候选组合", "否", "只作参考"),
        ("待补字段", "尚未确定的字段与影响范围", "否", "对应待补充内容清单"),
        ("字典", "下拉选项", "否", "隐藏表，勿删"),
    ]
    for i, row in enumerate(index_rows, start=13):
        for j, val in enumerate(row, start=1):
            c = ws.cell(row=i, column=j, value=val)
            c.font = BODY_FONT
            c.border = BORDER
            c.alignment = LEFT if j != 3 else CENTER
            c.fill = fill(INPUT if (i - 13) % 2 else PAPER)
        ws.row_dimensions[i].height = 40

    section(ws, 28, "三、改出怪的最短路径", 4)
    steps = [
        "① 在 `关卡总表` 找到战斗序号 1-9；第 9 场是 Boss。",
        "② 在 `出怪` 找到同一关卡的 8 行块。前 5 行已预填 5 种敌人，后面 3 行是空位。",
        "③ 填 `波次`、`波次触发`、`敌人ID`、`路线ID`、`相对时间`、`数量`、`间隔`。",
        "④ 同一波次的触发只需在该波第一行填写；其余行留空。不同波次用不同 `波次` 数字。",
        "⑤ 需要更多批次时，在关卡块内插入整行，复制格式；`数量` 留空的行不会导出。",
        "⑥ 运行 `python tools/export_design.py --xlsx 策划案/关卡设计.xlsx --out yongchang-killer/content/generated`。",
    ]
    for i, text in enumerate(steps, start=29):
        note(ws, i, text, 4, height=26)

    section(ws, 35, "四、出怪字段约定", 4)
    header_row(ws, 36, ["字段", "含义", "示例 / 取值", "必填"])
    field_rows = [
        ("关卡", "战斗序号 1-9", "1 / 9", "是"),
        ("波次", "同一关内从 1 开始；同波多行共享触发", "1", "是"),
        ("波次触发", "该波何时开始；同波只填第一行", "指定时间 / 上波清空 / 上波开始后 / Boss血量 / 手动", "是"),
        ("触发参数", "指定时间=秒；上波清空/开始后=延迟秒；Boss血量=0-1", "0 / 3 / 0.5", "视触发"),
        ("敌人ID", "见 `敌人数值`；Boss 关用 @boss", "WARRIOR / @boss", "是"),
        ("路线ID", "见 `地图` 路线表；路线决定出怪口和行进路径", "R1 / R6", "是"),
        ("出怪口", "留空=路线起点；也可显式指定红门", "D2 / I2", "否"),
        ("相对时间", "从本波开始算的秒数；0=波开始立刻", "0 / 5 / 12.5", "是"),
        ("数量", "这一批的总个数；留空=整行不启用", "3 / 12", "是"),
        ("间隔", "同一批相邻两个的秒数；1 个时可填 0", "0 / 1.5 / 2", "是"),
        ("最大存活", "这一批同时最多存活数；0=不限", "0 / 3", "否"),
        ("倍率", "生命/攻击/移速/攻速乘区；1=原值", "1.0 / 1.2", "否"),
        ("附加技能", "逗号分隔的技能 ID；没有就留空", "SKILL_ENRAGE", "否"),
        ("标签", "逗号分隔；用于变异/精英标记", "精英,变异", "否"),
    ]
    for i, row in enumerate(field_rows, start=37):
        for j, val in enumerate(row, start=1):
            c = ws.cell(row=i, column=j, value=val)
            c.font = BODY_FONT
            c.border = BORDER
            c.alignment = LEFT
            c.fill = fill(INPUT if (i - 37) % 2 else PAPER)
            if j == 4:
                c.alignment = CENTER
        ws.row_dimensions[i].height = 44

    section(ws, 52, "五、示例（只演示格式，不要把示例当最终数值）", 4)
    # 说明表只有 4 列，示例表用 A:D 放紧凑文本，避免撑出无数据的表头。
    ws.merge_cells("A54:D54")
    c = ws.cell(row=54, column=1, value=(
        "第1关 / 波次1 / 指定时间 0 / WARRIOR / R1 / 相对时间 0 / 数量 3 / 间隔 1.5\n"
        "第1关 / 波次1 / （触发留空） / ARCHER / R1 / 相对时间 6 / 数量 2 / 间隔 2\n"
        "第1关 / 波次2 / 上波清空 3 / TANK / R2 / 相对时间 0 / 数量 1 / 间隔 0"
    ))
    c.font = Font(name="Consolas", size=9, color=INK)
    c.alignment = TOP
    c.fill = fill(PAPER)
    c.border = BORDER
    ws.row_dimensions[54].height = 62

    section(ws, 56, "六、导出与校验", 4)
    export_lines = [
        "导出：`python tools/export_design.py --xlsx 策划案/关卡设计.xlsx --out yongchang-killer/content/generated`",
        "只校验：`python tools/export_design.py --xlsx 策划案/关卡设计.xlsx --out yongchang-killer/content/generated --check`",
        "校验会检查：关卡 1-9、数量>0、间隔>=0、敌人/路线/出怪口存在、Boss 只在第 9 场、@boss 只能第 9 场。",
        "有错误时导出停止；警告会写进 `validation_report.txt`，不影响其他表。",
    ]
    for i, text in enumerate(export_lines, start=57):
        note(ws, i, text, 4, height=28)

    section(ws, 62, "七、颜色与状态", 4)
    legend = [
        ("深绿", "表头", JADE),
        ("米白", "可编辑输入区", INPUT),
        ("黄色", "待定/需要确认", YELLOW_FILL),
        ("红色", "校验错误/必填缺失", RED_FILL),
        ("金色", "分组标题", GOLD),
    ]
    for i, (name, meaning, color) in enumerate(legend, start=63):
        c = ws.cell(row=i, column=1, value=name)
        c.fill = fill(color)
        c.font = BODY_FONT
        c.border = BORDER
        c.alignment = CENTER
        ws.cell(row=i, column=2, value=meaning).font = BODY_FONT
        ws.cell(row=i, column=2).alignment = LEFT
        ws.merge_cells(start_row=i, start_column=2, end_row=i, end_column=4)

    section(ws, 69, "八、版本", 4)
    note(ws, 70, "2026-11-24 重建：单线 12 节点、8 普通 + 3 事件 + 1 Boss、商店 3/5/7、出怪独立表。"
                 " 数值来自《完整游戏策划案.md》；待定字段见 `待补字段`。", 4, height=44)

    # ============================================================
    # 关卡总表
    # ============================================================
    ws = wb.create_sheet("关卡总表")
    setup_sheet(ws, VERMILION, "关卡总表",
                "9 场战斗的节奏。商店不占节点，只在第 3/5/7 场准备阶段开放。"
                " 第 9 场是 Boss；事件节点不计入战斗序号。", 17)
    headers = ["战斗序号", "节点类型", "基础补牌目标", "行动点", "部署位", "商店", "战后选卡轮数",
               "胜利基础金币", "大本营无伤奖励", "友方塔无伤奖励", "奖励基数上限",
               "地图ID", "遭遇ID", "敌人数量上限", "出怪批次数", "出怪总数", "备注"]
    header_row(ws, 3, headers, 50)
    for i, row in enumerate(PROGRESSION, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
        ws.cell(row=i, column=15, value=f'=COUNTIFS(出怪!$A:$A,$A{i},出怪!$J:$J,">0")')
        ws.cell(row=i, column=16, value=f'=SUMIFS(出怪!$J:$J,出怪!$A:$A,$A{i})')
    style_table(ws, 4, 12, 1, 17, number_formats={
        1: "0", 3: "0", 4: "0", 5: "0", 7: "0", 8: "0", 9: "0", 10: "0",
        11: "0", 14: "0", 15: "0", 16: "0",
    })
    widths(ws, {1: 12, 2: 12, 3: 10, 4: 8, 5: 8, 6: 7, 7: 10, 8: 11, 9: 12,
                10: 13, 11: 11, 12: 20, 13: 10, 14: 11, 15: 10, 16: 9, 17: 36})
    ws.freeze_panes = "B4"
    ws.auto_filter.ref = "A3:Q12"
    for i in range(4, 13):
        ws.cell(row=i, column=2).alignment = CENTER
        ws.cell(row=i, column=6).alignment = CENTER
    add_list_dv(ws, '"普通,Boss"', "B4:B12")
    add_whole_dv(ws, "D4:D12", 0, 99)
    add_whole_dv(ws, "E4:E12", 0, 99)
    add_list_dv(ws, '"是,否"', "F4:F12")

    section(ws, 15, "节点规则", 17)
    for j, text in ((1, "规则"), (2, "值"), (4, "说明")):
        c = ws.cell(row=16, column=j, value=text)
        c.font = HEADER_FONT
        c.fill = fill(JADE)
        c.alignment = CENTER
        c.border = BORDER
    ws.merge_cells("B16:C16")
    ws.merge_cells("D16:Q16")
    rules = [
        ("总节点数", 12, "单线，无分支"),
        ("普通战斗", 8, "第 1-8 次战斗"),
        ("事件", 3, "不重复、不相邻"),
        ("Boss", 1, "第 9 次战斗，节点最后"),
        ("事件位置", "运行时生成", "从合法空位随机；`节点编排` 只是示例"),
        ("商店", "不占节点", "第 3/5/7 场准备阶段开放"),
        ("Boss 池", "A/B/C 按权重", "进关前可查看"),
    ]
    for i, (a, b, c) in enumerate(rules, start=17):
        ws.cell(row=i, column=1, value=a).font = BOLD_FONT
        ws.merge_cells(start_row=i, start_column=2, end_row=i, end_column=3)
        ws.cell(row=i, column=2, value=b).font = BODY_FONT
        ws.merge_cells(start_row=i, start_column=4, end_row=i, end_column=17)
        ws.cell(row=i, column=4, value=c).font = BODY_FONT
        for col in (1, 2, 4):
            ws.cell(row=i, column=col).border = BORDER
            ws.cell(row=i, column=col).alignment = LEFT
            ws.cell(row=i, column=col).fill = fill(PAPER if (i - 17) % 2 == 0 else INPUT)
        ws.row_dimensions[i].height = 28

    # ============================================================
    # 节点编排
    # ============================================================
    ws = wb.create_sheet("节点编排")
    setup_sheet(ws, GOLD, "节点编排（示例）",
                "示例：战斗 1,2,4,5,7,9,10,11；事件 3,6,8；Boss 12。"
                " 运行时可以从合法空位随机抽 3 个不相邻事件位；本表用于检查规则。", 6)
    header_row(ws, 3, ["节点序号", "节点类型", "战斗序号", "事件ID", "备注", "校验"])
    for i, row in enumerate(NODE_LAYOUT, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 15, 1, 5, number_formats={1: "0", 3: "0"})
    widths(ws, {1: 10, 2: 10, 3: 12, 4: 12, 5: 36, 6: 20})
    checks = [
        "=IF(COUNTIF($B$4:$B$15,\"战斗\")=8,\"战斗数 OK\",\"战斗数错误\")",
        "=IF(COUNTIF($B$4:$B$15,\"事件\")=3,\"事件数 OK\",\"事件数错误\")",
        "=IF($B$15=\"Boss\",\"Boss 在最后\",\"Boss 位置错误\")",
        "=IF(SUMPRODUCT(($B$4:$B$14=\"事件\")*($B$5:$B$15=\"事件\"))=0,\"事件不相邻 OK\",\"事件相邻错误\")",
    ]
    for i, formula in enumerate(checks, start=4):
        c = ws.cell(row=i, column=6, value=formula)
        c.font = BOLD_FONT
        c.border = BORDER
        c.alignment = LEFT
        c.fill = fill(GOLD_LIGHT)
    add_list_dv(ws, '"战斗,事件,Boss"', "B4:B15")
    add_whole_dv(ws, "C4:C15", 0, 9)
    add_list_dv(ws, '"随机,A,B,C,D,E,F,G,H"', "D4:D15")

    # ============================================================
    # 地图
    # ============================================================
    ws = wb.create_sheet("地图")
    setup_sheet(ws, JADE, "永昌堡 · 战斗地图",
                "13×11 格，数据区 D2:P12。代码 R/B/G/D/X；右侧为路线表。",
                3, subtitle_end_col=2)
    widths(ws, {1: 15, 2: 20, 3: 5, **{c: 6.6 for c in range(4, 17)}, 17: 2,
                18: 10, 19: 8, 20: 34, 21: 8, 22: 30})
    for r in range(2, 13):
        ws.row_dimensions[r].height = 34

    # 列/行标签
    for idx, col in enumerate(range(4, 17)):
        c = ws.cell(row=1, column=col, value=get_column_letter(idx + 1))
        c.font = SMALL_FONT
        c.alignment = CENTER
    for idx, row in enumerate(range(2, 13)):
        c = ws.cell(row=row, column=3, value=idx + 1)
        c.font = SMALL_FONT
        c.alignment = CENTER

    fills = {
        "R": (VERMILION, "FFFFFF"),
        "B": (BASE_BLUE, "FFFFFF"),
        "G": (GREEN_FILL, INK),
        "D": (ORANGE_FILL, INK),
        "X": (INPUT, "B8B2A6"),
    }
    for r_idx, line in enumerate(MAP_GRID, start=2):
        for c_idx, code in enumerate(line, start=4):
            c = ws.cell(row=r_idx, column=c_idx, value=code)
            bg, fg = fills[code]
            c.fill = fill(bg)
            c.font = Font(name=FONT, size=9, bold=code in "RB", color=fg)
            c.alignment = CENTER
            c.border = Border(left=Side(style="thin", color="FFFFFF"),
                              right=Side(style="thin", color="FFFFFF"),
                              top=Side(style="thin", color="FFFFFF"),
                              bottom=Side(style="thin", color="FFFFFF"))

    # 元数据
    meta = [
        ("地图ID", "MAP_YONGCHANG"),
        ("地图名称", "永昌堡"),
        ("列数", 13),
        ("行数", 11),
        ("起始单元格", "D2"),
        ("大本营", "H11,H12"),
    ]
    for i, (k, v) in enumerate(meta, start=4):
        ws.cell(row=i, column=1, value=k).font = BOLD_FONT
        ws.cell(row=i, column=2, value=v).font = BODY_FONT
        for col in (1, 2):
            ws.cell(row=i, column=col).border = BORDER
            ws.cell(row=i, column=col).alignment = LEFT
            ws.cell(row=i, column=col).fill = fill(PAPER)
    ws.merge_cells("A20:F22")
    c = ws.cell(row=20, column=1, value="改格子的字母即可改地形；不要合并地图格。路线表在右侧。")
    c.font = SMALL_FONT
    c.alignment = TOP

    # 路线表
    route_headers = ["路线ID", "起点", "路径", "终点", "说明"]
    for j, h in enumerate(route_headers, start=18):
        c = ws.cell(row=2, column=j, value=h)
        c.font = HEADER_FONT
        c.fill = fill(JADE)
        c.alignment = CENTER
        c.border = BORDER
    for i, route in enumerate(ROUTES, start=3):
        for j, val in enumerate(route, start=18):
            c = ws.cell(row=i, column=j, value=val)
            c.font = BODY_FONT
            c.alignment = LEFT
            c.border = BORDER
            c.fill = fill(INPUT if i % 2 else PAPER)
        ws.row_dimensions[i].height = 30

    # 图例（竖排，避免横向挤在地图列宽里）
    ws.cell(row=13, column=1, value="图例").font = BOLD_FONT
    legend = [("R", "红门/出怪口"), ("B", "大本营"), ("G", "高台"),
              ("D", "地面"), ("X", "不可部署/不可通行")]
    for i, (code, text) in enumerate(legend, start=14):
        c = ws.cell(row=i, column=1, value=code)
        bg, fg = fills[code]
        c.fill = fill(bg)
        c.font = Font(name=FONT, size=9, bold=code in "RB", color=fg)
        c.alignment = CENTER
        c.border = BORDER
        ws.merge_cells(start_row=i, start_column=2, end_row=i, end_column=3)
        t = ws.cell(row=i, column=2, value=text)
        t.font = BODY_FONT
        t.alignment = LEFT
        t.border = BORDER
        ws.row_dimensions[i].height = 24

    # ============================================================
    # 出怪
    # ============================================================
    ws = wb.create_sheet("出怪")
    setup_sheet(ws, VERMILION, "出怪表",
                "一行 = 一个连续出怪批次。`数量` 留空 = 该行不启用。"
                " 波次触发只在该波第一行填写；相对时间从本波开始计算。", 19)
    headers = ["关卡", "波次", "波次触发", "触发参数", "敌人ID", "名称", "路线ID", "出怪口",
               "相对时间(s)", "数量", "间隔(s)", "最大存活", "生命倍率", "攻击倍率",
               "移速倍率", "攻速倍率", "附加技能", "标签", "备注"]
    header_row(ws, 3, headers, 44)
    widths(ws, {1: 6, 2: 6, 3: 12, 4: 10, 5: 14, 6: 14, 7: 8, 8: 8, 9: 10, 10: 8,
                11: 8, 12: 8, 13: 9, 14: 9, 15: 9, 16: 9, 17: 16, 18: 12, 19: 30})

    enemy_order = ["TANK", "ASSASSIN", "ARCHER", "WARRIOR", "SUPPORT"]
    top_rows = set()
    row = 4
    for level in range(1, 10):
        top_rows.add(row)
        for k in range(8):
            ws.cell(row=row, column=1, value=level)
            if k < 5:
                ws.cell(row=row, column=2, value=1)
                if k == 0:
                    ws.cell(row=row, column=3, value="指定时间")
                    ws.cell(row=row, column=4, value=0)
                ws.cell(row=row, column=5, value=enemy_order[k])
                ws.cell(row=row, column=6, value=f'=IFERROR(VLOOKUP($E{row},字典!$A$2:$B$10,2,FALSE),"")')
                ws.cell(row=row, column=9, value=0)
                ws.cell(row=row, column=10, value=None)
                ws.cell(row=row, column=11, value=0)
                ws.cell(row=row, column=12, value=0)
                for col in range(13, 17):
                    ws.cell(row=row, column=col, value=1)
            row += 1
    style_table(ws, 4, 75, 1, 19, number_formats={
        1: "0", 2: "0", 4: "0.0", 9: "0.0", 10: "0", 11: "0.0", 12: "0",
        13: "0.00", 14: "0.00", 15: "0.00", 16: "0.00",
    }, top_medium_rows=top_rows)
    # 关卡列视觉分块
    for r in range(4, 76):
        c = ws.cell(row=r, column=1)
        c.font = BOLD_FONT
        c.alignment = CENTER
        c.fill = fill(JADE_LIGHT)
    ws.freeze_panes = "D4"
    ws.auto_filter.ref = "A3:S75"

    add_list_dv(ws, '"1,2,3,4,5,6,7,8,9"', "A4:A75")
    add_whole_dv(ws, "B4:B75", 1, 99)
    add_list_dv(ws, "=字典!$E$2:$E$7", "C4:C75")
    add_list_dv(ws, "=字典!$A$2:$A$10", "E4:E75")
    add_list_dv(ws, "=字典!$C$2:$C$7", "G4:G75")
    add_list_dv(ws, "=字典!$G$2:$G$7", "H4:H75")
    add_whole_dv(ws, "J4:J75", 0, 999)
    add_decimal_dv(ws, "D4:D75", 0, 9999)
    add_decimal_dv(ws, "I4:I75", 0, 9999)
    add_decimal_dv(ws, "K4:K75", 0, 9999)
    add_decimal_dv(ws, "L4:L75", 0, 999)
    for col in "MNOP":
        add_decimal_dv(ws, f"{col}4:{col}75", 0, 99)

    # 校验：填了数量但缺敌人/路线/时间，或数量<=0
    ws.conditional_formatting.add(
        "A4:S75",
        FormulaRule(formula=['AND($J4<>"",OR($E4="",$G4="",$I4=""))'], fill=fill(RED_FILL))
    )
    ws.conditional_formatting.add(
        "J4:J75",
        FormulaRule(formula=['AND($J4<>"",$J4<=0)'], fill=fill(RED_FILL))
    )
    ws.conditional_formatting.add(
        "E4:E75",
        FormulaRule(formula=['AND($E4="@boss",$A4<>9)'], fill=fill(RED_FILL))
    )

    comments = {
        "C3": "同一波次只在第一行填触发方式；其余行留空。导出时取该波第一个非空值。",
        "D3": "指定时间=秒；上波清空/上波开始后=延迟秒；Boss血量=0-1 的比例。",
        "I3": "从本波开始算，不是从战斗开始。0=波开始立刻。",
        "J3": "这一批的总个数。留空=整行不启用。",
        "K3": "同一批相邻两个的秒数；只有 1 个时填 0。",
        "L3": "这一批同时最多存活数；0=不限。",
        "M3": "生命乘区；1=原值。",
    }
    for ref, text in comments.items():
        add_comment(ws, int(ref[1:]), ord(ref[0]) - 64, text)

    # 右侧汇总
    ws.cell(row=3, column=21, value="关卡").font = HEADER_FONT
    ws.cell(row=3, column=21).fill = fill(GOLD)
    ws.cell(row=3, column=22, value="批次数").font = HEADER_FONT
    ws.cell(row=3, column=22).fill = fill(GOLD)
    ws.cell(row=3, column=23, value="总敌人数").font = HEADER_FONT
    ws.cell(row=3, column=23).fill = fill(GOLD)
    for i, level in enumerate(range(1, 10), start=4):
        ws.cell(row=i, column=21, value=level).font = BODY_FONT
        ws.cell(row=i, column=22, value=f'=COUNTIFS($A:$A,$U{i},$J:$J,">0")').font = BODY_FONT
        ws.cell(row=i, column=23, value=f'=SUMIFS($J:$J,$A:$A,$U{i})').font = BODY_FONT
        for col in (21, 22, 23):
            ws.cell(row=i, column=col).border = BORDER
            ws.cell(row=i, column=col).alignment = CENTER
            ws.cell(row=i, column=col).fill = fill(PAPER)
    widths(ws, {21: 8, 22: 9, 23: 10})
    ws.merge_cells("U14:W14")
    c = ws.cell(row=14, column=21, value="第 9 场必须 @boss")
    c.font = SMALL_FONT
    c.alignment = TOP
    c.fill = fill(PAPER)
    ws.row_dimensions[14].height = 40

    # ============================================================
    # 敌人数值
    # ============================================================
    ws = wb.create_sheet("敌人数值")
    setup_sheet(ws, GOLD, "敌人数值",
                "普通敌人 + Boss 的基础数值。加号/减号字段拆成“基础 + 附加”，含义待定；"
                " 不要直接把 50+50 合并成 100，直到确认。", 20)
    headers = ["ID", "名称", "类型", "生命基础", "生命附加", "攻击基础", "攻击附加", "移速",
               "间隔基础", "间隔附加", "射程类型", "射程参数(格)", "阻挡数量", "标签",
               "技能1", "技能1参数", "技能2", "技能2参数", "加减号说明", "备注"]
    header_row(ws, 3, headers, 44)
    for i, row in enumerate(ENEMIES, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 11, 1, 20, number_formats={
        4: "0", 5: "0", 6: "0", 7: "0", 8: "0.00", 9: "0.00", 10: "0.00",
        12: "0", 13: "0",
    })
    widths(ws, {1: 12, 2: 10, 3: 7, 4: 9, 5: 9, 6: 9, 7: 9, 8: 8, 9: 9, 10: 9,
                11: 10, 12: 10, 13: 9, 14: 22, 15: 18, 16: 30, 17: 16, 18: 24,
                19: 18, 20: 42})
    ws.freeze_panes = "C4"
    ws.auto_filter.ref = "A3:T11"
    add_list_dv(ws, '"普通,Boss"', "C4:C11")
    add_list_dv(ws, "=字典!$Y$2:$Y$6", "K4:K11")
    add_comment(ws, 3, 4, "原串的基础部分。加号后含义未定，放 `生命附加`。")
    add_comment(ws, 3, 5, "原串加号后的部分。不要默认相加；等规则确认。")
    note(ws, 13,
         "待定：战士/肉盾的生命加号、射手/战士的攻击加号、刺客的间隔减号、射手的毒与八格伤害细节。"
         " 这些是数值表里的黄色待定项，不是导出错误。", 20, height=40, color=VERMILION)

    # ============================================================
    # Boss数值
    # ============================================================
    ws = wb.create_sheet("Boss数值")
    setup_sheet(ws, VERMILION, "Boss 机制",
                "只放 Boss 技能、冷却、半血阶段、抽取权重；基础生命/攻击/移速/间隔见 `敌人数值`。", 14)
    headers = ["BossID", "名称", "技能1", "CD1(s)", "参数1", "技能2", "CD2(s)", "参数2",
               "半血阈值", "锁血/无敌(s)", "半血后", "细节", "抽取权重", "备注"]
    header_row(ws, 3, headers, 40)
    for i, row in enumerate(BOSSES, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 6, 1, 14, number_formats={4: "0", 7: "0", 9: "0.00", 10: "0", 13: "0"})
    widths(ws, {1: 10, 2: 10, 3: 18, 4: 8, 5: 32, 6: 18, 7: 8, 8: 28, 9: 9, 10: 10,
                11: 30, 12: 36, 13: 9, 14: 28})
    note(ws, 8, "Boss 池抽取：权重 >0 的 Boss 参与随机；权重 0 = 不出现。", 14, height=24)
    add_comment(ws, 3, 13, "三个 Boss 的抽取权重；当前均为 1。")

    # ============================================================
    # 人物数值
    # ============================================================
    ws = wb.create_sheet("人物数值")
    setup_sheet(ws, BASE_BLUE, "人物数值（32 张）",
                "一星/二星基础生命与攻击、基础攻击间隔、职业阻挡、盟约归属、部署/合成行动点、"
                " 购买与出售价格。二星基础值 = 一星 ×140%，表中已按四舍五入填入。", 19)
    headers = ["ID", "名称", "品质", "职业", "一星生命", "二星生命", "一星攻击", "二星攻击",
               "攻击间隔", "基础阻挡", "所属盟约", "部署行动点", "合成行动点",
               "购买价(3张)", "单张基准", "满血售价", "零血售价", "技能ID", "备注"]
    header_row(ws, 3, headers, 54)
    ws.cell(row=3, column=9).comment = Comment("单位：秒。基础攻击间隔；攻速加成在此之上计算。", "设计表")
    for i, card in enumerate(CARDS, start=4):
        cid, name, quality, cls, hp1, hp2, atk1, atk2, interval, block, pact, remark = card
        deploy = 3 if quality == "金" else 2
        merge = 2 if quality == "金" else 1
        price = {"白": (30, 10, 5, 1), "蓝": (90, 30, 15, 3), "金": (240, 80, 40, 8)}[quality]
        values = [cid, name, quality, cls, hp1, hp2, atk1, atk2, interval, block, pact,
                  deploy, merge, price[0], price[1], price[2], price[3], cid, remark]
        for j, val in enumerate(values, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 35, 1, 19, number_formats={
        5: "0", 6: "0", 7: "0", 8: "0", 9: "0.00", 10: "0", 12: "0", 13: "0",
        14: "0", 15: "0", 16: "0", 17: "0",
    })
    widths(ws, {1: 6, 2: 16, 3: 6, 4: 7, 5: 9, 6: 9, 7: 9, 8: 9, 9: 10, 10: 8,
                11: 14, 12: 10, 13: 10, 14: 10, 15: 9, 16: 9, 17: 9, 18: 9, 19: 34})
    ws.freeze_panes = "C4"
    ws.auto_filter.ref = "A3:S35"
    add_list_dv(ws, '"金,蓝,白"', "C4:C35")
    add_list_dv(ws, '"射手,战士,肉盾,刺客,辅助"', "D4:D35")
    add_whole_dv(ws, "J4:J35", 0, 9)
    add_whole_dv(ws, "L4:L35", 0, 9)
    add_whole_dv(ws, "M4:M35", 0, 9)

    # 右侧统计
    for i, (label, quality) in enumerate([("金卡", "金"), ("蓝卡", "蓝"), ("白卡", "白")], start=3):
        ws.cell(row=i, column=21, value=label).font = BOLD_FONT
        ws.cell(row=i, column=22, value=f'=COUNTIF($C$4:$C$35,"{quality}")').font = BODY_FONT
        for col in (21, 22):
            ws.cell(row=i, column=col).border = BORDER
            ws.cell(row=i, column=col).alignment = CENTER
            ws.cell(row=i, column=col).fill = fill(PAPER)
    widths(ws, {21: 8, 22: 8})

    # ============================================================
    # 经济与概率
    # ============================================================
    ws = wb.create_sheet("经济与概率")
    setup_sheet(ws, GOLD, "经济与概率",
                "金币、行动点、人物价格、品质权重、胜利奖励。百分比用整数（90 = 90%）。", 5)
    widths(ws, {1: 26, 2: 12, 3: 12, 4: 12, 5: 14})

    section(ws, 4, "全局参数", 5)
    desc_header(ws, 5)
    for i, (name, value, desc) in enumerate(GLOBAL_PARAMS, start=6):
        desc_row(ws, i, name, value, desc, zebra=((i - 6) % 2 == 1))

    section(ws, 35, "行动点消耗", 5)
    header_row(ws, 36, ["操作", "消耗"])
    for i, (name, value) in enumerate(ACTION_COSTS, start=37):
        ws.cell(row=i, column=1, value=name).font = BODY_FONT
        ws.cell(row=i, column=2, value=value).font = BODY_FONT
        ws.cell(row=i, column=2).alignment = CENTER
    style_table(ws, 37, 51, 1, 2)

    section(ws, 53, "人物价格", 5)
    header_row(ws, 54, ["品质", "购买三张", "单张基准", "满血售价", "零血售价"])
    for i, row in enumerate(PRICES, start=55):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 55, 57, 1, 5, number_formats={2: "0", 3: "0", 4: "0", 5: "0"})

    section(ws, 59, "品质权重（%）", 5)
    header_row(ws, 60, ["生效时机", "白", "蓝", "金", "合计"])
    for i, row in enumerate(QUALITY_WEIGHTS, start=61):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
        ws.cell(row=i, column=5, value=f"=SUM(B{i}:D{i})")
    style_table(ws, 61, 69, 1, 5, number_formats={2: "0", 3: "0", 4: "0", 5: "0"})
    for i in range(61, 70):
        ws.cell(row=i, column=5).alignment = CENTER
    ws.conditional_formatting.add("E61:E69", FormulaRule(formula=['$E61<>100'], fill=fill(RED_FILL)))

    section(ws, 71, "胜利奖励", 5)
    desc_header(ws, 72)
    for i, (name, value, desc) in enumerate(REWARDS, start=73):
        desc_row(ws, i, name, value, desc, zebra=((i - 73) % 2 == 1))
    note(ws, 80, "品质权重每场普通战斗胜利后更新；第 2 场的两轮三选一共用第 2 档。"
                 " 补牌/过牌不从品质权重抽，只从自己的牌组抽。", 5, height=34)

    # ============================================================
    # 盟约数值
    # ============================================================
    ws = wb.create_sheet("盟约数值")
    setup_sheet(ws, JADE, "盟约数值（8 个）",
                "永久层数全局生效、无上限；0 层 = 未开启。成员归属以 `人物数值` 的“所属盟约”为准。", 8)
    headers = ["ID", "名称", "类型", "每层全队效果", "成员额外效果", "叠层来源 / 触发", "上限", "备注"]
    header_row(ws, 3, headers, 40)
    for i, row in enumerate(PACTS, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 11, 1, 8, number_formats={7: "0"})
    widths(ws, {1: 7, 2: 10, 3: 7, 4: 32, 5: 26, 6: 36, 7: 8, 8: 34})
    note(ws, 12, "上限 0 = 无上限。A03 的全局加层只做一次，不额外享“回合成员叠层 +1”。"
                 " B2 的临时层单独记录，结束只撤回自己的部分。", 8, height=34)

    # ============================================================
    # 事件
    # ============================================================
    ws = wb.create_sheet("事件")
    setup_sheet(ws, BASE_BLUE, "事件（A-H）",
                "一局抽 3 个不重复、不相邻的事件；每个事件都可以“不执行”离开。事件不消耗行动点，"
                " 不增加战斗计数。", 8)
    headers = ["ID", "名称", "触发/条件", "代价", "收益", "数量/参数", "可重复", "备注"]
    header_row(ws, 3, headers, 36)
    for i, row in enumerate(EVENTS, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 11, 1, 8)
    widths(ws, {1: 8, 2: 14, 3: 14, 4: 30, 5: 34, 6: 12, 7: 12, 8: 30})
    add_list_dv(ws, '"是,否,是（重随机）"', "G4:G11")

    # ============================================================
    # 道具
    # ============================================================
    ws = wb.create_sheet("道具")
    setup_sheet(ws, BASE_BLUE, "道具（6 种）",
                "全部只能在战斗内使用；默认 1 行动点，汤和在场 0。区域半径统一 1.5 格。", 9)
    headers = ["ID", "名称", "购买价", "正常售价", "作用时长(s)", "半径(格)", "目标", "效果", "备注"]
    header_row(ws, 3, headers, 36)
    for i, row in enumerate(ITEMS, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 9, 1, 9, number_formats={3: "0", 4: "0", 5: "0", 6: "0.0"})
    widths(ws, {1: 16, 2: 12, 3: 8, 4: 8, 5: 10, 6: 9, 7: 12, 8: 40, 9: 24})

    # ============================================================
    # 波次候选
    # ============================================================
    ws = wb.create_sheet("波次候选")
    setup_sheet(ws, MUTED, "波次候选（原稿 C06 / C07）",
                "只作难度参考，不是最终出怪。最终出怪在 `出怪` 表填写；`采用` 列可标记想用的组合。", 8)
    headers = ["来源", "原稿战斗层", "难度", "标记敌人数", "变异数", "候选组合", "采用", "备注"]
    header_row(ws, 3, headers, 40)
    for i, row in enumerate(WAVE_CANDIDATES, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 17, 1, 8, number_formats={3: "0", 4: "0", 5: "0"})
    widths(ws, {1: 8, 2: 12, 3: 7, 4: 11, 5: 8, 6: 62, 7: 7, 8: 34})
    add_list_dv(ws, '"是,否"', "G4:G17")
    note(ws, 19, "第 6 场 17 人方案里 `12刺3辅3盾` 实际是 18 人；保留原数，待策划确认改 17 还是 18。",
         8, height=30, color=VERMILION)

    # ============================================================
    # 待补字段
    # ============================================================
    ws = wb.create_sheet("待补字段")
    setup_sheet(ws, VERMILION, "待补字段",
                "这些字段会直接影响出怪/数值导出。优先级高 = 不填就无法做平衡或无法确定战斗行为。", 5)
    headers = ["对象", "已提供并纳入", "仍缺少 / 待确认", "影响表", "优先级"]
    header_row(ws, 3, headers, 36)
    for i, row in enumerate(GAPS, start=4):
        for j, val in enumerate(row, start=1):
            ws.cell(row=i, column=j, value=val)
    style_table(ws, 4, 13, 1, 5)
    widths(ws, {1: 16, 2: 44, 3: 44, 4: 20, 5: 8})
    add_list_dv(ws, '"高,中,低"', "E4:E13")
    ws.conditional_formatting.add("E4:E13", FormulaRule(formula=['$E4="高"'], fill=fill(YELLOW_FILL)))

    # ============================================================
    # 字典（隐藏）
    # ============================================================
    ws = wb.create_sheet("字典")
    ws.sheet_view.showGridLines = False
    ws.sheet_state = "hidden"
    widths(ws, {1: 14, 2: 14, 3: 10, 4: 14, 5: 14, 6: 14, 7: 10, 8: 14,
                9: 10, 10: 10, 11: 8, 12: 10, 13: 10, 14: 10, 15: 8, 16: 8,
                17: 6, 18: 6, 19: 8, 20: 8, 21: 8, 22: 8, 23: 8, 24: 10, 25: 8})
    columns = {
        1: ("敌人ID", ["WARRIOR", "ARCHER", "ASSASSIN", "TANK", "SUPPORT", "BOSS_A", "BOSS_B", "BOSS_C", "@boss"]),
        2: ("名称", ["战士", "射手", "刺客", "肉盾", "辅助", "Boss A", "Boss B", "Boss C", "随机 Boss"]),
        3: ("路线ID", ["R1", "R2", "R3", "R4", "R5", "R6"]),
        4: ("路线说明", ["上路", "左路", "右上", "右中", "右下", "最下横路"]),
        5: ("波次触发", ["开局", "指定时间", "上波清空", "上波开始后", "Boss血量", "手动"]),
        7: ("红门", ["D2", "I2", "P4", "P10", "P11", "P12"]),
        9: ("节点类型", ["战斗", "事件", "Boss"]),
        11: ("品质", ["白", "蓝", "金"]),
        13: ("职业", ["射手", "战士", "肉盾", "刺客", "辅助"]),
        15: ("是/否", ["是", "否"]),
        17: ("普通/Boss", ["普通", "Boss"]),
        19: ("可重复", ["是", "否", "是（重随机）"]),
        21: ("优先级", ["高", "中", "低"]),
        23: ("射程", ["阻挡", "药配", "八格", "四格", "吟游"]),
    }
    for col, (header, values) in columns.items():
        c = ws.cell(row=1, column=col, value=header)
        c.font = HEADER_FONT
        c.fill = fill(JADE)
        c.alignment = CENTER
        for i, val in enumerate(values, start=2):
            ws.cell(row=i, column=col, value=val).font = BODY_FONT
            ws.cell(row=i, column=col).alignment = LEFT

    # 工作簿属性
    wb.properties.title = "永昌堡 · 关卡与数值设计"
    wb.properties.creator = "GamejamWenzhou"
    wb.properties.description = "关卡设计、出怪、人物/敌人/经济数值；导出 JSON 给 Godot。"
    wb.properties.created = datetime(2026, 11, 24)

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    wb.save(OUT)
    print(f"saved: {OUT}")
    print(f"sheets: {', '.join(wb.sheetnames)}")


if __name__ == "__main__":
    if "--force-legacy" not in sys.argv:
        raise SystemExit(
            "已停用：此脚本生成的是旧波次模板，会覆盖工作版/原版。\n"
            "现行出怪请编辑 `策划案/关卡设计_工作版.xlsx` 的 `出怪时间轴`，然后运行 `tools/export_design.py`。\n"
            "如确需追溯旧模板，请加 --force-legacy，输出为 `策划案/关卡设计_模板.xlsx`。"
        )
    build()
