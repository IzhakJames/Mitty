#!/bin/bash
# Builds Mitty.app. Usage: ./build.sh            (build + launch)
#                          ./build.sh --install  (also copy to /Applications)
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install the Xcode Command Line Tools first:  xcode-select --install"
  exit 1
fi

APP="build/Mitty.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "🐾 Compiling Mitty..."
swiftc -O -parse-as-library \
  -target "$(uname -m)-apple-macos12.0" \
  Sources/Mitty.swift -o "$APP/Contents/MacOS/Mitty"

cp Info.plist "$APP/Contents/"
cp -R Resources/frames "$APP/Contents/Resources/"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

pkill -x Mitty 2>/dev/null || true
if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Mitty.app
  cp -R "$APP" /Applications/
  open /Applications/Mitty.app
  echo "✅ Installed to /Applications and launched. Look for the paw in your menu bar."
else
  open "$APP"
  echo "✅ Built $APP and launched. Look for the paw in your menu bar."
fi
