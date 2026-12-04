# Utter

**Free, open-source push-to-talk dictation for your Mac. Hold a key, speak, let go – your words appear in whatever app you're using.**

English · [Deutsch](README.de.md)

Utter lives in your menu bar. It records while you hold a key, turns your speech into text with Groq's free speech recognition, tidies it up (filler words, punctuation, stray "ums") and pastes it at the cursor. It works in any app.

## How to use it

| What you do | What happens |
|---|---|
| Hold the key, speak, release | Your text is inserted at the cursor |
| Tap the key twice | Hands-free mode: keep talking without holding anything |
| Tap the key again, or click the bar | Finish and insert |
| Press `Esc` | Cancel, nothing is inserted |
| Click the bar while idle | Start hands-free mode |

"The bar" is the small bar at the bottom center of the screen: it shows a waveform while you speak and three dots while Utter is processing.

A recording can be up to **10 minutes** long; after that Utter stops it automatically and inserts the text as usual.

- **Terminals** (Terminal, iTerm2, Warp, kitty, Ghostty, Alacritty, WezTerm, Hyper): line breaks are turned into spaces, so nothing runs by accident.
- **Switched apps?** If another app is in front by the time the text is ready, Utter does not paste it. Use **Copy Last Text** in the menu bar instead.

The default key is **fn / 🌐**. You can switch it in the menu bar under **Key**: fn / 🌐, Right ⌥ Option, Right ⌘ Command, or Control + ⌥.

### Modes

While recording (holding the key or hands-free), a quick tap on an extra key changes what Utter inserts. The bar shows the active mode next to the waveform.

- **Tap ⇧ Shift → Prompt:** your thoughts become a clear request for an AI assistant (Goal, Context, Requirements, Expected result), in the language you spoke.
- **Tap ⌥ Option → Translate** into the language chosen under **Translate to** in the menu bar (English, Deutsch, Español, Français, Italiano). If your key is Right ⌥, tap **⌃ Control** instead; with Control + ⌥ only Prompt is available.
- Tap the same key again to go back to normal; each new recording starts in normal mode.

Modes use the same Groq processing as the cleanup (even when **Clean up text** is Off); the transcript goes only to Groq, as with the cleanup.

### No internet?

If Utter can't reach Groq (no internet, Groq busy, or an invalid API key), your recording is **not lost**: it is saved on your Mac in `~/Library/Application Support/Utter/Pending` and the bar tells you (e.g. "Offline – recording saved"). When you're back online, Utter reminds you, but sends nothing on its own. Click into the app where the text should go, then choose **Send saved recordings** in the menu bar: the texts are inserted there together, oldest first. Saved recordings are deleted once they're sent, after 7 days at the latest, or right away with **Delete saved recordings**.

When there's no connection, Utter saves the recording right away instead of waiting. While a recording is still being processed, the bar says so and a new recording can't start yet.

## What you need

- macOS 12 or newer, Intel or Apple silicon
- A free [Groq](https://console.groq.com) account (for the API key)
- Only if you build it yourself (Options B and C): Apple's Command Line Tools, `xcode-select --install`

## Install

### Option A: download (easiest)

1. Download **Utter-x.y.z.dmg** from the [latest release](https://github.com/kmandl/utter/releases/latest).
2. Open it and drag **Utter** into **Applications**.
3. Start Utter. The setup window guides you through the rest.

The app is signed with a Developer ID and notarized by Apple, so macOS opens it without security warnings (macOS only asks once to confirm opening an app downloaded from the internet).

### Option B: with Claude Code (builds from source)

In Claude Code, run:

```
/plugin marketplace add kmandl/utter
/plugin install utter@utter
```

Then tell Claude: **Install Utter** (or in German: **Installier mir Utter**). It walks you through the rest.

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

**Downloaded version:** download the newest DMG from the [releases page](https://github.com/kmandl/utter/releases/latest) and replace the app in Applications. Your settings and permissions stay.

**Built from source:**

```bash
cd ~/utter && ./update.sh
```

This pulls the latest version and rebuilds. If you changed files in the folder, commit or discard those changes first.

## Cost and limits

Utter is free, and so is Groq's free tier. As of December 2026 (limits may change, see [console.groq.com](https://console.groq.com) for your current usage):

- **Speech recognition:** about 2,000 recordings and about 8 hours of audio per day
- **Text cleanup, prompt and translate:** roughly 200 dictations per day per model (each model has its own daily quota)

Pick the cleanup level under **Clean up text** in the menu bar (Off, Quality, Fast). When the Quality quota is used up, Utter switches to Fast automatically. If that one is used up too, it pastes the raw recognized text instead.

## Privacy

- Utter sends the following to Groq (`api.groq.com`) for processing: your **audio**, the **recognized text**, the **name of the frontmost app** (so the cleanup can match the context), your **language setting** (if not set to automatic) and the **terms from your dictionary** (as hints for recognition and cleanup). See Groq's privacy policy at [groq.com](https://groq.com).
- Recordings are **deleted from your Mac right after** they are processed. Leftover temporary recordings (for example after a crash) are cleaned up at the next launch.
- Exception: if a recording can't be sent (no internet, Groq busy, invalid key), it is **kept locally** in `~/Library/Application Support/Utter/Pending` (readable only by your user) until you send it, but **at most 7 days**. **Delete saved recordings** in the menu bar removes them right away.
- To insert the text, Utter briefly puts it on the clipboard, marked as private to this Mac and transient (so well-behaved clipboard managers and Universal Clipboard skip it), and then restores your previous clipboard.
- Your API key is stored in the **macOS Keychain** (service `com.kmandl.utter`), never in a file.
- No analytics, no tracking; no server other than Groq's API is contacted.
- Utter is a tool you run yourself with your own Groq account; the author does not receive or process any of your data. **Using it at work?** Before dictating confidential information or personal data about other people, check that you are allowed to send it to Groq.

## Disclaimer

**Disclaimer:** Utter is provided as is, without warranty of any kind, and you use it at your own risk. You are responsible for what you dictate and send to third-party services (Groq) and for complying with applicable laws and your employer's rules. See [LICENSE](LICENSE).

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
