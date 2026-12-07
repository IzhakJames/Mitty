"""Extract a sprite sheet described by a JSON spec into Resources/frames and merge it
into manifest.json.

Usage: extract_sheet.py tools/sheets/NAME.json [FRAMES_DIR]   (default Resources/frames)

Works on any layout, grid or not: the sheet only needs a transparent background.

1. Segmentation. Solid pixels (alpha > CORE_ALPHA) are split into connected parts; the
   `frames` largest are Mitty, in reading order (rows top to bottom, then left to
   right). Everything else (labels, frame numbers, brackets, motion lines, "!" marks)
   is dropped. Soft edge pixels (fur, antialiasing) go to the nearest sprite if it is
   within FRINGE px, so nothing from a neighbouring frame or a decoration leaks in.
2. Scale. One `scale` per sheet, chosen by head size (see frame_metrics.head_size and
   the spec's `scale_note`); the head check below fails if it drifts.
3. Placement on a shared canvas per animation:
   - horizontally by his body reference (`"mode": "body"`, frame_metrics.body_ref_x) or
     by the sheet's evenly spaced grid cells (`"mode": "grid"`);
   - vertically, `ground` frames stand on the ground line (lowest solid pixel, PAD px
     above the canvas bottom), `hang` frames (in the air, held) are aligned by the top
     of his head so he hangs steadily from the cursor, with the lowest-reaching one just
     touching the ground line.
   Each frame is resampled once, straight from the sheet, with a sub-pixel box, so
   registration isn't rounded to whole output pixels.
4. Anchor. Chosen so his body reference in frame `anchor.frame` is where it is in an
   existing animation (`match`, optionally its frame `match_frame`, 0-based), so he
   doesn't jump when switching between them. If the animation ends in a pose that
   leads into another one, `end_anchor` (same keys, plus `ease_from`) moves the frames
   from `ease_from` to `end_anchor.frame` forward or back a little more each frame, so
   the last one also matches, instead of him jumping when the next animation starts.
5. Grab point (`grab`, for animations with `hang` frames): where the cursor holds him,
   written to the manifest as [x from the anchor, y above the ground line]: his body
   reference, `below_head` of the way down from the top of his head.

Grid sheets (a spec with `grid`, e.g. tools/sheets/expansion1.json) use the older method
expansion 1 was cut with, kept so its frames stay pixel-identical: one animation per row of
evenly spaced cells; sprites found by dilating the solid pixels (alpha > 200, 3 px);
each row cropped to the union of its frames relative to their cells (so the grid registers
them) and scaled as a whole so the `scale_row`'s median height is REF_SIT_HEIGHT; the anchor
is `anchor_offset` (sheet px from the cell's left edge).
"""
import json, os, sys
import numpy as np
import scipy.ndimage as nd
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from frame_metrics import ALPHA, alpha_mask, body_ref_x, head_size, load_rgba, settle_on_ground
import manifest_meta

CORE_ALPHA = 100     # "solid" pixels, used to find the sprites
FRINGE = 3           # px (sheet scale) of soft edge kept around each sprite's solid pixels
PAD = 4              # transparent px under the paws (Cat.footPad) and around the canvas
CLEAR_BELOW = 12     # output alpha below this becomes fully transparent
REF_HEAD = 24.2      # head size in the walk/sit/idle frames (px)
HEAD_TOL = 0.08      # allowed error of the mean head size of `head_check_frames`


def fail(msg):
    print("ERROR:", msg)
    sys.exit(1)


def segment(img, n):
    """Label image of Mitty's pixels (0 = not him, k = his k-th frame in reading order)."""
    alpha = img[..., 3]
    core = alpha > CORE_ALPHA
    lab, count = nd.label(core)
    if count < n:
        fail(f"found {count} solid parts, expected at least {n} sprites")
    sizes = nd.sum(core, lab, range(1, count + 1))
    slices = nd.find_objects(lab)
    # label pills are solid rectangles; his silhouette fills well under 80% of its box
    fill = [sizes[i] / ((sl[0].stop - sl[0].start) * (sl[1].stop - sl[1].start)) for i, sl in enumerate(slices)]
    order = [i for i in np.argsort(sizes)[::-1] if fill[i] < 0.8]
    if count > n and sizes[order[n]] > 0.3 * sizes[order[n - 1]]:
        fail(f"part {n + 1} is nearly as big as a sprite ({int(sizes[order[n]])} px): wrong frame count?")
    cats = [int(i) + 1 for i in order[:n]]

    # reading order: group into rows by vertical overlap, then left to right
    def cy(c):
        s = slices[c - 1][0]
        return (s.start + s.stop) / 2
    rows = []
    for c in sorted(cats, key=cy):
        s = slices[c - 1][0]
        if rows and cy(c) < max(slices[r - 1][0].stop for r in rows[-1]):
            rows[-1].append(c)
        else:
            rows.append([c])
    ordered = [c for row in rows for c in sorted(row, key=lambda c: slices[c - 1][1].start)]

    # soft pixels belong to the nearest sprite within FRINGE px, unless they are part of
    # something else that is solid (a decoration)
    is_cat = np.isin(lab, ordered)
    dist, (iy, ix) = nd.distance_transform_edt(~is_cat, return_indices=True)
    owner = lab[iy, ix]
    owner[(dist > FRINGE) | (alpha == 0) | ((lab > 0) & ~is_cat)] = 0
    out = np.zeros_like(lab)
    for k, c in enumerate(ordered):
        out[owner == c] = k + 1
    nearby = [(int(sizes[i - 1]), slices[i - 1]) for i in range(1, count + 1)
              if i not in ordered and sizes[i - 1] >= 4 and dist[slices[i - 1]].min() <= 3 * FRINGE]
    return out, len(rows), nearby


REF_SIT_HEIGHT = 85  # seated height in the walk/sit rows (sit_5.png), for grid sheets


def extract_grid(spec, src, frames_dir):
    """The grid method (see the module notes)."""
    cols, nrows = spec["grid"]["columns"], spec["grid"]["rows"]
    img = np.array(Image.open(src).convert("RGBA"))
    H, W = img.shape[:2]
    mask = img[..., 3].astype(int) > 200
    lab, _ = nd.label(nd.binary_dilation(mask, iterations=3))
    objs = [(i + 1, sl) for i, sl in enumerate(nd.find_objects(lab))
            if sl is not None and (sl[0].stop - sl[0].start) * (sl[1].stop - sl[1].start) > 2000]
    cell_w, row_h = W / cols, H / nrows

    def frames_in_row(r):
        out = [(i, sl) for i, sl in objs if r * row_h <= (sl[0].start + sl[0].stop) / 2 < (r + 1) * row_h]
        return sorted(out, key=lambda t: t[1][1].start)

    rows = spec["rows"]
    ref = [r for r in rows if r.get("scale_row")]
    if len(ref) != 1:
        fail("a grid spec needs exactly one row with \"scale_row\": true")
    heights = [sl[0].stop - sl[0].start for _, sl in frames_in_row(ref[0]["row"])]
    scale = REF_SIT_HEIGHT / float(np.median(heights))
    print(f"{spec['source']}: grid {cols} x {nrows}, scale {scale:.3f} (from {ref[0]['name']})")

    manifest_path = os.path.join(frames_dir, "manifest.json")
    manifest = json.load(open(manifest_path))
    for row in rows:
        name, r = row["name"], row["row"]
        frames = frames_in_row(r)
        if len(frames) != cols:
            fail(f"{name}: found {len(frames)} sprites in row {r}, expected {cols}")
        ground = max(sl[0].stop for _, sl in frames)
        top = min(sl[0].start for _, sl in frames)
        lefts = [sl[1].start - c * cell_w for c, (_, sl) in enumerate(frames)]
        rights = [sl[1].stop - c * cell_w for c, (_, sl) in enumerate(frames)]
        x0, x1 = int(np.floor(min(lefts))), int(np.ceil(max(rights)))
        big_w, big_h = x1 - x0, ground - top
        out_w = int(round(big_w * scale)) + PAD * 2
        out_h = int(round(big_h * scale)) + PAD * 2
        files, canvases = [], []
        for c, (cid, sl) in enumerate(frames):
            cx0 = int(round(c * cell_w)) + x0
            crop = img[top:ground, cx0:cx0 + big_w].copy()
            keep = lab[top:ground, cx0:cx0 + big_w] == cid
            a = crop[..., 3].astype(int)
            a[~keep] = 0
            a[a < 40] = 0
            crop[..., 3] = a.astype(np.uint8)
            small = Image.fromarray(crop).resize((out_w - PAD * 2, out_h - PAD * 2), Image.LANCZOS)
            canvas = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
            canvas.paste(small, (PAD, PAD))
            canvases.append(np.array(canvas))
            files.append(f"{name}_{c + 1}.png")
        canvases, dropped = settle_on_ground(canvases, name)    # lowest paw on the ground line
        for fn, c in zip(files, canvases):
            Image.fromarray(c).save(os.path.join(frames_dir, fn))
        anchor = PAD + (row["anchor_offset"] - x0) * scale
        manifest[name] = dict(frames=files, width=out_w, height=out_h, anchor=round(anchor, 2))
        print(f"  {name}: {out_w} x {out_h}, anchor {anchor:.1f}" + (f", lowered {dropped} px" if dropped else ""))
    manifest_meta.apply(manifest)
    json.dump(manifest, open(manifest_path, "w"), indent=1)


def main():
    spec_path = sys.argv[1]
    frames_dir = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "frames")
    spec = json.load(open(spec_path))
    src = os.path.join(os.path.dirname(spec_path), spec["source"])
    if "grid" in spec:
        return extract_grid(spec, src, frames_dir)
    img = np.array(Image.open(src).convert("RGBA"))
    H0, W0 = img.shape[:2]
    s = float(spec["scale"])
    owners, nrows, nearby = segment(img, spec["frames"])
    print(f"{spec['source']}: {spec['frames']} sprites in {nrows} rows, scale {s}")
    if nearby:
        print(f"  dropped {len(nearby)} decorations close to a sprite (motion lines, marks)")

    # every sprite alone on a transparent sheet, with faint pixels cleared like the
    # other extractors do (shadows, stray antialiasing)
    sprites, boxes = [], []
    for k in range(1, spec["frames"] + 1):
        one = img.copy()
        a = one[..., 3].astype(int)
        a[owners != k] = 0
        a[a < ALPHA] = 0
        one[..., 3] = a.astype(np.uint8)
        one[a == 0] = 0
        ys, xs = np.nonzero(a)
        sprites.append(one)
        boxes.append((ys.min(), ys.max() + 1, xs.min(), xs.max() + 1))

    manifest_path = os.path.join(frames_dir, "manifest.json")
    manifest = json.load(open(manifest_path))
    for name, an in spec["animations"].items():
        first, last = an["frames"]
        idx = list(range(first, last + 1))
        ground = idx if an.get("ground") == "all" else an.get("ground", [])
        hang = an.get("hang", [])
        if sorted(ground + hang) != idx:
            fail(f"{name}: every frame must be either ground or hang")
        mode = an["horizontal"]["mode"]
        cell_w = W0 / an["horizontal"].get("columns", 1)

        # registration points in sheet px: x reference, and top / bottom edges
        ref = {}
        for i in idx:
            y0, y1, x0, x1 = boxes[i - 1]
            if mode == "body":
                m = sprites[i - 1][y0:y1, x0:x1, 3] >= ALPHA
                rx = x0 + body_ref_x(m)
            else:
                order_in_row = i - 1 - ((i - 1) // an["horizontal"]["columns"]) * an["horizontal"]["columns"]
                rx = order_in_row * cell_w
            ref[i] = rx
        # body offset (body reference minus anchor) wanted in another animation
        def target_offset(m):
            info = manifest[m["match"]]
            fs = info["frames"] if "match_frame" not in m else [info["frames"][m["match_frame"]]]
            return float(np.mean([body_ref_x(alpha_mask(load_rgba(os.path.join(frames_dir, f)))) - info["anchor"]
                                  for f in fs]))

        def src_body(i):
            y0, y1, x0, x1 = boxes[i - 1]
            return x0 + body_ref_x(sprites[i - 1][y0:y1, x0:x1, 3] >= ALPHA)

        # extra horizontal shift per frame (output px), easing into the end pose
        shift = {i: 0.0 for i in idx}
        am = an["anchor"]
        ea = an.get("end_anchor")
        if ea:
            a, e, f0 = am["frame"], ea["frame"], ea["ease_from"]
            if not a < f0 < e:
                fail(f"{name}: need anchor.frame < end_anchor.ease_from < end_anchor.frame")
            drift = ((src_body(e) - ref[e]) - (src_body(a) - ref[a])) * s
            total = (target_offset(ea) - target_offset(am)) - drift
            for i in range(f0, e + 1):
                shift[i] = total * (i - f0) / (e - f0)
            print(f"  frames {f0}-{e} ease {total:+.1f} px into {ea['match']}")
        hang_drop = max(((boxes[i - 1][1] - boxes[i - 1][0]) * s for i in hang), default=0)

        # extents in output px around (ref x, ground line), y down
        ext = {}
        for i in idx:
            y0, y1, x0, x1 = boxes[i - 1]
            l, r = (x0 - ref[i]) * s + shift[i], (x1 - ref[i]) * s + shift[i]
            if i in ground:
                t, b = -(y1 - y0) * s, 0.0
            else:
                t = -hang_drop
                b = t + (y1 - y0) * s
            ext[i] = (l, r, t, b)
        left = min(e[0] for e in ext.values())
        right = max(e[1] for e in ext.values())
        top = min(e[2] for e in ext.values())
        ox = PAD + int(np.ceil(-left))                # canvas x of the reference
        W = ox + int(np.ceil(right)) + PAD
        H = PAD + int(np.ceil(-top)) + PAD
        gy = H - PAD                                  # ground line (canvas row edge)

        files, outs = [], []
        M = 400
        for n, i in enumerate(idx):
            y0, y1, x0, x1 = boxes[i - 1]
            big = np.zeros((H0 + 2 * M, W0 + 2 * M, 4), np.uint8)
            big[M:M + H0, M:M + W0] = sprites[i - 1]
            bx = ref[i] - (ox + shift[i]) / s
            if i in ground:
                by = y1 - gy / s                      # bottom edge on the ground line
            else:
                by = y0 - (gy - hang_drop) / s        # top of the head at the hang line
            box = (bx + M, by + M, bx + M + W / s, by + M + H / s)
            out = np.array(Image.fromarray(big).resize((W, H), Image.LANCZOS, box=box))
            out[out[..., 3] < CLEAR_BELOW] = 0
            fn = f"{name}_{n + 1}.png"
            Image.fromarray(out).save(os.path.join(frames_dir, fn))
            files.append(fn)
            outs.append(out)

        # anchor: his body where it is in the matched animation
        target = target_offset(am)
        anchor = body_ref_x(alpha_mask(outs[am["frame"] - first])) - target
        for stale in os.listdir(frames_dir):
            if stale.startswith(name + "_") and stale.endswith(".png") and stale not in files:
                os.remove(os.path.join(frames_dir, stale))
        entry = dict(frames=files, width=W, height=H, anchor=round(anchor, 2))
        print(f"  {name}: {len(files)} frames, {W} x {H}, anchor {anchor:.1f} "
              f"(body {target:+.1f} like {am['match']}{'' if 'match_frame' not in am else ' frame ' + str(am['match_frame'])})")

        bad = []
        if ea:
            got = body_ref_x(alpha_mask(outs[ea["frame"] - first])) - anchor
            want = target_offset(ea)
            print(f"  frame {ea['frame']}: body {got:+.1f}, {ea['match']} has {want:+.1f}")
            if abs(got - want) > 1.5:
                bad.append(f"frame {ea['frame']} body offset {got:.1f}, wanted {want:.1f}")

        # grab point: body reference, `below_head` of the way down the hanging frames
        if hang and "grab" in an:
            tops, bottoms, bodies = [], [], []
            for i in hang:
                m = alpha_mask(outs[i - first])
                rows = np.where(m.any(axis=1))[0]
                tops.append(rows[0])
                bottoms.append(rows[-1] + 1)
                bodies.append(body_ref_x(m) - anchor)
            t, b = float(np.median(tops)), float(np.median(bottoms))
            gx = float(np.median(bodies))
            gyy = gy - (t + an["grab"]["below_head"] * (b - t))
            entry["grab"] = [round(gx, 1), round(gyy, 1)]
            print(f"  grab point {gx:+.1f}, {gyy:.1f} above the ground line")
        manifest[name] = entry

        # checks
        for n, i in enumerate(idx):
            m = alpha_mask(outs[n])
            rows = np.where(m.any(axis=1))[0]
            if i in ground and rows[-1] != gy - 1:
                bad.append(f"frame {i} doesn't stand on the ground line ({rows[-1]} vs {gy - 1})")
            if rows[0] == 0 or rows[-1] == H - 1 or m[:, 0].any() or m[:, -1].any():
                bad.append(f"frame {i} touches the canvas edge (clipped)")
        # head size: one frame is noisy (his far eye blends away), so check the mean
        heads = [head_size(outs[i - first]) for i in spec.get("head_check_frames", []) if first <= i <= last]
        heads = [h for h in heads if not np.isnan(h)]
        if heads:
            mean = float(np.mean(heads))
            print("  head size " + " ".join(f"{h:.1f}" for h in heads) + f", mean {mean:.1f} (walk/sit/idle {REF_HEAD})")
            if abs(mean / REF_HEAD - 1) > HEAD_TOL:
                bad.append(f"mean head size {mean:.1f} px is more than {HEAD_TOL:.0%} off {REF_HEAD}: adjust the scale")
        for b in bad:
            print("  FAIL", b)
        if bad:
            sys.exit(1)

    manifest_meta.apply(manifest)
    json.dump(manifest, open(manifest_path, "w"), indent=1)


if __name__ == "__main__":
    main()
