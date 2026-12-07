"""What the app needs to know about each animation besides its frames, merged into
manifest.json by every extractor (so the Swift code doesn't hard-code rules by name).

  facesRight  which way the art faces; the app mirrors it to face his way
  pose        the pose he's in (standing, sideSitting: sitting side-on, frontSitting:
              sitting facing you, lying, held: in the air, picked up); `framePoses` gives it
              per frame where it varies.
              The app reads the pose of the last frame it plays to know how he's sitting
              afterwards (the belly roll and carry end sitting side-on).
  kind        gait (frame time follows speed: needs `stride`), loop, or oneShot
  blendsOut   drawn in another style than the sit frames they hand over to: crossfade
              briefly when leaving them
"""

META = {
    "idle":      dict(facesRight=True, pose="frontSitting", kind="loop"),
    "walk":      dict(facesRight=True, pose="standing", kind="gait"),
    "run":       dict(facesRight=True, pose="standing", kind="gait"),
    "sit":       dict(facesRight=True, pose="standing", kind="oneShot",
                      framePoses=["standing", "standing", "standing", "sideSitting", "frontSitting"]),
    "sleep":     dict(facesRight=False, pose="lying", kind="loop"),
    "jump":      dict(facesRight=True, pose="standing", kind="oneShot"),
    "play":      dict(facesRight=True, pose="sideSitting", kind="loop"),
    "stretch":   dict(facesRight=True, pose="standing", kind="oneShot"),
    "groom":     dict(facesRight=True, pose="sideSitting", kind="oneShot"),
    "yawn":      dict(facesRight=True, pose="sideSitting", kind="oneShot"),
    "tailflick": dict(facesRight=True, pose="sideSitting", kind="loop"),
    "bellyroll": dict(facesRight=True, pose="lying", kind="oneShot", blendsOut=True,
                      framePoses=["standing"] * 3 + ["lying"] * 18 + ["sideSitting"] * 3),
    "carry":     dict(facesRight=True, pose="held", kind="oneShot", blendsOut=True,
                      framePoses=["sideSitting"] * 4 + ["held"] * 12 + ["sideSitting"] * 4),
}


def apply(manifest):
    """Adds each animation's metadata to its entry; fails for an animation without any."""
    for name, entry in manifest.items():
        if name not in META:
            raise SystemExit(f"ERROR: no metadata for '{name}': add it to tools/manifest_meta.py")
        meta = META[name]
        if "framePoses" in meta and len(meta["framePoses"]) != len(entry["frames"]):
            raise SystemExit(f"ERROR: '{name}' has {len(entry['frames'])} frames but "
                             f"{len(meta['framePoses'])} framePoses")
        if meta["kind"] == "gait" and not entry.get("stride"):
            raise SystemExit(f"ERROR: gait '{name}' needs a stride")
        entry.update(meta)
    return manifest
