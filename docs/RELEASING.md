# Releasing Utter (maintainers)

Produces a signed, Apple-notarized `Utter-<version>.dmg` that anyone can download and open without warnings.
Needs an Apple Developer Program membership. Everything runs locally on your Mac; no secrets go to GitHub.

## One-time setup

### 1. Developer ID certificate
Check whether you already have one:

```bash
security find-identity -v -p codesigning | grep "Developer ID Application"
```

If nothing shows up, create it (one of these):
- **Xcode:** Xcode → Settings → Accounts → select your Apple ID → *Manage Certificates…* → **+** → *Developer ID Application*.
- **Web:** developer.apple.com → Certificates → **+** → *Developer ID Application* (needs a CSR from Keychain Access → Certificate Assistant → *Request a Certificate from a Certificate Authority*), download and double-click the certificate.

### 2. Notarization credentials
1. Create an app-specific password at <https://account.apple.com> → *Sign-In and Security* → *App-Specific Passwords*.
2. Find your Team ID at developer.apple.com → *Membership details*.
3. Store the credentials in your keychain (you type the password; it is never written to a file):

```bash
xcrun notarytool store-credentials utter-notary \
  --apple-id "you@example.com" --team-id "ABCDE12345"
```

## Each release

```bash
./release.sh 1.0.0
```

The script builds a universal app (Apple silicon + Intel), signs it with the Hardened Runtime,
notarizes and staples the app and the DMG, and checks the result with Gatekeeper.
Output: `dist/Utter-1.0.0.dmg`.

Publish it:

```bash
gh release create v1.0.0 dist/Utter-1.0.0.dmg --title "Utter 1.0.0" --notes "…"
```

Then commit the version bump in `Info.plist`.

## Notes
- Accessibility and microphone permissions stay granted across updates, because every release is signed with the same Developer ID.
- `dist/` and `build/` are git-ignored.
- If notarization fails, show the log: `xcrun notarytool log <submission-id> --keychain-profile utter-notary`.
