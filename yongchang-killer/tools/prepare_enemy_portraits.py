"""Extract the author's eight sprites and separate existing neutral shadow pixels.

This is asset slicing/layer separation, never redraws the author's line work.
"""
from pathlib import Path
import json, shutil
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'ui/art/enemies'
SOURCE = ROOT / 'Cailiao/UI/敌军/八种敌军.png'
UPLOAD = Path('C:/Users/NANANM~1/AppData/Local/Temp/codex-clipboard-630c94fd-2cd0-402c-bcb6-e92dc4d45ece.png')
IDS = ['WARRIOR','ARCHER','TANK','SUPPORT','ASSASSIN','BOSS_A','BOSS_B','BOSS_C']
BOXES = [(45,100,240,280),(350,100,510,280),(635,100,815,280),(915,100,1080,280),
         (65,470,240,640),(350,470,510,640),(645,470,815,640),(900,470,1115,640)]

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    SOURCE.parent.mkdir(parents=True,exist_ok=True)
    if not SOURCE.exists(): shutil.copy2(UPLOAD,SOURCE)
    sheet=Image.open(SOURCE).convert('RGBA')
    manifest={'source':'res://Cailiao/UI/敌军/八种敌军.png','order':IDS,'sprites':{}}
    for id,box in zip(IDS,BOXES):
        tile=sheet.crop(box)
        a=np.array(tile)
        rgb=a[:,:,:3].astype(float)
        # Flat tan canvas, including its antialiased fringe. Retain white outlines.
        distance=np.linalg.norm(rgb-np.array([236,204,140]),axis=2)
        alpha=np.clip((distance-10)/22,0,1)
        a[:,:,3]=(a[:,:,3]*alpha).astype('uint8')
        tile=Image.fromarray(a)
        bounds=tile.getchannel('A').getbbox()
        assert bounds,id
        tile=tile.crop(bounds)
        # Small transparent padding retains every complete shoe and weapon.
        body=Image.new('RGBA',(tile.width+8,tile.height+6))
        body.alpha_composite(tile,(4,2))
        body.save(OUT/f'{id}.png')
        manifest['sprites'][id]={'region':box,'size':body.size}
    (OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
    from separate_character_ground import build, install
    install(build(("white",)))
    print('Extracted 8 enemy portraits; completely separated neutral shadows from 8 original white bodies')

if __name__=='__main__':main()
