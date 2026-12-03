#!/bin/bash
# Baut eine signierte, von Apple notarisierte Utter-Version als DMG (für Maintainer).
#
# Voraussetzungen (einmalig, siehe docs/RELEASING.md):
#   - Zertifikat "Developer ID Application: …" im Schlüsselbund
#   - Notarisierungs-Zugang gespeichert:  xcrun notarytool store-credentials utter-notary …
#
# Aufruf:  ./release.sh            → Version aus Info.plist
#          ./release.sh 1.1.0      → setzt Version 1.1.0 (Info.plist wird angepasst)
# Läuft nur bei sauberem Arbeitsverzeichnis (git status). Optional: EXPECTED_TEAM_ID=ABCDE12345
set -euo pipefail
cd "$(dirname "$0")"

APP="Utter"
MINOS="12.0"
PROFILE="${NOTARY_PROFILE:-utter-notary}"
OUT="dist"
WORK="build/release"

die() { echo "❌ $*" >&2; exit 1; }
step() { echo ""; echo "▶ $*"; }

WORKDIR=""
cleanup() { if [ -n "${WORKDIR:-}" ]; then rm -rf "$WORKDIR"; fi; }
trap cleanup EXIT

# --- Prüfungen -------------------------------------------------------------
if [ $# -ge 1 ]; then
  [[ ${1:-} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Ungültige Version „${1:-}“ – erwartet X.Y.Z, z. B. 1.2.0."
fi

# Nur aus einem sauberen, committeten Stand bauen (die Version wird erst danach angehoben).
[ -z "$(git status --porcelain)" ] \
  || die "Arbeitsverzeichnis nicht sauber (git status). Erst alles committen, dann ./release.sh starten."
COMMIT="$(git rev-parse --short HEAD)"

xcrun --find swiftc >/dev/null 2>&1 || die "Swift-Compiler fehlt: xcode-select --install"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  ID="$SIGN_IDENTITY"
else
  ID="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ && !f { print $2; f = 1 }')"
fi
[ -n "$ID" ] || die "Kein Zertifikat „Developer ID Application“ gefunden. Siehe docs/RELEASING.md, Schritt 1."
# Optional festnageln: EXPECTED_TEAM_ID=ABCDE12345 ./release.sh …
if [ -n "${EXPECTED_TEAM_ID:-}" ]; then
  case "$ID" in
    *"($EXPECTED_TEAM_ID)") ;;
    *) die "Identität „$ID“ gehört nicht zum Team $EXPECTED_TEAM_ID (EXPECTED_TEAM_ID)." ;;
  esac
fi
echo "Signiere mit: $ID"

xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
  || die "Notarisierungs-Zugang „$PROFILE“ fehlt. Siehe docs/RELEASING.md, Schritt 2."

PLIST="Info.plist"
BUMPED=0
if [ $# -ge 1 ]; then
  BUMPED=1
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $1" "$PLIST"
  BUILDNO="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")"
  [[ $BUILDNO =~ ^[0-9]+$ ]] || die "CFBundleVersion „$BUILDNO“ in $PLIST ist keine Zahl."
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILDNO + 1))" "$PLIST"
fi
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
echo "Version: $VERSION"

SDK="$(xcrun --show-sdk-path --sdk macosx)"
rm -rf "$WORK"
mkdir -p "$WORK" "$OUT"
WORKDIR="$(mktemp -d)"

# --- Universal-Binary (Apple-Chip + Intel) -------------------------------------
for ARCH in arm64 x86_64; do
  step "Kompiliere für $ARCH …"
  xcrun swiftc -O -swift-version 5 \
    -target "$ARCH-apple-macos$MINOS" -sdk "$SDK" \
    Sources/Core/*.swift Sources/App/*.swift \
    -o "$WORK/$APP-$ARCH"
done

BUNDLE="$WORK/$APP.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
lipo -create "$WORK/$APP-arm64" "$WORK/$APP-x86_64" -output "$BUNDLE/Contents/MacOS/$APP"
cp "$PLIST" "$BUNDLE/Contents/Info.plist"

# --- Signieren (Hardened Runtime) ----------------------------------------------
step "Signiere App …"
codesign --force --options runtime --timestamp \
  --entitlements Utter.entitlements --sign "$ID" "$BUNDLE"
codesign --verify --strict --verbose=2 "$BUNDLE"

# --- App notarisieren + Ticket anheften (damit sie auch offline startet) -------
step "Notarisiere App (dauert meist 1–5 Minuten) …"
ditto -c -k --keepParent "$BUNDLE" "$WORKDIR/$APP.zip"
xcrun notarytool submit "$WORKDIR/$APP.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$BUNDLE"

# --- DMG bauen, signieren, notarisieren ----------------------------------------
step "Erstelle DMG …"
DMG="$OUT/$APP-$VERSION.dmg"
rm -f "$DMG"
mkdir -p "$WORKDIR/dmg"
cp -R "$BUNDLE" "$WORKDIR/dmg/"
ln -s /Applications "$WORKDIR/dmg/Applications"
hdiutil create -volname "$APP" -srcfolder "$WORKDIR/dmg" -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$ID" "$DMG"

step "Notarisiere DMG …"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

# --- Abschlusskontrolle ----------------------------------------------------------
step "Prüfe mit Gatekeeper …"
spctl --assess --type execute --verbose "$BUNDLE"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo ""
echo "✅ Fertig: $DMG"
echo "   SHA-256: $SHA"
if [ "$BUMPED" = 1 ]; then
  echo "   Commit:  $COMMIT (plus Versionsanhebung in Info.plist, noch nicht committet)"
else
  echo "   Commit:  $COMMIT"
fi
echo ""
echo "Nächste Schritte – committen, taggen, auf GitHub veröffentlichen:"
if [ "$BUMPED" = 1 ]; then
  echo "   git commit -m \"release $VERSION\" Info.plist && git tag v$VERSION && git push && git push origin v$VERSION"
else
  echo "   git tag v$VERSION $COMMIT && git push origin v$VERSION"
fi
echo "   gh release create v$VERSION \"$DMG\" --title \"Utter $VERSION\" \\"
echo "     --notes \"Built from commit $COMMIT. SHA-256 (Utter-$VERSION.dmg): $SHA\""
