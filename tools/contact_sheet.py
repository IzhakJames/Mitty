"""Contact sheet of extracted frames, for checking them by eye before using them.

Usage: contact_sheet.py ANIM [ANIM...] [--frames DIR] [--out DIR] [--zoom N]

Writes previews/contact_ANIM.png: every frame at N x (nearest neighbour, so you see
the real pixels) on a checkerboard, numbered from 1 like the file names, with
  red    the ground line (PAD px above the canvas bottom: paws stand on it)
  blue   the anchor (his body centre; the window is positioned by it)
and, on the first row, walk frame 1 and sit frame 4 at the same zoom for scale.
It also prints, per frame, anything that suggests a bad cut: more than one separate
piece (a detached tail or a leftover mark), orange "!" pixels, or pixels touching the
canvas edge.
"""
import argparse, json, os
import numpy as np
import scipy.ndimage as nd
from PIL import Image, ImageDraw

PAD = 4
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def checker(w, h, n=6):
    y, x = np.mgrid[0:h, 0:w]
    c = np.where(((x // n) + (y // n)) % 2 == 0, 205, 170).astype(np.uint8)
    return Image.fromarray(np.dstack([c, c, c, np.full_like(c, 255)]))


def problems(rgba):
    a = np.asarray(rgba)
    out = []
    m = a[..., 3] >= 40
    lab, n = nd.label(m, structure=np.ones((3, 3)))
    if n > 1:
        sizes = sorted(nd.sum(m, lab, range(1, n + 1)), reverse=True)
        out.append(f"{n} pieces (sizes {', '.join(str(int(s)) for s in sizes[:4])})")
    hsv = np.asarray(Image.fromarray(np.ascontiguousarray(a[..., :3])).convert("HSV")).astype(int)
    orange = m & (hsv[..., 0] >= 12) & (hsv[..., 0] <= 26) & (hsv[..., 1] > 170) & (hsv[..., 2] > 170)
    if orange.sum() > 3:
        out.append(f"{int(orange.sum())} orange px")
    if m[0].any() or m[-1].any() or m[:, 0].any() or m[:, -1].any():
        out.append("touches the edge")
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("anims", nargs="+")
    ap.add_argument("--frames", default=os.path.join(ROOT, "Resources", "frames"))
    ap.add_argument("--out", default=os.path.join(ROOT, "previews"))
    ap.add_argument("--zoom", type=int, default=3)
    ap.add_argument("--cols", type=int, default=6)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    manifest = json.load(open(os.path.join(args.frames, "manifest.json")))
    z = args.zoom
    bad = 0
    for name in args.anims:
        info = manifest[name]
        W, H, anchor = info["width"], info["height"], info["anchor"]
        refs = [Image.open(os.path.join(args.frames, f)) for f in ("walk_1.png", "sit_4.png")]
        cells = [Image.open(os.path.join(args.frames, f)).convert("RGBA") for f in info["frames"]]
        cw, ch = W * z + 16, H * z + 26
        cols = min(args.cols, len(cells))
        rows = (len(cells) + cols - 1) // cols
        top = max(r.height for r in refs) * z + 26        # the scale references on their own row
        sheet = Image.new("RGB", (max(cols * cw, sum(r.width for r in refs) * z + 30), top + rows * ch), (40, 40, 44))
        d = ImageDraw.Draw(sheet)
        x = 8
        for r in refs:
            bg = checker(r.width * z, r.height * z)
            bg.alpha_composite(r.resize((r.width * z, r.height * z), Image.NEAREST))
            sheet.paste(bg.convert("RGB"), (x, 20))
            x += r.width * z + 8
        d.text((8, 4), "for scale: walk 1, sit 4", fill=(230, 230, 230))
        for k, im in enumerate(cells, start=1):
            ox, oy = ((k - 1) % cols) * cw + 8, top + ((k - 1) // cols) * ch + 20
            bg = checker(W * z, H * z)
            bg.alpha_composite(im.resize((W * z, H * z), Image.NEAREST))
            sheet.paste(bg.convert("RGB"), (ox, oy))
            gy = oy + (H - PAD) * z
            d.line([(ox, gy), (ox + W * z, gy)], fill=(220, 40, 40))
            ax = ox + anchor * z
            d.line([(ax, oy), (ax, oy + H * z)], fill=(40, 90, 230))
            p = problems(im)
            d.text((ox, oy - 16), f"{name} {k}" + ("  !" if p else ""), fill=(255, 120, 120) if p else (230, 230, 230))
            if p:
                bad += 1
                print(f"{name}_{k}: " + "; ".join(p))
        path = os.path.join(args.out, f"contact_{name}.png")
        sheet.save(path)
        print(f"wrote {os.path.relpath(path, ROOT)}")
    if bad:
        print(f"{bad} frame(s) to look at")


if __name__ == "__main__":
    main()
