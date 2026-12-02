"""Keep the visible AE card tracks; derive phase boundaries from the authored keys.

Conversion follows AE-Motion-Export/addons/ae_motion/ae_builder.gd:
milliseconds to seconds, centered asset anchor, negative XYZ Euler angles,
Y/Z world inversion and camera zoom perspective. No animation is re-eased.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "ui/art/deployment"
source = json.loads((ART / "打牌.ae.json").read_text(encoding="utf-8-sig"))
card = next(layer for layer in source["layers"] if layer.get("threeD"))
camera = next(layer["camera"] for layer in source["layers"] if layer["type"] == "camera")
tracks = card["tracks"]
alpha = tracks["alpha"]
fade_index = next(i for i, row in enumerate(alpha) if row[1] < alpha[0][1])
end_index = next(i for i, row in enumerate(alpha) if row[1] <= 0)
turn = tracks["rot3d"]
turn_end = next(i for i in range(len(turn)-1, 0, -1) if turn[i][1:] != turn[i-1][1:])
result = {
    "source": "打牌.ae.json",
    "fps": source["clip"]["sampleFps"],
    "comp": source["clip"]["comp"],
    "asset": card["asset"],
    "camera": camera,
    "flight_end": turn[turn_end][0] / 1000,
    "fade_start": alpha[fade_index-1][0] / 1000,
    "duration": alpha[end_index][0] / 1000,
    "tracks": {name: rows[:end_index+1] for name, rows in tracks.items() if rows},
}
(ART / "motion.json").write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
print(f"Compiled {end_index+1} samples: flight={result['flight_end']}s, fade={result['fade_start']}s, end={result['duration']}s")
