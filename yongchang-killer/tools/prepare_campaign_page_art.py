"""Lossless production layers from approved C-v2, with local live-value masks only.
Never pass production art through the compressed animation preview assets.
"""
from pathlib import Path
import json
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
ROOT=Path(__file__).resolve().parents[1]
source=Image.open(ROOT/'output/imagegen/level-select-concepts-20261201/C-v2.png').convert('RGBA')
target=ROOT/'ui/art/campaign'
manifest={}
def repair(im, boxes=(), polygons=()):
    mask=Image.new('L',im.size);d=ImageDraw.Draw(mask)
    for box in boxes:d.rectangle(box,fill=255)
    for poly in polygons:d.polygon(poly,fill=255)
    if not mask.getbbox():return im.copy()
    # Tight content boxes include the pale halo around generated lettering.
    # Keep masks clear of each authored border and restore from local paper.
    pixels=np.array(im.convert('RGB'))
    rgb=cv2.inpaint(pixels,np.array(mask),3,cv2.INPAINT_NS)
    result=Image.fromarray(rgb).convert('RGBA');result.putalpha(im.getchannel('A'))
    return result

def local_paper(im,box,sample):
    x,y,r,b=box;w,h=r-x,b-y
    tile=source.crop(sample).convert('RGB')
    # Mirrored repeats have no abrupt texture seam. Poisson blending matches
    # the original plate lighting without carrying old lettering into the fill.
    patch=Image.new('RGB',(w,h))
    for yy in range(0,h,tile.height):
        for xx in range(0,w,tile.width):
            t=tile.transpose(Image.Transpose.FLIP_LEFT_RIGHT) if (xx//tile.width)%2 else tile
            if (yy//tile.height)%2:t=t.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            patch.paste(t,(xx,yy))
    mask=np.full((h,w),255,dtype=np.uint8)
    rgb=cv2.seamlessClone(np.array(patch),np.array(im.convert('RGB')),mask,(x+w//2,y+h//2),cv2.NORMAL_CLONE)
    out=Image.fromarray(rgb).convert('RGBA');out.putalpha(im.getchannel('A'))
    return out

def add(name,box,polygon=None,image=None,padding=0):
    x,y,w,h=box
    im=source.crop((x,y,x+w,y+h)) if image is None else image.copy()
    if polygon:
        mask=Image.new('L',(w,h));ImageDraw.Draw(mask).polygon(polygon,fill=255)
        if padding:mask=mask.filter(ImageFilter.MaxFilter(padding*2+1)).filter(ImageFilter.GaussianBlur(1))
        im.putalpha(mask)
    im.save(target/(name+'.png'));manifest[name]=list(box)

# Keep the existing empty tabletop, which contains no UI or values.
manifest['table']=[0,0,2048,1152]
add('rollLeft',(0,80,155,852),[(49,13),(120,14),(142,39),(138,793),(115,837),(35,841),(12,817),(18,57)],padding=5)
add('rollRight',(1890,80,158,852),[(34,14),(111,14),(144,39),(150,804),(121,837),(37,838),(14,808),(14,46)],padding=5)
for name,box in [('title',(22,2,357,88)),('back',(1860,13,176,60))]:
    x,y,w,h=box;im=source.crop((x,y,x+w,y+h))
    rgb=np.array(im,dtype=np.float32)
    alpha=np.clip((rgb[:,:,0]-rgb[:,:,1]-16)/26,0,1)*255
    im.putalpha(Image.fromarray(alpha.astype('uint8')))
    add(name,box,image=im)
pacts=source.crop((508,12,1708,123))
pacts=local_paper(pacts,(31,17,1171,95),(646,41,687,90))
add('pacts',(508,12,1200,111),[(17,7),(1183,4),(1195,21),(1192,102),(8,109),(0,91),(6,18)],pacts,padding=3)

# Full original leaflet: keep its parchment edge, fibres, map frame and shadows.
panel=source.crop((124,137,600,859))
# The base leaflet contains paper only below the tabs. Map, enemy summary
# and action button are separate layers so switching tabs cannot reveal
# a baked copy under the live widgets (including the copy on the sheet).
for box in [(65,63,410,130),(27,220,432,699)]:
    panel=local_paper(panel,box,(175,270,532,297))
add('panel',(124,137,476,722),[(2,1),(470,0),(475,710),(5,721),(0,30)],panel,padding=3)
add('tabs',(160,300,383,56))
add('mapFrame',(157,364,385,246))
enter=source.crop((171,732,533,829))
enter=local_paper(enter,(65,17,306,78),(190,752,235,801))
add('enter',(171,732,362,97),[(9,8),(338,8),(350,16),(350,88),(338,94),(3,94),(1,83),(2,17)],enter,padding=1)

centers=[(798,301),(1027,301),(1252,301),(1463,301),(1663,301),(1660,511),(1486,511),(1299,511),(1111,511),(890,511),(999,696),(1276,696)]
route_mask=Image.new('L',source.size);d=ImageDraw.Draw(route_mask)
points=[(798,307),(1663,307),(1725,318),(1775,359),(1795,406),(1792,455),(1755,490),(1663,514),(890,514),(815,523),(775,554),(764,584),(764,640),(780,673),(819,692),(879,697),(997,697),(1276,697)]
d.line(points,fill=255,width=25,joint='curve')
d.rectangle((1715,364,1840,443),fill=255);d.rectangle((704,571,836,645),fill=255)
for cx,cy in centers:d.polygon([(cx,cy-63),(cx+70,cy+5),(cx,cy+68),(cx-70,cy+5)],fill=0)
route=source.copy();route.putalpha(route_mask.filter(ImageFilter.GaussianBlur(.5)))
add('route',(0,0,2048,1152),image=route)

# Remove foreground route/node ink from the underlying sheet. Foreground is
# independently revealed, with its original texture already in each layer.
mask=route_mask.copy();d=ImageDraw.Draw(mask)
for cx,cy in centers:d.polygon([(cx,cy-68),(cx+79,cy+7),(cx,cy+76),(cx-79,cy+7)],fill=255)
d.rectangle((1350,200,1566,408),fill=255)
for cx,cy in centers[:3]:d.rectangle((cx-30,cy+64,cx+34,cy+99),fill=255)
blank=Image.fromarray(cv2.inpaint(np.array(source.convert('RGB')),np.array(mask),7,cv2.INPAINT_TELEA)).convert('RGBA')
# Cover the partial tray/coin overlap below the scroll using the adjacent
# original lower paper edge, never a tiled rectangular paper patch.
edge=source.crop((620,740,1895,823))
blank.paste(edge.crop((0,0,1275,80)),(620,823))
# Retain the authored lower outline where it is visible to the right.
blank.paste(source.crop((1540,823,1900,906)),(1540,823))
blank.paste(panel,(124,137))
add('sheet',(105,125,1835,790),image=blank.crop((105,125,1940,915)))

node=source.crop((961,248,1087,366));node=repair(node,boxes=[(40,29,88,64),(43,66,86,91)])
add('node2',(961,248,126,118),[(63,1),(125,59),(63,117),(1,59)],node)
selected=source.crop((1351,191,1575,405));selected=repair(selected,boxes=[(80,86,135,120),(89,124,139,156)])
mask=Image.new('L',selected.size)
ImageDraw.Draw(mask).polygon([(112,58),(179,110),(112,176),(46,110)],fill=255)
rgb=np.array(selected.convert('RGB'))
ink=((rgb[:,:,2]<116)&((rgb[:,:,0].astype(int)-rgb[:,:,1])>25)).astype('uint8')*255
mask=Image.fromarray(np.maximum(np.array(mask),ink))
selected.putalpha(mask)
add('node4',(1351,191,224,214),image=selected)
# Small original pen-drawn pictograms, retaining paper colour only locally.
for name,box in [('battleIcon',(780,317,35,29)),('eventIcon',(1231,312,29,36)),('bossIcon',(1256,698,42,36)),('check',(773,366,49,35))]:
    x,y,w,h=box;im=source.crop((x,y,x+w,y+h))
    rgb=np.array(im.convert('RGB'),dtype=np.float32)
    alpha=np.clip((180-rgb[:,:,1])/65,0,1)*255
    im.putalpha(Image.fromarray(alpha.astype('uint8')))
    add(name,box,image=im)


# The tray silhouette, perspective and vertical label stay pixel-for-pixel.
deck=source.crop((499,807,1562,1151))
# The concept cards cover almost the whole tray floor. Restore that hidden
# floor from its own clean wood strip, preserving the complete original rim.
strip=source.crop((1504,878,1516,1083)).convert('RGB')
wood=strip.resize((1063,250),Image.Resampling.BICUBIC)
wood=wood.filter(ImageFilter.GaussianBlur(1.2))
gr=np.array(source.crop((1350,580,1580,640)).convert('RGB'),dtype=np.float32)
gr-=cv2.GaussianBlur(gr,(0,0),2)
gr=np.tile(gr,(5,5,1))[:250,:1063]
wood=Image.fromarray(np.clip(np.array(wood,dtype=np.float32)+gr*.65,0,255).astype('uint8')).convert('RGBA')
floor=deck.copy();floor.paste(wood,(0,34))
mask=Image.new('L',deck.size)
ImageDraw.Draw(mask).polygon([(135,34),(1005,34),(1025,284),(115,284)],fill=255)
mask=mask.filter(ImageFilter.GaussianBlur(2))
deck=Image.composite(floor,deck,mask)
add('deck',(499,807,1063,344),[(61,18),(1018,15),(1033,35),(1052,320),(13,332),(0,302)],deck,padding=4)
base=source.crop((74,916,425,1098));base=repair(base,boxes=[(205,39,300,83),(199,101,305,151)])
add('base',(74,916,351,182),[(31,20),(322,14),(338,33),(334,156),(23,169),(14,146),(19,36)],base,padding=4)
coin=source.crop((1530,832,1791,934));coin=repair(coin,boxes=[(171,24,224,75)])
add('coin',(1530,832,261,102),[(25,20),(232,14),(247,29),(245,81),(19,87),(14,35)],coin,padding=4)
add('items',(1536,905,372,228),[(28,19),(342,14),(357,201),(30,213),(14,34)],padding=4)
(target/'layout.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
print('Prepared',len(manifest),'lossless original art layers')
