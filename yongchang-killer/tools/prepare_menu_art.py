"""Prepare approved generated sprites and tone-match existing scroll textures."""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageOps
from scipy import ndimage


ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "output/imagegen/mainmenu"
ART = ROOT / "Cailiao/UI/开始页面/水墨主菜单"
ORIGINAL = ART.parent
REVIEW = ROOT / "build/menu_art_review"


def chroma_key(path: Path) -> Image.Image:
    rgb = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32) / 255.0
    # All subjects use warm pigments, so B>G identifies contaminated edge pixels.
    # Estimate each edge's foreground from its nearest uncontaminated neighbour.
    # Solving C = alpha * F + (1-alpha) * magenta avoids the neon fringes produced
    # by subtracting a fixed amount of magenta from thin brush strokes.
    solid = ((rgb[:, :, 2] < rgb[:, :, 1] - 0.035) |
             ((rgb.max(axis=2) < 0.25) & (rgb[:, :, 2] <= rgb[:, :, 1])))
    distance, nearest = ndimage.distance_transform_edt(~solid, return_indices=True)
    foreground = rgb[nearest[0], nearest[1]]
    matte = np.array([1.0, 0.0, 1.0], dtype=np.float32)
    direction = foreground - matte
    alpha = np.clip(np.sum((rgb - matte) * direction, axis=2) /
                    np.maximum(np.sum(direction * direction, axis=2), 0.01), 0, 1)
    alpha[solid] = 1
    alpha[distance > 8] = 0
    corrected = np.where(solid[:, :, None], rgb, foreground)
    # Drop isolated matte compression specks while retaining calligraphy texture.
    labels, count = ndimage.label(alpha > 0.08)
    areas = np.bincount(labels.ravel())
    keep = areas > 8
    keep[0] = False
    alpha[~keep[labels]] = 0
    rgba = np.dstack((np.clip(corrected, 0, 1), alpha))
    return Image.fromarray(np.rint(rgba * 255).astype(np.uint8), "RGBA")


def fit_art(image: Image.Image, size: tuple[int, int], padding: int = 0) -> Image.Image:
    bounds = image.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
    image = image.crop(bounds)
    image = ImageOps.contain(image, (size[0] - padding * 2, size[1] - padding * 2), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", size)
    canvas.alpha_composite(image, ((size[0] - image.width) // 2, (size[1] - image.height) // 2))
    return canvas


def paper_sample(rgba: np.ndarray, roller: bool = False) -> np.ndarray:
    if rgba.shape[1] > 1000:
        # The map's paper and left roller are the colour references. Sample below
        # its label so the black calligraphy does not darken the roller target.
        sample = rgba[450:800, 160:220] if roller else rgba[285:840, 330:965]
    else:
        sample = rgba[120:550, 5:77]
    color = sample[:, :, :3].astype(np.float32) / 255
    warm = ((sample[:, :, 3] > 252) & (color[:, :, 0] > 0.4) &
            (color[:, :, 1] > 0.25) & (color[:, :, 2] > 0.10) &
            (color[:, :, 0] > color[:, :, 1]) & (color[:, :, 1] > color[:, :, 2]))
    lab = cv2.cvtColor(color, cv2.COLOR_RGB2LAB)
    return np.median(lab[warm], axis=0)


def tone_scroll(name: str, reference: np.ndarray) -> None:
    source = Image.open(ORIGINAL / (name + ".png")).convert("RGBA")
    original = np.asarray(source)
    rgb = original[:, :, :3].astype(np.float32) / 255
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV)
    warm = np.clip((hsv[:, :, 0] - 12) / 12, 0, 1) * np.clip((78 - hsv[:, :, 0]) / 22, 0, 1)
    warm *= np.clip((hsv[:, :, 1] - 0.08) / 0.15, 0, 1)
    paper = cv2.cvtColor(rgb, cv2.COLOR_RGB2LAB)
    # Measure each source against the map instead of applying one fixed tint.
    # Offset Lab channels while preserving the original texture and shading.
    roller = name.startswith("卷柄")
    delta = paper_sample(reference, roller) - paper_sample(original, roller)
    mid = np.clip((paper[:, :, 0] - 18) / 35, 0, 1)
    w = warm * mid
    paper += w[:, :, None] * delta
    recolored = cv2.cvtColor(paper, cv2.COLOR_LAB2RGB)
    # Black calligraphy and roller ends become warm dark brown / warm gray.
    luma = rgb @ np.array([0.2126, 0.7152, 0.0722])
    ink = np.clip((0.24 - luma) / 0.17, 0, 1)
    recolored += ink[:, :, None] * np.array([0.105, 0.070, 0.040])
    rgba = np.dstack((np.rint(np.clip(recolored, 0, 1) * 255).astype(np.uint8), original[:, :, 3]))
    assert np.array_equal(rgba[:, :, 3], original[:, :, 3])
    Image.fromarray(rgba, "RGBA").save(ART / (name + ".png"))


def compose() -> None:
    image = Image.open(ART / "背景.png").convert("RGBA")
    components = [
        ("T3", (1672, 926), (1.14, 1.14), (968.0384, 551.979), (-836, -463)),
        ("T2", (534, 372), (1.17, 1.17), (713.7266, 861.4005), (-267, -186)),
        ("T1", (400, 208), (1.14, 1.14), (228.5891, 962.1489), (-200, -104)),
        ("标题", (723, 310), (1, 1), (480.5, 205.4286), (-361.5, -155)),
        ("开始游戏", (310, 78), (1.14, 1.14), (313.9286, 468.7), (-155, -39)),
        ("设置", (310, 78), (1.14, 1.14), (312.4286, 565.7), (-155, -39)),
        ("图鉴", (310, 78), (1.14, 1.14), (317.4286, 662.7), (-155, -39)),
    ]
    for name, size, scale, position, offset in components:
        sprite = Image.open(ART / (name + ".png")).convert("RGBA")
        sprite = sprite.resize((round(size[0] * scale[0]), round(size[1] * scale[1])), Image.Resampling.LANCZOS)
        image.alpha_composite(sprite, (round(position[0] + offset[0] * scale[0]), round(position[1] + offset[1] * scale[1])))
    image.convert("RGB").save(REVIEW / "组合预览.png")
    contact = Image.new("RGB", (1200, 900), "#eee4d0")
    draw = ImageDraw.Draw(contact)
    for index, name in enumerate(["背景", "T1", "T2", "T3", "标题", "开始游戏", "设置", "图鉴"]):
        sprite = Image.open(ART / (name + ".png")).convert("RGBA")
        sprite = ImageOps.contain(sprite, (570, 180), Image.Resampling.LANCZOS)
        x, y = (index % 2) * 600 + 15, (index // 2) * 225 + 28
        contact.paste(sprite, (x + (570 - sprite.width) // 2, y), sprite)
        draw.text((x, y - 18), ["Background", "Tower 1", "Tower 2", "Tower 3", "Title", "Start", "Settings", "Guide"][index], fill="#513b28")
    contact.save(REVIEW / "八组件预览.png")


def main() -> None:
    ART.mkdir(parents=True, exist_ok=True)
    REVIEW.mkdir(parents=True, exist_ok=True)
    Image.open(RAW / "background.png").convert("RGB").resize((1920, 1080), Image.Resampling.LANCZOS).save(ART / "背景.png")
    for name, size in [("T1", (400, 208)), ("T2", (534, 372)), ("T3", (1672, 926))]:
        keyed = chroma_key(RAW / (name + "-matte.png"))
        if name == "T3":
            # Lower the painted roof within the same authored canvas/anchor.
            # The complete wall remains flush with the bottom boundary.
            shifted = Image.new("RGBA", keyed.size)
            shorter = keyed.resize((keyed.width, round(keyed.height * 0.84)), Image.Resampling.LANCZOS)
            shifted.alpha_composite(shorter, (0, keyed.height - shorter.height))
            keyed = shifted
        # Keep full original normalized canvas to preserve authored placement.
        keyed.resize(size, Image.Resampling.LANCZOS).save(ART / (name + ".png"))
    title = fit_art(chroma_key(RAW / "title-matte.png"), (723, 310), 2)
    title_pixels = np.asarray(title).copy()
    title_rgb = title_pixels[:, :, :3].astype(np.float32) / 255
    # Some pale edge pigment is baked pink into the generated source. Bring those
    # highlights back to the reference's ochre without changing the brown ink.
    r, g, b = [title_rgb[:, :, channel] for channel in range(3)]
    pink = (g > 0.62) & (r - g > 2 * (g - b))
    title_rgb[:, :, 1] = np.where(pink, np.maximum(g, (r + b) * 0.5), g)
    circle = (title_rgb[:, :, 1] > 0.45) & (title_rgb[:, :, 0] > title_rgb[:, :, 1])
    title_pixels[:, :, 3] = np.rint(title_pixels[:, :, 3] * np.where(circle, 0.62, 1)).astype(np.uint8)
    # The reference underline is muted terracotta rather than saturated red.
    underline = ((np.indices(title_pixels.shape[:2])[0] > title.height * 0.70) &
                 (title_rgb[:, :, 0] > 0.55) &
                 (title_rgb[:, :, 0] > title_rgb[:, :, 1] * 1.5))
    for channel, ratio in [(1, 0.56), (2, 0.38)]:
        title_rgb[:, :, channel] = np.where(underline,
            np.maximum(title_rgb[:, :, channel], title_rgb[:, :, 0] * ratio),
            title_rgb[:, :, channel])
    title_pixels[:, :, :3] = np.rint(title_rgb * 255).astype(np.uint8)
    Image.fromarray(title_pixels, "RGBA").save(ART / "标题.png")
    for name in ["开始游戏", "设置", "图鉴"]:
        fit_art(chroma_key(RAW / (name + "-matte.png")), (310, 78), 1).save(ART / (name + ".png"))
    reference = np.asarray(Image.open(ORIGINAL / "卷轴地图.png").convert("RGBA"))
    for name in ["卷轴", "卷轴将士", "卷轴敌军", "卷轴设置", "卷轴特效", "卷柄", "卷柄将领", "卷柄设置"]:
        tone_scroll(name, reference)
    # The map is the grading reference; preserve it byte-for-byte.
    (ART / "卷轴地图.png").write_bytes((ORIGINAL / "卷轴地图.png").read_bytes())
    metadata = {}
    for path in ART.glob("*.png"):
        image = Image.open(path)
        metadata[path.name] = {"size": image.size, "mode": image.mode, "bounds": image.getbbox()}
    (ART / "素材清单.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding="utf-8")
    compose()
    print("Prepared 8 components, 6 scroll papers and 3 rollers; alpha preserved.")


if __name__ == "__main__":
    main()
