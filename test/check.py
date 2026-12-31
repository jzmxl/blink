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
for n, size in [("upright", (1080, 1920)), ("wide", (1920, 1080)), ("sound", (1080, 1920))]:
    f = f"{O}/{n}.mp4"
    if not os.path.exists(f): check(f"{n} film was made", False); continue
    p = probe(f); v = next(s for s in p["streams"] if s["codec_type"] == "video"); a = next(s for s in p["streams"] if s["codec_type"] == "audio")
    days = sum(1 for d, x in found.items() if d.startswith("2026-12") and x["picks"])
    check(f"{n}: size", (v["width"], v["height"]) == size, v); check(f"{n}: a second for each of {days} days", int(v["nb_frames"]) == days * 30, v["nb_frames"]); check(f"{n}: sound is as long as the picture", abs(float(a["duration"]) - float(v["duration"])) < 0.1, (a["duration"], v["duration"]))
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", f, "-vf", f"select='eq(mod(n,30),15)',scale={'160:-1' if size[0] < size[1] else '300:-1'},tile={'10x3' if size[0] < size[1] else '6x5'}", "-frames:v", "1", f"{O}/film-{n}.png"])
if os.path.exists(f"{O}/sound.mp4"): hz = tone(f"{O}/sound.mp4", 0.2); check("the first day keeps its own sound (440)", abs(hz[0] - 440) < 5, hz)
if os.path.exists(f"{O}/wide.mp4"): check("the music is there, and starts again after it ends", tone(f"{O}/wide.mp4", 3.2, 880) > 0.4 and tone(f"{O}/wide.mp4", 15.2, 880) > 0.4, (tone(f"{O}/wide.mp4", 3.2), tone(f"{O}/wide.mp4", 15.2)))
if os.path.exists(f"{O}/upright.mp4"): notes = open(f"{O}/notes.txt").read(); check("leaving the app starts the film again", "left the app true" in notes)
print(open(f"{O}/files.txt").read()); print("connections:", open(f"{O}/connections.txt").read() or "none"); print("crashes:", [x for x in os.listdir(O) if x.startswith("crash")])
sys.exit(bad > 0)
