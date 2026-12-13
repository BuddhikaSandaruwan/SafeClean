#!/bin/bash
# Builds SafeClean.app into ./build
#   ./scripts/build-app.sh               this Mac's chip only
#   ./scripts/build-app.sh --universal   Apple Silicon + Intel (for sharing)
#   ./scripts/build-app.sh --install     also copy it to /Applications
#
# Signing: a "Developer ID Application" certificate in your keychain is used automatically
# (it's what Apple notarizes); otherwise the app gets a local (ad-hoc) signature, which runs on
# this Mac but warns on others. See scripts/signing.sh to choose another certificate.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/scripts/signing.sh"

INSTALL=0
ARCH_FLAGS=()
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --universal) ARCH_FLAGS=(--arch arm64 --arch x86_64) ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

choose_signing_identity || exit 1

echo "→ Compiling (release${ARCH_FLAGS[*]:+, Apple Silicon + Intel})…"
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product SafeClean
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

if [ ! -f "$ROOT/Packaging/AppIcon.icns" ]; then
  echo "→ Drawing app icon…"
  "$ROOT/scripts/make-icon.sh"
fi

APP="$ROOT/build/SafeClean.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SafeClean" "$APP/Contents/MacOS/SafeClean"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Packaging/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Hardened runtime is required for notarization; local builds use it too so they behave the same.
if [ "$SIGN_ID" = "-" ]; then
  codesign --force --options runtime --sign - "$APP" >/dev/null
else
  echo "→ Signing as $SIGN_NAME…"
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi
codesign --verify --strict "$APP"

echo "✓ Built $APP ($(lipo -archs "$APP/Contents/MacOS/SafeClean"); signed: $SIGN_NAME)"

if [ "$INSTALL" = 1 ]; then
  TARGET="/Applications/SafeClean.app"
  # Quit a running copy so it can be replaced (also one built with the old bundle ID).
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Contents/Info.plist")"
  for id in "$BUNDLE_ID" local.safeclean.SafeClean; do
    osascript -e "if application id \"$id\" is running then tell application id \"$id\" to quit" >/dev/null 2>&1 || true
  done
  rm -rf "$TARGET"
  ditto "$APP" "$TARGET"
  # Make it show up in Launchpad and Spotlight right away.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET" >/dev/null 2>&1 || true
  echo "✓ Installed $TARGET"
  echo "  Open it from Launchpad, Spotlight (⌘ Space, type SafeClean) or the Applications folder."
else
  echo "  Open it:     open \"$APP\""
  echo "  Install it:  ./scripts/build-app.sh --install"
fi
