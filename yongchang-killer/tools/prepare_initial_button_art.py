"""Normalize the CLI-generated cutouts; retain the inventory's original alpha."""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "output/imagegen/initial-pick-buttons-20261202"
DEST = ROOT / "ui/art/initial_pick"
DEST.mkdir(parents=True, exist_ok=True)

for source_name, final_name, size in [
    ("enter", "enter_campaign", (1092, 357)),
    ("back", "back_menu", (858, 264)),
]:
    source = Image.open(SOURCE / f"{source_name}-alpha.png").convert("RGBA")
    bounds = source.getchannel("A").point(lambda a: 255 if a > 3 else 0).getbbox()
    cutout = source.crop(bounds)
    cutout.thumbnail((size[0] - 12, size[1] - 12), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", size)
    canvas.alpha_composite(cutout, ((size[0] - cutout.width) // 2, (size[1] - cutout.height) // 2))
    path = DEST / f"{final_name}.png"
    canvas.save(path)
    print(path.relative_to(ROOT), canvas.size)

original = Image.open(ROOT / "ui/art/campaign/items.png").convert("RGBA")
empty = Image.open(SOURCE / "items-empty-raw.png").convert("RGBA")
empty = empty.resize(original.size, Image.Resampling.LANCZOS)
empty.putalpha(original.getchannel("A"))
empty.save(ROOT / "ui/art/campaign/items_empty.png")
print("ui/art/campaign/items_empty.png", empty.size)
