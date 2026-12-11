# Utter – guidance for working on this repository

Utter is a small macOS menu-bar app: hold a key, speak, release → the text appears at the cursor.
It runs on other people's Macs. **First rule: Utter must never harm the person who owns the computer.**

## 1. What Utter may do – and nothing else

Utter may:
- Record audio, only while the key is held or a hands-free recording is running (bar visible).
- Send **only audio and text** to `https://api.groq.com` (transcription, cleanup, prompt, translate),
  plus the language setting and dictionary terms the user entered. **No other server, no app name,
  nothing else from the Mac.**
- Insert text at the cursor (clipboard + ⌘V, or Accessibility) and restore the previous clipboard.
- Manage its own data: settings (UserDefaults), its own Keychain item, and
  `~/Library/Application Support/Utter`.
- Keep recordings that could not be sent (at most 3 days) and list them in the menu.

Utter must **never**:
- Delete, move, rename or overwrite any file other than its own recordings.
- Read the user's documents or other files.
- Launch other programs or shell commands (`Process`, `NSTask`, `NSAppleScript`, `/bin/rm`, …).
- Change system settings, permissions, other Keychain items or other apps.
- Send data to any other server (no analytics, no tracking, no self-updates).
- Delete a recording because of an error (only an empty/unreadable file may be discarded).
- Paste text in normal mode that clearly differs from what was recognized (`TextFilter.plausible`).
- Execute anything in a terminal on its own (newlines become spaces there).
- Paste into a different app than the one the user dictated in.
- Capture Esc except while recording, or keep the clipboard changed permanently (unless the user
  turned on "Keep dictated text on clipboard").
- Log dictated content.

## 2. Deleting files – hard rule

- **Files are deleted only via `OwnFiles.remove(_:)`** (`Sources/App/OwnFiles.swift`), which checks
  every path against `DeletionPolicy` (`Sources/Core/DeletionPolicy.swift`):
  - temporary folder: exactly `utter-<UUID>.wav` / `.m4a`;
  - `~/Library/Application Support/Utter/Pending`: only `pending-<time>-<UUID>[.mode].wav|.m4a` and
    `….converting.m4a`;
  - no subfolders, no directories, no symlinks, nothing else.
- `removeItem`, `trashItem`, `replaceItem`, `unlink`, `rmdir`, `removefile` are **forbidden outside
  `OwnFiles.swift`**; `./test.sh` fails if they appear elsewhere in `Sources/`.
- Never decide that a file is "ours" by prefix or extension alone: `$TMPDIR` is shared by all of the
  user's apps. A file is ours only if its name matches the exact scheme Utter generates (with UUID)
  **and** it lies directly in an allowed folder.
- A new kind of file means extending `DeletionPolicy` first, **with tests** for allowed and forbidden
  cases (foreign names, other folders, subfolders, `..`, empty paths).

## 3. Before every commit

- `./test.sh` (core tests + forbidden-call check) must pass.
- For any change touching files, network, clipboard, Keychain or keyboard: check exactly what it
  touches on someone else's Mac and compare it with section 1:
  ```bash
  grep -rnE "removeItem|moveItem|copyItem|write\(to|createFile|createDirectory|setAttributes|\
  URL\(string|SecItem|UserDefaults|NSPasteboard|CGEvent|Process\(|NSWorkspace" Sources
  ```
- Review for the worst case on another person's Mac, not just "does it work": crashes, full disk,
  foreign files with similar names, app switches, flaky network, misbehaving AI responses.
- New network destinations, folders or permissions (entitlements) must be agreed with the maintainer
  first and documented in the README's Privacy section.

## 4. Repository conventions

- Everything public is in **English**: code comments, README, scripts, plugin. German appears only in
  functional text (German UI strings in `L10n`, German AI instructions, test data).
- **No personal data in the repository**: no real names (tests and examples use invented names such
  as "Mara"), no user or computer names, local paths, email addresses, team IDs or keys. Use
  placeholders like `/Users/a`, `you@example.com`, `ABCDE12345`.
- Don't name other products in the README or texts. Positioning: free, open-source dictation app,
  hobby project, provided as is.
- UI texts go through `L10n` (English and German).
- Release process: `docs/RELEASING.md`. Nothing is pushed or published without the maintainer's OK.
