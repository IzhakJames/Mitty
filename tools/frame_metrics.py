"""Measurements on Mitty's sprite frames, shared by the extractors and the checks.

All functions take frames facing right (every animation except `sleep`) and work on
boolean alpha masks (rows top to bottom, as numpy/PIL arrange them).
"""
import numpy as np
from PIL import Image

ALPHA = 40          # same threshold the extractors use to clear stray pixels


def alpha_mask(rgba, thr=ALPHA):
    return np.asarray(rgba)[..., 3] >= thr


def body_ref_x(mask, top_frac=0.6, reach=0.45):
    """x of Mitty's body reference: the centroid of his head-and-shoulders silhouette.

    Uses the top `top_frac` of his opaque height (above the legs), and keeps only
    pixels no further than `reach` x height behind the centroid (iterated until it
    settles), which leaves out his tail. Locomotion frames are registered so this
    point doesn't move from frame to frame.
    """
    rows = np.where(mask.any(axis=1))[0]
    if len(rows) == 0:
        return float("nan")
    top, bottom = rows[0], rows[-1] + 1
    h = bottom - top
    ys, xs = np.nonzero(mask[top:top + int(round(top_frac * h))])
    c = xs[xs >= np.median(xs)].mean()
    for _ in range(100):
        c2 = xs[xs >= c - reach * h].mean()
        if abs(c2 - c) < 1e-4:
            break
        c = c2
    return float(c)


def torso_band_x(mask, lo=0.35, hi=0.75):
    """Centroid of the opaque pixels in the middle rows of the canvas. Includes the
    tail, so it swings with the tail; kept only to compare with the old measurement."""
    h = mask.shape[0]
    ys, xs = np.nonzero(mask[int(h * lo):int(h * hi)])
    return float(xs.mean()) if len(xs) else float("nan")


def eye_x(rgba):
    """x of his green eyes (an independent head marker), or nan if they aren't visible."""
    a = np.asarray(rgba)
    hsv = np.asarray(Image.fromarray(np.ascontiguousarray(a[..., :3])).convert("HSV")).astype(int)
    sel = (a[..., 3] > 200) & (hsv[..., 0] > 35) & (hsv[..., 0] < 110) & (hsv[..., 1] > 90) & (hsv[..., 2] > 90)
    ys, xs = np.nonzero(sel)
    return float(xs.mean()) if len(xs) else float("nan")


def contacts(mask, ground, depth=3, gap=3):
    """Centre x of each paw touching the ground: runs of opaque pixels in the `depth`
    rows just above `ground` (the lowest opaque row of the animation)."""
    cols = mask[max(0, ground - depth + 1):ground + 1].any(axis=0)
    xs = np.where(cols)[0]
    if len(xs) == 0:
        return []
    runs, start, prev = [], xs[0], xs[0]
    for x in xs[1:]:
        if x - prev > gap:
            runs.append((start, prev))
            start = x
        prev = x
    runs.append((start, prev))
    return [(a + b) / 2 for a, b in runs if b - a >= 2]


def stride_per_frame(masks, loop=True, min_step=4, max_step=25, tol=2.0):
    """How far a planted paw moves backwards between consecutive frames, in sprite px.

    With the body registered, a paw on the ground slides back by exactly the distance
    the body should travel forwards in one frame. The source art isn't a clean cycle
    (some paws hover, some "planted" paws don't move), so this takes a consensus: every
    backward move of a ground contact between consecutive frames, between `min_step`
    and `max_step` px, is a candidate, and the result is the mean of the largest group
    of candidates that agree within `tol` px. Returns (stride, inlier steps).
    """
    ground = max(np.where(m.any(axis=1))[0][-1] for m in masks)
    cs = [contacts(m, ground) for m in masks]
    n = len(masks)
    pairs = range(n) if loop else range(n - 1)
    cands = []                         # one list of candidate steps per contact
    for i in pairs:
        a, b = cs[i], cs[(i + 1) % n]
        for x in a:
            back = [x - y for y in b if min_step <= x - y <= max_step]
            if back:
                cands.append(back)
    best = []
    for v in np.arange(min_step, max_step + 0.01, 0.25):
        inl = [min(c, key=lambda d: abs(d - v)) for c in cands]
        inl = [d for d in inl if abs(d - v) <= tol]
        if len(inl) > len(best):
            best = inl
    return (float(np.mean(best)) if best else float("nan")), best


def load_rgba(path):
    return np.asarray(Image.open(path).convert("RGBA"))


def eye_mask(rgba):
    """His green irises (pixels with a clearly green hue)."""
    a = np.asarray(rgba)
    hsv = np.asarray(Image.fromarray(np.ascontiguousarray(a[..., :3])).convert("HSV")).astype(int)
    return (a[..., 3] > 200) & (hsv[..., 0] > 35) & (hsv[..., 0] < 110) & (hsv[..., 1] > 90) & (hsv[..., 2] > 70)


def head_size(rgba):
    """Head size: vertical distance from his ear tips to the centre of his eyes, in px,
    or nan if his eyes are closed or out of view.

    Used to match the scale of new sheets to the walk/sit/idle rows (about 24 px there).
    It depends less on how far his head is turned than eye spacing or head width do,
    but tilting his head back shortens it, so compare upright poses.
    """
    import scipy.ndimage as nd
    a = np.asarray(rgba)
    sel = eye_mask(a)
    lab, n = nd.label(sel)
    if n == 0:
        return float("nan")
    sizes = nd.sum(sel, lab, range(1, n + 1))
    keep = [i + 1 for i in range(n) if sizes[i] >= 0.3 * sizes.max()]
    ys, xs = np.nonzero(np.isin(lab, keep))
    ey, ex = ys.mean(), xs.mean()
    m = a[..., 3] >= 60
    rows = np.where(m.any(axis=1))[0]
    d = int(max(8, 0.25 * (rows[-1] - rows[0] + 1)))
    cols = m[:, max(0, int(ex) - d):int(ex) + d]
    return float(ey - np.where(cols.any(axis=1))[0][0])


SOLID = 64          # alpha the app counts as solid (AlphaMask): what stands on the ground
FOOT_PAD = 4        # transparent rows under his paws (Cat.footPad)


def foot_pad(rgba):
    """Rows below his lowest solid pixel."""
    rows = np.where((rgba[..., 3] >= SOLID).any(axis=1))[0]
    return rgba.shape[0] - 1 - int(rows[-1])


def settle_on_ground(frames, name="?"):
    """Shifts all of an animation's frames (RGBA arrays, same size) down by the same amount,
    so the frame reaching lowest has exactly FOOT_PAD rows under its solid pixels; the others
    keep their height relative to it (a walk's bob, a jump's lift). Returns the new arrays
    and the shift. Rows shifted out at the bottom must be fully transparent."""
    shift = min(foot_pad(f) for f in frames) - FOOT_PAD
    if shift < 0:
        raise SystemExit(f"ERROR: {name} reaches below the {FOOT_PAD} px foot padding")
    if shift == 0:
        return frames, 0
    out = []
    for f in frames:
        if f[-shift:, :, 3].any():
            raise SystemExit(f"ERROR: {name}: can't settle on the ground, faint pixels in the bottom {shift} rows")
        g = np.zeros_like(f)
        g[shift:] = f[:-shift]
        out.append(g)
    return out, shift

