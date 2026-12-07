"""Extract an expansion sheet laid out as a grid (one animation per row) into
Resources/frames and merge it into manifest.json.

Usage: extract_expansion.py SHEET.png FRAMES_DIR

Frames are scaled so that Mitty's seated height matches the original idle
sprite (reference height REF_SIT_HEIGHT px), bottom-aligned per row, and
registered to the sheet's grid cells so the body doesn't drift between frames.
"""
import json, os, sys
import numpy as np
import scipy.ndimage as nd
from PIL import Image

REF_SIT_HEIGHT = 85           # seated height in the walk/sit rows (sit_5.png), the reference scale

# name, row index, anchor offset inside the cell (px, sheet scale), measure-for-scale?
# Row 0 (a belly roll) is no longer used: tools/sheets/bellyroll.png replaced it.
ROWS = [
    ("groom",     1, 195, False),
    ("yawn",      2, 195, False),
    ("tailflick", 3, 215, True),   # plain seated pose: used to compute the scale
]
COLS = 4

src, outdir = sys.argv[1], sys.argv[2]
img = np.array(Image.open(src).convert("RGBA"))
H, W = img.shape[:2]
alpha = img[..., 3].astype(int)
mask = alpha > 200
lab, _ = nd.label(nd.binary_dilation(mask, iterations=3))
objs = [(i + 1, s) for i, s in enumerate(nd.find_objects(lab))
        if s is not None and (s[0].stop - s[0].start) * (s[1].stop - s[1].start) > 2000]

cell_w = W / COLS
row_h = H / 4                 # the sheet has 4 rows

def frames_in_row(r):
    out = [(i, s) for i, s in objs if r * row_h <= (s[0].start + s[0].stop) / 2 < (r + 1) * row_h]
    return sorted(out, key=lambda t: t[1][1].start)

# scale from the plain seated row
ref_row = [r for r in ROWS if r[3]][0]
heights = [s[0].stop - s[0].start for _, s in frames_in_row(ref_row[1])]
scale = REF_SIT_HEIGHT / float(np.median(heights))
print(f"scale {scale:.3f}")

manifest_path = os.path.join(outdir, "manifest.json")
manifest = json.load(open(manifest_path))
pad = 4
for name, r, anchor_off, _ in ROWS:
    frames = frames_in_row(r)
    assert len(frames) == COLS, (name, len(frames))
    ground = max(s[0].stop for _, s in frames)
    top = min(s[0].start for _, s in frames)
    # union horizontal extent relative to each cell's left edge
    lefts = [s[1].start - c * cell_w for c, (_, s) in enumerate(frames)]
    rights = [s[1].stop - c * cell_w for c, (_, s) in enumerate(frames)]
    x0, x1 = int(np.floor(min(lefts))), int(np.ceil(max(rights)))
    big_w, big_h = x1 - x0, ground - top
    out_w = int(round(big_w * scale)) + pad * 2
    out_h = int(round(big_h * scale)) + pad * 2
    files = []
    for c, (cid, s) in enumerate(frames):
        cx0 = int(round(c * cell_w)) + x0
        crop = img[top:ground, cx0:cx0 + big_w].copy()
        keep = lab[top:ground, cx0:cx0 + big_w] == cid
        a = crop[..., 3].astype(int)
        a[~keep] = 0
        a[a < 40] = 0
        crop[..., 3] = a.astype(np.uint8)
        small = Image.fromarray(crop).resize((out_w - pad * 2, out_h - pad * 2), Image.LANCZOS)
        canvas = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
        canvas.paste(small, (pad, pad))
        fn = f"{name}_{c + 1}.png"
        canvas.save(os.path.join(outdir, fn))
        files.append(fn)
    anchor = pad + (anchor_off - x0) * scale
    manifest[name] = dict(frames=files, width=out_w, height=out_h, anchor=round(anchor, 2))
    print(name, out_w, "x", out_h, "anchor", round(anchor, 1))

json.dump(manifest, open(manifest_path, "w"), indent=1)
