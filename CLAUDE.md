# Mitty — macOS desktop pet

Mitty is the user's real cat (male: use he/him). This app puts a pixel-art Mitty on the
macOS desktop: he walks along the top of the Dock, perches on window tops, chases the
cursor, naps, grooms, and reacts to clicks, petting and dragging.

## Build & run
- `./build.sh` compiles with `swiftc` (no Xcode project), bundles `build/Mitty.app` and launches it.
- `./build.sh --install` also copies it to /Applications.
- After any code change: run `./build.sh`, fix compile errors and warnings, then relaunch.

## Layout
- `Sources/Mitty.swift`: the whole app, a single AppKit file (macOS 12+, `-parse-as-library`).
  - `SpriteLibrary` / `Player`: loads `Resources/frames/manifest.json` and plays frame sequences.
  - `Environment`: walkable surfaces (the floor is `visibleFrame.minY`, i.e. the top of the Dock,
    plus window top edges from `CGWindowListCopyWindowInfo`, with occluded parts cut away).
  - `Cat`: state machine (`CatState`), pose (`standing/sitting/lying`), physics, behaviours, decisions.
  - `CatPanel` / `CatView`: borderless, non-activating, transparent panel that follows the cat.
    Clicks pass through except on his opaque pixels (alpha hit-test on the current frame).
  - `AppDelegate`: 60 Hz timer and menu-bar (paw icon) menu. No Dock icon (`LSUIElement`).
- `Resources/frames/`: extracted PNG frames plus `manifest.json` (frames, width, height, anchor x).
- `tools/extract.py`: cuts the original sheet (`tools/sheet.png`) into frames, with per-row
  scale fixes in `SCALE`.
- `tools/extract_expansion.py`: cuts 4×4 grid expansion sheets (`tools/expansion1.png`) and
  merges them into the manifest. Remove those keys from the manifest before re-running it.

## Rules for sprites & animation
- Every animation must be at the walk/sit-row scale (judge by head size). The source sheets
  draw rows at different sizes; mismatches make him visibly grow or shrink between poses.
- Frames are bottom-aligned with 4 px of transparent padding under the paws (`Cat.footPad`).
- `anchor` is the x of his body centre, so he doesn't slide sideways when the animation changes.
- `facesRight`: every animation faces right except `sleep`. Flipping is done when drawing.
- Don't crossfade between poses that have in-between frames. Front↔side turns go through
  `sit` frame index 3 (the ¾ view): see `ensureSitting(side:)` / `ensureStanding`.
  Crossfades (`startFade`) are only for lying↔sitting and the belly roll.

## Roadmap (user's plan)
1. Foundation: runs natively. ✅ Running on the user's Mac.
2. Animation: consistent proportions, smooth transitions, expansion packs (next batch:
   pounce with bottom wiggle, grumpy stare, happy reaction, paw swipe).
3. Personality: more realistic cat behaviour; sleepier at night, playful in the morning;
   prefer the active window; ask for attention.
4. Polish: feeding/treats, a proper settings window, performance/battery, multi-monitor,
   automated tests for animation and physics.
