# Releasing Utter (maintainers)

Produces a signed, Apple-notarized `Utter-<version>.dmg` that anyone can download and open without security warnings.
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

1. **Commit everything first.** The script refuses to run if `git status --porcelain` shows any change,
   so the release is built from exactly one commit.
2. **Build, sign and notarize.** Pass the new version (format `X.Y.Z`); the script writes it to
   `Info.plist` and increments the build number:

   ```bash
   ./release.sh 1.0.0
   # optional: refuse any signing identity that is not from your team
   EXPECTED_TEAM_ID=ABCDE12345 ./release.sh 1.0.0
   ```

   The script builds a universal app (Apple silicon + Intel), signs it with the Hardened Runtime,
   notarizes and staples the app and the DMG, and checks the result with Gatekeeper.
   Output: `dist/Utter-1.0.0.dmg`. At the end it prints the DMG's SHA-256 and the commit it was built from.
3. **Commit the version bump and tag it:**

   ```bash
   git commit -m "release 1.0.0" Info.plist
   git tag v1.0.0
   git push && git push origin v1.0.0
   ```

4. **Publish** (the script prints this command with the real commit and checksum filled in):

   ```bash
   gh release create v1.0.0 dist/Utter-1.0.0.dmg --title "Utter 1.0.0" \
     --notes "Built from commit <commit>. SHA-256 (Utter-1.0.0.dmg): <sha256>"
   ```

If the script fails after it bumped the version, run `git checkout Info.plist` before trying again.

## Notes
- Accessibility and microphone permissions stay granted across updates, because every release is signed with the same Developer ID.
- `dist/` and `build/` are git-ignored.
- If notarization fails, show the log: `xcrun notarytool log <submission-id> --keychain-profile utter-notary`.
- `./build.sh` signs with your Developer ID automatically when it is in the keychain, so local test builds and the released DMG count as the same app for macOS permissions. Force the local certificate with `UTTER_LOCAL_SIGNING=1 ./build.sh`.
