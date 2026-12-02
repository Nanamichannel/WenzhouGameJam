"""Key the already-generated victory art, as authorized for gpt-image-2 assets."""
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
source = Image.open(ROOT / "output/imagegen/reward-ui-20261201/victory.png").convert("RGBA")
pixels = np.asarray(source, dtype=np.float32) / 255
excess = pixels[:, :, 1] - np.maximum(pixels[:, :, 0], pixels[:, :, 2])
key = np.clip((excess - .07) / .38, 0, 1)
key = key * key * (3 - 2 * key)
pixels[:, :, 3] = 1 - key
# The provider's green spills into semi-transparent golden brush fringes.
# Remove that spill even on the near-opaque edge; keep original warm gold.
spill = pixels[:, :, 1] > np.maximum(pixels[:, :, 0], pixels[:, :, 2])
pixels[:, :, 1] = np.where(spill, pixels[:, :, 0] * .92, pixels[:, :, 1])
result = Image.fromarray(np.clip(pixels * 255, 0, 255).astype("uint8"), "RGBA")
box = result.getchannel("A").getbbox()
result = result.crop((max(0, box[0]-20), max(0, box[1]-20),
                      min(source.width, box[2]+20), min(source.height, box[3]+20)))
result.save(ROOT / "ui/art/battle_victory.png")
print(f"Prepared transparent victory art: {result.size}")
