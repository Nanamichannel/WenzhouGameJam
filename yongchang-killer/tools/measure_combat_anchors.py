"""Measure visible pixel centers without changing the supplied art."""
from pathlib import Path
import json
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
def center(path, crop=None):
    image = Image.open(path).convert('RGBA')
    if crop: image = image.crop(crop)
    alpha = np.asarray(image, dtype=float)[:, :, 3]
    yy, xx = np.indices(alpha.shape)
    return [round(float(((xx + .5)*alpha).sum()/alpha.sum()/image.width), 6),
            round(float(((yy + .5)*alpha).sum()/alpha.sum()/image.height), 6)]

portraits = {}
for path in (ROOT/'ui/art/characters').glob('*.png'):
    if path.stem.startswith(('body_', 'blue_body_', 'neutral_body_')):
        portraits[path.stem] = center(path)
for path in (ROOT/'ui/art/enemies').glob('*.png'):
    portraits[path.stem] = center(path)
fire = ROOT/'ui/art/combat'
result = {'portraits': portraits, 'flame': [], 'impact': []}
for key, file in [('flame', 'skill_flame.png'), ('impact', 'impact_fire.png')]:
    for frame in range(16 if key == 'flame' else 15):
        x, y = frame % 4 * 256, frame // 4 * 256
        result[key].append(center(fire/file, (x, y, x+256, y+256)))
(fire/'anchors.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
print('Measured portrait, flame and impact visible centers')
