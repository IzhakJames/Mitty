# Changelog

## Smoother movement (P2.6, 2026-12-07)
- Mitty speeds up over a quarter second when he sets off and slows to a stop where he's
  going, and his paws never skate: walk and run frames step once per stride travelled.
- He no longer flips round mid-stride: he stops, looks over his shoulder at you, and turns.
- A bigger jump takes a longer crouch first, and after a long fall he lands with a heavier
  squash.
- Thrown hard, he lands already running at the speed you threw him.
- Every pose change is now checked against a table of allowed transitions. That caught him
  standing up straight from lying down; he now blends to sitting first.

## Animation pipeline (P2.1–P2.3, 2026-12-07)
- `tools/extract_all.sh` re-extracts every frame from the source sheets in one command, checks
  them, and keeps unchanged frames as they were (running it twice changes nothing).
- Expansion 1 is now cut by the same spec-driven extractor as the belly roll and carry, with
  identical pixels; the old one-off script is gone.
- The manifest now says which way each animation faces, his pose, how it plays and whether it
  blends out, instead of the app knowing that by animation name. No visible change.
- He no longer hovers: the original sheet's animations (walk, run, sit, idle, jump, play,
  sleep, and expansion 1) stood 1–2 px above the Dock; they now stand on it like the belly
  roll and carry, so he doesn't bob between animations either.
- `tools/audit.py` checks that he's the same size in every animation (`previews/audit.png`).
  It found expansion 1 (groom, yawn, tail flick) draws his head about 20 % smaller: that art
  needs redrawing (P2.5).

## Battery (P4.4 steps 4–5, 2026-12-07)
- Mitty stops completely while your displays are asleep, while you're switched to another user,
  and while he's hidden.
- In Low Power Mode he's calmer (fewer runs, chases and games, more naps) and updates at most
  30 times a second.
- He checks where your windows are once a second (every 5 s asleep) instead of every 0.4 s,
  and right before deciding what to do. While you drag the window he's sitting on, he checks
  10 times a second and rides along. A window moved by its app can leave him floating for up
  to a second.
- CPU now: sitting 0.1 %, walking 1.4 %, running 1.5 %, asleep 0.2 %.

## Performance (P4.4 steps 1–3, 2026-12-07)
- Mitty uses far less CPU (measured on this Mac): sitting 4.4 → 0.2 %, walking 10.8 → 1.5 %,
  running 10.7 → 2.7 %, asleep 17.9 → 0.2 %.
- He's drawn with Core Animation layers instead of being repainted every tick, and his window
  only moves every several seconds (he walks across it), since moving it was the biggest cost.
- He's updated only as often as needed: 60 times a second when flying, carried, running or
  chasing, 30 when walking or being petted, and otherwise only when his next frame is due.
  Moving the cursor near him wakes him straight away.
- Hearts and z's float on their own (Core Animation), without waking the app.
- The odds he starts chasing a fast cursor no longer depend on the tick rate.
- `tools/measure_cpu.sh` measures his CPU use while sitting, walking, running and asleep.

## Open at Login, done properly (P1.8, 2026-12-07)
- "Open at Login" only registers the installed copy (in Applications). From the build folder it
  explains how to install him instead, since that copy changes with every build.
- If macOS needs your OK, the item says "Approve in Settings…" and opens Login Items.
- Errors show a message instead of a beep.
- Only one Mitty runs at a time: a second copy quits straight away.

## Stable code signature (P1.7, 2026-12-07)
- Builds are signed with a local certificate, "Mitty Local Signing", so macOS sees every build
  as the same app; before, each build looked like a new app to Login Items and permissions.
  `tools/signing_cert.sh` creates it (once), `--status` shows it, `--remove` deletes it.
  Without it, `build.sh` still signs ad hoc as before.

## Crash safety (P1.6, 2026-12-07)
- A missing or broken sprite file now gets a clear message naming it (which file, which
  animation, what's wrong: missing, wrong size, bad field, anchor outside), instead of him
  quietly missing frames. Animations that don't match his moves are listed in an alert at launch,
  and he keeps running.
- Bad time steps (not a number, zero, negative) are ignored, and a long gap (the Mac waking)
  counts as at most one second.
- A watchdog brings him back if he's ever lost: off every display or below the Dock for 2 s, or a
  position that isn't a number, and he drops in by the cursor. If he's somehow stuck doing one
  thing for 2 minutes (not asleep, carried, or playing with you), he settles down again.
- Unplugging the display he's on brings him over to the one that's left.
- Logging: `/usr/bin/log stream --predicate 'subsystem == "com.izhak.mitty"' --level debug`.
- New tests: the loader's error cases, the watchdog, unplugging a display, and a fuzz run of
  24 simulated hours of random clicks, drags, throws, petting, windows, display changes and
  ragged time steps. 79 tests, about 11 s.

## Tests and physics (P1.5, 2026-12-07)
- Jumps now land where he aims (within 2 pt; they used to miss by up to 25 pt, more at lower
  frame rates): each step of flight follows the exact arc, and he lands where the arc meets the
  window top or the Dock instead of wherever the step ended.
- New physics tests (jumps at 60 and 30 Hz, falls from any height, throw cap, walls and menu bar,
  riding a moving window, dropping when it closes, a 30 s time step) and sprite loading tests
  (defaults, the grab point, missing frame files). 71 tests, 2.6 s, no window server needed.
- `./build.sh --test` retries the Swift Testing plugin hiccup up to twice instead of once.

## Belly roll and carrying (2026-12-07)

### New
- **Belly roll** (new art, 24 frames). From standing he lowers himself, lies on his side, rolls
  onto his back and looks at you, then stays belly up for 5-15 s, now and then blinking or
  shifting his paws. He rolls back over and sits up side-on.
  - He does it on his own now and then, more often after gentle clicks and petting (a new
    `affection` level that fades over about 10 minutes). Sustained petting while he sits can
    also tip him over.
  - Pet him while he's on his back: eyes squeezed shut, kneading the air, hearts, and he stays
    longer.
  - Click his belly and it's still the belly trap, now with the new roll-back frames. Interrupted
    while still lying down, he gets back up the way he came instead of snapping to another pose.
  - He doesn't roll over where he'd hang off the end of a window or the screen: he walks over
    to where there's room first, or skips it if the window is too short.
- **Picking him up** (new art, 20 frames). Press on him and drag (a plain click still does what
  it did). He looks up, reaches for your hand and is lifted off his paws, closes his eyes and
  hangs from the cursor, dozing and peeking at you.
  - No snapping: he starts from where you grabbed him and eases over to hang from his chest,
    keeping a little of where you grabbed him sideways. His head stays put as his paws leave
    the ground.
  - He swings like a pendulum when you move him (body and tail lag behind, then settle when
    you stop), and the tail-sway frames play while he's moving.
  - He turns to face the way you move him, around the spot you're holding.
  - Let go and he falls with your throw's momentum, facing the way he flies (and turning if he
    bounces off the screen edge). His legs reach down as he falls, and he only plays the landing
    when he touches a surface, then sits. After a hard throw (480+ pt/s sideways at touchdown)
    he scrambles up and scampers on the way he was flying instead, 150-500 pt depending on speed.
  - He can't be pushed down into the Dock while held. Chasing is paused while he's held.

### Changed
- The old 4-frame belly roll (`roll`, from Expansion 1) is gone; the new one replaces it.
- Leaving the belly roll or carry blends briefly into the sit frames, because the new sheets are
  drawn in a slightly different style. Falling off a window mid-roll blends too.
- The window reaches 16 pt below his paws, so a swinging tail is never cut off.

### Sprites and tools
- `tools/extract_sheet.py` with specs in `tools/sheets/`: finds the sprites by transparency, so
  labels, brackets, frame numbers, motion lines and "!" marks are dropped and no pixel from a
  neighbouring frame leaks in. Every frame came out as one piece with ears, whiskers, paws and
  tail intact.
- **Scale**, matched to his walk/sit head size:
  - Carry is 0.43, at a mean head size 2% under walk/sit/idle. That sheet draws him with a
    bigger head and a shorter body, so he sits 9% shorter.
  - Belly roll is 0.47, at a head size 7% small and a seated height 5% tall. The two measures
    disagree for this art, and 0.47 keeps both within 8%.
- **Placement:**
  - Grounded frames share one ground line.
  - Carried frames are aligned by the top of his head, so he hangs steadily from the cursor.
  - The belly roll starts exactly where walking/standing puts his body and eases into the
    sit-side pose over its last 10 frames (a 10.8 px correction spread across them).
  - Carry is body-registered to the sit-side pose (all frames within 0.1 px).
- Each frame is resampled once from the sheet (Lanczos, premultiplied alpha, sub-pixel exact).
  Nearest-neighbour would alias badly at these downscales, and the app already draws with
  high-quality interpolation.
- `tools/contact_sheet.py` and `tools/preview_sequences.py` for checking frames by eye.
- `tools/check_registration.py` now also checks that the new animations line up with the poses
  they hand over to.
- `tools/preview_walk.py` reads walk/run speeds from their new home in `Cat.swift`.

### Tests
- 17 new tests (61 in all):
  - Carrying:
    - the grab data;
    - he follows the cursor without jumping more than 6 pt in a tick;
    - he swings and settles;
    - he lands only on contact;
    - a throw keeps its momentum;
    - a hard throw runs on and a gentle one sits;
    - not through the Dock;
    - he faces the way he's carried and thrown;
    - picked up mid-roll.
  - Belly roll:
    - the full roll lasts 5-15 s;
    - he avoids window edges;
    - no roll on a short window;
    - petting gives the happy face;
    - the belly trap;
    - an early interrupt;
    - affection.
