# Mitty 🐾 — a desktop cat for macOS

## Install (about 1 minute)
1. Unzip the folder anywhere (e.g. your Downloads folder).
2. If you've never compiled anything on this Mac, install Apple's free developer tools once:
   `xcode-select --install`
3. In Terminal:
   ```
   cd ~/Downloads/Mitty
   ./build.sh --install
   ```
   This builds `Mitty.app`, copies it to /Applications and launches it. (Leave out `--install` to build and run without copying, or use `--no-launch` to only build.)

Mitty has no Dock icon and no window. You control him from the **paw icon in the menu bar**.

## What he does
- Walks, trots and sprints along the top of your Dock.
- Jumps up onto the top edges of your open windows. He rides along if you move the window and drops down if you close it.
- Curls up and naps on the Dock when he gets tired, with floating "z"s. After a nap he wakes up and stretches.
- Plays with his yarn ball, stretches, blinks and looks around.
- Chases your cursor when you whip it around near him. He runs after it, leaps at it when it's above him and pounces when it's at his level.

## Interacting with him
- **Click him:** he might hop with hearts, tilt his head, start playing or chase you. If he's asleep he wakes up startled.
- **Click him 4+ times quickly:** he gets annoyed 💢 and runs off.
- **Hover and wiggle the cursor over him:** petting, with hearts. A walking cat stops to enjoy it.
- **Drag him:** pick him up and drop or throw him. He lands on his feet.

## Menu bar options
Call Mitty Over Here · Nap Time · Play Chase · Always Follow My Cursor · Let Clicks Pass Through Him · Size (Small / Medium / Large) · Hide/Show · Open at Login · Quit

## Notes
- Mitty only catches clicks on his own pixels. The transparent area around him lets clicks through, and he never takes keyboard focus. To make him fully click-through, turn on "Let Clicks Pass Through Him".
- He stays visible on every Space and over full-screen apps.
- Window tops are read with the standard window list API, so he doesn't need Screen Recording permission.
- `Resources/frames` holds the animation frames cut from your sprite sheet. To re-extract them, set up the Python tools once (`python3 -m venv .venv && .venv/bin/pip install -r tools/requirements.txt`), then run `.venv/bin/python tools/extract.py tools/sheet.png Resources/frames` followed by `.venv/bin/python tools/extract_expansion.py tools/expansion1.png Resources/frames`.
