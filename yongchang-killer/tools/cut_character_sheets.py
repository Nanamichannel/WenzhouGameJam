"""Extract authored character sprites and their separate gold projections."""
from pathlib import Path
import json
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ORDER = ['B04', 'B07', 'B08', 'B01', 'B05', 'B02', 'B06', 'B03']
SHEETS = {
    'gold': '8张金（带阴影）.png',
    'white': '8张白带阴影.png',
    'projection': '8张金投影.png',
}


def main():
    output = ROOT / 'ui/art/characters'
    output.mkdir(parents=True, exist_ok=True)
    manifest = {'order': ORDER, 'sources': SHEETS, 'sprites': {}}
    for category, filename in SHEETS.items():
        sheet = Image.open(ROOT / 'Cailiao/UI/卡牌' / filename).convert('RGBA')
        bounds = sheet.getchannel('A').point(lambda value: 255 if value > 32 else 0).getbbox()
        left, top, right, bottom = bounds
        for index, card in enumerate(ORDER):
            col, row = index % 4, index // 4
            region = (round(left + (right-left)*col/4), round(top + (bottom-top)*row/2),
                      round(left + (right-left)*(col+1)/4), round(top + (bottom-top)*(row+1)/2))
            tile = sheet.crop(region)
            visible = tile.getchannel('A').point(lambda value: 255 if value > 16 else 0).getbbox()
            assert visible, (filename, card)
            tile = tile.crop(visible)
            tile.save(output / f'{category}_{card}.png')
            manifest['sprites'][f'{category}_{card}'] = {'region': region, 'trim': visible, 'size': tile.size}
    (output / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf8')
    from separate_character_ground import build, install
    install(build(("gold", "white")))
    print('Extracted character sprites with bodies separated from a single grounded shadow')


if __name__ == '__main__':
    main()
