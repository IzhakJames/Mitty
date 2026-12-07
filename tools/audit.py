"""Proportion audit: is it the same cat in every animation?

Usage: audit.py [FRAMES_DIR] [--scale 0.85] [--out previews/audit.png]

Draws every frame of every animation at in-game size, each animation on its own row but
all standing on the same ground line, with guides at idle_1's ear tips, eyes and chest
(the bottom of his white chest ruff, roughly halfway down). A cat that's too big or too
small, or floating, stands out against the guides.

Checks (exit 1 if one fails, other than KNOWN exceptions):
  head size    mean ear-tip-to-eye height of the HEAD_FRAMES (his head level, eyes open)
               within HEAD_TOL of REF_HEAD, the walk/sit/idle value. Tilting or lowering his
               head shortens it, so animations where it's never level (run, jump, play,
               stretch) aren't measured: judge those on the picture.
  paw padding  the frame reaching lowest has exactly FOOT_PAD rows under its solid pixels
"""
import argparse, json, os, sys
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from frame_metrics import FOOT_PAD, foot_pad, head_size, load_rgba

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
REF_HEAD = 24.2
HEAD_TOL = 0.08
# animation -> frames (0-based; None = all) where his head is level enough to measure
HEAD_FRAMES = {
    "idle": None, "walk": None, "sit": [3, 4],
    "bellyroll": [0, 21, 22, 23], "carry": [0, 1, 2, 16, 19],
    "groom": [0], "yawn": [0], "tailflick": None,
}
# animation -> why its head size is allowed to be off, until fixed
KNOWN = {
    "groom": "expansion 1 art: smaller head, leaner body (P2.5 redraws it)",
    "yawn": "expansion 1 art: smaller head, leaner body (P2.5 redraws it)",
    "tailflick": "expansion 1 art: smaller head, leaner body (P2.5 redraws it)",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("frames", nargs="?", default=os.path.join(ROOT, "Resources", "frames"))
    ap.add_argument("--scale", type=float, default=0.85)
    ap.add_argument("--zoom", type=int, default=2)
    ap.add_argument("--out", default=os.path.join(ROOT, "previews", "audit.png"))
    a = ap.parse_args()
    manifest = json.load(open(os.path.join(a.frames, "manifest.json")))
    s = a.scale * a.zoom

    # reference heights above the ground line from idle_1 (sprite px)
    idle = load_rgba(os.path.join(a.frames, manifest["idle"]["frames"][0]))
    rows = np.where((idle[..., 3] >= 64).any(axis=1))[0]
    ground = idle.shape[0] - FOOT_PAD
    ear = ground - rows[0]
    eye = ear - head_size(idle)
    chest = ear * 0.5
    guides = [("ears", ear), ("eyes", eye), ("chest", chest)]

    report, failed = [], False
    strips = []
    for name, e in manifest.items():
        imgs = [load_rgba(os.path.join(a.frames, f)) for f in e["frames"]]
        which = HEAD_FRAMES.get(name, [])
        heads = [head_size(im) for i, im in enumerate(imgs) if which is None or i in which]
        heads = [h for h in heads if not np.isnan(h)]
        pad = min(foot_pad(im) for im in imgs)
        problems = []
        mean = float(np.mean(heads)) if heads else float("nan")
        if heads and abs(mean / REF_HEAD - 1) > HEAD_TOL:
            problems.append(f"head {mean:.1f} px ({mean / REF_HEAD - 1:+.0%})")
        if pad != FOOT_PAD:
            problems.append(f"paw padding {pad} px")
        known = name in KNOWN and all(p.startswith("head") for p in problems)
        status = "ok" if not problems else ("known: " + KNOWN[name] if known else "FAIL")
        failed |= bool(problems) and not known
        head = f"head {mean:5.1f} ({len(heads)} frames)" if heads else "head  (not measured: angled)"
        report.append(f"{name:10s} {head:28s} pad {pad}  "
                      + (status if not problems else "; ".join(problems) + "  " + status))
        strips.append((name, imgs, e))

    # the picture: one row per animation, every frame, on a shared ground line
    label_w, gap = 90, 6
    rows_h = [int(max(e["height"] for _, _, e in strips) * s) + 8] * len(strips)
    widths = [label_w + sum(int(e["width"] * s) + gap for _ in imgs) for _, imgs, e in strips]
    W, H = max(widths) + 10, sum(rows_h) + 10
    out = Image.new("RGBA", (W, H), (236, 233, 226, 255))
    d = ImageDraw.Draw(out)
    y = 5
    for (name, imgs, e), rh in zip(strips, rows_h):
        gy = y + rh - 4 - int(FOOT_PAD * s)                          # ground line
        d.line([(0, gy), (W, gy)], fill=(70, 90, 200, 255))
        for label, h in guides:
            gyy = gy - int(h * s)
            d.line([(label_w, gyy), (W, gyy)], fill=(220, 80, 80, 120))
        d.text((6, gy - 20), name, fill=(40, 40, 40, 255))
        x = label_w
        for im in imgs:
            pil = Image.fromarray(im).resize((int(im.shape[1] * s), int(im.shape[0] * s)), Image.LANCZOS)
            out.alpha_composite(pil, (x, gy + int(FOOT_PAD * s) - pil.height))
            x += pil.width + gap
        y += rh
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    out.save(a.out)
    print("\n".join(report))
    print(f"guides from idle_1: ears {ear:.0f}, eyes {eye:.0f}, chest {chest:.0f} px above the ground line")
    print(f"wrote {os.path.relpath(a.out, ROOT)}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
