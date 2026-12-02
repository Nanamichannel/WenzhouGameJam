"""Apply the author-approved portrait roles to packaged content, with workbook edits as data."""
from pathlib import Path
import json,re
ROOT=Path(__file__).resolve().parents[1]
BASE=['B01','B02','B03','B04','B05','B06','B07','B08','B01','B01','B02','B02','B03','B07','B04','B08',
      'B06','B05','B06','B05','B04','B03','B06','B02','B03','B07','B06','B05','B01','B01','B06','B05']
GROUND={'B02','B03','B04','B06','B08'}
design_path=ROOT/'content/generated/design.json'
abilities_path=ROOT/'content/abilities/cards.json'
design=json.loads(design_path.read_text(encoding='utf-8'))
abilities=json.loads(abilities_path.read_text(encoding='utf-8'))
dtext=design_path.read_text(encoding='utf-8');atext=abilities_path.read_text(encoding='utf-8')
spec=[]
for card,base in zip(design['cards'],BASE):
    id=card['id'];ground=base in GROUND
    diameter=(1 if card['class']=='肉盾' else 3) if ground else 6
    name='破阵·王诤' if id=='B26' else card['name']
    terrain='ground' if ground else 'high'
    # Match one card entry, stopping at the next same-depth card key.
    pattern=rf'(    "{id}": \{{.*?)(?=\n    "B\d\d":|\n  \}}\n\}})'
    match=re.search(pattern,atext,re.S);assert match,id
    entry=match[1]
    entry=re.sub(r'"terrain": "(?:high|ground)"',f'"terrain": "{terrain}"',entry,count=1)
    entry=re.sub(r'\n      "deploymentOverride": \{"terrain": "high"\},','',entry)
    if not ground and (card['block']>0 or abilities['cards'][id].get('skill',{}).get('blockBonus',0)>0):
        entry=entry.replace(f'    "{id}": {{',f'    "{id}": {{\n      "deploymentOverride": {{"terrain": "high"}},',1)
    if re.search(r'\n      "range": ',entry):
        entry=re.sub(r'(\n      "range": )[-.\d]+',rf'\g<1>{diameter/2}',entry,count=1)
    else:entry=entry.replace(f'    "{id}": {{',f'    "{id}": {{\n      "range": {diameter/2},',1)
    overrides=[]
    skill=abilities['cards'][id].get('skill',{})
    if skill.get('rangeOverride',0)>0:
        entry=re.sub(r'("rangeOverride": )[-.\d]+',rf'\g<1>{diameter/2}',entry)
        overrides.append({'path':'skill/rangeOverride','value':diameter/2})
    atext=atext[:match.start()]+entry+atext[match.end():]
    dp=rf'(      "id": "{id}",.*?"rangeDiameter": )[-.\d]+'
    dtext,count=re.subn(dp,rf'\g<1>{float(diameter)}',dtext,count=1,flags=re.S);assert count,id
    if id=='B26':dtext=dtext.replace('"name": "破阵·王德"','"name": "破阵·王诤"')
    # Offline numeric skill tuning must agree with the new attack range too.
    if overrides:
        path_pattern=rf'(    "{id}": \{{[^{{}}]*?"skill/rangeOverride": )[-.\d]+'
        dtext=re.sub(path_pattern,rf'\g<1>{diameter/2}',dtext)
    spec.append({'id':id,'name':name,'base':base,'terrain':terrain,'job':card['class'],
                 'diameter':diameter,'skill_edits':overrides})
json.loads(atext);json.loads(dtext)
abilities_path.write_text(atext,encoding='utf-8');design_path.write_text(dtext,encoding='utf-8')
out=ROOT.parent/'build/character_roles_update';out.mkdir(exist_ok=True)
(out/'roles.json').write_text(json.dumps(spec,ensure_ascii=False,indent=2),encoding='utf-8')
print('Applied 32 portrait roles; ground',sum(x['terrain']=='ground' for x in spec),'high',sum(x['terrain']=='high' for x in spec))
