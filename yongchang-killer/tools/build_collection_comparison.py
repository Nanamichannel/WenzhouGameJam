"""Build the conversation preview from the poses exported by the Godot scene."""
from pathlib import Path
import argparse
import base64
import io
import json

from PIL import Image


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--template", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--poses", type=Path)
    parser.add_argument("--cards", nargs="+", default=["B02", "B03", "B04"])
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    poses = json.loads((args.poses or root / "build/collection_variants/poses.json").read_text(encoding="utf-8"))
    images = []
    for card_id in args.cards:
        image = Image.open(root / "Cailiao/UI/卡牌/独立卡面" / f"{card_id}.png").convert("RGBA")
        image.thumbnail((224, 282), Image.Resampling.LANCZOS)
        data = io.BytesIO()
        image.save(data, format="PNG", optimize=True)
        images.append("data:image/png;base64," + base64.b64encode(data.getvalue()).decode("ascii"))
    fragment = args.template.read_text(encoding="utf-8")
    fragment = fragment.replace("__POSES__", json.dumps(poses, separators=(",", ":")))
    fragment = fragment.replace("__IMAGES__", json.dumps(images, separators=(",", ":")))
    assert "__POSES__" not in fragment and "__IMAGES__" not in fragment
    assert len(fragment.encode("utf-8")) < 1_000_000
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(fragment, encoding="utf-8")
    print(f"Comparison: {args.output} ({len(fragment.encode('utf-8')):,} bytes)")


if __name__ == "__main__":
    main()
