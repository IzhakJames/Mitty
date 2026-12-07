"""Render a before/after GIF of Mitty's walk (or run) moving at real on-screen speed,
to check for sliding and skating without recording the screen.

Usage: preview_walk.py [--anim walk|run] [--before REV] [--ease] [--scale 0.85] [--seconds 6] [--out PATH]

--ease: the "after" lane walks as the app does since P2.6: from a standstill it speeds up over
`gaitEase` seconds (read from Cat+Gait.swift), slows to a stop at a mark, waits, and sets off
again, its frames advancing once per stride travelled. Paws should stay planted against the tick
marks during the ease-in and the stop too.

"before" is the frames and speed at git revision REV (default HEAD); "after" is the
working tree. Speeds are read from Cat.swift (walkSpeed / runSpeed; Sources/Mitty.swift in
revisions before the package split), and
frame times follow the app's rule: stride * scale / speed when the manifest has a
"stride" for the gait, else the old fixed 0.1 s (walk) / 0.065 s (run).

The GIF runs at 50 fps, 1 GIF pixel per screen point, so on any display it moves at
the same speed Mitty does at that size. The tick marks are fixed to the ground: a
planted paw should stay still against them.
"""
import argparse, io, json, os, re, subprocess
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
FPS = 50
LANE_H = 150
WIDTH = 900
GROUND = LANE_H - 30


def read(rev, path, binary=False):
    if rev is None:
        with open(os.path.join(ROOT, path), "rb") as f:
            data = f.read()
    else:
        data = subprocess.run(["git", "show", f"{rev}:{path}"], cwd=ROOT, check=True,
                              capture_output=True).stdout
    return data if binary else data.decode()


SPEED_FILES = ["Sources/MittyCore/Cat/Cat.swift", "Sources/Mitty.swift"]


def version(rev, anim):
    manifest = json.loads(read(rev, "Resources/frames/manifest.json"))[anim]
    var = "runSpeed" if anim == "run" else "walkSpeed"
    m = None
    for path in SPEED_FILES:                        # where Cat lived over time, newest first
        try:
            swift = read(rev, path)
        except (OSError, subprocess.CalledProcessError):
            continue
        m = re.search(var + r": CGFloat \{ ([\d.]+) \* sc \}", swift)
        if m:
            break
    if not m:
        raise SystemExit(f"couldn't find {var} in {' or '.join(SPEED_FILES)} at {rev or 'working tree'}")
    speed = float(m.group(1))                      # px/s at scale 1
    frames = [Image.open(io.BytesIO(read(rev, "Resources/frames/" + f, binary=True))).convert("RGBA")
              for f in manifest["frames"]]
    stride = manifest.get("stride", 0)
    dur = stride / speed if stride else (0.065 if anim == "run" else 0.1)   # sc cancels out
    return dict(frames=frames, anchor=manifest["anchor"], speed=speed, dur=dur, stride=stride)


def read_ease():
    m = re.search(r"static let gaitEase: CGFloat = ([\d.]+)", read(None, "Sources/MittyCore/Cat/Cat+Gait.swift"))
    if not m:
        raise SystemExit("couldn't find gaitEase in Cat+Gait.swift")
    return float(m.group(1))


def eased_trip(speed, ease, dist, pause=0.8, fps=FPS):
    """Positions (pt from the start) at each GIF frame of one trip: the app's rule, ramp up
    at speed/ease per second, never faster than lets him stop at `dist`; then a pause."""
    accel = speed / ease
    out, x, v, dt = [], 0.0, 0.0, 1 / fps
    while dist - x > 0.5:
        want = min(speed, (2 * accel * (dist - x)) ** 0.5)
        v = min(want, v + accel * dt) if v < want else max(want, v - accel * dt)
        v = max(v, min(speed, 25))
        x = min(dist, x + v * dt)
        out.append(x)
    return out + [dist] * int(pause * fps)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--anim", default="walk", choices=["walk", "run"])
    ap.add_argument("--before", default="HEAD", help="git revision for the 'before' lane")
    ap.add_argument("--scale", type=float, default=0.85, help="Mitty's size setting (Medium = 0.85)")
    ap.add_argument("--seconds", type=float, default=6.0)
    ap.add_argument("--ease", action="store_true", help="after lane sets off and stops, as the app does")
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    out = a.out or os.path.join(ROOT, "previews", f"{a.anim}_{'ease' if a.ease else 'before_after'}.gif")
    os.makedirs(os.path.dirname(out), exist_ok=True)

    lanes = [("before (" + a.before + ")", version(a.before, a.anim)), ("after (working tree)", version(None, a.anim))]
    sc = a.scale
    for _, v in lanes:
        v["sprites"] = [f.resize((max(1, round(f.width * sc)), max(1, round(f.height * sc))), Image.LANCZOS)
                        for f in v["frames"]]
    try:
        font = ImageFont.load_default(size=14)
    except TypeError:
        font = ImageFont.load_default()

    if a.ease:
        v = lanes[1][1]
        if not v["stride"]:
            raise SystemExit(f"--ease needs a stride for {a.anim} in the manifest")
        trip = eased_trip(v["speed"] * sc, read_ease(), WIDTH - 200)
        v["trip"] = trip
        lanes[1] = (f"after, eased (gaitEase {read_ease():g} s)", v)
    n = int(a.seconds * FPS)
    gif = []
    for i in range(n):
        t = i / FPS
        img = Image.new("RGBA", (WIDTH, LANE_H * len(lanes)), (58, 62, 74, 255))
        d = ImageDraw.Draw(img)
        for li, (label, v) in enumerate(lanes):
            y0 = li * LANE_H
            gy = y0 + GROUND
            d.rectangle([0, gy, WIDTH, y0 + LANE_H], fill=(92, 98, 112, 255))           # the Dock
            for x in range(0, WIDTH, 30):
                d.line([(x, gy), (x, gy + 8)], fill=(150, 156, 170, 255))
            px_per_s = v["speed"] * sc
            if "trip" in v:                                           # eased: frames follow distance
                pos = v["trip"][i % len(v["trip"])]
                fi = int(pos / (v["stride"] * sc)) % len(v["sprites"])
                spr = v["sprites"][fi]
                x = 100 + pos
            else:
                fi = int(t / v["dur"]) % len(v["sprites"])
                spr = v["sprites"][fi]
                travel = WIDTH + spr.width
                x = (40 + px_per_s * t) % travel - spr.width / 2      # body anchor, wraps around
            left = round(x - v["anchor"] * sc)
            top = round(gy - spr.height + 4 * sc)                     # 4 px of padding under his paws
            img.paste(spr, (left, top), spr)                          # clips at the edges
            timing = "1 frame per stride travelled" if "trip" in v else f"{v['dur']:.3f} s/frame"
            info = (f"{label}: {v['speed']:.0f} px/s x {sc:g}, {timing}"
                    + (f", stride {v['stride']:.1f} px/frame" if v["stride"] else ", no stride (fixed frame time)"))
            d.text((10, y0 + 8), info, fill=(235, 235, 240, 255), font=font)
            if li:
                d.line([(0, y0), (WIDTH, y0)], fill=(30, 30, 36, 255), width=2)
        gif.append(img.convert("RGB").quantize(colors=128, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE))
    gif[0].save(out, save_all=True, append_images=gif[1:], duration=int(1000 / FPS), loop=0, optimize=True)
    print(out)


if __name__ == "__main__":
    main()
