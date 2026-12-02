from pathlib import Path
from io import BytesIO
import json,base64
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
CAP=ROOT.parent/'build/initial_deal_candidates'
VIEW=Path('C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be')
data=json.loads((CAP/'capture.json').read_text(encoding='utf-8'))
def encode(path,extent,q):
    image=Image.open(path).convert('RGBA');image.thumbnail(extent,Image.Resampling.LANCZOS)
    stream=BytesIO();image.save(stream,'WEBP',quality=q,method=6)
    return 'data:image/webp;base64,'+base64.b64encode(stream.getvalue()).decode()
assets={'background':encode(CAP/'background.png',(1280,720),83),'cards':[]}
for c in data['cards']:
    assets['cards'].append(encode(ROOT/c['path'].removeprefix('res://'),(324,408),89))
text=(VIEW/'initial-deal-options.template.html').read_text(encoding='utf-8')
text=text.replace('__DEAL_ASSETS__',json.dumps(assets,separators=(',',':'))).replace('__DEAL_DATA__',json.dumps(data,separators=(',',':')))
target=VIEW/'initial-deal-options.html';target.write_text(text,encoding='utf-8')
assert target.stat().st_size<1_000_000,target.stat().st_size
print(f'{target}: {target.stat().st_size:,} bytes')
