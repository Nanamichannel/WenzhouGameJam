"""Build three map-window entry proposals, using approved art and native HUD/hand motion."""
from pathlib import Path
from io import BytesIO
import base64
import json
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
CAP=ROOT.parent/'build/map_entry_options'
VIEW=Path('C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be')
data=json.loads((CAP/'capture.json').read_text(encoding='utf-8'))
def encode(img,q=83):
    b=BytesIO();img.save(b,'WEBP',quality=q,method=6)
    return 'data:image/webp;base64,'+base64.b64encode(b.getvalue()).decode()
def screen(path):
    img=Image.open(path).convert('RGB');img.thumbnail((1280,720),Image.Resampling.LANCZOS)
    return encode(img)
def layer(name,box=None):
    img=Image.open(CAP/name).convert('RGBA');box=box or img.getbbox()
    img=img.crop(box);img.thumbnail((max(1,round(img.width*.65)),max(1,round(img.height*.65))),Image.Resampling.LANCZOS)
    return {'src':encode(img,86),'rect':[box[0],box[1],box[2]-box[0],box[3]-box[1]]}
assets={'level':screen(ROOT/'output/imagegen/level-select-concepts-20261201/C-v2.png'),'map':screen(CAP/'map_only.png'),
        'hud':[layer(x['file']) for x in data['hud']],'cards':[]}
for x in data['cards']:
    px,py=x['origin'];w,h=x['size']
    assets['cards'].append(layer(x['file'],(round(px),round(py),round(px+w),round(py+h))))
poses=[];lookup={}
def frames(trace):
    result=[]
    for frame in trace:
        row=[]
        for pose in frame:
            key=tuple(round(v,4) for v in pose)
            if key not in lookup:lookup[key]=len(poses);poses.append(key)
            row.append(lookup[key])
        result.append(row)
    return result
payload={'hud':frames(data['hud_frames']),'cards':frames(data['card_frames']),'poses':poses,'fps':data['fps']}
template=(VIEW/'map-window-entry-options.template.html').read_text(encoding='utf-8')
html=template.replace('__WINDOW_ASSETS__',json.dumps(assets,separators=(',',':'))).replace('__WINDOW_DATA__',json.dumps(payload,separators=(',',':')))
target=VIEW/'map-window-entry-options.html';target.write_text(html,encoding='utf-8')
assert target.stat().st_size<1_000_000,target.stat().st_size
assert '__WINDOW_' not in html
print(f'{target}: {target.stat().st_size:,} bytes; native HUD {len(assets["hud"])}, hand {len(assets["cards"])}')
