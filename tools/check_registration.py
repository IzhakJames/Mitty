"""Check that Mitty's body stays put inside his animation frames.

Usage: check_registration.py [FRAMES_DIR]      (default Resources/frames)

For every animation it prints, per frame, the x of his body reference (centroid of
his head and shoulders, see frame_metrics.body_ref_x) measured from the manifest
anchor, plus the spread (max - min) of:
  body   the body reference: what extract.py registers on
  eyes   his green eyes: an independent head marker (heads bob a little, so info only)
  band   centroid of the middle 35-75% of rows: includes the tail, so info only

It fails (exit 1) if:
  - a looping locomotion animation (LOCOMOTION) moves his body by more than MAX_SPREAD px,
  - or a body-registered frame (REGISTERED) puts his body more than MAX_SPREAD px away
    from where the walk puts it, which would make him lurch when the animation changes,
  - or a frame he hands over from or to another animation (HANDOFF) puts his body more
    than MAX_SPREAD px away from where that animation's frame has it.
"""
import json, os, sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from frame_metrics import alpha_mask, body_ref_x, eye_x, load_rgba, stride_per_frame, torso_band_x

MAX_SPREAD = 2.0
LOCOMOTION = ["walk", "run"]
# animation -> frame indices that extract.py registers to the walk's body position
REGISTERED = {"walk": None, "run": None, "jump": None, "sit": [0, 1, 2]}
# (animation, frames) -> (animation, frame) whose body position they must match: where
# one animation starts from or ends in another's pose (extract_sheet.py's anchors)
SIT_SIDE = ("sit", 3)
HANDOFF = {
    ("bellyroll", (0,)): ("walk", None),          # starts standing
    ("bellyroll", (-1,)): SIT_SIDE,               # ends sitting side-on
    ("carry", None): SIT_SIDE,                    # body-registered throughout
}

frames_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "frames")
manifest = json.load(open(os.path.join(frames_dir, "manifest.json")))


def spread(v):
    v = [x for x in v if not np.isnan(x)]
    return max(v) - min(v) if len(v) > 1 else 0.0


def offsets(name):
    """Body reference minus anchor, per frame (sprite px)."""
    info = manifest[name]
    out = []
    for f in info["frames"]:
        m = alpha_mask(load_rgba(os.path.join(frames_dir, f)))
        out.append(body_ref_x(m) - info["anchor"])
    return out


failures = []
walk_offset = float(np.mean(offsets("walk")))
print(f"{'animation':10s} {'body - anchor, per frame':52s} {'body':>5s} {'eyes':>5s} {'band':>5s}")
for name, info in manifest.items():
    imgs = [load_rgba(os.path.join(frames_dir, f)) for f in info["frames"]]
    masks = [alpha_mask(a) for a in imgs]
    body = offsets(name)
    eyes = [eye_x(a) for a in imgs]
    band = [torso_band_x(m) for m in masks]
    per_frame = " ".join(f"{b:5.1f}" for b in body)
    line = f"{name:10s} {per_frame:52s} {spread(body):5.1f} {spread(eyes):5.1f} {spread(band):5.1f}"
    if name in LOCOMOTION:
        stride, inliers = stride_per_frame(masks)
        line += f"   stride {stride:.1f} px/frame ({len(inliers)} paw contacts agree)"
        if spread(body) > MAX_SPREAD:
            failures.append(f"{name}: body moves {spread(body):.1f} px within the loop (max {MAX_SPREAD})")
    print(line)
    if name in REGISTERED:
        idx = REGISTERED[name] if REGISTERED[name] is not None else range(len(body))
        for i in idx:
            if abs(body[i] - walk_offset) > MAX_SPREAD:
                failures.append(f"{name}_{i + 1}: body is {body[i] - walk_offset:+.1f} px from the walk's position")

for (name, idx), (other, k) in HANDOFF.items():
    if name not in manifest:
        failures.append(f"{name}: missing from the manifest")
        continue
    body = offsets(name)
    want = walk_offset if k is None else offsets(other)[k]
    for i in (idx if idx is not None else range(len(body))):
        if abs(body[i] - want) > MAX_SPREAD:
            failures.append(f"{name}_{range(len(body))[i] + 1}: body is {body[i] - want:+.1f} px from "
                            f"{other}{'' if k is None else '_' + str(k + 1)}'s position")

print(f"\nwalk body reference: {walk_offset:.1f} px ahead of the anchor")
if failures:
    print("\nFAIL")
    for f in failures:
        print("  " + f)
    sys.exit(1)
print("OK: locomotion frames are body-registered, handoffs line up")
