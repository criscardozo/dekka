#!/bin/bash
# Builds "Dekka.app" and signs it with the personal Apple Development
# certificate. A stable signature matters: macOS ties privacy grants (Calendar,
# Full Disk Access) to it, so ad-hoc signing would make you re-grant on every build.
#
#   apps/macos/build-app.sh            # build into apps/macos/build
#   apps/macos/build-app.sh --install  # build, copy to ~/Applications and relaunch
set -euo pipefail
cd "$(dirname "$0")"                  # apps/macos; the web clients live in ../web

TEAM_ID="FA737M2U79"                  # Personal Team (cardozocristian@gmail.com)
BUNDLE_ID="dev.cardozo.dekka"
VERSION="0.1.0"
APP_NAME="Dekka"
APP="build/$APP_NAME.app"
INSTALL_DIR="$HOME/Applications"

echo "→ swift build (release)"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Dekka"

echo "→ bundling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Dekka"
# Only what the pages need: the hub refuses other extensions anyway, but the
# README and dotfiles have no business inside the app.
rsync -a --exclude 'README.md' --exclude '.*' ../web/ "$APP/Contents/Resources/web/"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/" \
    -e "s/__VERSION__/$VERSION/" \
    -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" \
    Support/Info.plist > "$APP/Contents/Info.plist"

# Pick the Apple Development identity whose certificate belongs to TEAM_ID.
IDENTITY=""
while read -r hash; do
  subject=$(security find-certificate -a -Z -p -c "Apple Development" 2>/dev/null \
    | awk -v h="$hash" '
        /^SHA-1 hash:/ { cur = $3; next }
        cur == h { print }' \
    | openssl x509 -noout -subject 2>/dev/null || true)
  if [[ "$subject" == *"OU=$TEAM_ID"* ]]; then IDENTITY="$hash"; break; fi
done < <(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2 }')

if [[ -z "$IDENTITY" ]]; then
  echo "✗ No Apple Development certificate for team $TEAM_ID in the keychain." >&2
  echo "  Open Xcode → Settings → Accounts, sign in with the personal account and create one." >&2
  exit 1
fi

echo "→ signing with $IDENTITY (team $TEAM_ID)"
codesign --force --timestamp=none --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "→ installing to $INSTALL_DIR"
  mkdir -p "$INSTALL_DIR"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  pkill -x Dekka >/dev/null 2>&1 || true
  sleep 1
  rm -rf "$INSTALL_DIR/$APP_NAME.app"
  cp -R "$APP" "$INSTALL_DIR/"
  open "$INSTALL_DIR/$APP_NAME.app"
  echo "✓ Dekka running from $INSTALL_DIR"
else
  echo "✓ Built $APP"
fi
