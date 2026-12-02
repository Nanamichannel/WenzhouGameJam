"""Pack ffmpeg-keyed video frames into stable transparent 60 FPS clips."""
from pathlib import Path
import json
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
DECODED = ROOT.parent / 'build/melee_decode'
OUT = ROOT / 'ui/art/melee_skills'
OUT.mkdir(parents=True, exist_ok=True)
files = sorted(DECODED.glob('frame_*.png'))
spans=[]
start=last=None
counts=[]
for n,path in enumerate(files):
    alpha=np.array(Image.open(path).getchannel('A'))
    count=int(np.count_nonzero(alpha>40))
    counts.append(count)
    if count>20:
        if start is None:start=n
        last=n
    elif start is not None and n-last>8:
        spans.append((start,last));start=None
if start is not None:spans.append((start,last))
assert len(spans)==16, spans
manifest={}
review=Image.new('RGB',(1024,880),(32,29,37))
draw=ImageDraw.Draw(review)
for motif,(first,last) in enumerate(spans,1):
    bounds=[]
    for n in range(first,last+1):
        alpha=Image.open(files[n]).getchannel('A').point(lambda a:255 if a>12 else 0)
        box=alpha.getbbox()
        if box:bounds.append(box)
    box=(max(0,min(b[0] for b in bounds)-4),max(0,min(b[1] for b in bounds)-4),
         min(640,max(b[2] for b in bounds)+4),min(360,max(b[3] for b in bounds)+4))
    count=last-first+1
    atlas=Image.new('RGBA',(1024,((count+7)//8)*128))
    previews=[]
    for index,n in enumerate(range(first,last+1)):
        frame=Image.open(files[n]).convert('RGBA').crop(box)
        frame.thumbnail((120,120),Image.Resampling.LANCZOS)
        cell=Image.new('RGBA',(128,128))
        cell.paste(frame,((128-frame.width)//2,(128-frame.height)//2))
        atlas.paste(cell,((index%8)*128,(index//8)*128))
        palette=cell.convert('RGB').quantize(colors=255)
        palette.paste(255,mask=cell.getchannel('A').point(lambda a:255 if a<24 else 0))
        palette.info['transparency']=255
        previews.append(palette)
    key=f'slash_{motif:02d}'
    atlas.save(OUT/(key+'.png'))
    previews[0].save(OUT/(key+'.gif'),save_all=True,append_images=previews[1:],
                     duration=([20,20,10]*((count+2)//3))[:count],loop=0,transparency=255,disposal=2)
    peak=max(counts[first:last+1])
    impact=next(n-first for n in range(first,last+1) if counts[n]>=peak*0.55)/60
    manifest[key]={'atlas':f'res://ui/art/melee_skills/{key}.png','frames':count,'fps':60,
                   'impact':min(0.30,max(0.10,impact)), 'duration':count/60,
                   'sourceSeconds':[first/60,last/60], 'crop':box}
    peak_frame=max(range(first,last+1),key=lambda n:counts[n])-first
    tile=atlas.crop(((peak_frame%8)*128,(peak_frame//8)*128,(peak_frame%8+1)*128,(peak_frame//8+1)*128))
    tile=tile.resize((192,192),Image.Resampling.LANCZOS)
    x=((motif-1)%4)*256+32;y=((motif-1)//4)*220
    review.paste(tile,(x,y),tile);draw.text((x,y+194),key,fill='white')
(OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
review.save(ROOT.parent/'build/melee_skill_catalog.png')
print('Packed',len(manifest),'clips,',sum(x['frames'] for x in manifest.values()),'frames at 60 FPS')
