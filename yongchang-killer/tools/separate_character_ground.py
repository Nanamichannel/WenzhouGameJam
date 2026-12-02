"""Separate authored people from their floor shadows without redrawing them.

The floor alpha plateaus are measured per sprite, including the lighter blue
variants and the two portraits with vertically offset duplicate grey shadows.
Only the person's neutral oval is retained. Original source PNGs stay intact.
"""
from pathlib import Path
from collections import Counter
import argparse
import hashlib
import json
import shutil

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "ui/art/characters"
OUTPUT = ROOT / "output/character-ground-layers"
BACKUP = ROOT.parent / "build/character_ground_before_20261202"
BLUE = {
    # base, registration dx/dy, coloured-floor alpha, combined-floor alpha
    "B09": ("B01", 1, 7, 144, 182), "B10": ("B01", 1, 7, 78, 138),
    "B11": ("B02", 0, 8, 87, 144), "B12": ("B02", 0, 8, 56, 87),
    "B13": ("B03", 0, 8, 144, 182), "B14": ("B07", 0, 7, 144, 182),
    "B15": ("B04", 1, 8, 144, 182), "B16": ("B08", 0, 8, 144, 182),
    "B17": ("B06", -1, 8, 0, 87), "B18": ("B05", 0, 7, 177, 202),
    "B19": ("B06", 0, 8, 0, 87), "B20": ("B05", 0, 7, 81, 140),
    "B21": ("B04", 1, 8, 79, 139), "B22": ("B03", 0, 8, 78, 138),
    "B23": ("B06", 0, 8, 87, 144),
}


def load(path):
    return np.array(Image.open(path).convert("RGBA"))


def image(a):
    a = np.clip(np.rint(a), 0, 255).astype(np.uint8)
    a[a[:, :, 3] == 0] = 0
    return Image.fromarray(a)


def grey_bounds(a):
    rgb = a[:, :, :3].astype(int)
    yy = np.indices(a.shape[:2])[0]
    mask = (rgb.max(2) - rgb.min(2) <= 3) & (a[:, :, 3] > 5)
    mask &= (a[:, :, 3] < 150) & (yy >= a.shape[0] * .8)
    visited = np.zeros(mask.shape, dtype=bool)
    largest = []
    for y, x in zip(*np.where(mask)):
        if visited[y, x]:
            continue
        stack, component = [(int(y), int(x))], []
        visited[y, x] = True
        while stack:
            py, px = stack.pop()
            component.append((py, px))
            for ny, nx in ((py-1, px), (py+1, px), (py, px-1), (py, px+1)):
                if 0 <= ny < mask.shape[0] and 0 <= nx < mask.shape[1] \
                        and mask[ny, nx] and not visited[ny, nx]:
                    visited[ny, nx] = True
                    stack.append((ny, nx))
        if len(component) > len(largest):
            largest = component
    assert largest, "No neutral floor shadow found"
    yy, xx = np.array(largest).T
    return [int(xx.min()), int(yy.min()), int(xx.max() + 1), int(yy.max() + 1)]


def neutral_shadow(size, reference, bounds, offset=(0, 0)):
    x0, y0, x1, y1 = bounds
    dx, dy = offset
    mask = Image.new("L", (size[0] * 8, size[1] * 8))
    box = (x0 + dx - .5, y0 + dy - .5, x1 + dx + .5, y1 + dy - .5)
    ImageDraw.Draw(mask).ellipse(tuple(round(v * 8) for v in box), fill=87)
    result = np.zeros((size[1], size[0], 4), dtype=np.uint8)
    for y in range(y0, y1):
        candidates = [tuple(p) for p in reference[y]
            if 80 <= p[3] < 150 and int(p[:3].max()) - int(p[:3].min()) <= 3]
        rgb = Counter(candidates).most_common(1)[0][0][:3] if candidates else (0, 0, 0)
        if 0 <= y + dy < size[1]:
            result[y + dy, :, :3] = rgb
    result[:, :, 3] = np.array(mask.resize(size, Image.Resampling.LANCZOS))
    return image(result)


def matte(a, bands, special=None):
    result = a.astype(float) / 255
    profile = []
    for start, end, opacity in bands:
        rows = {}
        for y in range(max(0, start), min(a.shape[0], end)):
            candidates = [tuple(p) for p in a[y]
                if abs(int(p[3]) - opacity) <= 5 and int(p[:3].max()) < 200]
            if candidates:
                rows[y] = np.array(Counter(candidates).most_common(1)[0][0][:3], dtype=float)
        assert rows, (special, start, end, opacity)
        for y in range(max(0, start), min(a.shape[0], end)):
            rgb = rows[min(rows, key=lambda row: abs(row - y))]
            if special == "B13" and y == 140:
                rgb = np.array([130, 156, 141], dtype=float)
            color = rgb / 255
            bg_alpha = opacity / 255
            for x, pixel in enumerate(a[y].astype(float) / 255):
                fg_alpha = np.clip((pixel[3] - bg_alpha) / (1 - bg_alpha), 0, 1)
                if pixel[3] <= bg_alpha + 2 / 255 and pixel[:3].max() < .8:
                    fg_alpha = 0
                if special != "B13" and a[y, x, 3] < 170 \
                        and int(a[y, x, :3].max()) - int(a[y, x, :3].min()) <= 3:
                    fg_alpha = 0
                if fg_alpha > .001:
                    result[y, x, :3] = (pixel[:3] * pixel[3]
                        - color * bg_alpha * (1 - fg_alpha)) / fg_alpha
                    result[y, x, 3] = fg_alpha
                else:
                    result[y, x] = 0
            profile.append([y, opacity, *rgb.astype(int).tolist()])
    return image(result * 255), profile


def build(families=("gold", "white", "blue")):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    manifest = {"rule": "one neutral floor shadow per person; projections have no floor shadow", "sprites": {}}
    for family in families:
        ids = list(BLUE) if family == "blue" else [f"B{i:02d}" for i in range(1, 9)]
        for card in ids:
            source = ART / f"{family}_{card}.png"
            a = load(source)
            height, width = a.shape[:2]
            prefix = {"gold": "", "white": "neutral_", "blue": "blue_"}[family]
            if family == "blue":
                base, dx, dy, projection_alpha, combined_alpha = BLUE[card]
                ref = load(ART / f"white_{base}.png")
                bounds = grey_bounds(ref)
                start = bounds[1] + dy
                bands = []
                if card in ("B11", "B23"):
                    bands.append((start - 7, start, projection_alpha))
                elif card == "B12":
                    bands.append((start - 6, start - 4, projection_alpha))
                elif projection_alpha:
                    bands.append((start - 6, start, projection_alpha))
                if card in ("B12", "B17", "B19"):
                    bands.append((start, height, 87))
                else:
                    bands += [(start, start + 8, combined_alpha), (start + 8, height, 87)]
                shadow = neutral_shadow((width, height), ref, bounds, (dx, dy))
            else:
                bounds = grey_bounds(a)
                bands = [(bounds[1], height, 87)]
                shadow = neutral_shadow((width, height), a, bounds)
            body, profile = matte(a, bands, card if family == "blue" else None)
            # Every completely opaque authored pixel, including coloured rims,
            # shoes, weapons and paper outlines, must stay byte-for-byte intact.
            opaque = a[:, :, 3] == 255
            assert np.array_equal(a[opaque], np.array(body)[opaque]), (family, card, "opaque art changed")
            body_name, shadow_name = f"{prefix}body_{card}.png", f"{prefix}shadow_{card}.png"
            body.save(OUTPUT / body_name)
            shadow.save(OUTPUT / shadow_name)
            manifest["sprites"][f"{family}_{card}"] = {
                "source": source.name, "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                "body": body_name, "shadow": shadow_name, "size": [width, height],
                "bands": bands, "profile": profile, "opaque_pixels_preserved": int(opaque.sum()),
            }
            print(f"Prepared {family}/{card}: {bands}")
    (OUTPUT / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest


def install(manifest):
    BACKUP.mkdir(parents=True, exist_ok=True)
    for row in manifest["sprites"].values():
        for key in ("body", "shadow"):
            name = row[key]
            if not (BACKUP / name).exists():
                shutil.copy2(ART / name, BACKUP / name)
            shutil.copy2(OUTPUT / name, ART / name)
    target = ART / "ground_layers_manifest.json"
    combined = json.loads(target.read_text(encoding="utf-8")) if target.exists() else {"sprites": {}}
    combined["rule"] = manifest["rule"]
    combined["sprites"].update(manifest["sprites"])
    target.write_text(json.dumps(combined, indent=2), encoding="utf-8")
    print(f"Installed {len(manifest['sprites'])} body/shadow pairs; original combined sheets remain untouched.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true")
    args = parser.parse_args()
    manifest = build()
    if args.install:
        install(manifest)
