---
name: utter-install
description: Install, update or uninstall Utter, the free push-to-talk dictation app for macOS. Use when the user asks to install/set up/update/remove Utter or wants system-wide voice dictation on a Mac. Auch auf Deutsch - z.B. "Installier mir Utter", "Utter einrichten", "Diktier-App einrichten", "Utter aktualisieren", "Utter deinstallieren", "Sprache zu Text auf dem Mac".
---

# Install, update or uninstall Utter

Utter is built from source on the user's own Mac (repo `https://github.com/kmandl/utter`, folder `~/utter`, app `~/Applications/Utter.app`). Reply in the user's language (German or English). Run commands yourself, except the prompts and settings that only the user can answer (marked USER).

## Rules

- Never ask for, read, print or store the Groq API key. The user pastes it into Utter's setup window themselves.
- macOS/keychain/Accessibility prompts are for the user to answer, never for you.
- Ask before deleting or changing anything that already exists.

## 0. Check the system

Run `uname -s`. If it is not `Darwin`, explain that Utter is macOS-only (macOS 12+, Intel or Apple silicon) and stop.

Pick the flow: install (default), update (Utter already installed, or the user says update), uninstall (the user wants it removed).

## 1. Install

1. **Command Line Tools:** run `xcode-select -p`. If it fails, run `xcode-select --install`. This opens a macOS installer window; tell the user to click Install, wait until it finishes and tell you. Continue only after they confirm, then re-run `xcode-select -p`.
2. **Get the source:** check `~/utter`.
   - Missing: `git clone https://github.com/kmandl/utter.git ~/utter`
   - Exists and `git -C ~/utter remote get-url origin` points to `kmandl/utter`: skip the clone and use the Update flow (section 2).
   - Exists but is not a git clone of kmandl/utter: ask the user what to do. Do not touch it without their OK.
3. **Warn, then build.** Before running the build, tell the user: "The first build creates a local signing certificate called 'Utter Local Signing'. macOS will ask for your Mac login password once (to trust the certificate) and may ask 'codesign wants to use key'. Please click **Always Allow**. These prompts are yours to answer, I can't and won't enter your password." Wait for their go-ahead, then run `cd ~/utter && ./build.sh` with a generous timeout (several minutes): the script waits for the user's password and keychain prompts. If it seems to hang, a prompt is probably waiting on their screen; remind them.
4. **Setup window:** when the build ends, Utter starts and its setup window opens automatically on first launch (otherwise open it via menu bar > **Setup ...**). Walk the user through its four rows:
   1. **Groq API key:** click **Get key**, sign in at console.groq.com/keys (free), create a key, paste it into Utter, click **Save**. Remind them not to paste the key into this chat.
   2. **Microphone:** click **Allow** in the macOS dialog.
   3. **Accessibility:** click **Open Settings**, switch Utter on under Privacy & Security > Accessibility. Utter needs it to detect the key and insert text.
   4. **Push-to-talk key:** choose fn / 🌐 (default), Right Option, Right Command or Control + Option.
5. **fn / 🌐 key:** if they use fn, macOS may open the emoji picker or switch input sources. In System Settings > Keyboard, set **Press 🌐 key to** to **Do Nothing** (the setup window has an **Open Keyboard Settings** button).
6. **Verify** (run yourself):
   - `pgrep -x Utter` prints a PID, so Utter is running.
   - `codesign -dv ~/Applications/Utter.app 2>&1 | grep Authority` shows `Utter Local Signing`. If it is ad-hoc instead (no such Authority), explain: the build fell back to an ad-hoc signature, so macOS will ask for Accessibility again after every rebuild. Fix: re-run `./build.sh` and approve the password and "Always Allow" prompts.
7. **Try it:** hold the key, speak, release; the text appears at the cursor. Double-tap for hands-free, `Esc` cancels. The key can be changed in the menu bar under **Key**.

## 2. Update

`cd ~/utter && ./update.sh` pulls the latest version and rebuilds. If git reports local changes, tell the user and ask before discarding or committing them. Then verify as in 1.6.

## 3. Uninstall

First list exactly what will be removed and ask for confirmation. Delete nothing before they agree.

1. Quit Utter (menu bar > **Quit Utter**, or `pkill -x Utter`).
2. Remove `~/Applications/Utter.app`.
3. Optional, ask separately:
   - `~/Library/Application Support/Utter` (the dictionary)
   - the keychain item holding the API key: `security delete-generic-password -s com.kmandl.utter`
   - the source folder `~/utter`
4. Manual steps for the user: delete the certificate "Utter Local Signing" in Keychain Access, and remove Utter from System Settings > Privacy & Security > Accessibility.

## Troubleshooting

- Key does nothing: Utter is not enabled under Accessibility (the menu bar says "Accessibility access missing").
- Emoji picker pops up: set "Press 🌐 key to" to "Do Nothing".
- "Invalid API key": the user re-enters it via **Setup ...** in the menu bar.
- Accessibility asked again after every rebuild: ad-hoc signature, see 1.6.
- Privacy note if asked: audio, recognized text, the frontmost app's name and the dictionary terms go to Groq for processing; recordings are deleted right after; the key lives only in the macOS Keychain.
