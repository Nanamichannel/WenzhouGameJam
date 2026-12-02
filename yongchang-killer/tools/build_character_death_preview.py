"""Embed the native Godot curves and original portrait layers in the review panel."""
from pathlib import Path
import base64
import json

PROJECT = Path(__file__).resolve().parents[1]
PREVIEW = PROJECT.parent / "build" / "character_death_options"
VIEWER = Path("C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be")
ART = PROJECT / "ui" / "art" / "characters"


def compact(value):
    if isinstance(value, float):
        return round(value, 5)
    if isinstance(value, list):
        return [compact(item) for item in value]
    if isinstance(value, dict):
        return {key: compact(item) for key, item in value.items()}
    return value


def data_url(name):
    return "data:image/png;base64," + base64.b64encode((ART / name).read_bytes()).decode("ascii")


curves = compact(json.loads((PREVIEW / "curves.json").read_text(encoding="utf-8")))
assets = [
    {"body": data_url("body_B04.png"), "gold": data_url("projection_B04.png"), "shadow": data_url("shadow_B04.png")},
    {"body": data_url("blue_body_B11.png"), "shadow": data_url("blue_shadow_B11.png")},
    {"body": data_url("neutral_body_B06.png"), "shadow": data_url("neutral_shadow_B06.png")},
]
template = (VIEWER / "character-death-options.template.html").read_text(encoding="utf-8")
output = template.replace("__DEATH_CURVES__", json.dumps(curves, separators=(",", ":")))
output = output.replace("__DEATH_ASSETS__", json.dumps(assets, separators=(",", ":")))
target = VIEWER / "character-death-options.html"
target.write_text(output, encoding="utf-8")
assert target.stat().st_size < 1_000_000
assert "__DEATH_" not in output
print(f"Built {target.name}: {target.stat().st_size:,} bytes, 3 variants, native curves at 60fps")
