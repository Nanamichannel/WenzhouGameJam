# -*- coding: utf-8 -*-
"""
把 MindNode 的 .mm（其实是 JSON）渲染成一张思维导图 PNG。

用法：
    python mm_to_png.py <输入.mm> <输出.png> [--scale 2] [--title "标题"]

结构（MindNode 导出）：
    {"root": {"objectClass":"MindNode", "text":"...", "lineColor":"#RRGGBB",
              "children": {"0": {...}, "1": {...}, "objectClass": "NSArray"}}}
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\msyhbd.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
    r"C:\Windows\Fonts\simsun.ttc",
]

# 调色：按深度给节点底色
PALETTE_BG = ["#2E3A4E", "#3D4E66", "#F5EFE3", "#FFFFFF", "#FBF7EF", "#F7F3EA"]
PALETTE_FG = ["#FFFFFF", "#FFFFFF", "#3A3128", "#3A3128", "#3A3128", "#3A3128"]
PALETTE_LINE = ["#8FA6C4", "#9FB4CF", "#C9A227", "#C9A227", "#C9A227", "#C9A227"]
PALETTE_BORDER = ["#2E3A4E", "#3D4E66", "#D8C7A8", "#E2D6BE", "#E2D6BE", "#E2D6BE"]


def load_font(size):
    for p in FONT_CANDIDATES:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                continue
    return ImageFont.load_default()


def parse_node(raw, depth=0):
    """MindNode dict → 简化树"""
    if not isinstance(raw, dict):
        return None
    text = raw.get("text")
    if text is None:
        text = raw.get("title") or ""
    text = str(text).strip()
    note = raw.get("note")
    kids = []
    ch = raw.get("children")
    if isinstance(ch, dict):
        idx = [k for k in ch.keys() if str(k).isdigit()]
        idx.sort(key=lambda k: int(k))
        for k in idx:
            n = parse_node(ch[k], depth + 1)
            if n is not None:
                kids.append(n)
    elif isinstance(ch, list):
        for c in ch:
            n = parse_node(c, depth + 1)
            if n is not None:
                kids.append(n)
    # MindNode 的「另一侧子节点」放在 children2 里，漏掉会丢整棵子树
    ch2 = raw.get("children2")
    if isinstance(ch2, dict):
        idx2 = [k for k in ch2.keys() if str(k).isdigit()]
        idx2.sort(key=lambda k: int(k))
        for k in idx2:
            n = parse_node(ch2[k], depth + 1)
            if n is not None:
                kids.append(n)
    elif isinstance(ch2, list):
        for c in ch2:
            n = parse_node(c, depth + 1)
            if n is not None:
                kids.append(n)
    return {"text": text, "note": note, "color": raw.get("lineColor"),
            "depth": depth, "children": kids}


def count_leaves(n):
    if not n["children"]:
        return 1
    return sum(count_leaves(c) for c in n["children"])


def max_depth(n):
    if not n["children"]:
        return n["depth"]
    return max(max_depth(c) for c in n["children"])


def render(tree, out_path, title=None, scale=2.0):
    base = 26 * scale
    font_root = load_font(int(34 * scale))
    font_main = load_font(int(27 * scale))
    font_sub = load_font(int(24 * scale))

    pad_x = int(26 * scale)      # 节点左右内边距
    pad_y = int(13 * scale)      # 上下内边距
    gap_x = int(62 * scale)      # 层间距
    gap_y = int(9 * scale)       # 同层节点间距
    margin = int(70 * scale)

    # 量每个节点的文字尺寸
    def measure(n):
        f = font_root if n["depth"] == 0 else (font_main if n["depth"] == 1 else font_sub)
        lines = (n["text"] or " ").split("\n")
        w = 0
        for ln in lines:
            bb = f.getbbox(ln if ln else " ")
            w = max(w, bb[2] - bb[0])
        h = (f.getbbox("字")[3] - f.getbbox("字")[1]) * len(lines) + (len(lines) - 1) * int(6 * scale)
        n["_font"] = f
        n["_lines"] = lines
        n["_box"] = (int(w + pad_x * 2), int(h + pad_y * 2))
        for c in n["children"]:
            measure(c)

    measure(tree)

    # 每一层的最大宽度
    depth_w = {}
    def scan_w(n):
        depth_w[n["depth"]] = max(depth_w.get(n["depth"], 0), n["_box"][0])
        for c in n["children"]:
            scan_w(c)
    scan_w(tree)
    col_x = {}
    x = margin
    for d in range(0, max(depth_w.keys()) + 1):
        col_x[d] = x
        x += depth_w.get(d, 0) + gap_x

    # 垂直布局：叶子按顺序排
    cursor = [margin]
    def place(n):
        if not n["children"]:
            y = cursor[0] + n["_box"][1] / 2.0
            cursor[0] += n["_box"][1] + gap_y
        else:
            for c in n["children"]:
                place(c)
            y = (n["children"][0]["_y"] + n["children"][-1]["_y"]) / 2.0
        n["_y"] = y
        n["_x"] = col_x[n["depth"]]
        n["_cx"] = n["_x"] + n["_box"][0] / 2.0
    place(tree)

    total_w = int(x - gap_x + margin)
    total_h = int(cursor[0] - gap_y + margin)
    if title:
        total_h += int(56 * scale)
        title_h = int(56 * scale)
    else:
        title_h = 0

    img = Image.new("RGB", (total_w, total_h), "#FBF8F1")
    dr = ImageDraw.Draw(img)

    if title:
        ft = load_font(int(30 * scale))
        bb = ft.getbbox(title)
        dr.text(((total_w - (bb[2] - bb[0])) / 2, int(14 * scale)), title, font=ft, fill="#2E3A4E")

    for n in walk(tree):
        n["_y"] += title_h

    # 先连线
    for n in walk(tree):
        for c in n["children"]:
            x0 = n["_x"] + n["_box"][0]
            y0 = n["_y"]
            x1 = c["_x"]
            y1 = c["_y"]
            color = c["color"] if c["color"] else PALETTE_LINE[min(c["depth"], 5)]
            mx = (x0 + x1) / 2.0
            pts = []
            steps = 26
            for i in range(steps + 1):
                t = i / steps
                # 水平三次贝塞尔
                px = (1 - t) ** 3 * x0 + 3 * (1 - t) ** 2 * t * mx + 3 * (1 - t) * t ** 2 * mx + t ** 3 * x1
                py = (1 - t) ** 3 * y0 + 3 * (1 - t) ** 2 * t * y0 + 3 * (1 - t) * t ** 2 * y1 + t ** 3 * y1
                pts.append((px, py))
            dr.line(pts, fill=color, width=max(2, int(2.6 * scale)), joint="curve")

    # 再画节点（从浅到深，保证父节点盖住连线）
    order = sorted(walk(tree), key=lambda n: -n["depth"])
    for n in order:
        w, h = n["_box"]
        x0 = n["_x"]
        y0 = n["_y"] - h / 2.0
        r = int(12 * scale) if n["depth"] > 0 else int(18 * scale)
        bg = PALETTE_BG[min(n["depth"], 5)]
        fg = PALETTE_FG[min(n["depth"], 5)]
        bd = PALETTE_BORDER[min(n["depth"], 5)]
        dr.rounded_rectangle([x0, y0, x0 + w, y0 + h], radius=r, fill=bg, outline=bd,
                             width=max(1, int(1.6 * scale)))
        f = n["_font"]
        lines = n["_lines"]
        lh = (f.getbbox("字")[3] - f.getbbox("字")[1]) + int(6 * scale)
        ty = n["_y"] - lh * len(lines) / 2.0 + int(1 * scale)
        for i, ln in enumerate(lines):
            bb = f.getbbox(ln if ln else " ")
            tw = bb[2] - bb[0]
            dr.text((x0 + (w - tw) / 2.0 - bb[0], ty + i * lh), ln, font=f, fill=fg)

    img.save(out_path)
    print("已导出:", out_path, img.size, " 节点数:", sum(1 for _ in walk(tree)))


def walk(n):
    yield n
    for c in n["children"]:
        for x in walk(c):
            yield x


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("用法: python mm_to_png.py <in.mm> <out.png> [标题]")
        sys.exit(1)
    src, dst = sys.argv[1], sys.argv[2]
    title = sys.argv[3] if len(sys.argv) > 3 else None
    data = json.load(open(src, encoding="utf-8"))
    tree = parse_node(data["root"]) if "root" in data else parse_node(data)
    if not tree:
        raise SystemExit("解析失败：找不到 root 节点")
    if title is None:
        title = tree["text"] or "思维导图"
    render(tree, dst, title=title)
