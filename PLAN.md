# Mitty: implementation plan

Status: draft for review (2026-12-07). No code has changed for this plan.

## 0. Where things stand

**Working today:** walking and running along the Dock, perching on window tops (riding
along when the window moves, falling when it closes), cursor chasing and pouncing, napping
on the Dock, yarn play, stretching, grooming, yawning, tail flicking, belly roll (and the
belly trap), petting hearts, click reactions, drag and throw, and the menu-bar menu (call,
nap, chase, follow cursor, click-through, size, hide, open at login, quit).

**Already fixed:** the walk/run "slide backwards each step" bug (commit `6a83daa`). Gait
frames are now body-registered, and gait frame times come from a measured stride.
`tools/check_registration.py` guards it.

**Measured while preparing this plan:**

| What | Finding | Consequence |
|---|---|---|
| CPU | 7–20 % of a core with Mitty idle on the Dock (MacBook Pro, battery, macOS 27.2) | Too high for an always-on pet. Phase 4 targets < 1 % asleep, < 3 % walking. |
| Rendering | Every 1/60 s tick redraws the whole panel with `NSImage.draw` + text, even when nothing changed | The main cause of the CPU use. |
| Toolchain | Only the Command Line Tools (Swift 6.4.2), no Xcode | `swift test` works with **Swift Testing** (`import Testing`), not XCTest, and only if the package targets **macOS 14+**. I checked this with a throwaway package. |
| build.sh | `pkill` then `open` straight away can fail with LaunchServices error −600 (happened once) | Wait for the old process to exit before launching. |
| Python tools | System Python had no Pillow/NumPy/SciPy | Now in `.venv` (see CLAUDE.md). Add a `requirements.txt`. |
| Pillow | Re-encoding produces different PNG bytes for identical pixels | Extraction script should restore pixel-identical frames, so diffs stay small. |
| Art scale | Seated height reference = 85 px (sit_5, idle, walk all 85 px tall opaque). Expansion 1 was scaled by 0.394 | The art guide (§7) pins sizes to this. |
| Paw padding | Measured 5–7 px of transparent rows under the paws (alpha > 60), CLAUDE.md says 4 | Pin the real rule in an asset test; fix any frames that float. |
| Expansion 1 art | Slimmer body, shorter fur, thinner tail than the original sheet | Re-draw (Phase 2), the extractor can't add fluff. |

## 1. How to read this plan

- Tasks are numbered `P<phase>.<n>`, in the order I'd do them. **Each task ends with the app
  building with no warnings, running, and committed.** Large tasks are split into steps that
  each meet that bar.
- **Effort**: S ≈ up to 2 hours, M ≈ half a day to a day, L ≈ 2–3 days of focused work.
  Art time (yours) is listed separately.
- **Depends on** lists hard dependencies only.
- "Core" means the testable, AppKit-free module introduced in P1.2–P1.4.

---

## Phase 1: Foundation (finish native macOS)

Goal: a project that's easy to work in and test, builds cleanly, survives odd situations,
and starts at login reliably.

### P1.1 Harden `build.sh` (S)
- Wait for the old Mitty to exit after `pkill` (poll `pgrep`, up to 3 s) before `open`. This fixes −600.
- Add `--no-launch` (for tests and CI) and keep `--install`.
- Treat warnings as errors (`-warnings-as-errors`) so warnings can't creep in.
- Stamp `CFBundleVersion` with the git commit count, and `CFBundleShortVersionString` from a `VERSION` file.
- Add `tools/requirements.txt` (pillow, numpy, scipy) and a one-line venv setup in the README.
- **Files:** `build.sh`, `Info.plist`, `VERSION`, `tools/requirements.txt`, `README.md`
- **Acceptance:** 10 back-to-back `./build.sh` runs all relaunch Mitty, with zero warnings.

### P1.2 Swift package skeleton, no behaviour change (M)
- Add `Package.swift` with three targets: `MittyCore` (library), `Mitty` (executable), `MittyCoreTests`.
- Move `Sources/Mitty.swift` to `Sources/Mitty/` unchanged. `MittyCore` starts with one trivial type.
- `build.sh` calls `swift build -c release --product Mitty` and bundles the result exactly as now.
- Raise the deployment target to **macOS 14** (needed for `swift test` with the Command Line
  Tools; also gives `NSView.displayLink` and `SMAppService` without `#available`). *Open question Q1.*
- **Files:** `Package.swift`, `Sources/Mitty/*`, `Sources/MittyCore/*`, `Tests/MittyCoreTests/*`, `build.sh`, `CLAUDE.md`
- **Acceptance:** app behaves identically, and `swift test` runs one smoke test.

### P1.3 Split the app into files (M)
A mechanical move of code into files, without logic changes. One commit per group:

```
Sources/
  MittyCore/                     Foundation + CoreGraphics + ImageIO only (no AppKit)
    Sprites/   Manifest.swift  Animation.swift  AlphaMask.swift  Player.swift  Choreography.swift
    World/     Geometry.swift (ScreenInfo, WindowInfo, Surface)  SurfaceBuilder.swift  World.swift
    Cat/       Cat.swift  CatState.swift  Physics.swift  Behaviours/*.swift  Particles.swift
    Mind/      Needs.swift  Circadian.swift  Brain.swift          (Phase 3)
    Support/   Clock.swift  Random.swift (seedable)  Settings.swift
  Mitty/                         AppKit/SwiftUI shell
    App.swift  AppDelegate.swift  StatusMenu.swift  CatPanel.swift  CatRenderer.swift
    SpriteImages.swift  WindowSource.swift (CGWindowList -> [WindowInfo])  PowerMonitor.swift
    LoginItem.swift  Settings/SettingsView.swift (Phase 4)
Tests/MittyCoreTests/
```

### P1.4 Decouple the core from the screen (L, in 4 committable steps)
1. **Sprites:** `Manifest` (Codable) and `Animation` hold metadata plus an `AlphaMask` (a bit
   array decoded with ImageIO) for hit-testing. The app keeps a parallel `[CGImage]` for
   drawing. `Player` moves to the core as-is.
2. **World:** split `Environment` into a pure `SurfaceBuilder.surfaces(windows:screen:catHeight:)`
   (occlusion cutting, size filters) and an app-side `WindowSource` that reads
   `CGWindowListCopyWindowInfo` and `NSScreen`. `support()` and `landing()` move to `World` in the core.
3. **Inputs:** `Cat` stops calling `NSEvent.mouseLocation`, `CACurrentMediaTime()` and
   `Double.random` directly. It gets `tick(dt:, input: Input)` (mouse position, buttons, time),
   a `Clock`, and a seedable `RandomNumberGenerator`.
4. **Choreography:** the frame sequences now written inline (`[0, 1, 2, 3, 4]`, `[3, 2, 1, 0]`…)
   move into a named table, so tests can check every index against the manifest.
- **Acceptance:** app unchanged to the eye; `MittyCore` builds without importing AppKit.

### P1.5 First tests (M)
The test suite is described in §6. In this task: Player, manifest, surface builder, physics.
- **Acceptance:** `swift test` passes in under 10 s, with no window server needed (also passes over SSH).
- **Status (2026-12-07): done.** 71 tests in 12 suites; `swift test` takes 2.6 s (tests 1 s). Verified
  without a window server by running the test bundle in a sandbox that denies the window server's
  Mach services (SSH isn't enabled on this Mac); a GUI control program sees 0 screens there.
  PhysicsTests found that jumps missed their targets by up to 25 pt (the integration step and
  landing detection depended on the tick rate); flight now follows the exact parabola and lands
  where the arc meets the surface. Left for P1.6: NaN `dt`, and a missing frame file as an error.

### P1.6 Crash safety and self-repair (M)
- Remove the force-unwraps (`anims["idle"]!`, `Environment` assumptions). A missing or broken
  manifest shows a clear alert naming the bad file.
- Validate the manifest at launch: frame files exist, sizes match, anchors inside the canvas,
  every choreography index valid.
- Guard physics against NaN/∞ and huge `dt` (sleep/wake can produce a multi-second jump).
- **Watchdog:** if Mitty is off every screen, below the floor, or stuck in a non-sleep state for
  over 2 minutes, log it and re-summon him gently. This covers display unplugging too.
- Use `os.Logger` (subsystem `com.izhak.mitty`) for state changes and recoveries.
- Optional: relaunch after a crash via an `SMAppService.agent` LaunchAgent with `KeepAlive`.
  *Open question Q6.*
- **Acceptance:** fuzz test (§6) runs 24 simulated hours with random input and no traps;
  unplugging a display doesn't lose him.
- **Status (2026-12-07): done.** The loader is strict (`SpriteLibrary.LoadError` names the file
  and field; the app shows it and quits); `Moves.problems(in:)` checks every move and
  by-name animation at launch (reported, not fatal); `tick` ignores NaN/≤0 steps and caps them at
  1 s; `Cat+Watchdog` summons him if his position isn't a number or he's off every display or
  below the floor for 2 s, and settles him if one state lasts 2 min without a new plan; `Log`
  (`os.Logger`, subsystem `com.izhak.mitty`). Fuzz: 24 h + 2 × 6 h simulated, no rescues needed,
  never off screen for more than 0.05 s. KeepAlive relaunch (Q6) skipped: nothing crashes yet.

### P1.7 Code signing (S)
- Today: ad-hoc (`codesign -s -`). Every build gets a new identity, so Login Items and any
  permission prompts can treat each build as a new app.
- Recommended for personal use: a self-signed "Mitty Local Signing" certificate in your
  keychain (free, stable identity). `build.sh` uses it if present and falls back to ad-hoc.
- To share Mitty with other people: a Developer ID certificate ($99/yr) plus notarization
  (`notarytool`). *Open question Q3.*
- **Acceptance:** `codesign -dv` shows the stable identity, and the login item survives a rebuild and reinstall.
- **Status (2026-12-07): done for personal use.** `tools/signing_cert.sh` makes the self-signed
  "Mitty Local Signing" identity in the login keychain (`--status`, `--remove`); `build.sh` signs
  with it (or `$MITTY_SIGN_IDENTITY`), else ad hoc. The designated requirement is now
  `identifier "com.izhak.mitty" and certificate leaf = H"7334af15…"`, identical across builds.
  The login-item half of the acceptance needs an `--install` and a check after the next one.
  Developer ID and notarization (Q3) are left until you want to share Mitty.

### P1.8 Launch at login, done properly (S)
- Keep `SMAppService.mainApp`, but handle `.requiresApproval` by offering to open System Settings
  (`SMAppService.openSystemSettingsLoginItems()`), and show the status in the menu.
- Only register from `/Applications`. Warn if run from `build/` (dev builds move around).
- **Depends on:** P1.7.
- **Acceptance:** after a reboot, Mitty starts once (no duplicates) and remembers his size and settings.
- **Status (2026-12-07): code done; the reboot check is yours.** `LoginItem` (core, tested)
  decides the menu item: on/off; "Approve in Settings…" when macOS wants approval (opens Login
  Items); from a copy outside /Applications or ~/Applications it explains `--install` instead of
  registering. Switching off works from any copy. A second Mitty (login launch while one runs,
  or another copy) logs it and quits. Size, follow-cursor and click-through were already saved.

**Phase 1 total:** about 5–7 working days. Every later phase depends on P1.2–P1.5.

---

## Phase 2: Animation

Goal: Mitty looks like the same cat in every pose, moves without pops or skating, and gains the
next five animations.

### P2.1 Extraction pipeline in one command (S)
- `tools/extract_all.sh`: runs `extract.py`, then the expansion sheets, then
  `check_registration.py`, then restores pixel-identical frames from git (so Pillow's byte
  changes don't flood the diff).
- **Acceptance:** running it twice on a clean tree leaves no changes.
- **Status (2026-12-07): done.** `tools/extract_all.sh` plus `tools/keep_unchanged.py`; two runs
  on a clean tree: no changes (36 byte-only rewrites restored each time).

### P2.2 Manifest metadata instead of hard-coded rules (S)
- Add `facesRight`, `pose` (standing / sideSitting / frontSitting / lying), `kind`
  (gait / loop / oneShot) and the existing `stride` to the manifest.
- The app stops hard-coding `name != "sleep"` and the `sideSitting` switch in `play()`.
- **Files:** extractors, `Manifest.swift`, `Cat.swift`
- **Acceptance:** same behaviour; a test checks every animation has the metadata.
- **Status (2026-12-07): done.** `tools/manifest_meta.py` (one table, applied by both extractors)
  adds `facesRight`, `pose` (+ `framePoses` for `sit`), `kind` and `blendsOut`; the loader
  validates them (a gait without `stride` is an error). The core no longer checks names for
  facing, side-sitting, blending or gait timing. A test checks every move gives the same
  side-sitting result as the old name rule.

### P2.3 Generic, spec-driven sheet extractor (M)
- `tools/extract_sheet.py SHEET.png SPEC.json FRAMES_DIR` replaces `extract_expansion.py`. The
  JSON spec lists the grid (columns, rows), and per row: name, pose, facing, loop, whether to
  body-register, and which row sets the scale.
- It replaces only its own keys in the manifest (no more "remove the keys first").
- `tools/sheets/expansion1.json` reproduces today's expansion frames **pixel-identically**
  (regression check), then `extract_expansion.py` is deleted.
- **Acceptance:** the expansion 1 frames are pixel-identical, and the spec format is documented in §7.
- **Status (2026-12-07): done.** `tools/extract_sheet.py` extracts the belly roll and carry
  sheets (any layout, segmentation by transparency) and expansion 1 (`tools/sheets/expansion1.json`,
  a `grid` spec that keeps the old method, so all 12 frames are pixel-identical).
  `extract_expansion.py` is deleted. The spec format is in §7.2.

### P2.4 Proportion audit and guard rails (M)
- `tools/contact_sheet.py`: renders every animation at in-game scale on one ground line, with
  horizontal guides at the reference ear-tip, eye and chest heights from `idle_1`. One PNG to
  eyeball "same cat?".
- Automated head-size checks:
  - **Front views** (idle, sit_5, grumpy, happy): the distance between his eye centroids
    (eyes are already detected by `frame_metrics.eye_x`) must be within ±8 % of `idle_1`'s.
  - **All seated frames:** opaque height within ±3 px of 85.
  - **Every frame:** pin the paw padding rule.
- Fix whatever the audit finds (a `SCALE` tweak or a per-row scale in the spec).
- **Acceptance:** contact sheet reviewed by you; asset tests pass.
- **Status (2026-12-07):** `tools/contact_sheet.py` (per animation, with walk/sit for scale) and
  `frame_metrics.head_size` with a mean-head-size check in `extract_sheet.py` exist. Eye spacing
  turned out to vary too much with head angle (19 px front, 9 px at ¾), so ear-to-eye height is
  used instead.
- **Status (2026-12-07): done, pending your review of `previews/audit.png`.** `tools/audit.py`
  (also run by `extract_all.sh`) draws every animation on one ground line with idle_1's ear,
  eye and chest guides, and checks head size (on frames where his head is level) and paw
  padding. Findings: (1) the original sheet's frames sat 1–3 px above the ground line (boxes
  from dilated masks): every animation is now settled so its lowest paw has exactly 4 px under
  it (`frame_metrics.settle_on_ground`, pure shifts). (2) Expansion 1's head is ~20 % small
  with a leaner body; no scale fixes both, so it's a known exception until P2.5 redraws it.
  (3) Run, jump, play and stretch can't be measured (head never level); they look right on the
  picture. Seated-height test: front-sitting rest frames (idle, sit 5) are 85 ± 3 px; action
  frames vary with the pose (yawn 92, groom 79), so they aren't held to it. Poses are now
  honest per frame (belly roll lying, carry `held`).

### P2.5 Re-draw Expansion 1 to match the original (art + S)
- You regenerate roll / groom / yawn / tailflick per the art guide (§7): rounder body, longer
  fur, fluffy chest ruff and his **huge bushy tail**. Same 4×4 layout as `expansion1.png`, saved
  as `tools/expansion1b.png`.
- Extract with the P2.3 spec, then compare on the contact sheet.
- **Depends on:** P2.3, P2.4, and your art. *Open question Q2.*
- **Acceptance:** you can't tell from the contact sheet which frames came from which sheet.

### P2.6 Smoother transitions (M–L, 4 commits)
1. **Distance-driven gait playback:** advance gait frames by distance travelled
   (one frame per `stride × sc`) instead of by time. This lets him speed up and slow down
   smoothly (0.2–0.3 s ease in/out) with zero skating at every speed, including chase and
   ramps. Generalises today's `playGait`.
2. **Turning around:** today he flips instantly mid-walk. Instead: decelerate, a short pause,
   then flip on the sit ¾ frame (`sit_4`), or use dedicated turn frames if you draw them
   (optional art, §7).
3. **Transition table in the core:** pose → pose, either via frames (e.g. `sit [4,3]`) or via
   crossfade (only lying↔sitting and the belly roll, as CLAUDE.md says). Every pose change goes
   through it; a test fails if code switches pose any other way.
4. **Landing and take-off:** crouch time scales with jump height; a heavier landing squash
   (`jump_5` held longer) after long falls.
- **Acceptance:** recorded transition sequences in tests contain no disallowed pairs;
  `preview_walk.py` shows the ease-in with no skating.
- **Status (2026-12-07): done, pending your look in the app.** (1) `Cat+Gait`: `stepGait` advances
  walk/run frames once per `stride × sc` travelled; speed eases in over `gaitEase` (0.25 s) and
  brakes to a stop at the target; a hard throw lands him running (`nextGaitSpeed`).
  `preview_walk.py --ease` shows it. (2) Turning: brakes, `Moves.turnLook` (sit 0 → 1), flips on
  sit index 1 (standing, head turned to you, which reads better than the seated ¾ frame mid-walk),
  `Moves.turnAway` (1 → 0), sets off; in chases too. (3) `PoseTransitions`: `pose` has a private
  setter, `setPose(_:via:)` checks `.frames` (frame shown has the new pose), `.fade` (lying ↔
  sitting only), `.airborne` and `.appear` (summoned); the 24 h fuzz expects zero violations. It
  caught standing up straight from lying; that now blends to sitting first. (4) `crouchTime` (0.1
  → 0.25 s with height) and `landingTimes` (squash frame up to 0.28 s after long falls).

### P2.7–P2.11 New animations: one task and one commit each (S–M each)
Art specs are in §7.3. Behaviour triggers are minimal here; Phase 3 decides how often.

| Task | Animation | Integration |
|---|---|---|
| P2.7 | **Pounce**: crouch, bottom wiggle, leap | Replaces the current pounce in `tryPounce`: crouch, 2–5 random wiggles, coil, physics leap using the leap frames, pin landing, look at his paws. Also used when he stalks the cursor along the Dock. |
| P2.8 | **Paw swipe** | When the cursor hovers within reach above or in front of his head (side-sitting or chase-watching). If the cursor is inside the paw's box at the extended frame: "caught!" particle. |
| P2.9 | **Grumpy stare** | Front-sitting, ears back, tail lashing; replaces the instant run-away after over-clicking. More clicks during the stare: 💢 and he leaves. |
| P2.10 | **Happy reaction** | Front-sitting, eyes closed, leaning into the petting; plays while you pet him, with hearts and "prrr". |
| P2.11 | **Sprawl sleep**: on his side, white paws stretched out | An alternative to the curled `sleep` for warm, relaxed naps; transitions from lying via crossfade, or from the belly roll. |

- **Depends on:** P2.3 (extractor), your art sheet (`expansion2.png`).
- **Acceptance per animation:** the check scripts pass, the contact sheet matches, the trigger
  works in the app, and a test covers its choreography indices.

**Phase 2 total:** about 6–9 working days, plus art.

---

## Phase 3: Personality

Goal: Mitty behaves like a real cat with his own agenda: needs and moods drive what he does, not a dice roll.

### P3.1 Needs and mood model (M)
- `Needs` in the core, each 0…1, persisted across launches with the elapsed time applied on
  launch (come back in the morning and he's hungry and full of beans):

| Need | Rises | Falls |
|---|---|---|
| **energy** (inverse of sleepiness) | sleeping (faster in deep sleep) | activity: running ≫ walking > sitting; the circadian curve shapes the rates |
| **hunger** | ~every 4–6 h | feeding, treats (Phase 4); until then it only adds mild "mew?" begging |
| **affection** (need for attention) | time without interaction | petting, happy clicks; drops slightly when over-clicked |
| **boredom** (play drive) | sitting idle, being ignored | playing, chasing, pouncing |

- **Mood** is derived, not stored: content, playful, sleepy, needy, grumpy (grumpy is a short
  decaying "grudge" after being over-clicked or belly-trapped).
- **Files:** `Mind/Needs.swift`, `Cat.swift`, persistence in the app.

### P3.2 Debug overlay and time warp (S–M)
- Option-click the paw icon to show needs, mood, current state and the last 10 decisions with
  their scores, plus a "time ×60" switch. Essential for tuning a cat that's meant to feel natural.

### P3.3 Circadian rhythm (S)
- A smooth curve from local time (handles DST via `Calendar`):
  - **06–10:** playful peak (boredom rises faster, zoomies more likely)
  - **10–16:** naps
  - **17–20:** second active window, as real cats are crepuscular
  - **22–06:** sleepy (energy drains fast, long naps on the Dock)
- Quiet hours (P4.3) override it.
- Uses `CGEventSource.secondsSinceLastEventType`. This needs no permission: when you're away
  he naps, and when you come back he wakes and stretches.

### P3.4 Utility-based decision making (L)
- Replace `decide()`'s fixed weights with scores: each behaviour scores itself from needs, mood,
  time, place (Dock, window top, near cursor) and recency.
- Choose with a softmax (temperature = how unpredictable he is), plus per-behaviour cooldowns
  and a short memory so he doesn't do the same thing three times running.
- Behaviours become small types (`Behaviour` protocol: `score(context)`, `start()`), one file each.

### P3.5 Grumpy stare on over-clicking (S)
- 4+ clicks in 2.5 s: grumpy stare (P2.9 art) and the grudge mood for ~30–60 s. During the
  grudge, petting gets a tail flick and he turns away; after it he forgives.
- **Depends on:** P2.9 art. Without it, fall back to the current 💢 run-away.

### P3.6 Petting and affection (S)
- Sustained petting: happy reaction (P2.10) and purr particles. Affection is satisfied; long
  sessions may still end in the belly roll (and the trap).

### P3.7 Asking for attention, gently escalating (S–M)
- When affection-need is high and you're active, he escalates over several minutes:
  1. sits near the cursor's screen area, "mew?"
  2. walks over to below the cursor, tail flicking
  3. swipes at the cursor (P2.8)
  4. gives up and grooms, sulkily
- Limits: at most once per ~45 min, never in quiet hours, never over full-screen apps, and only
  while you're at the computer.

### P3.8 Preferring the active window (M)
- `WindowInfo` gains the owner PID. The active window is the frontmost layer-0 window of
  `NSWorkspace.frontmostApplication`, updated on `didActivateApplicationNotification`.
- Perch choice strongly prefers the active window's top edge. After you switch apps, with a
  delay of 5–60 s and a probability set by his energy, he trots and jumps over, like a cat
  following you around. He doesn't always come, because he's a cat.
- Edge cases: maximised windows (no room under the menu bar), windows too narrow, Stage Manager strips.

### P3.9 "A day in the life" simulation tests (M)
- 24 simulated hours with scripted input (you working, away for lunch, petting sessions,
  over-clicking), in under 2 seconds.
- Assertions:
  - asleep ≥ 60 % of 23:00–06:00
  - more play in 06–10 than in 12–16
  - attention requests within the limits
  - no stuck states, never off-screen
- Seeded RNG, so failures reproduce.

**Phase 3 total:** about 7–10 working days.

---

## Phase 4: Polish

### P4.1 Settings model (S)
- One `Settings` Codable struct (core) stored in UserDefaults, with migration from today's keys
  (`scale`, `clickThrough`, `followCursor`). The menu toggles read and write it.

### P4.2 Settings window, SwiftUI (M–L)
- Opened from the paw menu. For an accessory app this means `NSApp.activate()` plus a regular
  `NSWindow` hosting SwiftUI. Tabs:
  - **Mitty:** size (continuous slider 0.5–1.5, live preview), speed (0.7–1.3×), mood readout, "reset his needs"
  - **Behaviour:** toggles for chasing, perching, following the active window, asking for
    attention (with a frequency slider), belly trap, sounds-as-text particles
  - **Interaction:** click-through, petting sensitivity, show over full-screen apps
  - **Schedule:** quiet hours (from/to, and whether he sleeps or hides), launch at login
  - **Displays:** which screens he may visit (Phase 4.5)

### P4.3 Quiet hours (S)
- During quiet hours: he goes to sleep on the Dock (or hides, if chosen), with no attention
  requests, no chases and no particles. You can still wake him by clicking.

### P4.4 Performance and battery (L, 5 commits; I recommend pulling steps 1–3 forward, see §9)
1. **Measure:** `tools/measure_cpu.sh` samples `ps`/`top` for 60 s per scenario (asleep, idle,
   walking, chasing) and prints average CPU; `os_signpost` around tick and draw.
   Baseline: 7–20 % idle.
2. **Renderer:** replace `draw(_:)` with layers: a sprite `CALayer` whose `contents` is a
   pre-made `CGImage`, flipped with a transform, and particles as reused layers. Only set
   `contents` when the frame actually changes (every 60–250 ms, not every tick). Moving the
   panel is cheap; repainting it was not.
3. **Adaptive tick:** use `NSView.displayLink` (macOS 14) with `preferredFrameRateRange`:
   - 60 Hz in the air, while dragged or chasing; 30 Hz walking
   - otherwise wake only at the next frame change or deadline (event-driven idle)
   - ~1 Hz asleep, for the "z" particles

   A global `mouseMoved` monitor (no permission needed) wakes him when the cursor comes near,
   for petting and chasing.
4. **Pause and throttle:**
   - pause on `screensDidSleep`, `sessionDidResignActive` and when the panel is fully occluded
   - cap at 30 Hz and drop optional behaviours in Low Power Mode
     (`NSProcessInfoPowerStateDidChange`) and, optionally, on battery
5. **Window list:** refresh on app activation and window events plus every 1 s while active,
   every 5 s while asleep (today: every 0.4 s always).
- **Status (2026-12-07): steps 1–3 done.** CPU (`tools/measure_cpu.sh -s 30`, this Mac, on
  power), before → after: idle 4.4 → 0.2 %, walking 10.8 → 1.5 %, running 10.7 → 2.7 %, asleep
  17.9 → 0.2 %. (The walk/run baselines may include some sitting: scenarios started late then.)
  Finding: moving the panel window was the biggest cost, not drawing, so the panel now has
  600 pt of slack each side and moves only every 6–16 s. Particles are CA animations. Pacing:
  60 / 30 Hz display link or a timer for the next frame (≤ 0.5 s); a paced simulated hour
  averages 8 ticks/s.
- **Status (2026-12-07): steps 4–5 done.** Paused while the displays sleep, in another user's
  session, or while the panel isn't visible; Low Power Mode: 30 Hz cap, fewer runs/chases/games,
  more naps (battery-only throttling skipped: Low Power Mode covers it). Window list: 1 s, 5 s
  asleep, before each decision, 0.1 s while a button is held and he's on a window. CPU now:
  idle 0.1 %, walking 1.4 %, running 1.5 %, asleep 0.2 %. Left: checking on battery and
  Activity Monitor's Energy Impact; pausing isn't covered by automated tests (AppKit side).
- **Acceptance:**
  - < 1 % CPU asleep, < 3 % walking, < 6 % chasing, on battery
  - Activity Monitor's Energy Impact "Low"
  - no visible change in smoothness

### P4.5 Multiple monitors (L)
- `World` covers all screens: a floor per screen (the Dock is only on one screen; other screens'
  floors are their `visibleFrame.minY`), and window surfaces from every screen.
- At a shared screen edge: if the floors are level (±10 px) he walks across. If the floors
  differ, he jumps up or down across the seam. If the screens don't touch, the edge is a wall.
- He drifts towards the screen with the active window or the cursor (P3.8), at cat pace.
- Display unplugged: re-home him on the main screen (dropping in from above). Different scale
  factors: re-pick images on `backingScaleFactor` change.
- Tests with synthetic screen layouts (side by side, stacked, offset, different heights).
- *Open question Q8.*

### P4.6 Feeding, treats, affection (M–L)
- **Feed Mitty:** a bowl appears on the Dock near him; he runs over and eats (eat animation,
  §7.3 Expansion 3), hunger resets, then he grooms.
- **Give a treat:** a treat drops from the cursor with physics, onto the Dock or a window; he
  hunts it (stalk and pounce), eats it, and gets a small affection boost.
- **Affection:** shown as hearts in the menu (0–5); slowly reflects how you've treated him over days.
- **Depends on:** P3.1 (hunger), Expansion 3 art.

### P4.7 Final polish (S)
- README rewrite, an About panel, tidied menu (sub-menus: Mitty ▸ Call / Nap / Play / Feed),
  icon check at all sizes.

**Phase 4 total:** about 9–12 working days, plus Expansion 3 art.

---

## 5. Order and dependencies at a glance

```
P1.1 → P1.2 → P1.3 → P1.4 → P1.5 → P1.6   P1.7 → P1.8
                              │
     ┌────────────────────────┼─────────────────────────────┐
     ▼                        ▼                             ▼
P2.1 → P2.2 → P2.3 → P2.4 → P2.5 (art)            P4.4 steps 1–3 (perf; recommended early)
            │        └→ P2.6 (transitions)
            └→ P2.7…P2.11 (each needs expansion2 art)
                              │
P3.1 → P3.2 → P3.3 → P3.4 → P3.5 (needs P2.9) P3.6 (needs P2.10) P3.7 (uses P2.8) P3.8 → P3.9
                              │
P4.1 → P4.2 → P4.3     P4.4 (rest)     P4.5     P4.6 (needs P3.1 + expansion3 art)   P4.7
```

Art can be made in parallel with Phase 1. The new animations only need P2.3 and the sheet.

---

## 6. Automated tests (`swift test`, no screen needed)

**Setup:** Swift Testing (`import Testing`; XCTest isn't in the Command Line Tools), package
platform macOS 14, target `MittyCoreTests`, which depends only on `MittyCore`. Images are
decoded with ImageIO, which works without a window server. Assets load from the repo's
`Resources/frames` (tests find it via `#filePath`).

**Run:** `swift test`. Later also `./build.sh --test`, and an optional git pre-commit hook
running `swift test` and `check_registration.py`.

| Suite | Tests |
|---|---|
| **PlayerTests** | looping wraps; non-loop finishes and stays on the last frame; `dt` larger than several frames advances correctly; durations padded from the last value; invalid indices dropped; empty sequence → frame 0; distance-driven gait mode (P2.6) advances once per stride |
| **ManifestTests** | decode the real manifest; anchor defaults to w/2; missing frame file → error naming it; every animation has metadata (P2.2) |
| **AssetTests** (real PNGs) | all frames of an animation share a canvas; paw padding rule; seated height 85 ± 3 px; eye spacing of front views within ±8 % of idle; body registration (Swift port of `check_registration.py`) for gaits ≤ 2 px |
| **ChoreographyTests** | every named sequence's indices exist in its animation; every pose change in the transition table uses allowed frames or an allowed crossfade |
| **SurfaceBuilderTests** | single window gives a top edge; window in front cuts the edge into two segments; fully covered edge disappears; narrow segments (< 70 px) dropped; windows too high (under the menu bar) or too low (near the Dock) excluded; own windows and low-alpha windows ignored; CG → Cocoa coordinate flip with multiple screens |
| **WorldTests** | `support()` picks the highest surface at or below him, within tolerance; floor fallback; `landing()` picks the first surface crossed while falling, not one above him; multi-screen floors and seams (P4.5) |
| **PhysicsTests** | `jump(toX:y:apex:)` lands within 2 px of the target for a grid of distances and heights at 1/60 s and 1/30 s ticks; falling from any height lands on the floor; throw velocity capped; walls bounce; window moved under him → he rides along; window closed → he falls and lands; NaN/huge `dt` safe |
| **CatStateTests** (seeded) | click while asleep → startled wake; 4 quick clicks → grumpy; belly trap; drag and release → air → land → settle; chase starts and ends; sit/stand transitions use the right frames |
| **SimulationTests** | 24 simulated hours fuzz (random input): never stuck, never off-screen, never NaN; "day in the life" assertions (P3.9); needs stay in 0…1 |

---

## 7. Sprite-sheet spec and art guide

### 7.1 Who Mitty is (the character sheet)
Everything here comes from `tools/sheet.png`, which is **the** reference: when in doubt, match it.
- **Coat:** long-haired brown tabby. Warm mid-brown base with dark brown/black mackerel stripes,
  on legs and tail too. Fur reads as fluffy: soft ragged silhouette edges, never smooth outlines.
- **Chest:** big cream-white fluffy ruff (a bib) from chin to chest, visibly wider than the neck.
- **Socks:** white paws on all four feet: front paws white to just above the toes, hind feet
  white toes. White paw pads stay visible when he walks. Pink toe beans show when paws face the
  viewer (belly roll, sprawl).
- **Face:** bright **yellow-green eyes** (measured about #BED272 highlight, darker olive edge),
  pink nose, white muzzle and whisker pads, pink inner ears with **ear tufts**.
- **Tail:** enormous and bushy, as long as his body and, at its widest, about as thick as his
  head. Banded with darker stripes and a dark tip. This is the most common thing new art gets
  wrong: if the tail looks like a normal cat's, redo it.
- **Build:** chubby and huggable. A round chest and belly; head about 40 % of seated height
  (ears included); short sturdy legs mostly hidden by fur.
- **Palette** (sampled from the sheet's swatch panel; use as a guide, not a strict limit):
  `#41343A` darkest stripe, `#755A50` / `#7B5E52` / `#7B6559` browns, `#ECC59E` / `#F1C9A2` tan,
  `#F4E2CC` cream ruff, `#EF8580` pink (nose, ears, beans).
- **Rendering:** pixel art with soft shading (not flat 4-colour), a 1 px darker outline in the
  fur colour (not black), no anti-aliased glow, no drop shadow (the app draws his shadow).
  Lighting from the top left.

### 7.2 Sheet format (what `extract_sheet.py` ingests)
- **Transparent PNG** (RGBA, real alpha, not a checkerboard), with nothing but the cat in each
  cell: no labels, numbers, sparkles or "z"s (the app adds particles). Props that belong to
  the animation (yarn, bowl) are fine if they touch the cat's cell.
- **Grid:** 4 columns × N rows of **square cells of 320 × 320 px** (sheet 1280 × 320·N).
  One animation per row; an animation longer than 4 frames continues on the next row.
- **Scale:** a plain seated Mitty (front or side) is **about 230 px tall** in its cell, ears to
  paws. The extractor scales it to 85 px in game (factor ≈ 0.37), the same as Expansion 1. Draw
  every row at that same cat size; never enlarge to fill the cell.
- **Ground line:** paws on the ground touch a common line about 24 px above the bottom of the
  cell, in every frame of every row. Airborne frames: draw him at his height relative to that
  same ground line (the app adds jump height via physics, so keep airborne frames low:
  lowest pixel within ~20 px of the ground line).
- **Body stays put:** keep his body (chest and shoulders) in the same place in every cell of a
  row. The cell is a treadmill, not a stage: don't move him forward across the cells. (The
  extractor re-registers anyway, but less drift means less correction.) Put his body centre
  at **x ≈ 60 % of the cell width** for side views and **50 %** for front views.
- **Facing:** side views face **right**. The app mirrors him for walking left.
- **Consistency within a row:** same size, same colours, same stripe layout, same tail length.
  Generate a row as one image if your tool allows it, rather than frame by frame.
- **The spec** (`tools/sheets/NAME.json`, next to `NAME.png`; see `bellyroll.json`, `carry.json`):
  `source` (the PNG), `frames` (how many sprites; they're found in reading order), `scale`
  (one per sheet, by head size; `scale_note` says why), `head_check_frames` (upright frames
  whose mean head size must be within 8 % of 24.2 px), and `animations`: per name, `frames`
  [first, last], `horizontal` (`{"mode": "body"}` to register on his body, or
  `{"mode": "grid", "columns": N}`), `ground` (frames on the ground line, or `"all"`) and `hang`
  (frames held in the air), `anchor` (`frame`, `match` animation, optional `match_frame`),
  optional `end_anchor` (same plus `ease_from`), and `grab` (`below_head`) for carried frames.
  Grid specs (`expansion1.json`) instead give `grid` {columns, rows} and `rows` [{name, row,
  anchor_offset, scale_row}].

### 7.3 Frames needed

**Expansion 2** (`tools/expansion2.png`, 4 × 6 cells, 1280 × 1920 px)

| Row | Animation | Frames (left to right) | Base pose / notes |
|---|---|---|---|
| 1 | `pounce` 1–4 | 1 alert stand, ears forward · 2 lowering, front end down · 3 full crouch, belly almost touching, eyes wide · 4 crouch, **hips raised and shifted back** (wiggle A) | Side view, facing right. Hind paws planted throughout. Tail low and straight, tip curled up. |
| 2 | `pounce` 5–8 | 5 crouch, hips shifted **forward** (wiggle B) · 6 launch: hind legs extending, front paws lifting · 7 airborne: fully stretched, front paws reaching ahead, white paws spread · 8 landing pin: front paws together on the ground, head down looking at them, rear still up | Frames 4↔5 loop for the wiggle. Frame 7 per the airborne rule. |
| 3 | `swipe` 1–4 | 1 side-sit looking up · 2 paw lifting to chest height · 3 paw extended high and forward, toes spread (claws as 2–3 tiny light pixels) · 4 paw swiping down, slight body twist | Same side-sitting base as `tailflick` frame 1: the same tail position, so it blends in. |
| 4 | `grumpy` 1–4 | 1 front sit, ears turning sideways · 2 ears flat back (airplane ears), eyes narrowed to slits, mouth flat · 3 same face, tail lashed out to his left · 4 same face, tail lashed to his right | Must match `idle_1`'s silhouette exactly apart from ears, eyes and tail. Front view, centred. |
| 5 | `happy` 1–4 | 1 front sit, eyes half closed · 2 eyes closed in contented arcs (^ ^), tiny smile · 3 head tilted to his left, leaning into a hand · 4 chin raised, eyes closed, chest puffed (purring) | Same base as `idle_1`. No hearts drawn (the app adds them). |
| 6 | `sprawl` 1–4 | 1 lying on his side, belly towards the viewer, **white front paws stretched out ahead**, hind legs stretched back, tail extended · 2 breathing out (chest slightly lower) · 3 one front paw twitches (toes curl) · 4 breathing out again | Facing right (unlike the curled `sleep`). Eyes closed. Pink beans visible on the outstretched paws. |

**Expansion 1b** (`tools/expansion1b.png`, a redraw at the original style, same 4 × 4 layout as
`expansion1.png`): `roll`, `groom`, `yawn`, `tailflick`, frame for frame as now, but with the
fluffier body, ruff and **big bushy tail**.

**Expansion 3** (for Phase 4, `tools/expansion3.png`, 4 × 3):

| Row | Animation | Frames |
|---|---|---|
| 1 | `eat` | head down into a bowl (bowl on the ground in front of him) · chewing A · chewing B · head up licking lips |
| 2 | `props` | bowl empty · bowl full · treat (small fish biscuit) · *(spare)* |
| 3 | `turn` *(optional)* | standing side, facing right · ¾ front · front · ¾ facing left |

### 7.4 Delivery checklist (for each sheet)
1. Transparent background, correct grid and size, nothing outside the cat.
2. Put a plain seated reference cat next to `idle_1` at the same scale: same head size?
3. White socks, green eyes, chest ruff, ear tufts, bushy banded tail: all present?
4. Run `tools/extract_all.sh`, then look at `tools/contact_sheet.py`'s output and the check scripts.

### 7.5 Prompt template for image generators
> Pixel-art sprite sheet, transparent background, 4 columns × N rows of equal square cells.
> Character: "Mitty", a chubby long-haired brown mackerel tabby cat with a fluffy cream-white
> chest ruff, white socks on all four paws, bright yellow-green eyes, pink nose, ear tufts, and
> an enormous bushy striped tail as long as his body. Soft-shaded pixel art matching the
> attached reference sheet exactly in scale, palette and style. Side views face right. Same
> size and position in every cell; paws on the same ground line. No text, labels, numbers or
> effects. Row 1: … (paste the row descriptions from §7.3)

Attach `tools/sheet.png` (or a crop of the walk and sit rows) as the style reference every time.

---

## 8. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| **Generated art doesn't match** (size, fur, tail, stripes drift between frames) | Mitty visibly changes between poses, the core complaint today | Strict sheet spec, a reference cat beside `idle_1`, automated size/eye checks, contact sheet review; generate whole rows at once |
| Generated frames aren't real motion cycles (seen in walk/run: hovering paws) | Skating, popping | Body registration + stride consensus (done); distance-driven playback; you review the preview GIFs |
| Refactor (P1.2–P1.4) introduces regressions before tests exist | Subtle behaviour changes | Mechanical moves first, then tests, then logic changes; each step committed separately and run |
| Command Line Tools only: Swift Testing needs macOS 14+, XCTest unavailable | Test setup fails | Verified working with a probe package; raise the minimum to 14 (Q1) |
| `CGWindowListCopyWindowInfo` limits: Stage Manager, full-screen Spaces, windows with odd shapes | Perching on invisible or odd edges | Size and alpha filters (exist); tests with captured real window lists; setting to disable perching |
| Battery: an always-on 60 Hz app | Your MacBook drains faster (measured 7–20 % CPU) | P4.4, with numeric targets; pull the first steps forward |
| Ad-hoc signing changes identity on every build | Login item breaks or duplicates | Stable local signing identity (P1.7) |
| Multi-monitor geometry edge cases | Lost or stuck cat | Watchdog (P1.6), synthetic layout tests (P4.5) |
| Personality tuning is subjective | "Feels random" or "annoying" | Debug overlay, time warp, settings sliders, attention limits; iterate with you |
| macOS 27 API changes (window list, login items) | Breakage after OS updates | Isolated in the app layer (`WindowSource`, `LoginItem`), logged |

## 9. Recommendation

Start with **Phase 1 (P1.1–P1.5)**, and pull **P4.4 steps 1–3 (measure, layer renderer,
adaptive tick)** in right after P1.5. Mitty costs 7–20 % CPU on battery today, and every later
feature adds to that. Meanwhile you can generate the Expansion 2 and 1b art in parallel, so the
animation work isn't blocked when Phase 1 is done.

## 10. Open questions for you

1. **Minimum macOS 14?** Needed for `swift test` with the Command Line Tools (and gives modern
   APIs). Your Mac runs 27.2, so it only matters if Mitty should run on older Macs.
2. **Art:** will you generate Expansion 2 (and the Expansion 1 redraw) yourself? With which tool?
   Should I adjust the spec for its limits (e.g. if it can't do 1280 × 1920 or true transparency)?
3. **Signing:** personal use only (free local certificate) or will you share Mitty with others
   (Developer ID, $99/yr, plus notarization)?
4. **Intel Macs:** build a universal binary, or Apple silicon only?
5. **Walk speed:** the fix raised it from 52 to 90 px/s so his legs match. Happy with the pace,
   or should he stroll slower (slower leg motion)?
6. **Crash relaunch:** should macOS restart Mitty automatically if he ever crashes?
7. **Quiet hours:** default times, and should he sleep or disappear?
8. **Displays:** do you use external monitors? Which arrangement, and is your Dock always on
   the built-in screen?
9. **Attention seeking:** how pushy is acceptable? (Proposed: at most every 45 min, only while you're active, never in full-screen apps.)
10. **Hunger:** should hunger build up when you don't feed him (begging more over time), or stay a gentle optional game?
