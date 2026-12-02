"""Pack generated fire plates and derive restrained ordinary shots from skill sheets."""
from pathlib import Path
import json
import numpy as np
from PIL import Image,ImageOps
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'ui/art/combat';OUT.mkdir(parents=True,exist_ok=True)

def key_black(image):
    rgb=np.asarray(image.convert('RGB'),dtype=float)/255
    bright=rgb.max(axis=2)
    alpha=np.clip((bright-.025)/.975,0,1)
    unpremul=np.clip(rgb/np.maximum(alpha[:,:,None],.001),0,1)
    # Keep the hand-painted brightness, neutralize amber so each skill tint reads cleanly.
    gray=unpremul.max(axis=2)[:,:,None]
    unpremul=unpremul*.25+gray*.75
    return Image.fromarray(np.uint8(np.dstack((unpremul,alpha))*255),'RGBA')

def impact():
    image=Image.open(ROOT/'output/imagegen/combat/impact-source.png')
    sheet=Image.new('RGBA',(1024,1024))
    # The generator returned 5x3 visible chronological frames, not the requested 4x4.
    for index in range(15):
        cx=[103,303,505,710,921][index%5]
        cy=[260,507,742][index//5]
        frame=key_black(image.crop((cx-99,cy-112,cx+100,cy+113)))
        frame.thumbnail((226,226),Image.Resampling.LANCZOS)
        sheet.alpha_composite(frame,((index%4)*256+(256-frame.width)//2,(index//4)*256+(256-frame.height)//2))
    sheet.save(OUT/'impact_fire.png')
    return sheet

impact()
aura_path=ROOT/'output/imagegen/combat/aura-source.png'
if aura_path.exists():
    source=key_black(Image.open(aura_path))
    source=source.crop(source.getbbox())
    source.thumbnail((214,226),Image.Resampling.LANCZOS)
    base=Image.new('RGBA',(256,256));base.alpha_composite(source,((256-source.width)//2,232-source.height))
    atlas=Image.new('RGBA',(1024,1024))
    for index in range(16):
        phase=index/16*np.pi*2
        mesh=[]
        for y in range(0,256,16):
            def wave(at):return np.sin(phase+at/95)*4.5*max(0,1-at/244)
            top=wave(y);bottom=wave(y+16)
            mesh.append(((0,y,256,y+16),(top,y,bottom,y+16,256+bottom,y+16,256+top,y)))
        frame=base.transform((256,256),Image.Transform.MESH,mesh,Image.Resampling.BICUBIC)
        atlas.alpha_composite(frame,((index%4)*256,(index//4)*256))
    atlas.save(OUT/'skill_flame.png')
for path in (ROOT/'ui/art/projectiles').glob('*.png'):
    if path.stem.startswith(('ordinary_','source_')):continue
    sheet=Image.open(path).convert('RGBA')
    if sheet.size!=(1024,1024):continue
    arr=np.array(sheet).astype(float)/255
    yy,xx=np.indices((1024,1024));xx=xx%256;yy=yy%256
    core=np.clip(1.2-((xx-170)/180)**2-((yy-128)/125)**2,0,1)
    arr[:,:,3]*=.74*core
    gray=arr[:,:,:3].mean(axis=2,keepdims=True)
    arr[:,:,:3]=arr[:,:,:3]*.82+gray*.18
    Image.fromarray(np.uint8(np.clip(arr,0,1)*255),'RGBA').save(OUT/('ordinary_'+path.name))
manifest={'mode':'user-authorized third-party gpt-image-2 via image_api_compat.py','impact_source':'output/imagegen/combat/impact-source.png',
          'impact_grid_detected':[5,3],'impact_output_grid':[4,4],'frame_size':256,'ordinary_projectiles':9,
          'aura_source':'output/imagegen/combat/aura-source.png','aura_animation':'16 phase-looped fixed-foot flame deformations'}
(OUT/'generation.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
print('Packed true-alpha impact explosion and 9 quieter ordinary projectile sheets')
