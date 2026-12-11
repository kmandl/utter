<img src="Resources/AppIcon.svg" width="96" alt="Utter icon">

# Utter

**Free, open-source push-to-talk dictation for your Mac. Hold a key, speak, let go – your words appear in whatever app you're using.**


Utter lives in your menu bar (there is no Dock icon). It records while you hold a key, turns your speech into text with Groq's free speech recognition, tidies it up (filler words, punctuation, stray "ums") and pastes it at the cursor. It works in any app.

## How to use it

| What you do | What happens |
|---|---|
| Hold the key, speak, release | Your text is inserted at the cursor |
| Tap the key twice | Hands-free mode: keep talking without holding anything |
| Tap the key again, or click the bar | Finish and insert |
| Press `Esc` | Cancel, nothing is inserted (the `Esc` doesn't reach the app you're in) |
| Click the bar while idle | Start hands-free mode |

"The bar" is the small bar at the bottom center of the screen: it shows a waveform while you speak and three dots while Utter is processing.

A recording can be up to **10 minutes** long; after that Utter stops it automatically and inserts the text as usual.

- **Terminals** (Terminal, iTerm2, Warp, kitty, Ghostty, Alacritty, WezTerm, Hyper): line breaks are turned into spaces, so nothing runs by accident.
- **Switched apps?** If another app is in front by the time the text is ready, Utter does not paste it. Use **Copy Last Text** in the menu bar instead.
- **Only what you said:** the cleanup may fix punctuation and remove filler words, but not add anything. If the cleaned text contains noticeably different words than what was recognized (for example an answer instead of your question), Utter inserts the recognized text as it is. Prompt and Translate are exempt, since they are meant to produce new text.
- **Password fields:** if the cursor is in a password field, Utter doesn't paste. It copies the text instead and says "Copied – press ⌘V". The same happens if Utter has no Accessibility access yet. Everywhere else it pastes, even when an app (Slack, VS Code, browsers, other Electron apps) doesn't report its text field to macOS.
- **`Esc` stays with Utter:** while you're recording, `Esc` only cancels the recording and doesn't reach the app in front (it won't close a dialog or leave vim's insert mode).
- **Hold mode:** once the bar has appeared, pressing other keys no longer cancels it (only `Esc` does).
- **Quitting while processing:** if you quit Utter while it is still processing, the recording is kept and can be sent later.

The default key is **fn / 🌐**. You can switch it in the menu bar under **Key**: fn / 🌐, Right ⌥ Option, Right ⌘ Command, or Control + ⌥.

### Modes

While recording (holding the key or hands-free), a quick tap on an extra key changes what Utter inserts. The bar shows the active mode next to the waveform.

- **Tap ⇧ Shift → Prompt:** your thoughts become a clear request for an AI assistant (Goal, Context, Requirements, Expected result), in the language you spoke.
- **Tap ⌥ Option → Translate** into the language chosen under **Translate to** in the menu bar (English, Deutsch, Español, Français, Italiano). If your key is Right ⌥, tap **⌃ Control** instead; with Control + ⌥ only Prompt is available.
- Tap the same key again to go back to normal; each new recording starts in normal mode.
- Only a real tap counts: press and release the key without pressing anything else in between. Typing a capital letter with ⇧ or a character with ⌥ (like `@` on a German keyboard) doesn't change the mode.

Modes use the same Groq processing as the cleanup (even when **Clean up text** is Off); the transcript goes only to Groq, as with the cleanup.

### No internet?

If Utter can't reach Groq (no internet, Groq busy, or an invalid API key), your recording is **kept**: it is saved on your Mac in `~/Library/Application Support/Utter/Pending` and the bar tells you, e.g. "Offline – recording saved" when your Mac has no internet, or "Can't reach Groq – saved" when it is online but the connection to Groq fails (proxy, VPN, firewall, hotel Wi-Fi login page). While you're offline, the bar at the bottom shows **Offline** (if **Always show bar at the bottom** is on), and next to the waveform while you record. When you're back online, it briefly says "Back online" and how many recordings are saved, but only after a real outage (not right after waking your Mac, and for short drops only if recordings are saved). Utter sends nothing on its own. Click into the app where the text should go, then open **Saved recordings** in the menu bar. Each recording is listed with day, time, length and mode (e.g. "Today 14:32 · 12 s", newest first): click one to send **only that recording**; the others stay saved. Hold `⌥ Option` to turn an entry into "Delete: …" and remove just that one. **Send all** sends every recording and inserts the texts together, oldest first; the bar shows the progress ("Sending 2/5…") and `Esc` stops after the current one and keeps the rest.

Saved recordings are deleted only when Utter can confirm the text landed in a text field. Some apps (Slack, VS Code, browsers, other Electron apps) don't report their text fields to macOS: Utter still pastes there, but keeps the recordings and says "Pasted – recordings kept (menu)". If the text arrived, choose **Copy Last Text** or delete the recording (**Saved recordings** → `⌥` + click, or **Delete all…**) so it isn't sent twice. **Copy Last Text** deletes the recordings of that send, since you've taken the text. In a password field Utter only copies ("Copied – press ⌘V") and keeps the recordings. Saved recordings are stored compressed (AAC) and deleted once they're sent, after 3 days at the latest, or right away via **Saved recordings** (`⌥` + click for one, **Delete all…** for all).

When there's no connection, Utter saves the recording right away instead of waiting. With a VPN that connects on demand, Utter treats the Mac as online and simply tries. While a recording is still being processed, the bar says so and a new recording can't start yet.

## What you need

- macOS 12 or newer, Intel or Apple silicon
- A free [Groq](https://console.groq.com) account (for the API key)
- Only if you build from source (Option C, or Option B if you choose the source build): Apple's Command Line Tools, `xcode-select --install`

## Install

### Option A: download (easiest)

1. Download **Utter-x.y.z.dmg** from the [latest release](https://github.com/kmandl/utter/releases/latest).
2. Open it and drag **Utter** into **Applications**.
3. Start Utter. The setup window guides you through the rest.

The app is signed with a Developer ID and notarized by Apple, so macOS normally opens it without security warnings (macOS only asks once to confirm opening an app downloaded from the internet).

### Option B: with Claude Code (offers the download, or builds from source)

In Claude Code, run:

```
/plugin marketplace add kmandl/utter
/plugin install utter@utter
```

Then tell Claude: **Install Utter**. It walks you through the rest.

### Option C: in the Terminal (builds from source)

1. Only if you don't have the Command Line Tools yet, run `xcode-select --install`, click **Install** in the window that opens and **wait until the installer has finished**.
2. Then clone and build:

```bash
git clone https://github.com/kmandl/utter.git ~/utter && cd ~/utter && ./build.sh
```

The script builds Utter, installs it to `~/Applications/Utter.app` (or replaces an existing `/Applications/Utter.app`, so there is only ever one copy) and starts it.

**First build only:** the script creates a code-signing key and certificate called "Utter Local Signing" in your login keychain. It keeps the permissions you grant Utter in place when you rebuild or update later. macOS asks for your Mac login password once to trust the certificate, and may ask "codesign wants to use key": **Always Allow** lets future builds use the key without asking; **Allow** is the stricter choice and asks again on every build. If you don't need to build Utter yourself, prefer the download (Option A), which needs none of this.

## First-time setup

On first launch a setup window guides you through four things (you can reopen it any time from the menu bar via **Setup …**):

1. **Groq API key.** Click **Get key**, sign in at Groq, create a key, paste it into Utter and click **Save**. It is free.
2. **Microphone.** Click **Allow** when macOS asks.
3. **Accessibility.** Utter needs it to detect your key and to insert text into other apps. Click **Open Settings**, then switch Utter on under Privacy & Security › Accessibility.
4. **Push-to-talk key.** Choose the key you want to hold while speaking (default: fn / 🌐).

So the window has four rows: key, microphone, accessibility, push-to-talk key.

**macOS 12 (Monterey):** the settings app is called "System Preferences", and the paths read "System Preferences › Security & Privacy" instead of "System Settings › Privacy & Security".

### If you use the fn / 🌐 key

macOS may open the emoji picker or switch input sources when you press 🌐. In System Settings › Keyboard, set **Press 🌐 key to** to **Do Nothing**. The setup window has an **Open Keyboard Settings** button for this.

## Update

**Downloaded version:** quit Utter first, then download the newest DMG from the [releases page](https://github.com/kmandl/utter/releases/latest) and replace the app in Applications. Your settings and permissions stay.

**Built from source:**

```bash
cd ~/utter && ./update.sh
```

This installs the latest release (the newest version tag, not unreleased work) and rebuilds. Quit Utter first. If you changed files in the folder, commit or discard those changes first.

## Cost and limits

Utter is free, and so is Groq's free tier. As of December 2026 (limits may change, see [console.groq.com](https://console.groq.com) for your current usage):

- **Speech recognition:** about 2,000 recordings and about 8 hours of audio per day
- **Text cleanup, prompt and translate:** roughly 200 dictations per day per model (each model has its own daily quota)

Pick the cleanup level under **Clean up text** in the menu bar (Off, Quality, Fast). When the Quality quota is used up, Utter switches to Fast automatically. If that one is used up too, it pastes the raw recognized text instead.

## Privacy

This section describes how Utter is designed to behave. Utter is a hobby project provided as is, without warranty (see [LICENSE](LICENSE)).

- Utter sends the following to Groq (`api.groq.com`) for processing: only your **audio** and the **recognized text**, plus your **language setting** (if not set to automatic) and the **terms from your dictionary**, but only if you added any (as hints for recognition and cleanup). Nothing else: not which app you're in, not your name, nothing from your Mac. See Groq's privacy policy at [groq.com/privacy-policy](https://groq.com/privacy-policy/).
- Recordings are designed to be **deleted from your Mac right after** they are processed. A recording left behind by a crash is not deleted but kept as a saved recording (see below).
- Exception: if a recording can't be sent (no internet, Groq busy, invalid key), it is **kept locally**, compressed (AAC), in `~/Library/Application Support/Utter/Pending` (readable only by your user) until you send it, but **at most 3 days**. They are excluded from Time Machine backups and deleted only after the text was delivered or when you delete them (**Saved recordings** → **Delete all…** in the menu bar removes them right away). Utter is designed so that errors don't delete a recording (only an empty or unreadable file is discarded).
- To insert the text, Utter briefly puts it on the clipboard, marked as private to this Mac and transient (so well-behaved clipboard managers and Universal Clipboard skip it), and restores your previous clipboard right after the app has taken the text (within a fraction of a second, at most 2 seconds later; also when you dictate several times in a row). If your clipboard is very large (over 10 MB, e.g. a big screenshot), Utter inserts the text directly instead and leaves the clipboard alone. If the app doesn't allow that, Utter pastes as usual and says "Clipboard replaced".
- Want the dictated text to stay on the clipboard so you can paste it again with ⌘V? Turn on **Keep dictated text on clipboard** in the menu bar. Then Utter does not restore your previous clipboard (off by default).
- Your API key is stored in the **macOS Keychain** (service `com.kmandl.utter`), never in a file.
- **Utter is built to touch only its own files.** It deletes nothing but its own recordings: temporary ones named exactly `utter-<ID>.wav`/`.m4a` and saved ones in `~/Library/Application Support/Utter/Pending`. It writes only the current recording to the macOS temporary folder, plus `~/Library/Application Support/Utter` (saved recordings, your dictionary), its own settings and its own Keychain entry. It is designed not to read, change or delete your documents or other files, and runs no other programs (it only opens what you click in its menu: the Groq website, your dictionary in TextEdit, System Settings). In other apps it only does what you'd do yourself: insert the text at the cursor.
- No analytics, no tracking; no server other than Groq's API is contacted.
- Utter is a tool you run yourself with your own Groq account; the author does not receive or process any of your data. **Using it at work?** Before dictating confidential information or personal data about other people, check that you are allowed to send it to Groq.

## Disclaimer

Utter is provided as is, without warranty of any kind, and you use it at your own risk. You are responsible for what you dictate and send to third-party services (Groq) and for complying with applicable laws and your employer's rules. Utter is not affiliated with Groq, Apple or Anthropic. See [LICENSE](LICENSE).

## Troubleshooting

- **Pressing the key does nothing.** Check that Utter is switched on in System Settings › Privacy & Security › Accessibility. The menu bar shows "Accessibility access missing" when it isn't. **Open Accessibility Settings …** takes you there.
- **The emoji picker pops up.** Set "Press 🌐 key to" to "Do Nothing" in System Settings › Keyboard.
- **"Invalid API key".** Re-enter the key via **Setup …** in the menu bar.
- **macOS asks for Accessibility again after every rebuild.** The signing certificate could not be set up and the build fell back to an ad-hoc signature. Run `./build.sh` again and approve the password and keychain prompts. If the build says the certificate is not usable, delete it as shown under Uninstall and build again.

## Uninstall

1. Quit Utter from the menu bar (**Quit Utter**).
2. Delete the app: `/Applications/Utter.app` (downloaded version) and/or `~/Applications/Utter.app` (built from source). Check both places.
3. Optional clean-up:
   - Delete `~/Library/Application Support/Utter` (your dictionary and, in the `Pending` folder inside it, any recordings saved while offline).
   - In Keychain Access, delete the item `com.kmandl.utter` (your API key).
   - Built from source only: delete the local signing key and certificate in Terminal with `security delete-identity -c "Utter Local Signing" ~/Library/Keychains/login.keychain-db`.
   - Remove Utter from System Settings › Privacy & Security › Accessibility and from the Microphone list (same place, "Microphone").
   - If you enabled it, remove Utter from System Settings › General › Login Items.

## License

[MIT](LICENSE), Copyright (c) 2026 kmandl.
