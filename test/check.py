"""Checks what the app picked and the films it made, against the right answers. check.py <pictures folder>"""
import json, os, subprocess, sys
import numpy as np
O = sys.argv[1]; bad = 0
def check(n, ok, extra=""):
    global bad; bad += not ok; print(("ok   " if ok else "FAIL ") + n, "" if ok else extra)
found = json.load(open(f"{O}/diary.json"))["found"]; first = lambda d: (found.get(d, {}).get("picks") or [None])[0]
def near(d, a, b, why): p = first(d); check(why, bool(p) and a <= p["start"] <= b, p)
check("every pretend photo and video went in", open(f"{O}/seeded.txt").read().strip() == "", open(f"{O}/seeded.txt").read())
near("2026-12-01", 2.9, 3.6, "finds the sharp part of a blurred clip"); near("2026-12-02", 2.9, 5, "finds the face"); near("2026-12-08", 23.5, 27.5, "finds the sharp part of a long clip")
near("2026-12-05", 0, 0, "a clip under a second starts at the start"); check("a saved video isn't used", first("2026-12-03") is None and found["2026-12-03"]["skipped"] == 1, found.get("2026-12-03"))
check("a photo is used instead of a saved video", (first("2026-12-04") or {}).get("kind") == 0, first("2026-12-04")); check("a Live Photo is used as a moving clip", (first("2026-12-10") or {}).get("kind") == 1, first("2026-12-10"))
check("a favourite photo beats a video", (first("2026-12-11") or {}).get("kind") == 0, first("2026-12-11")); print("     receipt:", found.get("2026-12-09"))
def probe(f): return json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", f], capture_output=True, text=True).stdout)
def tone(f, t, hz=None):
    x = np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-ss", str(t), "-t", "0.6", "-i", f, "-ac", "1", "-ar", "44100", "-f", "f32le", "-"], capture_output=True).stdout, np.float32)
    s = abs(np.fft.rfft(x * np.hanning(len(x)))); q = np.fft.rfftfreq(len(x), 1 / 44100)
    return (q[s.argmax()], float(abs(x).max())) if hz is None else float(s[abs(q - hz) < 8].max() / s.max())
FILMS = any(x.endswith(".mp4") for x in os.listdir(O))
for n, size in [("upright", (1080, 1920)), ("wide", (1920, 1080)), ("sound", (1080, 1920))] if FILMS else []:
    f = f"{O}/{n}.mp4"
    if not os.path.exists(f): check(f"{n} film was made", False); continue
    p = probe(f); v = next(s for s in p["streams"] if s["codec_type"] == "video"); a = next(s for s in p["streams"] if s["codec_type"] == "audio")
    days = sum(1 for d, x in found.items() if d.startswith("2026-12") and x["picks"])
    check(f"{n}: size", (v["width"], v["height"]) == size, v); check(f"{n}: a second for each of {days} days", int(v["nb_frames"]) == days * 30, v["nb_frames"]); check(f"{n}: sound is as long as the picture", abs(float(a["duration"]) - float(v["duration"])) < 0.1, (a["duration"], v["duration"]))
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", f, "-vf", f"select='eq(mod(n,30),15)',scale={'160:-1' if size[0] < size[1] else '300:-1'},tile={'10x3' if size[0] < size[1] else '6x5'}", "-frames:v", "1", f"{O}/film-{n}.png"])
if os.path.exists(f"{O}/sound.mp4"): hz = tone(f"{O}/sound.mp4", 0.2); check("the first day keeps its own sound (440)", abs(hz[0] - 440) < 5, hz)
if os.path.exists(f"{O}/wide.mp4"): check("the music is there, and starts again after it ends", tone(f"{O}/wide.mp4", 3.2, 880) > 0.4 and tone(f"{O}/wide.mp4", 15.2, 880) > 0.4, (tone(f"{O}/wide.mp4", 3.2), tone(f"{O}/wide.mp4", 15.2)))
if os.path.exists(f"{O}/upright.mp4"): notes = open(f"{O}/notes.txt").read(); check("leaving the app starts the film again", "left the app true" in notes)

# The films made after some days were changed by hand.
from PIL import Image
M = os.path.join(os.path.dirname(os.path.abspath(__file__)), "media"); part = {}; now = None
for l in open(f"{O}/notes.txt"):
    if l.startswith("== "): now = l[3:].strip(); part[now] = []
    elif now and " film 20" in l: w = l.split(" film ")[1]; part[now].append((w[:12], int(w.split(", ")[1].split()[0])))
def whole(n, w, h, codec="h264"):
    f = f"{O}/{n}.mp4"
    if not os.path.exists(f): check(f"{n} film was made", False); return None
    p = probe(f); v = next(x for x in p["streams"] if x["codec_type"] == "video"); a = next(x for x in p["streams"] if x["codec_type"] == "audio"); total = sum(k for _, k in part.get(n, []))
    check(f"{n}: size and kind", (v["width"], v["height"], v["codec_name"]) == (w, h, codec), (v["width"], v["height"], v["codec_name"])); check(f"{n}: every frame is there", int(v["nb_frames"]) == total, (v["nb_frames"], part.get(n))); check(f"{n}: sound is as long as the picture", abs(float(a["duration"]) - total / 30) < 0.1, a["duration"])
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", f, "-vf", f"select='eq(mod(n,15),7)',scale=200:-1,tile=9x{max(1, -(-total // 135))}", "-frames:v", "1", f"{O}/film-{n}.png"]); return f
def picture(f, t): return np.asarray(Image.open(__import__("io").BytesIO(subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{t:.3f}", "-i", f, "-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "-"], capture_output=True).stdout)).convert("RGB"))
def expected(file, t, W, H, turn=0, flip=False, zoom=1, focus=None):
    """What the frame should look like, worked out separately from the app."""
    i = Image.fromarray(picture(f"{M}/{file}", t)); i = i.rotate(-90 * turn, expand=True); p = focus or None
    if p:
        for _ in range(turn): p = [1 - p[1], p[0]]
        if flip: p = [1 - p[0], p[1]]
    if flip: i = i.transpose(Image.FLIP_LEFT_RIGHT)
    w, h = i.size; k = max(W / w, H / h) * zoom; sw, sh = w * k, h * k; f = p or [0.5, 0.42 if h > w else 0.5]
    x = min(0, max(W - sw, W / 2 - f[0] * sw)); y = min(0, max(H - sh, H * (0.44 if p else 0.5) - f[1] * sh))
    return np.asarray(i.crop((int(-x / k), int(-y / k), int((W - x) / k), int((H - y) / k))).resize((W // 10, H // 10)).convert("L")).astype(float)
def alike(a, b): return float(np.corrcoef(a.ravel(), b.ravel())[0, 1])
if os.path.exists(f"{O}/edited.json") and "edited" in part:
    e = json.load(open(f"{O}/edited.json")); days = [f"2026-12-{x:02d}" for x in range(1, 11)]; pick = lambda d, n=0: e["choices"][d]["cuts"][n]
    right = [("2026-12-01-0", 30), ("2026-12-02-0", 30), ("2026-12-04-0", 60), ("2026-12-04-1", 30), ("2026-12-06-0", 30), ("2026-12-07-0", 90), ("2026-12-08-0", 30)] + ([("2026-12-09-0", 30)] if e["found"]["2026-12-09"]["picks"] else []) + [("2026-12-10-0", 30)]
    check("changed days: the right clips for the right time", part["edited"] == right, part["edited"]); f = whole("edited", 1080, 1920)
    if f:
        top = lambda t: np.asarray(Image.fromarray(picture(f, t)).resize((108, 192)).convert("L")).astype(float)[:150]
        def same(name, t, file, at, **how): got, want = top(t), expected(file, at, 1080, 1920, **how)[:150]; plain = expected(file, at, 1080, 1920)[:150]; c = alike(got, want); check(f"{name} ({c:.3f}, unchanged would be {alike(got, plain):.3f})", c > 0.93 and c > alike(got, plain) + 0.03); return got, want
        s1, s6 = pick("2026-12-01")["pick"]["start"], pick("2026-12-06")["pick"]["start"]
        same("a turned clip", 0.5, "IMG_0001.mov", s1 + 0.5, turn=1); same("a flipped clip from another date", 4.5, "IMG_0006.mov", 25.5, flip=True, focus=pick("2026-12-04", 1)["pick"].get("focus")); same("a zoomed clip", 5.5, "IMG_0004.mov", s6 + 0.5, zoom=2.5, focus=[0.2, 0.2])
        a = pick("2026-12-02")["pick"]; got, want = top(1.5), expected("IMG_0002.mov", a["start"] + 0.5, 1080, 1920, focus=a.get("focus"))[:150]; check(f"a brighter clip ({got.mean() / want.mean():.2f} times)", 1.12 < got.mean() / want.mean() < 1.6 and alike(got, want) > 0.9, alike(got, want))
        check("a silent clip among noisy ones", tone(f, 6.3)[1] < 0.01 and tone(f, 0.2)[1] > 0.02, (tone(f, 6.3), tone(f, 0.2)))
if "beat" in part and (f := whole("beat", 1920, 1080)):
    at = np.cumsum([k for _, k in part["beat"]]) / 30; off = [min(abs((t % 21.014) - (0.25 + 0.6 * k)) for k in range(35)) for t in at]; check("every cut lands on a beat", max(off) < 0.06, [round(x, 3) for x in off])
    p = picture(f, 4.0).astype(int)[300:900]; check("black and white has no colour", abs(p[..., 0] - p[..., 2]).max() < 14, abs(p[..., 0] - p[..., 2]).max())
if "square" in part and (f := whole("square", 2160, 2160, "hevc")): p = picture(f, 0.5); check("white shows behind pictures that don't fit", p[20:60, 20:60].min() > 245 or p[1000:1100, 10:40].min() > 245, (p[20:60, 20:60].min(), p[1000:1100, 10:40].min()))
if "stars" in part: check("only big moments, twice as fast", part["stars"] == [("2026-12-02-0", 15), ("2026-12-04-0", 15)], part["stars"]); whole("stars", 1080, 1920)
if "project" in part: check("a project plays in its own order", [x[:10] for x, _ in part["project"]] == [f"2026-12-{x}" for x in ("07", "02", "13", "10", "01", "15", "16", "17")] and part["project"][2][1] == 60, part["project"]); whole("project", 1080, 1920)
if "best" in part: check("a year in a minute", 30 < len(part["best"]) <= 60 and part["best"][0][0].startswith("2026-01-01") and any(x.startswith("2026-12-02") for x, _ in part["best"]), part["best"]); whole("best", 1080, 1920)
if "years" in part: check("a film across New Year", [d[:10] for d, _ in part["years"]] == ["2025-12-31", "2026-01-01", "2026-01-02"], part["years"]); whole("years", 1080, 1920)
if os.path.exists(f"{O}/received.json"):
    r = json.load(open(f"{O}/received.json")); q = r["projects"][-1]; names = open(f"{O}/clips.txt").read().split(); ids = [x["cut"]["pick"]["id"] for x in q["entries"]]
    check("a sent project arrives whole", q["name"] == "Garden" and len(ids) == 8 and all(i.startswith("own:") and i[4:] in names for i in ids) and len(names) == 8, (q, names)); print(f"     sent file: {os.path.getsize(O + '/sent.blinkproject') / 1e6:.1f} MB")
    z = json.load(open(f"{O}/restored.json")); check("a backup adds, and never replaces", z["choices"]["2026-12-31"]["note"].startswith("Last day") and not z["choices"]["2026-12-31"]["hidden"] and z["choices"]["2026-12-18"]["note"] == "From the backup" and [p["name"] for p in z["projects"]] == ["Garden", "Garden", "Garden", "From the backup"], (z["choices"]["2026-12-31"], [p["name"] for p in z["projects"]]))
if os.path.exists(f"{O}/glance.json"): g = json.load(open(f"{O}/glance.json")); check("the widget has something to show", len(g["pages"]) >= 1, len(g["pages"])); print("     widget:", [(p["day"], p["year"], p["words"], len(p["picture"])) for p in g["pages"]])
print(open(f"{O}/files.txt").read()); print("connections:", (open(f"{O}/connections.txt").read() or "none") if FILMS else "not checked here"); print("crashes:", [x for x in os.listdir(O) if x.startswith("crash")])
sys.exit(bad > 0)
