#!/bin/bash
# Builds Utter.app and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP="Utter"
MINOS="12.0"
IDENTITY="Utter Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Temporary directory for key material; deleted on every exit (including Ctrl-C).
SIGN_TMP=""
cleanup_tmp() {
  if [ -n "${SIGN_TMP:-}" ]; then rm -rf "$SIGN_TMP"; fi
}
trap cleanup_tmp EXIT
trap 'cleanup_tmp; exit 130' INT
trap 'cleanup_tmp; exit 143' TERM

# Hint: delete the unusable certificate and rebuild.
delete_hint() {
  echo "⚠️  The certificate \"$IDENTITY\" exists but is not usable (no private key, not trusted or not a code-signing certificate)."
  echo "   Delete it, then run ./build.sh again:"
  echo "     security delete-identity -c \"$IDENTITY\" ~/Library/Keychains/login.keychain-db"
  echo "   (or delete the certificate \"$IDENTITY\" in Keychain Access)"
}

# Ensures a local code-signing certificate exists (one time).
# Returns 0 if the identity is usable, otherwise 1 (then ad-hoc signature).
ensure_signing_identity() {
  if security find-identity -v -p codesigning 2>/dev/null | grep -F "$IDENTITY" >/dev/null; then
    return 0
  fi

  local tmp pass cfg log exportflags=()
  tmp="$(mktemp -d)" || return 1
  SIGN_TMP="$tmp"
  log="$tmp/sign.log"
  # Prefer the system openssl (LibreSSL): Homebrew OpenSSL 3 often produces .p12 files
  # that the macOS keychain cannot import.
  local OPENSSL="openssl"
  if [ -x /usr/bin/openssl ]; then OPENSSL="/usr/bin/openssl"; fi
  fail() {
    echo "   ✖ $1"
    if [ -s "$log" ]; then sed 's/^/     /' "$log" | tail -n 8; fi
    return 0
  }

  if ! security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "▶ Creating local signing certificate (one time) …"
    pass="$("$OPENSSL" rand -hex 16)" || { fail "openssl rand"; return 1; }
    cfg="$tmp/openssl.cnf"
    cat > "$cfg" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    "$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -config "$cfg" >"$log" 2>&1 || { fail "openssl req"; return 1; }
    # OpenSSL 3 needs -legacy for macOS-compatible .p12; LibreSSL does not.
    if "$OPENSSL" version 2>/dev/null | grep '^OpenSSL 3' >/dev/null; then
      exportflags=(-legacy)
    fi
    "$OPENSSL" pkcs12 -export ${exportflags[@]+"${exportflags[@]}"} -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
      -name "$IDENTITY" -out "$tmp/id.p12" -passout "pass:$pass" >"$log" 2>&1 || { fail "openssl pkcs12"; return 1; }
    # -x: private key not exportable.
    security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$pass" -x -T /usr/bin/codesign >"$log" 2>&1 || { fail "security import"; return 1; }
    # Delete the unencrypted private key immediately, before it becomes interactive.
    rm -f "$tmp/key.pem" "$tmp/id.p12"
    cp "$tmp/cert.pem" "$tmp/trust.pem"
  else
    # Certificate is already imported, but the identity is not (yet) valid, usually: not trusted.
    # Only set trust again if the private key is present (identity listed without -v)
    # and it is a pure signing certificate (CA:FALSE), never for a foreign or CA certificate.
    if ! security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -F "$IDENTITY" >/dev/null; then
      delete_hint
      return 1
    fi
    security find-certificate -c "$IDENTITY" -p "$KEYCHAIN" > "$tmp/trust.pem" 2>"$log" || { fail "security find-certificate"; return 1; }
    if ! "$OPENSSL" x509 -in "$tmp/trust.pem" -noout -text 2>/dev/null | grep -A1 "Basic Constraints" | grep -q "CA:FALSE"; then
      delete_hint
      return 1
    fi
  fi

  echo "🔑 Your Mac password is requested once to trust the signing certificate."
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$tmp/trust.pem" 2>"$log" || { fail "security add-trusted-cert"; return 1; }

  if security find-identity -v -p codesigning 2>/dev/null | grep -F "$IDENTITY" >/dev/null; then
    return 0
  fi
  delete_hint
  return 1
}

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "❌ The Swift compiler is missing."
  echo "   Install the developer tools with:  xcode-select --install"
  echo "   and then run this script again."
  exit 1
fi

ARCH="$(uname -m)"          # x86_64 (Intel) or arm64 (Apple silicon)
SDK="$(xcrun --show-sdk-path --sdk macosx)"
BUILD="build"
BUNDLE="$BUILD/$APP.app"

rm -rf "$BUILD"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

echo "▶ Compiling for $ARCH …"
xcrun swiftc -O -swift-version 5 \
  -target "$ARCH-apple-macos$MINOS" -sdk "$SDK" \
  Sources/Core/*.swift Sources/App/*.swift \
  -o "$BUNDLE/Contents/MacOS/$APP"

cp Info.plist "$BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"

echo "▶ Signing …"
# If a "Developer ID Application" is in the keychain (e.g. for the maintainer), sign with it:
# then macOS sees a self-built app and the official DMG as the same app, and permissions are kept.
# Disable with:  UTTER_LOCAL_SIGNING=1 ./build.sh
DEVID=""
if [ -z "${UTTER_LOCAL_SIGNING:-}" ]; then
  DEVID="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application/ && !f { print $2; f = 1 }')"
fi
if [ -n "$DEVID" ]; then
  echo "   Developer ID: $DEVID"
  SIGN_ID="$DEVID"
  IDENTITY="$DEVID"
elif ensure_signing_identity; then
  SIGN_ID="$IDENTITY"
else
  echo "⚠️  Could not set up the local signing certificate; using an ad-hoc signature."
  echo "   macOS will ask for the Accessibility permission again after every rebuild."
  SIGN_ID="-"
fi
# Hardened Runtime + entitlements (microphone), as in the official release.
if ! codesign --force --options runtime --entitlements Utter.entitlements --sign "$SIGN_ID" --timestamp=none "$BUNDLE"; then
  if [ "$SIGN_ID" != "-" ]; then
    echo "⚠️  Signing with \"$IDENTITY\" failed; falling back to ad-hoc."
    codesign --force --options runtime --entitlements Utter.entitlements --sign - --timestamp=none "$BUNDLE"
  else
    exit 1
  fi
fi

# If Utter is already installed in /Applications (e.g. from the DMG), replace it –
# two copies of the same app confuse the macOS permissions.
if [ -d "/Applications/$APP.app" ] && [ -w "/Applications" ]; then
  DEST="/Applications"
  if [ -d "$HOME/Applications/$APP.app" ]; then
    echo "   Removing the second copy in ~/Applications"
    rm -rf "$HOME/Applications/$APP.app"
  fi
else
  DEST="$HOME/Applications"
  if [ -d "/Applications/$APP.app" ]; then
    echo "⚠️  Another Utter is installed in /Applications. Delete one copy so macOS permissions don't get mixed up."
  fi
fi
mkdir -p "$DEST"
pkill -x "$APP" 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/$APP.app"
cp -R "$BUNDLE" "$DEST/"

echo ""
echo "✅ Done: $DEST/$APP.app"
echo "   Utter is starting now. Allow Microphone + Accessibility when macOS asks."
open "$DEST/$APP.app"
