"""Prepare animated layers from the approved C artwork; no game assets replaced."""
from pathlib import Path
from io import BytesIO
import base64
import json
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'output/imagegen/level-select-concepts-20261201'
VIEW = Path('C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be')
source = Image.open(OUT / 'C-v2.png').convert('RGBA')
assert source.size == (2048, 1152), source.size

def tiled(box, sample):
    x, y, w, h = box
    tile = source.crop(sample)
    layer = Image.new('RGBA', (w, h))
    for py in range(0, h, tile.height):
        for px in range(0, w, tile.width):
            layer.paste(tile, (px, py))
    return layer

def patch(target, box, sample):
    target.paste(tiled(box, sample), box[:2])

def encode(img, quality=82):
    if img.width > 1536:
        img = img.resize((1536, round(img.height * 1536 / img.width)), Image.Resampling.LANCZOS)
    buffer = BytesIO()
    img.save(buffer, 'WEBP', quality=quality, method=6)
    return 'data:image/webp;base64,' + base64.b64encode(buffer.getvalue()).decode()

assets = {}
def add(name, box, polygon=None, image=None, ink=False):
    x,y,w,h = box
    image = image if image is not None else source.crop((x,y,x+w,y+h))
    if polygon:
        # Preserve the ragged outer paper edge and its original soft shadow.
        padding = 14
        expanded = source.crop((x-padding,y-padding,x+w+padding,y+h+padding))
        expanded.paste(image,(padding,padding))
        mask = Image.new('L', expanded.size)
        ImageDraw.Draw(mask).polygon([(px+padding,py+padding) for px,py in polygon], fill=255)
        mask = mask.filter(ImageFilter.MaxFilter(13)).filter(ImageFilter.GaussianBlur(1.4))
        expanded.putalpha(mask)
        image = expanded
        box = (x-padding,y-padding,w+2*padding,h+2*padding)
    if ink:
        pixels = image.load()
        for yy in range(image.height):
            for xx in range(image.width):
                r,g,b,a = pixels[xx,yy]
                alpha = min(1.0,max(0.0,(r-g-13)/14))
                pixels[xx,yy] = (r,g,b,round(alpha*255))
    assets[name] = {'src':encode(image), 'rect':box}

paper_sample = (1350,580,1580,640)
table_sample = (395,5,480,76)
table = tiled((0,0,2048,1152),table_sample)
assets['table'] = {'src':encode(table), 'rect':[0,0,2048,1152]}
# Build the sheet after all foreground masks are known. Preserve the original
# paper and cloud decoration everywhere except underneath the moving UI.
add('rollLeft',(7,89,131,826),[(42,0),(113,4),(130,21),(126,778),(108,820),(28,825),(0,800),(7,46)])
add('rollRight',(1904,89,137,827),[(20,0),(96,0),(130,27),(136,795),(107,825),(23,824),(0,795),(0,33)])
add('title',(22,2,357,88),ink=True)
add('back',(1860,13,176,60),ink=True)
add('pacts',(508,12,1200,111),[(17,7),(1183,4),(1195,21),(1192,102),(8,109),(0,91),(6,18)])

panel = source.crop((124,137,600,859))
patch(panel,(35,50,381,631),(195,274,510,294))
add('panel',(124,137,476,722),[(2,1),(470,0),(475,710),(5,721),(0,30)],panel)
for name,box in [
    ('heading',(191,193,326,82)),('tabs',(160,300,383,56)),
    ('map',(157,364,385,246)),('enemies',(170,620,365,93)),
    ('enter',(171,732,362,97)),
]: add(name,box)

centers=[(798,301),(1027,301),(1252,301),(1463,301),(1663,301),
         (1660,511),(1486,511),(1299,511),(1111,511),(890,511),(999,696),(1276,696)]
node_masks=[]
for i,(cx,cy) in enumerate(centers):
    if i==3:
        box=(cx-112,cy-110,224,214)
        poly=[(4,4),(220,4),(220,210),(4,210)]
    else:
        box=(cx-72,cy-65,144,139)
        poly=[(72,0),(143,65),(73,138),(0,65)]
    add('node'+str(i+1),box,poly)
    node_masks.append((box,poly))
    if i<3: add('check'+str(i+1),(cx-33,cy+66,66,40))

# Keep the original hand-drawn connections, revealed along the route on playback.
route_mask=Image.new('L',source.size)
md=ImageDraw.Draw(route_mask)
route_points=[(798,307),(1663,307),(1725,318),(1775,359),(1795,406),(1792,455),
              (1755,490),(1663,514),(890,514),(815,523),(775,554),(764,584),
              (764,640),(780,673),(819,692),(879,697),(997,697),(1276,697)]
md.line(route_points,fill=255,width=25,joint='curve')
md.rectangle((1736,366,1830,440),fill=255)
md.rectangle((715,577,823,640),fill=255)
for (x,y,w,h),poly in node_masks:
    md.polygon([(x+px,y+py) for px,py in poly],fill=0)
route=source.copy();route.putalpha(route_mask)
add('route',(0,0,2048,1152),image=route)

remove = route_mask.copy()
rd = ImageDraw.Draw(remove)
for (x,y,w,h),poly in node_masks:
    rd.polygon([(x+px,y+py) for px,py in poly],fill=255)
for cx,cy in centers[:3]:
    rd.rectangle((cx-40,cy+60,cx+40,cy+114),fill=255)
remove = remove.filter(ImageFilter.MaxFilter(19))
small_rgb = np.asarray(source.convert('RGB').resize((512,288),Image.Resampling.LANCZOS))
small_mask = np.asarray(remove.resize((512,288),Image.Resampling.NEAREST))
repaired = cv2.inpaint(small_rgb,small_mask,5,cv2.INPAINT_TELEA)
restored = Image.fromarray(repaired).resize(source.size,Image.Resampling.BICUBIC)
# Add original fine paper fibres back only to the repaired areas.
grain_source = tiled((0,0,2048,1152),paper_sample).convert('RGB')
grain = np.asarray(grain_source,dtype=np.float32)-np.asarray(grain_source.filter(ImageFilter.GaussianBlur(2)),dtype=np.float32)
restored = Image.fromarray(np.clip(np.asarray(restored,dtype=np.float32)+grain,0,255).astype('uint8')).convert('RGBA')
blank = Image.composite(restored,source,remove)
# The large hidden leaflet area needs real paper fibres, not colour propagated
# from the neighbouring tabletop/wood by a broad inpaint mask.
paper_fill = tiled((0,0,2048,1152),paper_sample)
feather = Image.new('L',source.size)
ImageDraw.Draw(feather).rectangle((83,90,653,901),fill=255)
feather = feather.filter(ImageFilter.GaussianBlur(13))
blank = Image.composite(paper_fill,blank,feather)
# These overlaps belong to the bottom tray/coin, not the scroll sheet.
patch(blank,(510,827,1280,89),paper_sample)
edge = source.crop((1810,840,1900,916))
for px in range(510,1790,edge.width):
    blank.paste(edge,(px,840))
add('sheet',(105,125,1835,790),image=blank.crop((105,125,1940,915)))

deck=source.crop((513,821,1548,1137))
patch(deck,(112,25,874,270),paper_sample)
add('deck',(513,821,1035,316),[(49,6),(1004,2),(1017,20),(1033,302),(2,314),(0,292)],deck)
for i,x in enumerate([631,802,973,1140,1309]):
    add('card'+str(i+1),(x,849,160,259),[(18,0),(143,0),(158,16),(156,245),(143,258),(12,257),(1,244),(2,18)])
add('base',(88,930,323,154),[(19,5),(307,0),(321,19),(318,142),(9,152),(0,132),(5,22)])
add('coin',(1544,846,233,74),[(11,6),(218,0),(231,15),(229,67),(5,73),(0,21)])
add('items',(1550,919,344,200),[(14,5),(328,0),(343,187),(16,199),(0,20)])

template=(VIEW/'level-page-entrance-options.template.html').read_text(encoding='utf-8')
html=template.replace('__LEVEL_ASSETS__',json.dumps(assets,separators=(',',':')))
target=VIEW/'level-page-entrance-options.html'
target.write_text(html,encoding='utf-8')
assert len(html.encode('utf-8'))<1_000_000,len(html.encode('utf-8'))
assert '__LEVEL_' not in html
print(f'{target}: {target.stat().st_size:,} bytes, {len(assets)} layers')
