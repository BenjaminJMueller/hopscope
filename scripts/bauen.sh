#!/bin/bash
# Baut die App und ein DMG nach dist/ (nur auf macOS mit Xcode).
# Ad hoc signiert, nicht notarisiert (kein Developer-ID-Zertifikat).
set -euo pipefail
cd "$(dirname "$0")/.."
source packaging/app.env
EXEC="${NAME// /}"
VERSION="$(cat VERSION)"
BUILD="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
APP="dist/$NAME.app"
DMG="dist/${NAME// /-}.dmg"

echo "== Übersetzungen prüfen"
python3 -I scripts/pruefe_texte.py

echo "== Kompilieren (Apple Silicon und Intel)"
swift build -c release --arch arm64 --arch x86_64 --product App
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "== App"
rm -rf "$APP" "$DMG"
RES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/MacOS" "$RES/de.lproj" "$RES/en.lproj"
cp "$BIN/App" "$APP/Contents/MacOS/$EXEC"
# Öffentlicher Schlüssel für Updates, in der CI aus dem Secret abgeleitet. Ohne ihn bleibt die Update-Suche aus.
SPARKLE_KEY="${SPARKLE_PUBLIC_KEY:-}"
fill() {
  sed -e "s/@VERSION@/$VERSION/g" -e "s/@BUILD@/$BUILD/g" -e "s/@NAME@/$NAME/g" -e "s/@EXEC@/$EXEC/g" \
    -e "s/@ID@/$BUNDLE_ID/g" -e "s|@WEBSITE@|$WEBSITE|g" -e "s|@SPARKLE_KEY@|$SPARKLE_KEY|g" "$1"
}
fill packaging/Info.plist > "$APP/Contents/Info.plist"
fill packaging/en.InfoPlist.strings > "$RES/en.lproj/InfoPlist.strings"
plutil -lint "$APP/Contents/Info.plist" "$RES/en.lproj/InfoPlist.strings"
cp Localization/en.json "$RES/en.json"

echo "== Symbol"
SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s packaging/icon/AppIcon-1024.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) packaging/icon/AppIcon-1024.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$RES/AppIcon.icns"

echo "== Sparkle (Updates) einbetten"
SPARKLE_SRC="$BIN/Sparkle.framework"
[ -d "$SPARKLE_SRC" ] || SPARKLE_SRC="$(find .build/artifacts -type d -path "*macos-arm64_x86_64/Sparkle.framework" | head -1)"
[ -d "$SPARKLE_SRC" ] || { echo "Sparkle.framework nicht gefunden"; exit 1; }
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/Frameworks"
ditto "$SPARKLE_SRC" "$SPARKLE"
# Die XPC-Dienste braucht Sparkle nur in Apps mit Sandbox.
rm -rf "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/XPCServices"
cp packaging/licenses/Sparkle-LICENSE.txt "$RES/Sparkle-LICENSE.txt"

echo "== Signieren (ad hoc)"
# Sparkle wie dokumentiert von innen nach außen
codesign --force --sign - "$SPARKLE/Versions/B/Autoupdate"
codesign --force --sign - "$SPARKLE/Versions/B/Updater.app"
codesign --force --sign - "$SPARKLE"
codesign --force --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
lipo -info "$APP/Contents/MacOS/$EXEC"

echo "== DMG"
STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
fill packaging/DMG-LIESMICH.txt > "$STAGE/Bitte zuerst lesen.txt"
# hdiutil liefert auf ausgelasteten Rechnern gelegentlich ein unvollständiges Abbild. Dann neu erzeugen.
for attempt in 1 2 3 4; do
  [ "$attempt" -lt 4 ] || { echo "DMG ließ sich nicht erzeugen"; exit 1; }
  rm -f "$DMG"
  if hdiutil create -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG" && sync && hdiutil verify "$DMG" >/dev/null; then break; fi
  ls -l "$DMG" || true
  echo "Versuch $attempt fehlgeschlagen"
  sleep 5
done
rm -rf "$STAGE"
echo "Fertig: $DMG ($(du -h "$DMG" | cut -f1))"
