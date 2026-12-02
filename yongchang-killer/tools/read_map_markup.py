"""Read the author's saturated color centers without including black grid strokes."""
from pathlib import Path
from collections import deque
import json
import numpy as np
from PIL import Image,ImageFilter

ROOT=Path(__file__).resolve().parents[1]
SOURCE=Path('C:/Users/NANANM~1/AppData/Local/Temp/codex-clipboard-e2670aaa-d02d-4eb5-9a44-92ddb7439fae.png')
im=Image.open(SOURCE).convert('RGB')
a=np.asarray(im)
r,g,b=[a[:,:,i].astype(int) for i in range(3)]
labels=np.zeros(r.shape,dtype=np.uint8)
for index,color in enumerate([((r>230)&(g<100)&(b<100)),((g>230)&(r<180)&(b<100)),((b>230)&(r<100)&(g<100)),((r>230)&(g>180)&(b<100))],1):
    closed=np.asarray(Image.fromarray((color*255).astype('uint8')).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9)))>0
    labels[closed]=index
mask=labels>0
seen=np.zeros(mask.shape,dtype=bool)
components=[]
for y,x in np.argwhere(mask):
    if seen[y,x]:continue
    queue=deque([(int(x),int(y))]);seen[y,x]=True
    points=[]
    while queue:
        px,py=queue.popleft();points.append((px,py))
        for nx,ny in [(px-1,py),(px+1,py),(px,py-1),(px,py+1)]:
            if 0<=nx<im.width and 0<=ny<im.height and labels[ny,nx]==labels[py,px] and not seen[ny,nx]:
                seen[ny,nx]=True;queue.append((nx,ny))
    if len(points)<800:continue
    xs,ys=zip(*points)
    components.append({'center':[(min(xs)+max(xs))/2,(min(ys)+max(ys))/2],'box':[min(xs),min(ys),max(xs),max(ys)],'pixels':len(points)})
columns=[154,290,405,508,620,740,847,939,1043,1159,1270,1375,1483]
data=json.loads((ROOT/'content/generated/formal_map.json').read_text(encoding='utf-8'))
result={}
for x,cx in enumerate(columns):
    marks=sorted([c for c in components if min(range(len(columns)),key=lambda i:abs(c['center'][0]-columns[i]))==x],key=lambda c:c['center'][1])
    cells=[y for y in range(11) if data['cells'][y][x] in 'DG']
    print(chr(68+x),'rows',[y+2 for y in cells],'points',[c['center'] for c in marks])
    if len(cells)==len(marks):
        for y,mark in zip(cells,marks):result[f'{chr(68+x)}{y+2}']=mark['center']
out=ROOT.parent/'build/straight_map_review'
out.mkdir(parents=True,exist_ok=True)
im.save(out/'author_markup.png')
(out/'author_centers.json').write_text(json.dumps({'image_size':list(im.size),'centers':result,'components':components},indent=2),encoding='utf-8')
