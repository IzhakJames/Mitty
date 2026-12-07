"""Extract Mitty animation frames from the sprite sheet into individual PNGs.

Usage: extract.py SHEET.png FRAMES_DIR   (it rewrites manifest.json: use tools/extract_all.sh)

Each animation gets a shared canvas size; frames are bottom-aligned (feet on the
ground). Horizontally, frames are placed by one of two rules:

- Body-registered rows (REGISTER): each frame is shifted so his body reference
  (frame_metrics.body_ref_x, the centroid of his head and shoulders) is at the same
  x in every frame, BODY_OFFSET px ahead of the anchor. The sheet's artist did not
  keep the body still inside the cells, so without this he slides back and forth
  on screen while the window moves at constant speed.
- Other rows: the sheet's evenly spaced cell grid, as drawn.
"""
import json, sys, os
import numpy as np
import scipy.ndimage as nd
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from frame_metrics import body_ref_x, settle_on_ground, stride_per_frame

src, outdir = sys.argv[1], sys.argv[2]
os.makedirs(outdir, exist_ok=True)
img = np.array(Image.open(src).convert("RGBA"))
alpha = img[..., 3].astype(int)

mask = alpha > 200
mask[:200, :] = False
dil = nd.binary_dilation(mask, iterations=3)
lab, n = nd.label(dil)
objs = nd.find_objects(lab)

# label pills to ignore (y0, x0) approximate
LABELS = [(371, 26), (486, 27), (598, 27), (728, 27), (878, 28), (255, 25),
          (197, 24), (598, 802), (715, 823)]

def is_label(s):
    return any(abs(s[0].start - y) < 6 and abs(s[1].start - x) < 6 for y, x in LABELS)

comps = []
for i, s in enumerate(objs):
    if s is None:
        continue
    h, w = s[0].stop - s[0].start, s[1].stop - s[1].start
    comps.append(dict(id=i + 1, y0=s[0].start, y1=s[0].stop, x0=s[1].start, x1=s[1].stop,
                      area=int((lab[s] == i + 1).sum()), label=is_label(s)))
big = [c for c in comps if c["area"] > 1500 and not c["label"]]
small = [c for c in comps if 40 < c["area"] <= 1500 and not c["label"]]

ROWS = {
    "idle":    dict(y=(200, 330), x=(250, 1536)),
    "walk":    dict(y=(345, 460), x=(150, 1536)),
    "run":     dict(y=(465, 570), x=(150, 1536)),
    "sit":     dict(y=(575, 690), x=(130, 780)),
    "sleep":   dict(y=(575, 690), x=(930, 1536), keep_small=False),
    "jump":    dict(y=(695, 820), x=(140, 800)),
    "play":    dict(y=(695, 820), x=(965, 1536), keep_small=True),
    "stretch": dict(y=(835, 990), x=(185, 1536)),
}

# The source sheet draws some rows larger than others. These factors bring every
# row to the walk/sit rows' scale (matched by head size), so Mitty doesn't grow
# or shrink when he changes animation.
SCALE = {"idle": 0.84, "stretch": 0.80, "sleep": 0.90}

# Side-on frames whose body must not drift: row -> frame indices (None = all).
# sit 0-2 go from standing to sitting side-on; sit 3-4 (the 3/4 and front views) stay on
# the grid, where they line up with idle and the expansion frames.
REGISTER = {"walk": None, "run": None, "jump": None, "sit": [0, 1, 2]}
# Rows whose manifest gets a "stride": px a planted paw moves back per frame (looping gaits).
GAITS = ["walk", "run"]


def inside(c, r):
    cy, cx = (c["y0"] + c["y1"]) / 2, (c["x0"] + c["x1"]) / 2
    return r["y"][0] <= cy < r["y"][1] and r["x"][0] <= cx < r["x"][1]

def row_frames(name, r):
    frames = sorted([c for c in big if inside(c, r)], key=lambda c: c["x0"])
    # attach nearby small parts (yarn ball, etc.) to the closest frame
    if r.get("keep_small", False):
        for sm in small:
            if not inside(sm, r):
                continue
            cx = (sm["x0"] + sm["x1"]) / 2
            best = min(frames, key=lambda f: abs((f["x0"] + f["x1"]) / 2 - cx))
            if sm["x0"] < best["x1"] + 25 and sm["x1"] > best["x0"] - 25:
                best.setdefault("extra", []).append(sm)
    for f in frames:
        ids = [f["id"]] + [e["id"] for e in f.get("extra", [])]
        for e in f.get("extra", []):
            f["y0"], f["y1"] = min(f["y0"], e["y0"]), max(f["y1"], e["y1"])
            f["x0"], f["x1"] = min(f["x0"], e["x0"]), max(f["x1"], e["x1"])
        f["ids"] = ids
        # body reference in sheet coordinates, measured on the pixels that will be kept
        sl = (slice(f["y0"], f["y1"]), slice(f["x0"], f["x1"]))
        keep = np.isin(lab[sl], ids) & (alpha[sl] >= 40)
        f["ref"] = f["x0"] + body_ref_x(keep)

    # cell grid: evenly spaced between first and last frame centres
    cxs = [(f["x0"] + f["x1"]) / 2 for f in frames]
    k = len(frames)
    if k > 1:
        grid = [cxs[0] + (cxs[-1] - cxs[0]) * i / (k - 1) for i in range(k)]
    else:
        grid = cxs
    return frames, grid


rows = {name: row_frames(name, r) for name, r in ROWS.items()}

# How far his body reference sits ahead of the anchor in registered frames. Taken from
# the walk row's average, so the walk's average position (and its anchor) is unchanged.
walk_frames, walk_grid = rows["walk"]
BODY_OFFSET = float(np.mean([f["ref"] - g for f, g in zip(walk_frames, walk_grid)]))
print(f"body reference {BODY_OFFSET:.1f} px ahead of the anchor")

manifest = {}
for name, r in ROWS.items():
    frames, grid = rows[name]
    k = len(frames)
    if name in REGISTER:
        assert SCALE.get(name, 1.0) == 1.0, f"{name}: registration assumes walk scale"
        idx = REGISTER[name] if REGISTER[name] is not None else range(k)
        grid = [f["ref"] - BODY_OFFSET if i in idx else g for i, (f, g) in enumerate(zip(frames, grid))]
    pad = 4
    left = max(g - f["x0"] for g, f in zip(grid, frames)) + pad
    right = max(f["x1"] - g for g, f in zip(grid, frames)) + pad
    height = max(f["y1"] - f["y0"] for f in frames) + pad * 2
    W, H = int(np.ceil(left + right)), int(np.ceil(height))
    files, canvases = [], []
    for i, (g, f) in enumerate(zip(grid, frames)):
        sl = (slice(f["y0"], f["y1"]), slice(f["x0"], f["x1"]))
        crop = img[sl].copy()
        keep = np.isin(lab[sl], f["ids"])
        a = crop[..., 3].astype(int)
        a[~keep] = 0
        a[a < 40] = 0
        crop[..., 3] = a.astype(np.uint8)
        canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ox = int(round(left - (g - f["x0"])))
        oy = H - pad - (f["y1"] - f["y0"])  # bottom-aligned
        canvas.paste(Image.fromarray(crop), (ox, oy))
        sc = SCALE.get(name, 1.0)
        if sc != 1.0:
            canvas = canvas.resize((int(round(W * sc)), int(round(H * sc))), Image.LANCZOS)
        canvases.append(np.array(canvas))
        files.append(f"{name}_{i + 1}.png")
    # the boxes above come from dilated masks, so frames sit a little high: put his lowest
    # paw exactly on the ground line (4 px of padding), the whole animation alike
    canvases, dropped = settle_on_ground(canvases, name)
    for fn, c in zip(files, canvases):
        Image.fromarray(c).save(os.path.join(outdir, fn))
    sc = SCALE.get(name, 1.0)
    manifest[name] = dict(frames=files, width=int(round(W * sc)), height=int(round(H * sc)),
                          anchor=round(float(left) * sc, 2))
    if name in GAITS:
        masks = [np.asarray(Image.open(os.path.join(outdir, fn)))[..., 3] >= 40 for fn in files]
        stride, _ = stride_per_frame(masks)
        manifest[name]["stride"] = round(stride * sc, 2)
    print(name, k, "frames", W, "x", H, "stride", manifest[name].get("stride", "-"), f"(lowered {dropped} px)" if dropped else "")

import manifest_meta
manifest_meta.apply(manifest)
json.dump(manifest, open(os.path.join(outdir, "manifest.json"), "w"), indent=1)
