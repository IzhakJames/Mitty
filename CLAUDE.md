# Mitty — macOS desktop pet

Mitty is the user's real cat (male: use he/him). This app puts a pixel-art Mitty on the
macOS desktop: he walks along the top of the Dock, perches on window tops, chases the
cursor, naps, grooms, and reacts to clicks, petting and dragging.

## Build & run
- `./build.sh` builds the Swift package (`swift build -c release`, no Xcode project), bundles
  `build/Mitty.app` and launches it.
- `./build.sh --install` also copies it to /Applications; `--no-launch` only builds; `--test` runs
  the tests first. Options combine.
- Tests: `./build.sh --test --no-launch`. It retries up to twice if the toolchain fails to load the
  Swift Testing macro plugin ("plugin for module 'TestingMacros' not found"; sometimes it shows up
  as bogus "no calls to throwing functions occur within 'try'" errors), which happens on the first
  test builds after a plain `swift build` used the same cache. Headless cat tests use `Rig`
  (`Tests/MittyCoreTests/Rig.swift`): a made-up laptop desktop (`desktop.windowList` to move or
  close windows), a manual clock, a cursor, and helpers to park, carry and run him. Plain `swift test` works too, but creates `.build/` in
  the project, which iCloud then syncs; the script keeps SwiftPM's cache in Caches instead.
- Minimum macOS 14 (Swift Testing needs it with the Command Line Tools; there is no Xcode).
- Compiler warnings fail the build (`-warnings-as-errors`), and so does a failed code signature.
- Signing: `build.sh` signs as "Mitty Local Signing" (a self-signed identity in the login
  keychain, made by `tools/signing_cert.sh`; `--status` / `--remove`), or `$MITTY_SIGN_IDENTITY`,
  else ad hoc. It keeps the designated requirement the same across builds, so Login Items and
  permissions stick. `codesign --verify --strict` on the `build/` copy may complain about iCloud
  "detritus"; the staged bundle in Caches is the one that's verified.
- The bundle is assembled and signed in `~/Library/Caches/com.izhak.mitty.build/app` (SwiftPM's
  cache is next to it in `spm/`), then copied to `build/`. The project lives on an iCloud-synced Desktop, whose file provider adds extended
  attributes that make `codesign` fail intermittently inside the project folder.
- Version: `VERSION` holds the marketing version; the build number is the git commit count.
- After any code change: run `./build.sh`, fix compile errors and warnings, then relaunch.

## Layout
- `Package.swift`: targets `Mitty` (the app, Swift 5 language mode for now), `MittyCore`
  (testable code without AppKit; being filled by PLAN.md P1.3–P1.4) and `MittyCoreTests`
  (Swift Testing: `import Testing`, `@Test`, `#expect`; XCTest isn't available).
- `Sources/MittyCore/Sprites/`: `SpriteLibrary` (loads `manifest.json` + PNGs via ImageIO into
  `CGImage`s), `Anim` / `Frame`, `AlphaMask` (solid pixels for the click hit-test: alpha ≥ 64,
  rows from the top) and `Player` (plays frame sequences).
- `Sources/MittyCore/World/`: `World` (walkable surfaces: the floor is `visibleFrame.minY`, i.e. the
  top of the Dock, plus window top edges with occluded parts cut away; `support` / `landing`),
  `ScreenInfo`, `WindowInfo` (window-server coordinates, y down), `Surface`, and the `WorldSource`
  protocol that feeds it (the real system in the app, `FakeWorldSource` in tests).
- `Sources/MittyCore/Cat/`: `Cat.swift`: state (`CatState`), pose (`standing/sitting/lying`),
  animation helpers and the main `tick(dt:input:)`. Behaviours live in extensions: `Cat+Behaviours`
  (moving, perching, jumping, sleeping), `Cat+ExpansionPack1` (groom, yawn, tail flick, asking for
  attention), `Cat+BellyRoll` (rolls over where there's room, belly up 5-15 s, happy face when
  petted, belly trap), `Cat+Carry` (press and drag: pickup, hanging from the cursor with a pendulum
  `tilt`, turning to face the way he's moved, thrown with momentum, landing on contact, and
  scampering on after a hard throw),
  `Cat+Gait` (walking and running: easing, turning round), `Cat+Chase`, `Cat+Decisions`, `Cat+Interaction` (clicks, hit-test), `Cat+Particles`,
  `Cat+Watchdog` (after each tick: summons him if lost off every screen or below the floor for
  2 s, or his position isn't a number; settles him if one state lasts 2 min with no new plan;
  `recoveries` lists what it did). `tick` ignores NaN/≤0 `dt` and caps it at 1 s. Only what the app uses is `public`; the rest is internal to the core (tests see
  it via `@testable import`).
- `Cat/Choreography.swift`: every frame sequence he plays, by name (`Moves.sitFrontToSide`,
  `Moves.jumpLanding`…). Add new sequences there (and to `Moves.all`), not inline: a test checks
  each against the real frame counts, since `Player` silently drops missing frames.
- Pose changes go through `setPose(_:via:)` (`pose` has a private setter), checked against
  `PoseTransitions`: `.frames` (the frame shown already has the new pose), `.fade` (lying ↔
  sitting only), `.airborne`, `.appear`. Violations land in `poseViolations`; the fuzz expects none.
- Flight (`updateAir`) follows the exact parabola each step and lands where the arc meets the
  surface, so jumps land on target at any tick rate (`PhysicsTests` checks 60 and 30 Hz).
- `Cat` never reads globals: time comes from a `Clock`, randomness from a `RandomSource` (always
  pass `using: &rng` to `random`), the cursor from `CatInput`, the desktop from its `World`, and
  particles name their colour (`ParticleColor`). This keeps him runnable and repeatable in tests.
- `Sources/MittyCore/Support/`: `Clock` / `ManualClock`, `RandomSource` (`.system()`, `.seeded(_:)`),
  `Log` (`os.Logger`, subsystem `com.izhak.mitty`, categories `cat` and `app`).
- `SpriteLibrary` is strict: any bad entry or frame file throws a `LoadError` naming it (the app
  shows it and quits). `Moves.problems(in:)` checks moves against the frames at launch.
- `SimulationTests` has the fuzz run (24 simulated hours, about 7 s) and the display-unplug test.
- `Sources/Mitty/`: the app (AppKit), one folder per area:
  - `World/SystemWorldSource.swift`: copies `NSScreen` and `CGWindowListCopyWindowInfo` into the
    core's `ScreenInfo` / `WindowInfo`, unfiltered.
  - `Panel/CatPanel.swift` / `Panel/CatView.swift`: borderless, non-activating, transparent panel
    that follows the cat. Clicks pass through except on his opaque pixels (alpha hit-test). The
    panel reaches `CatView.bottomMargin` below his ground line, and the view rotates him by
    `cat.tilt` around `cat.tiltPivot` while he's carried.
  - Drawing is Core Animation layers, not `draw(_:)`: `CatView.render()` sets the sprite layer's
    `contents` to the frame's `CGImage` only when it changes (flipped by a transform); particles
    are layers animated by CA from when they appear (`Particle.id` tells new ones apart). The
    panel is `AppDelegate.slack` (600 pt) wider on each side and only jumps when he nears its
    edge: moving a window costs a window-server round trip, so he walks across a still panel.
  - Ticking is paced (`Cat.pace`, `Cat+Pacing`): a display link at 60 Hz (flying, carried,
    running, chasing, crossfades) or 30 Hz (walking, cursor over him); otherwise paused, with a
    timer for when his frame or plan is next due (at most 0.5 s). A global mouse-moved monitor
    wakes him when the cursor comes within `attentionRadius`. Menu commands call `nudge()`.
    Anything new that changes on screen between ticks needs a `pace` rule, or it'll stutter.
  - Paused (no ticks at all) while the displays sleep, another user's session is active, or
    the panel isn't visible (hidden or covered): `AppDelegate.pausedFor`. Low Power Mode sets
    `cat.lowPower` (calmer choices, no chasing a fast cursor) and caps ticking at 30 Hz.
  - The window list is read once a second (every 5 s asleep), before each decision, and 10
    times a second while a mouse button is held and he's on a window (`CatInput.mouseHeld`,
    `envRefreshInterval`), so he rides a dragged window. A window moved by its app (not
    dragged) can leave him floating or sunk for up to a second.
  - Measuring: `tools/measure_cpu.sh [-s SECS] [idle walk run sleep]` launches him held in one
    behaviour (`-MittyScenario`, `Cat+Scenario`) and averages `top`. Debug options:
    `-MittySnapshotDir DIR` saves the panel's layers as PNGs every second (no Screen Recording
    permission needed); `Log.perf` signposts wrap each tick.
  - `App/SystemClock.swift`: `CACurrentMediaTime`. `Panel/CatView.swift` also maps `ParticleColor`
    to `NSColor` (`Palette`).
  - `App/AppDelegate.swift` (tick loop, panel), `App/StatusMenu.swift` (menu-bar paw menu),
    `App/MittyApp.swift` (`@main`). No Dock icon (`LSUIElement`). A second running copy quits
  at launch. "Open at Login" follows `LoginItem` (core): only the copy in /Applications or
  ~/Applications registers.
- Logs: `/usr/bin/log stream --predicate 'subsystem == "com.izhak.mitty"' --level debug` (plain
  `log` is a zsh builtin).
- `Resources/frames/`: extracted PNG frames plus `manifest.json` (frames, width, height, anchor x,
  and `stride` / `grab` where needed, plus metadata from `tools/manifest_meta.py`: `facesRight`,
  `pose` / `framePoses`, `kind`, `blendsOut`). New animations need a `META` entry there, or the
  extractors fail. The core reads rules from it instead of names: `Cat.play` takes how he's
  sitting afterwards from the pose of the last frame played.
- `tools/extract_all.sh`: re-extracts everything in order (extract.py, then every
  `tools/sheets/*.json`), runs `check_registration.py`, then `keep_unchanged.py` restores frames
  whose pixels didn't change. Run it after changing any extractor or sheet; on a clean tree it
  changes nothing.
- `tools/extract.py`: cuts the original sheet (`tools/sheet.png`) into frames, with per-row
  scale fixes in `SCALE`. It rewrites the manifest from scratch (`extract_all.sh` then re-adds
  the rest).
- `tools/extract_sheet.py tools/sheets/NAME.json`: the extractor for every other sheet. It
  replaces only its own manifest keys. Specs with `grid` (`expansion1`) use the method expansion
  1 was first cut with (4×4 cells, seated-height scale, cell-registered), kept so those frames
  stay pixel-identical; its row 0 (an old belly roll) is unused. Other specs (`bellyroll`,
  `carry`) work on any layout: finds the sprites by transparency (labels, numbers, motion lines and
  marks are dropped), scales by the spec's `scale` (chosen by head size), places frames on a
  shared canvas (`ground` frames on the ground line, `hang` frames by the top of the head),
  sets the anchor to match the pose it starts from (`anchor`) and eases into the pose it ends in
  (`end_anchor`), and writes the `grab` point for carried animations. It replaces only its own
  manifest keys and fails on clipped frames or a head size more than 8 % off.
- `tools/audit.py`: every animation on one ground line with idle_1's ear/eye/chest guides
  (`previews/audit.png`); checks head size on level-headed frames (`HEAD_FRAMES`) and paw
  padding, with `KNOWN` exceptions (expansion 1's small head, until P2.5).
- Extractors finish each animation with `frame_metrics.settle_on_ground`: the whole animation
  shifts down so its lowest solid paw (alpha ≥ 64) has exactly 4 px under it.
- `tools/contact_sheet.py ANIM…`: every frame at 3× with ground line and anchor, next to walk and
  sit for scale, in `previews/`; flags detached pieces, leftover orange marks and clipping.
- `tools/preview_sequences.py`: GIFs of the belly roll and carry at real speed, with the sit
  frames they hand over from and to, in `previews/`.
- `tools/frame_metrics.py`: shared frame measurements (body reference, eyes, paw contacts, stride).
- `tools/check_registration.py`: prints body drift per animation; exits 1 if locomotion frames
  aren't body-registered, or if a hand-over (`HANDOFF`: belly roll start/end, carry) doesn't line
  up with the pose it meets. Run it after any re-extraction.
- `tools/preview_walk.py`: before/after GIF of the walk or run at real speed, in `previews/`
  (`--before REV` picks the git revision to compare with).
- Python tools need Pillow, NumPy and SciPy (pinned in `tools/requirements.txt`):
  `python3 -m venv .venv && .venv/bin/pip install -r tools/requirements.txt`, then run them with
  `.venv/bin/python`. Pillow's PNG bytes vary between
  versions: after re-extracting, `git checkout` frames whose pixels didn't change.

## Rules for sprites & animation
- Every animation must be at the walk/sit-row scale (judge by head size). The source sheets
  draw rows at different sizes; mismatches make him visibly grow or shrink between poses.
  `frame_metrics.head_size` (ear tips to eyes) is about 24 px in walk/sit/idle; it's noisy per
  frame, so compare the mean of a few upright frames, and check side by side on the contact
  sheet. Seated height (85 px) is a second opinion; when art draws him chunkier, head size wins.
- Frames are bottom-aligned with 4 px of transparent padding under the paws (`Cat.footPad`).
- `anchor` is the x of his body centre, so he doesn't slide sideways when the animation changes.
- Locomotion frames must be body-registered: within walk, run and jump (and sit frames 1–3),
  his body reference (`frame_metrics.body_ref_x`, the centroid of his head and shoulders) must
  sit at the same x in every frame, at the walk's offset from the anchor. The source art drifts
  inside its cells, and since the window moves at constant speed, any drift shows on screen as
  him sliding backwards each step. `extract.py` registers them (`REGISTER`);
  `tools/check_registration.py` must pass (≤2 px).
- Gait frames advance by distance, from the manifest's `stride` (px a planted paw moves back per
  frame): one frame per `stride × sc` travelled (`Cat+Gait`, `stepGait`, which also eases speed in
  and out and turns him round via sit frames 0 → 1, flip, 1 → 0). Change walk/run speed in Swift and the
  legs follow, so his paws don't skate. Don't hard-code gait frame times.
- `facesRight` (manifest): every animation faces right except `sleep`. Flipping is done when drawing.
- Don't crossfade between poses that have in-between frames. Front↔side turns go through
  `sit` frame index 3 (the ¾ view): see `ensureSitting(side:)` / `ensureStanding`.
  Crossfades (`startFade`) are only for lying↔sitting and the belly roll.
- Front↔side turns: `Moves.sitSideFrame` (sit index 3) is the ¾ view they go through.
- The belly roll starts from standing (sit frame 1 / walk) and ends sitting side-on (sit frame 4);
  carry starts and ends sitting side-on. Their art is drawn in a different style, so leaving
  them blends briefly (`Cat.blendsOut`). Carried (`hang`) frames hang above the ground line:
  `Cat.hangGap` makes him land when his lowest pixel touches down.

## Roadmap (user's plan)
1. Foundation: runs natively. ✅ Running on the user's Mac.
2. Animation: consistent proportions, smooth transitions, expansion packs (next batch:
   pounce with bottom wiggle, grumpy stare, happy reaction, paw swipe).
3. Personality: more realistic cat behaviour; sleepier at night, playful in the morning;
   prefer the active window; ask for attention.
4. Polish: feeding/treats, a proper settings window, performance/battery, multi-monitor,
   automated tests for animation and physics.
