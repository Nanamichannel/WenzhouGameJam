"""Extract the selected A design losslessly; live cards/text stay independent."""
from pathlib import Path
import json
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT=Path(__file__).resolve().parents[1]
source=Image.open(ROOT/'output/imagegen/reward-ui-20261201/A.png').convert('RGBA')
OUT=ROOT/'ui/art/reward_scroll';OUT.mkdir(parents=True,exist_ok=True)
layout={}

def paper(im,box,sample):
    x,y,r,b=box;w,h=r-x,b-y
    tile=source.crop(sample).convert('RGB');patch=Image.new('RGB',(w,h))
    for yy in range(0,h,tile.height):
        for xx in range(0,w,tile.width):
            t=tile.transpose(Image.Transpose.FLIP_LEFT_RIGHT) if xx//tile.width%2 else tile
            if yy//tile.height%2:t=t.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            patch.paste(t,(xx,yy))
    rgb=cv2.seamlessClone(np.array(patch),np.array(im.convert('RGB')),np.full((h,w),255,dtype=np.uint8),(x+w//2,y+h//2),cv2.NORMAL_CLONE)
    result=Image.fromarray(rgb).convert('RGBA');result.putalpha(im.getchannel('A'))
    return result

def add(name,box,im=None,polygon=None):
    x,y,w,h=box
    im=source.crop((x,y,x+w,y+h)) if im is None else im
    if polygon:
        mask=Image.new('L',im.size);ImageDraw.Draw(mask).polygon(polygon,fill=255)
        mask=mask.filter(ImageFilter.GaussianBlur(1))
        im.putalpha(mask)
    im.save(OUT/(name+'.png'));layout[name]=list(box)

# Exact grain from the source, no flat colour or final screenshot replacement.
tile=source.crop((420,10,800,110))
table=Image.new('RGBA',source.size)
for y in range(0,1152,100):
    for x in range(0,2048,380):table.paste(tile,(x,y))
add('table',(0,0,2048,1152),table)
blank=paper(source,(325,355,1690,928),(1700,380,1810,780))
# User removed both the page title and instruction; also remove baked round
# ornaments so the compact live round label can move up without remnants.
blank=paper(blank,(755,151,1290,361),(1700,380,1810,780))
blank.paste(source.crop((1310,932,1810,999)),(770,932))
add('sheet',(110,133,1820,865),blank.crop((110,133,1930,998)))
add('left',(32,72,170,971),polygon=[(69,4),(124,7),(154,43),(127,842),(114,934),(80,962),(12,954),(3,924),(24,69)])
add('right',(1848,74,185,979),polygon=[(78,7),(132,8),(166,40),(182,922),(162,956),(122,972),(50,957),(18,932),(37,49)])
add('times',(428,825,168,80))
add('confirm',(772,945,493,137))
add('skip',(174,1028,210,78))
add('deck',(1428,15,214,87))
coin=source.crop((1665,12,1940,100))
coin=paper(coin,(168,8,273,80),(1980,12,2038,90))
add('coin',(1665,12,275,88),coin)
(OUT/'layout.json').write_text(json.dumps(layout,indent=2),encoding='utf-8')
print('Prepared selected A: original scroll, grain, shadows and controls')
