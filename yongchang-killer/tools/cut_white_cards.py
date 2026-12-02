"""Cut the user's nine authored white card faces, retaining their handwritten labels."""
from collections import deque
from pathlib import Path
import json
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'Cailiao/UI/卡牌'
ORDER = ['B27', 'B24', 'B25', 'B28', 'B26', 'B29', 'B31', 'B32']


def clear_outside(tile):
    tile = tile.copy().convert('RGBA')
    width, height = tile.size
    pixels = tile.load()
    seen, pending = set(), deque()
    for x in range(width):
        pending.extend(((x, 0), (x, height-1)))
    for y in range(height):
        pending.extend(((0, y), (width-1, y)))
    while pending:
        x, y = pending.popleft()
        if not (0 <= x < width and 0 <= y < height) or (x, y) in seen:
            continue
        seen.add((x, y))
        red, green, blue, alpha = pixels[x, y]
        if alpha == 0 or max(red, green, blue)-min(red, green, blue) < 12 and 180 <= red <= 238:
            pixels[x, y] = (0, 0, 0, 0)
            pending.extend(((x-1, y), (x+1, y), (x, y-1), (x, y+1)))
    return tile


def main():
    sheet = Image.open(ART / '八张白卡.png').convert('RGBA')
    target = ART / '独立卡面'
    target.mkdir(exist_ok=True)
    tiles = [sheet.crop((round(i % 4*sheet.width/4), 0 if i < 4 else 438,
                         round((i % 4+1)*sheet.width/4), 420 if i < 4 else sheet.height))
             for i in range(8)]
    # The supplied sheet includes two gallery arrows over its outer frame at the row seam.
    # Restore only those edge areas from another copy of the same authored paper frame.
    tiles[0].paste(tiles[1].crop((35, 396, 125, 420)), (35, 396))
    tiles[3].paste(tiles[1].crop((215, 396, 305, 420)), (215, 396))
    tiles[4].paste(tiles[1].crop((35, 0, 125, 50)), (35, 0))
    tiles[7].paste(tiles[5].crop((215, 0, 305, 50)), (215, 0))
    tiles.append(Image.open(ART / '一张白卡.png').convert('RGBA'))
    ids = ORDER + ['B30']
    mapping = {}
    for index, (card_id, source) in enumerate(zip(ids, tiles)):
        tile = clear_outside(source)
        bounds = tile.getchannel('A').point(lambda a: 255 if a > 20 else 0).getbbox()
        assert bounds
        tile = tile.crop(bounds)
        factor = min(624/tile.width, 798/tile.height)
        tile = tile.resize((round(tile.width*factor), round(tile.height*factor)), Image.Resampling.LANCZOS)
        art = Image.new('RGBA', (672, 846))
        art.alpha_composite(tile, ((672-tile.width)//2, (846-tile.height)//2))
        blur = art.getchannel('A').filter(ImageFilter.GaussianBlur(5))
        shadow = Image.new('RGBA', art.size, (39, 23, 18, 0))
        shadow.putalpha(blur.point(lambda a: round(a*44/255)))
        final = Image.new('RGBA', art.size)
        final.alpha_composite(shadow, (8, 9))
        final.alpha_composite(art)
        final.save(target / f'{card_id}.png')
        mapping[card_id] = {'source': '一张白卡.png' if index == 8 else '八张白卡.png',
                            'cell': None if index == 8 else [index % 4+1, index//4+1],
                            'pacts': {'B27':['A07'], 'B28':['A06'], 'B30':['A01'], 'B31':['A08'], 'B32':['A05']}.get(card_id, [])}
    (target/'white_mapping.json').write_text(json.dumps(mapping, ensure_ascii=False, indent=2), encoding='utf8')
    print('Saved nine white card faces:', ', '.join(ids))


if __name__ == '__main__':
    main()
