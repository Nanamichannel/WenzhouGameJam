"""Decode source GIF frames and encode rendered sprite sheets as preview GIFs."""
from pathlib import Path
import sys
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'Cailiao/UI/特效/飞行物'
OUT = ROOT / 'ui/art/projectiles'
DECODED = ROOT.parent / 'build/projectile_sources'
OUT.mkdir(parents=True, exist_ok=True)
DECODED.mkdir(parents=True, exist_ok=True)

if '--encode' in sys.argv:
    for path in OUT.glob('*.png'):
        if path.stem.startswith('source_'):
            continue
        sheet = Image.open(path).convert('RGBA')
        if sheet.size != (1024, 1024):
            continue
        frames = []
        for n in range(16):
            frame = sheet.crop(((n % 4)*256, (n // 4)*256, (n % 4+1)*256, (n // 4+1)*256))
            # GIF has binary alpha. Full soft alpha is preserved in the game PNG.
            indexed = frame.convert('RGB').quantize(colors=255)
            indexed.paste(255, mask=frame.getchannel('A').point(lambda a: 255 if a < 24 else 0))
            indexed.info['transparency'] = 255
            frames.append(indexed)
        frames[0].save(OUT / (path.stem+'.gif'), save_all=True, append_images=frames[1:],
                       duration=[20, 20, 10]*5+[20], loop=0, transparency=255, disposal=2)
        previews = SOURCE / '动画预览'
        previews.mkdir(exist_ok=True)
        (previews / (path.stem+'.gif')).write_bytes((OUT / (path.stem+'.gif')).read_bytes())
        print('GIF', path.stem, 16)
else:
    for name, key in [('huaban-3652416501.gif', 'fire'), ('huaban-5621285294.gif', 'portal'), ('huaban-6263998822.gif', 'frost')]:
        image = Image.open(SOURCE / name)
        count = min(24, image.n_frames)
        for n in range(count):
            image.seek(round(n*(image.n_frames-1)/max(1,count-1)))
            image.convert('RGBA').save(DECODED / f'source_{key}_{n:02d}.png')
        print('decoded', key, count)
