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

1. **Clean tree on `main`.** Commit everything first and be on `main`. The script refuses to run if
   `git status --porcelain` shows any change, if you are not on `main`, if `main` is behind `origin/main`
   (it runs `git fetch` itself and needs the connection), or if the tag `vX.Y.Z` already exists locally or on `origin`.
   It also runs `./test.sh` and aborts if the tests fail.
2. **Build, sign and notarize:** `./release.sh X.Y.Z` (format `X.Y.Z`). It writes the version to
   `Info.plist` (and increments the build number) **and** to `plugins/utter/.claude-plugin/plugin.json`
   (installed plugin copies only update when that version changes). If the build fails after the bump, both files are restored automatically.

   ```bash
   ./release.sh 1.0.0
   # optional: refuse any signing identity that is not from your team
   EXPECTED_TEAM_ID=ABCDE12345 ./release.sh 1.0.0
   ```

   The script builds a universal app (checked with `lipo -archs`: x86_64 and arm64), signs it with the Hardened Runtime,
   notarizes and staples the app and the DMG, and checks the result with Gatekeeper.
   Output: `dist/Utter-1.0.0.dmg` plus its SHA-256.
3. **Commit the bump:**

   ```bash
   git commit -m "Release 1.0.0" Info.plist plugins/utter/.claude-plugin/plugin.json
   ```

4. **Tag it:** `git tag v1.0.0`
5. **Push commit and tag:** `git push origin main v1.0.0`

   `--follow-tags` is deliberately not used: it only pushes *annotated* tags, and `git tag vX.Y.Z` creates a lightweight one,
   so the tag would silently stay local. Naming `main` and the tag explicitly also does not depend on `push.default`
   or on which branch is checked out. Afterwards `git show v1.0.0:Info.plist` should show the new version.
6. **Publish the GitHub release with the DMG** (the script prints this command with the checksum filled in):

   ```bash
   gh release create v1.0.0 dist/Utter-1.0.0.dmg --title "Utter 1.0.0" \
     --notes "SHA-256 (Utter-1.0.0.dmg): <sha256>"
   ```

   Source users get this release via `./update.sh`, which checks out the newest `v*` tag.

## Notes
- Accessibility and microphone permissions stay granted across updates, because every release is signed with the same Developer ID.
- `dist/` and `build/` are git-ignored.
- If notarization fails, show the log: `xcrun notarytool log <submission-id> --keychain-profile utter-notary`.
- `./build.sh` signs with your Developer ID automatically when it is in the keychain, so local test builds and the released DMG count as the same app for macOS permissions. Force the local certificate with `UTTER_LOCAL_SIGNING=1 ./build.sh`.
