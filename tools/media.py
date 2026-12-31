"""Makes the pretend camera roll used by the automatic checks, from public-domain pictures that come with scikit-image.
Every tricky case has a known right answer, written beside it in test/check.py."""
import os, random, subprocess, sys
from PIL import Image, ImageDraw, ImageFont
import skimage
D = os.path.join(os.path.dirname(skimage.__file__), "data"); O = sys.argv[1]; T = "/tmp/blinkmedia"; os.makedirs(T, exist_ok=True); os.makedirs(O, exist_ok=True)
names = {"coffee": "coffee.png", "space": "hubble_deep_field.jpg", "cat": "chelsea.png", "rocket": "rocket.jpg", "face": "astronaut.png", "grass": "grass.png", "brick": "brick.png", "moon": "moon.png"}
tint = {"grass": (120, 190, 90), "brick": (205, 105, 80), "moon": (120, 150, 215)}
for k, f in names.items():
    i = Image.open(os.path.join(D, f)).convert("RGB")
    if k in tint: i = Image.merge("RGB", [c.point(lambda v, m=m: min(255, int(v * m / 150))) for c, m in zip(i.split(), tint[k])])
    s = 1400 / min(i.size); i.resize((int(i.width * s), int(i.height * s)), Image.LANCZOS).save(f"{T}/{k}.png")

def ff(*a): subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *map(str, a)], check=True)
def pan(w, h, dx=8, dy=4): return f"scale={int(w*1.25)}:{int(h*1.25)}:force_original_aspect_ratio=increase,crop={w}:{h}:x='(iw-{w})/2+{dx}*(t-2)*4':y='(ih-{h})/2+{dy}*(t-2)*4'"
def clip(out, pic, secs, w, h, extra="", hz=330, codec=("-c:v", "libx264", "-crf", 27, "-preset", "slow", "-pix_fmt", "yuv420p"), before=()):
    ff("-loop", 1, "-framerate", 30, "-t", secs, "-i", f"{T}/{pic}.png", "-f", "lavfi", "-t", secs, "-i", f"sine=frequency={hz}:sample_rate=44100", "-vf", pan(w, h) + extra, *codec, "-c:a", "aac", "-b:a", "64k", "-shortest", *before, f"{O}/{out}")
blur = lambda a, b: f",gblur=sigma=14:enable='not(between(t,{a},{b}))'"

clip("IMG_0001.mov", "coffee", 6, 720, 1280, blur(3, 4.5), 440)
Image.open(f"{T}/face.png").crop((0, 0, 1400, 900)).save(f"{T}/head.png")  # the whole face, for a widescreen clip
clip("a.mp4", "grass", 3, 1280, 720, "", 300); clip("b.mp4", "head", 3, 1280, 720, "", 500)
ff("-i", f"{O}/a.mp4", "-i", f"{O}/b.mp4", "-filter_complex", "[0:v][0:a][1:v][1:a]concat=n=2:v=1:a=1", "-crf", 27, f"{O}/IMG_0002.mov"); os.remove(f"{O}/a.mp4"); os.remove(f"{O}/b.mp4")
clip("v12044gd0000saved.mp4", "rocket", 5, 540, 960, "", 700)
clip("IMG_0003.mov", "cat", 0.5, 960, 540, "", 600)
clip("t.mp4", "face", 3, 1280, 720, "", 350); ff("-display_rotation", 90, "-i", f"{O}/t.mp4", "-c", "copy", f"{O}/IMG_0004.mov"); os.remove(f"{O}/t.mp4")
clip("IMG_0005.mov", "rocket", 3, 1280, 720, "", 390, ("-c:v", "libx265", "-crf", 28, "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1", "-x265-params", "log-level=error:colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc", "-color_primaries", "bt2020", "-color_trc", "arib-std-b67", "-colorspace", "bt2020nc"))
ff("-loop", 1, "-framerate", 30, "-t", 40, "-i", f"{T}/space.png", "-f", "lavfi", "-t", 40, "-i", "sine=frequency=250:sample_rate=44100", "-vf", "scale=1280:1280,crop=960:540:x='160+40*sin(t/4)':y='300'" + blur(24, 28), "-crf", 30, "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "48k", f"{O}/IMG_0006.mov")
clip("live.mov", "cat", 3, 720, 960, "", 520); Image.open(f"{T}/cat.png").crop((300, 0, 1350, 1400)).resize((1080, 1440)).save(f"{O}/live.jpg", quality=85)
Image.open(f"{T}/coffee.png").resize((2016, 1344)).save(f"{O}/IMG_0010.jpg", quality=82)
i = Image.open(f"{T}/face.png").crop((200, 0, 1250, 1400)).rotate(90, expand=True); e = Image.Exif(); e[274] = 6; i.save(f"{O}/IMG_0011.jpg", quality=85, exif=e)
r = Image.new("RGB", (1200, 1600), "white"); d = ImageDraw.Draw(r); f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 40)
for n, l in enumerate(["RECEIPT", "", "Milk            1.45", "Bread           1.20", "Basmati rice    6.00", "Onions          0.95", "", "TOTAL           9.60", "", "Thank you"]): d.text((160, 200 + n * 90), l, fill="black", font=f)
r.save(f"{O}/IMG_0012.jpg", quality=80)

fill = []
for n, (k, shape) in enumerate([(k, s) for k in names for s in ((960, 540), (540, 960))]):
    out = f"IMG_1{n:03d}.mov"; clip(out, k, 2.5, *shape, f",hue=h={n * 11 % 40 - 20}", 260 + n * 30); fill.append(out)

random.seed(4); plan = []
def on(day, name, time="12:00:00", *more): plan.append(" ".join(["2026-" + day + "T" + time + "Z", name, *more]))
import datetime
d0 = datetime.date(2026, 1, 1)
for n in range(334):
    if random.random() < 0.42: on((d0 + datetime.timedelta(n)).strftime("%m-%d"), random.choice(fill), f"{random.randint(8, 20):02d}:15:00")
on("12-01", "IMG_0001.mov"); on("12-02", "IMG_0002.mov"); on("12-03", "v12044gd0000saved.mp4"); on("12-04", "v12044gd0000saved.mp4"); on("12-04", "IMG_0010.jpg", "18:00:00")
on("12-05", "IMG_0003.mov"); on("12-06", "IMG_0004.mov"); on("12-07", "IMG_0005.mov"); on("12-08", "IMG_0006.mov"); on("12-09", "IMG_0012.jpg"); on("12-10", "live.jpg", "12:00:00", "live.mov")
on("12-11", "IMG_1003.mov"); on("12-11", "IMG_0010.jpg", "19:00:00", "favourite"); on("12-13", "IMG_0011.jpg")
for h, x in enumerate(["IMG_1001.mov", "IMG_1006.mov", "IMG_0010.jpg", "IMG_1010.mov", "IMG_1015.mov", "IMG_0011.jpg"]): on("12-12", x, f"{10 + h}:00:00")
for n in range(14, 31): on(f"12-{n}", fill[(n * 5) % len(fill)]); 
on("12-31", "IMG_0001.mov", "09:30:00"); on("12-31", "IMG_1004.mov", "11:00:00"); on("12-31", "IMG_0010.jpg", "11:40:00"); on("12-31", "IMG_1009.mov", "13:00:00")
for y, x in [(2025, "IMG_1005.mov"), (2024, "IMG_1012.mov"), (2022, "IMG_1002.mov")]: plan += [f"{y}-12-31T15:00:00Z {x}", f"{y}-06-14T10:00:00Z IMG_1009.mov"]
def where(l):
    """Home is Nottingham, with three trips. Saved videos and one photo have no place, as in real life."""
    d, name = l[:10], l.split()[1]
    if name.startswith("v12") or d == "2026-12-13": return l
    trip = [(a, b, p) for a, b, p in [("2026-05-03", "2026-05-07", "51.508,-0.128"), ("2026-08-01", "2026-08-07", "35.777,10.826"), ("2026-12-20", "2026-12-22", "25.2048,55.2708")] if a <= d <= b]
    return l + " @" + (trip[0][2] if trip else "52.954,-1.150")
plan = [where(l) for l in plan]
open(f"{O}/plan.txt", "w").write("\n".join(sorted(plan)) + "\n")
ff("-f", "lavfi", "-t", 7, "-i", "sine=frequency=880:sample_rate=48000", "-c:a", "aac", "-b:a", "64k", f"{O}/tune.m4a")
ff("-f", "lavfi", "-i", "aevalsrc='0.7*sin(2*PI*220*t)*exp(-14*mod(t+0.35,0.6))+0.05*sin(2*PI*330*t)':s=44100:d=21", "-c:a", "aac", "-b:a", "64k", f"{O}/beat.m4a")  # 100 beats a minute
