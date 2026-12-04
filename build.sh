#!/bin/bash
# Baut Utter.app und installiert sie nach ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP="Utter"
MINOS="12.0"
IDENTITY="Utter Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Temporäres Verzeichnis für Schlüsselmaterial; wird bei jedem Ende (auch Strg-C) gelöscht.
SIGN_TMP=""
cleanup_tmp() {
  if [ -n "${SIGN_TMP:-}" ]; then rm -rf "$SIGN_TMP"; fi
}
trap cleanup_tmp EXIT
trap 'cleanup_tmp; exit 130' INT
trap 'cleanup_tmp; exit 143' TERM

# Hinweis: unbrauchbares Zertifikat löschen und neu bauen (zweisprachig).
delete_hint() {
  echo "⚠️  The certificate \"$IDENTITY\" exists but is not usable (no private key, not trusted or not a code-signing certificate)."
  echo "   Delete it, then run ./build.sh again:"
  echo "     security delete-identity -c \"$IDENTITY\" ~/Library/Keychains/login.keychain-db"
  echo "   (or delete the certificate \"$IDENTITY\" in Keychain Access)"
  echo "⚠️  Das Zertifikat \"$IDENTITY\" ist vorhanden, aber nicht nutzbar (kein privater Schlüssel, nicht vertraut oder kein Signatur-Zertifikat)."
  echo "   Lösche es und starte ./build.sh erneut:"
  echo "     security delete-identity -c \"$IDENTITY\" ~/Library/Keychains/login.keychain-db"
  echo "   (oder lösche das Zertifikat \"$IDENTITY\" in der Schlüsselbundverwaltung)"
}

# Stellt sicher, dass ein lokales Code-Signing-Zertifikat existiert (einmalig).
# Gibt 0 zurück, wenn die Identität nutzbar ist, sonst 1 (dann Ad-hoc-Signatur).
ensure_signing_identity() {
  if security find-identity -v -p codesigning 2>/dev/null | grep -F "$IDENTITY" >/dev/null; then
    return 0
  fi

  local tmp pass cfg log exportflags=()
  tmp="$(mktemp -d)" || return 1
  SIGN_TMP="$tmp"
  log="$tmp/sign.log"
  # Systemeigenes openssl (LibreSSL) bevorzugen: Homebrew-OpenSSL 3 erzeugt oft .p12-Dateien,
  # die der macOS-Schlüsselbund nicht importiert.
  local OPENSSL="openssl"
  if [ -x /usr/bin/openssl ]; then OPENSSL="/usr/bin/openssl"; fi
  fail() {
    echo "   ✖ $1"
    if [ -s "$log" ]; then sed 's/^/     /' "$log" | tail -n 8; fi
    return 0
  }

  if ! security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "▶ Creating local signing certificate (one time) / Lokales Signatur-Zertifikat wird einmalig angelegt …"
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
    # OpenSSL 3 braucht -legacy für macOS-kompatible .p12; LibreSSL nicht.
    if "$OPENSSL" version 2>/dev/null | grep '^OpenSSL 3' >/dev/null; then
      exportflags=(-legacy)
    fi
    "$OPENSSL" pkcs12 -export ${exportflags[@]+"${exportflags[@]}"} -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
      -name "$IDENTITY" -out "$tmp/id.p12" -passout "pass:$pass" >"$log" 2>&1 || { fail "openssl pkcs12"; return 1; }
    # -x: privater Schlüssel nicht exportierbar.
    security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$pass" -x -T /usr/bin/codesign >"$log" 2>&1 || { fail "security import"; return 1; }
    # Unverschlüsselten privaten Schlüssel sofort löschen, bevor es interaktiv wird.
    rm -f "$tmp/key.pem" "$tmp/id.p12"
    cp "$tmp/cert.pem" "$tmp/trust.pem"
  else
    # Zertifikat ist schon importiert, aber die Identität ist (noch) nicht gültig, meist: nicht vertraut.
    # Vertrauen nur erneut setzen, wenn der private Schlüssel dazu da ist (Identität ohne -v gelistet)
    # und es ein reines Signatur-Zertifikat ist (CA:FALSE), nie für ein fremdes oder CA-Zertifikat.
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
  echo "🔑 Dein Mac-Passwort wird einmal abgefragt, um dem Signatur-Zertifikat zu vertrauen."
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$tmp/trust.pem" 2>"$log" || { fail "security add-trusted-cert"; return 1; }

  if security find-identity -v -p codesigning 2>/dev/null | grep -F "$IDENTITY" >/dev/null; then
    return 0
  fi
  delete_hint
  return 1
}

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "❌ Der Swift-Compiler fehlt."
  echo "   Installiere die Entwicklerwerkzeuge mit:  xcode-select --install"
  echo "   und starte danach dieses Skript erneut."
  exit 1
fi

ARCH="$(uname -m)"          # x86_64 (Intel) oder arm64 (Apple-Chip)
SDK="$(xcrun --show-sdk-path --sdk macosx)"
BUILD="build"
BUNDLE="$BUILD/$APP.app"

rm -rf "$BUILD"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

echo "▶ Kompiliere für $ARCH …"
xcrun swiftc -O -swift-version 5 \
  -target "$ARCH-apple-macos$MINOS" -sdk "$SDK" \
  Sources/Core/*.swift Sources/App/*.swift \
  -o "$BUNDLE/Contents/MacOS/$APP"

cp Info.plist "$BUNDLE/Contents/Info.plist"

echo "▶ Signing / Signiere …"
# Ist eine „Developer ID Application“ im Schlüsselbund (z. B. beim Maintainer), damit signieren:
# Dann sieht macOS Selbstbau und offizielle DMG als dieselbe App, Berechtigungen bleiben erhalten.
# Abschalten mit:  UTTER_LOCAL_SIGNING=1 ./build.sh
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
  echo "⚠️  Lokales Signatur-Zertifikat konnte nicht eingerichtet werden; verwende Ad-hoc-Signatur."
  echo "   macOS fragt nach jedem Neubau erneut nach der Bedienungshilfen-Berechtigung."
  SIGN_ID="-"
fi
# Hardened Runtime + Entitlements (Mikrofon), wie beim offiziellen Release.
if ! codesign --force --options runtime --entitlements Utter.entitlements --sign "$SIGN_ID" --timestamp=none "$BUNDLE"; then
  if [ "$SIGN_ID" != "-" ]; then
    echo "⚠️  Signing with \"$IDENTITY\" failed; falling back to ad-hoc / Signieren fehlgeschlagen, Ad-hoc-Signatur."
    codesign --force --options runtime --entitlements Utter.entitlements --sign - --timestamp=none "$BUNDLE"
  else
    exit 1
  fi
fi

# Gibt es schon eine Utter-Installation in /Programme (z. B. aus der DMG), diese ersetzen –
# zwei Kopien derselben App verwirren die macOS-Berechtigungen.
if [ -d "/Applications/$APP.app" ] && [ -w "/Applications" ]; then
  DEST="/Applications"
  if [ -d "$HOME/Applications/$APP.app" ]; then
    echo "   Removing the second copy in ~/Applications / Entferne zweite Kopie in ~/Applications"
    rm -rf "$HOME/Applications/$APP.app"
  fi
else
  DEST="$HOME/Applications"
  if [ -d "/Applications/$APP.app" ]; then
    echo "⚠️  Another Utter is installed in /Applications. Delete one copy so macOS permissions don't get mixed up."
    echo "⚠️  In /Programme liegt ein weiteres Utter. Lösche eine der Kopien, sonst vermischt macOS die Berechtigungen."
  fi
fi
mkdir -p "$DEST"
pkill -x "$APP" 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/$APP.app"
cp -R "$BUNDLE" "$DEST/"

echo ""
echo "✅ Fertig: $DEST/$APP.app"
echo "   Utter startet jetzt. Erlaube Mikrofon + Bedienungshilfen, wenn macOS fragt."
open "$DEST/$APP.app"
