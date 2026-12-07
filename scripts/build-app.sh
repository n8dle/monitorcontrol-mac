#!/bin/bash
# Builds dist/MonitorControl.app (release, Apple silicon). Usage: scripts/build-app.sh [--install]
#
# Signing: uses the first "Apple Development" identity in the keychain if there is one, so the
# Accessibility permission survives rebuilds; otherwise ad-hoc. Override with CODESIGN_IDENTITY.
# Release builds are ad-hoc (CODESIGN_IDENTITY=-), so the signature carries no personal certificate.
set -euo pipefail
cd "$(dirname "$0")/.."

# Icon: Resources/AppIcon.png (from scripts/make-icon.swift) → AppIcon.icns when the PNG is newer.
if [ ! -f Resources/AppIcon.icns ] || [ Resources/AppIcon.png -nt Resources/AppIcon.icns ]; then
  SET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) Resources/AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o Resources/AppIcon.icns
fi

# SwiftPM stamps the deployment target (14.0) as the SDK version, which makes macOS 26 run the app in
# compatibility mode with pre-Liquid Glass controls. Record the real SDK version instead.
SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)
swift build -c release --arch arm64 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDK_VERSION"
APP=dist/MonitorControl.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/MonitorControl" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP (signed: $([ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ] && echo "Apple Development" || echo ad-hoc))"
(cd dist && rm -f MonitorControl.zip && ditto -c -k --keepParent MonitorControl.app MonitorControl.zip)

if [ "${1:-}" = "--install" ]; then
  # Never touches the original MonitorControl (me.guillaumeb.MonitorControl): while it occupies
  # /Applications/MonitorControl.app, this one goes to ~/Applications instead. Not launched here.
  DEST=/Applications
  OTHER=$(defaults read /Applications/MonitorControl.app/Contents/Info.plist CFBundleIdentifier 2>/dev/null || true)
  if [ -n "$OTHER" ] && [ "$OTHER" != "local.monitorcontrol.controller" ]; then
    DEST="$HOME/Applications"
  fi
  mkdir -p "$DEST"
  pkill -f "^$DEST/MonitorControl.app/Contents/MacOS/MonitorControl" || true  # only this app's own copy
  rm -rf "$DEST/MonitorControl.app"
  cp -R "$APP" "$DEST/"
  echo "Installed to $DEST/MonitorControl.app"
fi
