"""Extract the user's numbered blue portraits without including the handwritten indices."""
from pathlib import Path
import hashlib
import json
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ORDER = ['B19', 'B21', 'B12', 'B22', 'B20', 'B09', 'B17', 'B15',
         'B13', 'B11', 'B18', 'B14', 'B10', 'B16', 'B23']
SHEETS = {
    '八张蓝卡.png': [8, 12, 14, 6, 11, 10, 15, 9],
    '七张蓝卡.png': [2, None, 7, 13, 5, 3, 1, 4],
}


def portrait_bounds(sheet, col, row):
    left, right = round(col*sheet.width/4), round((col+1)*sheet.width/4)
    # Each row contains a portrait and then a separate handwritten number.
    # Use the first occupied vertical run, stopping at the transparent gap above the number.
    top, limit = (95, 280) if row == 0 else (460, 634)
    alpha = sheet.getchannel('A')
    first, bottom = None, None
    for y in range(top, limit):
        visible = alpha.crop((left, y, right, y+1)).getbbox() is not None
        if visible and first is None:
            first = y
        elif not visible and first is not None:
            bottom = y
            break
    assert first is not None and bottom is not None, (col, row, first, bottom)
    strip = sheet.crop((left, first, right, bottom))
    bounds = strip.getchannel('A').getbbox()
    return (left+bounds[0], first+bounds[1], left+bounds[2], first+bounds[3])


def main():
    target = ROOT/'ui/art/characters'
    target.mkdir(exist_ok=True)
    manifest = {'reference': '十五张蓝.png', 'order': ORDER, 'sources': {}, 'sprites': {}}
    for filename, numbers in SHEETS.items():
        path = ROOT/'Cailiao/UI/卡牌'/filename
        sheet = Image.open(path).convert('RGBA')
        manifest['sources'][filename] = hashlib.sha256(path.read_bytes()).hexdigest()
        for slot, number in enumerate(numbers):
            if number is None:
                continue
            card_id = ORDER[number-1]
            bounds = portrait_bounds(sheet, slot % 4, slot//4)
            original = sheet.crop(bounds)
            original.putdata([p if p[3] else (0, 0, 0, 0) for p in original.getdata()])
            original.save(target/f'blue_{card_id}.png')
            manifest['sprites'][card_id] = {'number': number, 'source': filename,
                'cell': [slot % 4+1, slot//4+1], 'bounds': bounds, 'size': original.size}
            print(f'{number:02d} -> {card_id}: {filename}, cell {slot % 4+1},{slot//4+1}, {original.size}')
    assert len(manifest['sprites']) == 15
    (target/'blue_manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf8')
    from separate_character_ground import build, install
    install(build(("blue",)))
    print('PASS: all 15 portraits extracted without labels; one neutral ground shadow per person')


if __name__ == '__main__':
    main()
