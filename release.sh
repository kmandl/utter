#!/bin/bash
# Builds a signed, Apple-notarized Utter release as a DMG (for maintainers).
#
# Prerequisites (one time, see docs/RELEASING.md):
#   - Certificate "Developer ID Application: …" in the keychain
#   - Notarization credentials stored:  xcrun notarytool store-credentials utter-notary …
#
# Usage:   ./release.sh            → version from Info.plist (must match plugin.json)
#          ./release.sh 1.0.0      → sets version 1.0.0 in Info.plist AND plugins/utter/.claude-plugin/plugin.json
# Runs only with a clean working directory on main (up to date with origin/main), after a successful ./test.sh
# and only if the tag vX.Y.Z does not exist yet. Optional: EXPECTED_TEAM_ID=ABCDE12345
set -euo pipefail
cd "$(dirname "$0")"

APP="Utter"
MINOS="12.0"
PROFILE="${NOTARY_PROFILE:-utter-notary}"
OUT="dist"
WORK="build/release"

die() { echo "❌ $*" >&2; exit 1; }
step() { echo ""; echo "▶ $*"; }

PLIST="Info.plist"
PLUGIN_JSON="plugins/utter/.claude-plugin/plugin.json"
WORKDIR=""
BAKDIR=""
BUMPED=0
SUCCESS=0
cleanup() {
  # If anything fails after the version bump, both files are reset.
  if [ "$BUMPED" = 1 ] && [ "$SUCCESS" != 1 ] && [ -n "${BAKDIR:-}" ]; then
    cp "$BAKDIR/Info.plist" "$PLIST"
    cp "$BAKDIR/plugin.json" "$PLUGIN_JSON"
    echo "Version bump reverted ($PLIST, $PLUGIN_JSON)." >&2
  fi
  if [ -n "${WORKDIR:-}" ]; then rm -rf "$WORKDIR"; fi
  if [ -n "${BAKDIR:-}" ]; then rm -rf "$BAKDIR"; fi
}
trap cleanup EXIT

# --- Checks ----------------------------------------------------------------
if [ $# -ge 1 ]; then
  [[ ${1:-} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Invalid version \"${1:-}\" – expected X.Y.Z, e.g. 1.0.0."
fi

# Build only from a clean, committed state (the version is bumped only afterwards).
[ -z "$(git status --porcelain)" ] \
  || die "Working directory not clean (git status). Commit everything first, then run ./release.sh."

step "Tests ..."
./test.sh || die "./test.sh failed. Release aborted."

# Only from main, up to date with origin/main, and the tag must not exist yet.
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] \
  || die "Not on branch main. Release only from main."
git fetch --tags origin || die "git fetch origin failed (offline?). A release needs a connection to origin."
BEHIND="$(git rev-list --count HEAD..origin/main)"
[ "$BEHIND" = 0 ] || die "main is $BEHIND commit(s) behind origin/main. Run git pull --ff-only first."

CURRENT="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
TARGET="${1:-$CURRENT}"
if [ $# -ge 1 ] && [ "$TARGET" != "$CURRENT" ]; then
  [ "$(printf '%s\n%s\n' "$CURRENT" "$TARGET" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n1)" = "$TARGET" ] \
    || die "New version $TARGET is not greater than the current one ($CURRENT)."
fi
if git rev-parse -q --verify "refs/tags/v$TARGET" >/dev/null; then
  die "Tag v$TARGET already exists locally."
fi
REMOTE_RC=0
git ls-remote --exit-code --tags origin "refs/tags/v$TARGET" >/dev/null 2>&1 || REMOTE_RC=$?
[ "$REMOTE_RC" = 2 ] || die "Tag v$TARGET already exists on origin (or origin is unreachable, code $REMOTE_RC)."

xcrun --find swiftc >/dev/null 2>&1 || die "Swift compiler missing: xcode-select --install"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  ID="$SIGN_IDENTITY"
else
  ID="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ && !f { print $2; f = 1 }')"
fi
[ -n "$ID" ] || die "No \"Developer ID Application\" certificate found. See docs/RELEASING.md, step 1."
# Optionally pin: EXPECTED_TEAM_ID=ABCDE12345 ./release.sh …
if [ -n "${EXPECTED_TEAM_ID:-}" ]; then
  case "$ID" in
    *"($EXPECTED_TEAM_ID)") ;;
    *) die "Identity \"$ID\" does not belong to team $EXPECTED_TEAM_ID (EXPECTED_TEAM_ID)." ;;
  esac
fi
echo "Signing with: $ID"

xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
  || die "Notarization credentials \"$PROFILE\" missing. See docs/RELEASING.md, step 2."

BAKDIR="$(mktemp -d)"
cp "$PLIST" "$BAKDIR/Info.plist"
cp "$PLUGIN_JSON" "$BAKDIR/plugin.json"
if [ $# -ge 1 ]; then
  BUMPED=1
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $1" "$PLIST"
  BUILDNO="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")"
  [[ $BUILDNO =~ ^[0-9]+$ ]] || die "CFBundleVersion \"$BUILDNO\" in $PLIST is not a number."
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILDNO + 1))" "$PLIST"
  sed -E -i.bak "s/^([[:space:]]*\"version\"[[:space:]]*:[[:space:]]*\")[^\"]*(\")/\1$1\2/" "$PLUGIN_JSON"
  rm -f "$PLUGIN_JSON.bak"
  plutil -lint "$PLIST" >/dev/null || die "$PLIST is invalid after the bump."
  if command -v python3 >/dev/null 2>&1; then
    python3 -m json.tool "$PLUGIN_JSON" >/dev/null || die "$PLUGIN_JSON is not valid JSON after the bump."
  fi
fi
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
PLUGIN_VERSION="$(sed -nE 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/p' "$PLUGIN_JSON" | head -n1)"
[ "$PLUGIN_VERSION" = "$VERSION" ] \
  || die "Version in $PLUGIN_JSON ($PLUGIN_VERSION) does not match $PLIST ($VERSION)."
echo "Version: $VERSION"

SDK="$(xcrun --show-sdk-path --sdk macosx)"
rm -rf "$WORK"
mkdir -p "$WORK" "$OUT"
WORKDIR="$(mktemp -d)"

# --- Universal binary (Apple silicon + Intel) -------------------------------------
for ARCH in arm64 x86_64; do
  step "Compiling for $ARCH …"
  xcrun swiftc -O -swift-version 5 \
    -target "$ARCH-apple-macos$MINOS" -sdk "$SDK" \
    Sources/Core/*.swift Sources/App/*.swift \
    -o "$WORK/$APP-$ARCH"
done

BUNDLE="$WORK/$APP.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
lipo -create "$WORK/$APP-arm64" "$WORK/$APP-x86_64" -output "$BUNDLE/Contents/MacOS/$APP"
cp "$PLIST" "$BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
ARCHS="$(lipo -archs "$BUNDLE/Contents/MacOS/$APP")"
case " $ARCHS " in *" x86_64 "*) ;; *) die "Binary is not universal (architectures: $ARCHS), x86_64 missing." ;; esac
case " $ARCHS " in *" arm64 "*) ;; *) die "Binary is not universal (architectures: $ARCHS), arm64 missing." ;; esac

# --- Signing (Hardened Runtime) ----------------------------------------------
step "Signing app …"
codesign --force --options runtime --timestamp \
  --entitlements Utter.entitlements --sign "$ID" "$BUNDLE"
codesign --verify --strict --verbose=2 "$BUNDLE"

# --- Notarize app + staple ticket (so it also launches offline) -------
step "Notarizing app (usually takes 1–5 minutes) …"
ditto -c -k --keepParent "$BUNDLE" "$WORKDIR/$APP.zip"
xcrun notarytool submit "$WORKDIR/$APP.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$BUNDLE"

# --- Build, sign and notarize the DMG ----------------------------------------
step "Creating DMG …"
DMG="$OUT/$APP-$VERSION.dmg"
rm -f "$DMG"
mkdir -p "$WORKDIR/dmg"
cp -R "$BUNDLE" "$WORKDIR/dmg/"
ln -s /Applications "$WORKDIR/dmg/Applications"
hdiutil create -volname "$APP" -srcfolder "$WORKDIR/dmg" -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$ID" "$DMG"

step "Notarizing DMG …"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

# --- Final check ----------------------------------------------------------
step "Checking with Gatekeeper …"
spctl --assess --type execute --verbose "$BUNDLE"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
SUCCESS=1
echo ""
echo "✅ Done: $DMG"
echo "   SHA-256: $SHA"
echo ""
echo "Next steps (in order):"
if [ "$BUMPED" = 1 ]; then
  echo "   git commit -m \"Release $VERSION\" $PLIST $PLUGIN_JSON"
fi
echo "   git tag v$VERSION"
echo "   git push origin main v$VERSION"
echo "   gh release create v$VERSION \"$DMG\" --title \"Utter $VERSION\" \\"
echo "     --notes \"SHA-256 (Utter-$VERSION.dmg): $SHA\""
