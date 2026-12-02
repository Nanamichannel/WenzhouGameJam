"""Encode native Godot proposals, including full native card entrance, inline."""
from pathlib import Path
from io import BytesIO
import base64
import json
import subprocess
import imageio_ffmpeg
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
FOLDER=ROOT.parent/'build/victory_reward_candidates'
VIEW=Path('C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be')
template=(VIEW/'victory-reward-options.template.html').read_text(encoding='utf-8')
poster=Image.open(FOLDER/'A/frame_0102.png');buffer=BytesIO();poster.save(buffer,'WEBP',quality=80)
template=template.replace('__POSTER__','data:image/webp;base64,'+base64.b64encode(buffer.getvalue()).decode())
for crf in [30,32,34,36]:
    html=template
    for key in 'ABC':
        folder=FOLDER/key
        capture=json.loads((folder/'capture.json').read_text(encoding='utf-8'))
        movie=FOLDER/f'{key}.mp4'
        subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-y','-loglevel','error','-framerate',str(capture['fps']),'-i',str(folder/'frame_%04d.png'),'-frames:v',str(capture['frames']),'-c:v','libx264','-preset','medium','-crf',str(crf),'-pix_fmt','yuv420p','-movflags','+faststart',str(movie)],check=True)
        html=html.replace(f'__VIDEO_{key}__','data:video/mp4;base64,'+base64.b64encode(movie.read_bytes()).decode())
    if len(html.encode('utf-8'))<1_000_000:break
assert len(html.encode('utf-8'))<1_000_000
assert '__VIDEO_' not in html
target=VIEW/'victory-reward-options.html';target.write_text(html,encoding='utf-8')
print(f'Native Godot video preview: {target.stat().st_size:,} bytes, CRF {crf}')
