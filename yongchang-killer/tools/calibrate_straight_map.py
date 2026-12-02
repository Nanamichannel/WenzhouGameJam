"""Calibrate directly from the author's marked map, never uniform logical row spacing."""
from pathlib import Path
from PIL import Image, ImageDraw
import json
ROOT=Path(__file__).resolve().parents[1]
MARKUP_SIZE=(1711,969)
SOURCE_SIZE=(1192,669)
data=json.loads((ROOT/'content/generated/formal_map.json').read_text(encoding='utf-8'))
xs=[154,290,405,508,620,740,847,939,1039,1159,1270,1375,1483,1620]
ys=[90,161,232,300,390,467,550,637,716,788,862]
rows=[[[x,y] for x in xs] for y in ys]
measured={
 'D3':(160,161),'D4':(166,232),'D5':(151,319),'D6':(155,390),'D7':(171,462),
 'E3':(282,154),'E4':(288,222),'E5':(293,293),'E6':(274,387),'E7':(291,465),'E8':(298,545),'E9':(305,623),
 'F5':(405,296),'F6':(387,404),'F7':(397,484),'F8':(408,565),'F9':(404,628),'F10':(395,691),'F11':(406,752),
 'G5':(507,295),'G6':(507,381),'G7':(515,447),'G8':(510,578),'G9':(507,648),'G10':(501,706),'G11':(501,753),
 'H3':(624,173),'H4':(617,240),'H5':(626,307),'H6':(623,403),'H7':(624,475),'H8':(627,567),'H9':(619,637),'H10':(619,711),
 'I4':(742,230),'I5':(746,304),'I6':(734,389),'I7':(749,466),'I8':(748,529),'I9':(721,639),'I10':(735,706),'I11':(753,781),'I12':(767,858),
 'J8':(843,526),'J9':(831,633),'J10':(846,699),'J11':(861,768),'J12':(856,867),
 'K8':(934,527),'K9':(939,633),'K10':(939,699),'K11':(946,763),'K12':(941,869),
 'L5':(1041,273),'L6':(1045,336),'L7':(1040,400),'L8':(1042,466),'L9':(1036,644),'L10':(1042,711),'L11':(1039,787),'L12':(1052,867),
 'M5':(1158,273),'M6':(1156,330),'M7':(1161,398),'M8':(1147,456),'M9':(1161,620),'M10':(1157,726),'M11':(1154,793),'M12':(1159,864),
 'N5':(1263,279),'N9':(1265,611),'N10':(1278,726),'N11':(1265,788),'N12':(1265,845),
 'O5':(1367,284),'O9':(1363,620),'O10':(1372,724),'O11':(1371,794),'O12':(1380,862),
 'P5':(1478,284),'P10':(1484,726),'P11':(1477,784),'P12':(1486,839),
}
for address,point in measured.items():rows[int(address[1:])-2][ord(address[0])-68]=list(point)
# Long straight roads share one axis instead of copying hand-mark wobble.
for y in range(11):rows[y][4][0]=620
for y in range(5):rows[y][0][0]=154
for x in range(3):rows[4][x][1]=390
for y in range(4,7):rows[y][2][0]=405
for x in range(2,5):rows[6][x][1]=567
for x in range(3,9):rows[7][x][1]=637
for y in range(3,11):rows[y][8][0]=1039
for x in range(8,14):rows[3][x][1]=280
for x in range(4,14):rows[8][x][1]=716
for x in range(8,14):rows[9][x][1]=788
for x in range(4,14):rows[10][x][1]=862
for y in [8,9]:rows[y][5][0]=740
scale=720/SOURCE_SIZE[1]
crop_x=(SOURCE_SIZE[0]*scale-1280)/2
source_rows=[[[x/MARKUP_SIZE[0]*SOURCE_SIZE[0],y/MARKUP_SIZE[1]*SOURCE_SIZE[1]] for x,y in row] for row in rows]
converted=[[[round(x*scale-crop_x,3),round(y*scale,3)] for x,y in row] for row in source_rows]
lines=['extends RefCounted','','## Calibrated to author markup e2670aaa (1711x969), not uniform row spacing.',
       '## Centers use the same 1192x669 map aspect-cover transform as the visible art.','const ROWS := [']
for row in converted:lines.append('\t['+', '.join(f'Vector2({x}, {y})' for x,y in row)+'],')
# Roadside wall seams. Local high-platform footprints/centers are defined in
# ui/art/fort_platforms.gd, independently of this road and fallback grid lattice.
terrace_corners={
 (8,4):(688,209),(8,5):(688,252),(8,6):(688,294),(8,7):(688,400),(8,8):(688,448),
 (9,4):(756,209),(10,4):(833,209),
 (9,5):(758,252),(10,5):(834,252),
 (9,6):(760,294),(10,6):(835,294),
 (9,7):(765,400),(10,7):(838,400),(11,7):(913,400),(12,7):(990,400),
 (9,8):(767,448),(10,8):(841,448),(11,8):(916,448),(12,8):(990,448),
}
lines+= [']','','## Source-image wall/terrace edges; shared by drawing and pointer picking.','const CORNERS := {']
for (x,y),(px,py) in terrace_corners.items():
    lines.append(f'\tVector2i({x}, {y}): Vector2({px*scale-crop_x:.3f}, {py*scale:.3f}),')
lines+= ['}','','const CORNER_Y_OFFSETS := {}','']
(ROOT/'ui/art/fort_layout.gd').write_text('\n'.join(lines),encoding='utf-8')
im=Image.open(ROOT/'ui/art/battle_layout_straight.png').convert('RGB');draw=ImageDraw.Draw(im)
for y,row in enumerate(source_rows):
    for x,(px,py) in enumerate(row):
        mark=data['cells'][y][x]
        if mark=='X':continue
        tint=(25,100,210) if mark=='G' else (175,40,40)
        draw.ellipse((px-3,py-3,px+3,py+3),fill=tint)
        draw.text((px+3,py-12),f'{chr(68+x)}{y+2}',fill=tint)
for route in data['routes']:
    points=[tuple(source_rows[p['y']][p['x']]) for p in route['pathXY']]
    draw.line(points,fill=(215,145,10),width=2)
out=ROOT.parent/'build/straight_map_review';out.mkdir(parents=True,exist_ok=True)
im.save(out/'calibration.png')
(out/'centers.json').write_text(json.dumps({'source_size':SOURCE_SIZE,'author_markup_size':MARKUP_SIZE,'rows':source_rows,'art_rows':converted,'author_measured':measured},indent=2),encoding='utf-8')
print('Calibrated directly to author markup; G9-L9 at markup y637; six road axes straight')
