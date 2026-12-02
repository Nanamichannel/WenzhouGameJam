"""Build a compact inline comparison using captured Godot frames, not simulated FX."""
from pathlib import Path
from io import BytesIO
import base64
import json
import subprocess
import imageio_ffmpeg
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
CAPTURE = ROOT.parent / "build/card_selection_candidates_20261202"
VIEW = Path("C:/Users/NananmiRainn/.codex/visualizations/2026/12/01/01a2328f-9350-7711-8499-9ea6a530ac24")
VIEW.mkdir(parents=True, exist_ok=True)
template = (ROOT / "tools/card_selection_options.template.html").read_text(encoding="utf-8")
meta = json.loads((CAPTURE / "capture.json").read_text(encoding="utf-8"))

for quality in (27, 30, 33, 36):
    fragment = template
    sizes = {}
    for key in "ABC":
        video = CAPTURE / f"{key}.mp4"
        subprocess.run([
            imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error",
            "-framerate", str(meta["fps"]), "-i", str(CAPTURE / key / "frame_%04d.png"),
            "-frames:v", str(meta["frames"]), "-vf", "crop=780:360:90:80",
            "-c:v", "libx264", "-preset", "medium", "-crf", str(quality),
            "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(video)
        ], check=True)
        poster = Image.open(CAPTURE / f"{key}.png").convert("RGB")
        poster = poster.crop((120, 107, 1160, 587)).resize((780, 360), Image.Resampling.LANCZOS)
        stream = BytesIO()
        poster.save(stream, "WEBP", quality=82)
        fragment = fragment.replace(f"__POSTER_{key}__", "data:image/webp;base64," + base64.b64encode(stream.getvalue()).decode())
        fragment = fragment.replace(f"__VIDEO_{key}__", "data:video/mp4;base64," + base64.b64encode(video.read_bytes()).decode())
        sizes[key] = video.stat().st_size
    if len(fragment.encode("utf-8")) < 1_000_000:
        break
assert len(fragment.encode("utf-8")) < 1_000_000
assert "__VIDEO_" not in fragment and "__POSTER_" not in fragment
assert '\\"' not in fragment
target = VIEW / "card-selection-options.html"
target.write_text(fragment, encoding="utf-8")
print(json.dumps({"path": str(target), "bytes": target.stat().st_size, "crf": quality, "videos": sizes}, ensure_ascii=False))
