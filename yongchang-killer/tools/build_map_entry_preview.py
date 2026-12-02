"""Embed real Godot screen layers and sampled production entrance transforms."""
from pathlib import Path
from io import BytesIO
import base64
import json
from PIL import Image

PROJECT = Path(__file__).resolve().parents[1]
CAPTURE = PROJECT.parent / "build" / "map_entry_options"
VIEWER = Path("C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be")
data = json.loads((CAPTURE / "capture.json").read_text(encoding="utf-8"))


def encode(image, quality=80):
    buffer = BytesIO()
    image.save(buffer, format="WEBP", quality=quality, method=6)
    return "data:image/webp;base64," + base64.b64encode(buffer.getvalue()).decode("ascii")


def screen(name):
    image = Image.open(CAPTURE / name).convert("RGB")
    image.thumbnail((1152, 648), Image.Resampling.LANCZOS)
    return encode(image, 83)


def layer(name, box=None):
    image = Image.open(CAPTURE / name).convert("RGBA")
    box = box or image.getbbox()
    assert box, name
    cropped = image.crop(box)
    cropped = cropped.resize((max(1, round(cropped.width * .7)), max(1, round(cropped.height * .7))), Image.Resampling.LANCZOS)
    return {"src": encode(cropped, 88), "rect": [box[0], box[1], box[2]-box[0], box[3]-box[1]]}


assets = {"level": screen("level_page.png"), "map": screen("map_only.png"), "hud": [], "cards": []}
for item in data["hud"]:
    assets["hud"].append(layer(item["file"]))
for item in data["cards"]:
    x, y = item["origin"]
    w, h = item["size"]
    assets["cards"].append(layer(item["file"], (round(x), round(y), round(x+w), round(y+h))))

# Deduplicate static and repeated poses: all UI uses an indexed transform table.
poses = []
pose_ids = {}


def pack_frames(frames):
    result = []
    for frame in frames:
        row = []
        for pose in frame:
            key = tuple(round(value, 4) for value in pose)
            if key not in pose_ids:
                pose_ids[key] = len(poses)
                poses.append(key)
            row.append(pose_ids[key])
        result.append(row)
    return result


hud_frames = pack_frames(data["hud_frames"])
card_frames = pack_frames(data["card_frames"])


def rounded(value):
    if isinstance(value, float):
        return round(value, 4)
    if isinstance(value, list):
        return [rounded(item) for item in value]
    return value


payload = {"poses": poses, "hud": hud_frames, "cards": card_frames,
           "entry": rounded(data["entry_frames"]), "fps": data["fps"],
           "button": data["button"], "selected": data["selected"],
           "durations": data["durations"], "hudStart": data["hud_start"], "handStart": data["hand_start"]}
template = (VIEWER / "map-entry-options.template.html").read_text(encoding="utf-8")
text = template.replace("__ENTRY_DATA__", json.dumps(payload, separators=(",", ":")))
text = text.replace("__ENTRY_ASSETS__", json.dumps(assets, separators=(",", ":")))
target = VIEWER / "map-entry-options.html"
target.write_text(text, encoding="utf-8")
assert target.stat().st_size < 1_000_000, target.stat().st_size
assert "__ENTRY_" not in text
print(f"Built {target.name}: {target.stat().st_size:,} bytes; {len(assets['hud'])} actual HUD layers, {len(assets['cards'])} cards")
