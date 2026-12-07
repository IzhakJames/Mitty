#!/bin/bash
# Re-extracts every animation frame from the source sheets, in order, then checks them:
#   1. tools/extract.py           the original sheet (rewrites manifest.json from scratch)
#   2. tools/extract_sheet.py     every tools/sheets/*.json (expansion 1, belly roll, carry…)
#   3. tools/check_registration.py and tools/audit.py (head size, paw padding)
#   4. tools/keep_unchanged.py    restores frames whose pixels didn't change, so the git diff
#                                 shows only real changes
# Run from anywhere: tools/extract_all.sh. Needs the Python tools (.venv, see CLAUDE.md).
set -euo pipefail
cd "$(dirname "$0")/.."
PY=.venv/bin/python
FRAMES=Resources/frames
[[ -x $PY ]] || { echo "No .venv: python3 -m venv .venv && .venv/bin/pip install -r tools/requirements.txt" >&2; exit 1; }

echo "== tools/sheet.png"
$PY tools/extract.py tools/sheet.png "$FRAMES"
for spec in tools/sheets/*.json; do
  echo "== $spec"
  $PY tools/extract_sheet.py "$spec" "$FRAMES"
done
echo "== registration"
$PY tools/check_registration.py "$FRAMES" > "${TMPDIR:-/tmp}/mitty_registration.txt" || { cat "${TMPDIR:-/tmp}/mitty_registration.txt"; exit 1; }
tail -3 "${TMPDIR:-/tmp}/mitty_registration.txt"
echo "== proportions (picture: previews/audit.png)"
$PY tools/audit.py "$FRAMES"
echo "== changes"
$PY tools/keep_unchanged.py "$FRAMES"
