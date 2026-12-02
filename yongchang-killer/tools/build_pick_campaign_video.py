"""Encode actual Godot transition frames into a self-contained playback preview."""
from pathlib import Path
import subprocess,base64,json
from io import BytesIO
import imageio_ffmpeg
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
FOLDER=ROOT.parent/'build/pick_campaign_video'
VIEW=Path('C:/Users/NananmiRainn/.codex/visualizations/2026/11/29/01a22612-e5a4-74f1-a331-6eb96ebf81be')
movie=FOLDER/'collection-to-scroll.mp4'
capture=json.loads((FOLDER/'capture.json').read_text(encoding='utf-8'))
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),'-y','-loglevel','error','-framerate',str(capture['fps']),'-i',str(FOLDER/'frame_%04d.png'),'-frames:v',str(capture['frames']),'-c:v','libx264','-preset','medium','-crf','29','-pix_fmt','yuv420p','-movflags','+faststart',str(movie)],check=True)
poster=Image.open(FOLDER/'frame_0000.png');b=BytesIO();poster.save(b,'WEBP',quality=78)
template=(VIEW/'pick-campaign-transition.template.html').read_text(encoding='utf-8')
html=template.replace('__MOVIE__','data:video/mp4;base64,'+base64.b64encode(movie.read_bytes()).decode()).replace('__POSTER__','data:image/webp;base64,'+base64.b64encode(b.getvalue()).decode())
target=VIEW/'pick-campaign-transition.html';target.write_text(html,encoding='utf-8')
assert target.stat().st_size<1_000_000,target.stat().st_size
print(f'Actual video {movie.stat().st_size:,} bytes; inline preview {target.stat().st_size:,} bytes')
