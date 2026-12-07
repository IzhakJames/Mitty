"""Animated previews of the belly roll and carry sequences, at their real frame times.

Usage: preview_sequences.py [--scale 0.85] [--zoom 2] [--out previews]

Writes previews/sequence_bellyroll.gif and previews/sequence_carry.gif. Each frame is
placed by its animation's anchor and ground line exactly as the app places it (the
window doesn't move here: walking, falling and being carried are left out), and each
sequence starts and ends with the sit frames it hands over from and to, so any jump
at the hand-over shows. Frame times follow Cat+BellyRoll.swift / Cat+Carry.swift;
the random parts (how long he rests, peeks, blinks) are fixed to typical values.
"""
import argparse, json, os
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PAD = 4

# (animation, 0-based frame, seconds)
BELLYROLL = (
    [("sit", 0, 0.6)]                                                       # standing
    + [("bellyroll", i, d) for i, d in zip(range(10), [0.3, 0.22, 0.22, 0.25, 0.3, 0.3, 0.22, 0.16, 0.16, 0.3])]
    + [("bellyroll", 9, 1.6), ("bellyroll", 11, 0.16), ("bellyroll", 9, 1.2)]  # looking at you, blink
    + [("bellyroll", 10, 0.4), ("bellyroll", 9, 0.8)]                          # paws
    + [("bellyroll", i, d) for i, d in zip([11, 12, 13, 12] * 2, [0.3, 0.28, 0.32, 0.28] * 2)]  # petted
    + [("bellyroll", i, d) for i, d in zip(range(14, 24), [0.22, 0.2, 0.2, 0.22, 0.25, 0.22, 0.22, 0.22, 0.25, 0.5])]
    + [("sit", 3, 0.5), ("sit", 4, 1.0)]                                    # turns to face you
)
CARRY = (
    [("sit", 4, 0.6), ("sit", 3, 0.12)]
    + [("carry", i, d) for i, d in zip([1, 2, 3, 4], [0.12, 0.13, 0.15, 0.17])]
    + [("carry", i, d) for i, d in zip([5, 6, 7], [0.25, 0.3, 0.4])]
    + [("carry", 10, 1.4), ("carry", 12, 0.12), ("carry", 8, 0.9), ("carry", 12, 0.12)]   # dozing, a peek
    + [("carry", i, 0.09) for i in [8, 9, 10, 11, 12, 13, 12, 11, 10, 9] * 2]               # swinging
    + [("carry", 14, 0.35), ("carry", 15, 0.3)]                                             # let go, falling
    + [("carry", i, d) for i, d in zip([16, 17, 18, 19], [0.08, 0.3, 0.45, 0.35])]
    + [("sit", 3, 0.5), ("sit", 4, 1.0)]
)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frames", default=os.path.join(ROOT, "Resources", "frames"))
    ap.add_argument("--out", default=os.path.join(ROOT, "previews"))
    ap.add_argument("--scale", type=float, default=0.85, help="his size in the app (Medium = 0.85)")
    ap.add_argument("--zoom", type=int, default=2)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    manifest = json.load(open(os.path.join(args.frames, "manifest.json")))
    s = args.scale * args.zoom
    for name, seq in (("bellyroll", BELLYROLL), ("carry", CARRY)):
        anims = {a for a, _, _ in seq}
        left = max(manifest[a]["anchor"] for a in anims) * s
        right = max(manifest[a]["width"] - manifest[a]["anchor"] for a in anims) * s
        top = max(manifest[a]["height"] - PAD for a in anims) * s
        W, H = int(left + right) + 40, int(top) + 50
        ax, gy = 20 + int(left), H - 30            # anchor x and ground line in the preview
        frames, durs = [], []
        for a, i, d in seq:
            info = manifest[a]
            im = Image.open(os.path.join(args.frames, info["frames"][i])).convert("RGBA")
            im = im.resize((round(info["width"] * s), round(info["height"] * s)), Image.LANCZOS)
            bg = Image.new("RGBA", (W, H), (236, 233, 226, 255))
            d2 = ImageDraw.Draw(bg)
            d2.rectangle([0, gy, W, H], fill=(196, 190, 178, 255))             # the Dock top
            d2.line([(ax, gy + 4), (ax, gy + 12)], fill=(90, 110, 200, 255))   # anchor tick
            bg.alpha_composite(im, (round(ax - info["anchor"] * s), round(gy + PAD * s - info["height"] * s)))
            d2.text((6, 4), f"{a}_{i + 1}", fill=(90, 90, 90, 255))
            frames.append(bg.convert("P", palette=Image.ADAPTIVE, colors=255))
            durs.append(int(round(d * 1000)))
        path = os.path.join(args.out, f"sequence_{name}.gif")
        frames[0].save(path, save_all=True, append_images=frames[1:], duration=durs, loop=0, disposal=2)
        print(f"wrote {os.path.relpath(path, ROOT)} ({len(frames)} frames, {sum(durs) / 1000:.1f} s)")


if __name__ == "__main__":
    main()
