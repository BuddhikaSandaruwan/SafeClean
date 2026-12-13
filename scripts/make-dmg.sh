#!/bin/bash
# Makes dist/SafeClean-<version>.dmg to install SafeClean on another Mac
# (Apple Silicon + Intel, macOS 14 or later). Open the DMG and drag SafeClean to Applications.
#
# With a "Developer ID Application" certificate in your keychain, the app and the DMG are signed
# with it, sent to Apple for notarization and stapled, so other Macs open SafeClean without the
# "Apple could not verify" warning. Apple needs your notary login saved once (the script says how);
# SAFECLEAN_NOTARY_PROFILE names it (default "SafeClean").
# Without that certificate the DMG is unsigned, and the first launch needs "Open Anyway".
# SAFECLEAN_SIGN_IDENTITY chooses the certificate (see scripts/signing.sh); "-" forces unsigned.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/scripts/signing.sh"

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Packaging/Info.plist)"
DMG="$ROOT/dist/SafeClean-$VERSION.dmg"
PROFILE="${SAFECLEAN_NOTARY_PROFILE:-SafeClean}"

choose_signing_identity || exit 1
NOTARIZE=0
case "$SIGN_NAME" in "Developer ID Application: "*) NOTARIZE=1 ;; esac

# Check the notary login before the build, so a missing one is reported right away.
if [ "$NOTARIZE" = 1 ] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  TEAM_ID="$(printf '%s' "$SIGN_NAME" | sed -nE 's/.*\(([A-Z0-9]{10})\)$/\1/p')"
  cat >&2 <<EOF
✗ No working notary login named "$PROFILE" in your keychain. Save one once; it's kept in your keychain.

  With an App Store Connect API key (an Admin can make one once the Account Holder has turned on API access):
    App Store Connect › Users and Access › Integrations › Team Keys › + (Access: Developer).
    Download the .p8 file and note the Key ID and the Issuer ID, then:
    xcrun notarytool store-credentials "$PROFILE" --key "<path to AuthKey_….p8>" --key-id "<Key ID>" --issuer "<Issuer ID>"

  Or with an Apple Account that's on the developer team ${TEAM_ID:-}:
    xcrun notarytool store-credentials "$PROFILE" --apple-id "<Apple Account email>" --team-id "${TEAM_ID:-<Team ID>}"
    Terminal asks for an app-specific password (account.apple.com › Sign-In and Security).

  To make an unsigned DMG instead:  SAFECLEAN_SIGN_IDENTITY=- ./scripts/make-dmg.sh
EOF
  exit 1
fi

SAFECLEAN_SIGN_IDENTITY="$SIGN_ID" "$ROOT/scripts/build-app.sh" --universal

STAGE="$(mktemp -d)"
LOG="$(mktemp)"
trap 'rm -rf "$STAGE" "$LOG"' EXIT
ditto "$ROOT/build/SafeClean.app" "$STAGE/SafeClean.app"
ln -s /Applications "$STAGE/Applications"
if [ "$NOTARIZE" = 1 ]; then
  cp "$ROOT/Packaging/How to install SafeClean.txt" "$STAGE/"
else
  cp "$ROOT/Packaging/How to open SafeClean.txt" "$STAGE/"
fi

echo "→ Making disk image…"
mkdir -p "$ROOT/dist"
rm -f "$DMG"
hdiutil create -volname "SafeClean" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
if [ "$SIGN_ID" != "-" ]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
fi

if [ "$NOTARIZE" = 1 ]; then
  echo "→ Sending to Apple for notarization (usually a few minutes)…"
  if ! xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait 2>&1 | tee "$LOG" \
     || ! grep -q "status: Accepted" "$LOG"; then
    SUBMISSION="$(sed -nE 's/^ *id: ([0-9a-f-]+)$/\1/p' "$LOG" | head -n 1)"
    rm -f "$DMG"
    echo "✗ Apple didn't notarize it, so the DMG was removed." >&2
    if [ -n "$SUBMISSION" ]; then
      echo "  See why:  xcrun notarytool log $SUBMISSION --keychain-profile \"$PROFILE\"" >&2
    fi
    exit 1
  fi
  xcrun stapler staple "$DMG" >/dev/null
  spctl --assess --type open --context context:primary-signature "$DMG"
  echo "✓ Notarized by Apple and stapled."
fi

echo "✓ Made $DMG ($(du -h "$DMG" | cut -f1 | xargs); signed: $SIGN_NAME)"
if [ "$NOTARIZE" = 1 ]; then
  echo "  Send this file. On the other Mac: open it, drag SafeClean to Applications, open it."
else
  echo "  Send this file. On the other Mac: open it, drag SafeClean to Applications,"
  echo "  then follow \"How to open SafeClean.txt\" the first time."
fi
