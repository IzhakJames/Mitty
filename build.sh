#!/bin/bash
# Builds Mitty.app.
#   ./build.sh               build and launch
#   ./build.sh --install     also copy to /Applications and launch that copy
#   ./build.sh --no-launch   build only (doesn't stop a running Mitty)
#   ./build.sh --test        run the tests first (swift test); stop if they fail
# Signs as "Mitty Local Signing" if tools/signing_cert.sh made it (or $MITTY_SIGN_IDENTITY), else ad hoc.
# Options combine. Compiler warnings fail the build.
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=0
LAUNCH=1
TEST=0
for arg in "$@"; do
  case "$arg" in
    --install)   INSTALL=1 ;;
    --no-launch) LAUNCH=0 ;;
    --test)      TEST=1 ;;
    -h|--help)   sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

if ! command -v swift >/dev/null 2>&1; then
  echo "swiftc not found. Install the Xcode Command Line Tools first:  xcode-select --install"
  exit 1
fi

# Version: marketing version from VERSION, build number = number of commits.
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

# Build outside the project: when ~/Desktop is synced to iCloud Drive, the file provider
# re-adds extended attributes to new files within moments, and codesign rejects those as
# "detritus" (it failed about 6 builds in 10); it would also upload SwiftPM's build cache.
# The signed app is then copied to build/, where the attributes come back but the
# signature stays valid.
CACHE="$HOME/Library/Caches/com.izhak.mitty.build"
SCRATCH="$CACHE/spm"                 # SwiftPM build cache, kept between builds
STAGE="$CACHE/app"
APP="$STAGE/Mitty.app"
OUT="build/Mitty.app"
SWIFT_FLAGS=(--scratch-path "$SCRATCH" -Xswiftc -warnings-as-errors)

if [[ $TEST == 1 ]]; then
  echo "🧪 Running tests..."
  mkdir -p "$CACHE"
  LOG="$CACHE/test.log"
  # The Command Line Tools' build planner sometimes omits the Swift Testing macro plugin on
  # the first test builds after the build plan changed (e.g. after a plain `swift build`),
  # occasionally twice in a row; the same build then succeeds. Retry only for that error
  # (up to twice), never for real failures.
  tries=0
  until swift test "${SWIFT_FLAGS[@]}" 2>&1 | tee "$LOG"; do
    tries=$((tries + 1))
    if [[ $tries -le 2 ]] && grep -q "plugin for module 'TestingMacros' not found" "$LOG"; then
      echo "↻ Retrying the tests ($tries of 2; known toolchain hiccup: Swift Testing macro plugin not loaded)."
    else
      exit 1
    fi
  done
fi

rm -rf "$STAGE" build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build

echo "🐾 Compiling Mitty $VERSION ($BUILD_NUMBER)..."
swift build -c release --product Mitty "${SWIFT_FLAGS[@]}"
BIN_DIR="$(swift build -c release --product Mitty "${SWIFT_FLAGS[@]}" --show-bin-path)"
cp "$BIN_DIR/Mitty" "$APP/Contents/MacOS/Mitty"

cp Info.plist "$APP/Contents/"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
cp -R Resources/frames "$APP/Contents/Resources/"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null \
  || echo "⚠️  Couldn't build the app icon; continuing without it."
# Copied files carry extended attributes (e.g. quarantine flags on downloaded icons) that
# codesign rejects as "detritus", so strip them from the bundle before signing it.
xattr -cr "$APP"
# Sign with a stable identity when there is one, so macOS treats every build as the same app
# (Login Items, permissions): $MITTY_SIGN_IDENTITY, else "Mitty Local Signing" (make it with
# tools/signing_cert.sh), else ad hoc, which gives each build a new identity.
IDENTITY="${MITTY_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-certificate -c "Mitty Local Signing" >/dev/null 2>&1; then
  IDENTITY="Mitty Local Signing"
fi
if [[ -n "$IDENTITY" ]]; then
  echo "🔏 Signing as \"$IDENTITY\"..."
  codesign --force --sign "$IDENTITY" "$APP"
else
  echo "🔏 Signing ad hoc (run tools/signing_cert.sh once for a stable identity)..."
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
ditto "$APP" "$OUT"

if [[ $INSTALL == 1 ]]; then
  pkill -x Mitty 2>/dev/null || true   # can't replace the app while it's running
  rm -rf /Applications/Mitty.app
  ditto "$APP" /Applications/Mitty.app
  TARGET=/Applications/Mitty.app
else
  TARGET="$OUT"
fi

if [[ $LAUNCH == 0 ]]; then
  echo "✅ Built $TARGET (not launched)."
  exit 0
fi

# Quit the running Mitty and wait until it has really gone: launching while the old
# process is still exiting fails with LaunchServices error -600.
pkill -x Mitty 2>/dev/null || true
for _ in $(seq 30); do
  pgrep -x Mitty >/dev/null || break
  sleep 0.1
done
if pgrep -x Mitty >/dev/null; then
  pkill -9 -x Mitty 2>/dev/null || true
  sleep 0.3
fi

if ! open "$TARGET" 2>/dev/null; then
  sleep 1                              # one retry, in case LaunchServices was still busy
  open "$TARGET"
fi
echo "✅ Built $TARGET and launched. Look for the paw in your menu bar."
