"""Key user-authorized generated variants, preserving their original palette."""
from pathlib import Path
from PIL import Image
import numpy as np
import json

ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'output/imagegen/victory-title-20261201'
background=Image.open(ROOT.parent/'build/victory_reward_candidates/battle_source.png').convert('RGBA')
# Identical real gameplay background/scale for an honest title comparison.
shade=Image.new('RGBA',background.size,(33,23,10,28))
background=Image.alpha_composite(background,shade)
manifest={'model':'gpt-image-2','mode':'user-authorized CLI edit via image_api_compat.py',
          'reference':'output/imagegen/level-select-concepts-20261201/C-v2.png',
          'selected':None,'candidates':{}}
for key,name in [('A','朴墨纸边'),('B','素纸捷报'),('C','朱砂报捷')]:
    source=Image.open(OUT/f'{key}-source.png').convert('RGBA')
    pixels=np.array(source,dtype=np.float32)/255
    excess=pixels[:,:,1]-np.maximum(pixels[:,:,0],pixels[:,:,2])
    mask=np.clip((excess-.07)/.38,0,1);mask=mask*mask*(3-2*mask)
    pixels[:,:,3]*=1-mask
    spill=pixels[:,:,1]>np.maximum(pixels[:,:,0],pixels[:,:,2])
    pixels[:,:,1]=np.where(spill,pixels[:,:,0]*.92,pixels[:,:,1])
    cut=Image.fromarray(np.clip(pixels*255,0,255).astype('uint8'),'RGBA')
    box=cut.getchannel('A').getbbox()
    cut=cut.crop((max(0,box[0]-20),max(0,box[1]-20),min(cut.width,box[2]+20),min(cut.height,box[3]+20)))
    cut.save(OUT/f'{key}.png')
    framed=background.copy()
    thumbnail=cut.resize((1020,round(cut.height*1020/cut.width)),Image.Resampling.LANCZOS)
    framed.alpha_composite(thumbnail,((framed.width-thumbnail.width)//2,(framed.height-thumbnail.height)//2))
    framed.convert('RGB').save(OUT/f'{key}-ingame.jpg',quality=95)
    visible=np.array(cut)[:,:,3]>128
    rgb=np.array(cut)[:,:,:3]/255
    saturation=(rgb.max(2)-rgb.min(2))/np.maximum(rgb.max(2),.001)
    vivid_yellow=visible&(rgb[:,:,0]>.85)&(rgb[:,:,1]>.55)&(rgb[:,:,2]<.32)&(saturation>.6)
    manifest['candidates'][key]={'name':name,'asset':str((OUT/f'{key}.png').relative_to(ROOT)),
         'preview':str((OUT/f'{key}-ingame.jpg').relative_to(ROOT)),
         'prompt':str((OUT/f'prompt-{key}.txt').relative_to(ROOT)),
         'vivid_yellow_pixel_fraction':float(vivid_yellow.sum()/visible.sum())}
    print(key,name,cut.size,'vivid yellow',round(float(vivid_yellow.sum()/visible.sum()),5))
(OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
prompts='# 战斗胜利标题重画提示词\n\n用户要求降低黄色饱和度，贴近手绘纸纹与棕墨游戏美术。沿用已授权第三方 gpt-image-2 和兼容脚本；三图均独立生成，参考原 C-v2。输出为候选，尚未替换正式胜利素材。\n'
for key in 'ABC':prompts+='\n## '+key+'\n\n'+(OUT/f'prompt-{key}.txt').read_text(encoding='utf-8-sig')+'\n'
(OUT/'prompts.md').write_text(prompts,encoding='utf-8')
