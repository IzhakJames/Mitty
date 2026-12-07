"""Undo byte-only changes after re-extracting: Pillow's PNG encoder output varies between
versions, so a re-extraction can rewrite every frame without changing a pixel.

Usage: keep_unchanged.py [FRAMES_DIR]      (default Resources/frames)

Restores from git (HEAD) every modified frame PNG whose decoded pixels are identical, and
manifest.json if it parses to the same data. Prints what really changed.
"""
import io, json, os, subprocess, sys
import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def git(*args, binary=False):
    out = subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True).stdout
    return out if binary else out.decode()


def main():
    frames = os.path.relpath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "Resources", "frames"), ROOT)
    changed = git("diff", "--name-only", "--", frames).split()
    restore, real = [], []
    for f in changed:
        old = git("show", "HEAD:" + f, binary=True)
        path = os.path.join(ROOT, f)
        if f.endswith(".png"):
            a = np.array(Image.open(io.BytesIO(old)).convert("RGBA"))
            b = np.array(Image.open(path).convert("RGBA"))
            same = a.shape == b.shape and (a == b).all()
        elif f.endswith(".json"):
            same = json.loads(old) == json.load(open(path))
        else:
            same = False
        (restore if same else real).append(f)
    if restore:
        git("checkout", "--", *restore)
    new = git("ls-files", "--others", "--exclude-standard", "--", frames).split()
    print(f"{len(restore)} files rewritten with identical content restored from git; "
          f"{len(real)} changed, {len(new)} new")
    for f in real:
        print("  changed:", f)
    for f in new:
        print("  new:", f)


if __name__ == "__main__":
    main()
