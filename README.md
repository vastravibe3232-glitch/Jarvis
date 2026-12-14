# J.A.R.V.I.S. OS

Stark-style tactical HUD assistant for Android (`com.jarvis.hud`). Voice in, Claude as the brain, native device actions out.

## Build the APK in the cloud

1. Create a GitHub repository and push this whole folder, including the hidden `.github` directory.
2. Open the repository's **Actions** tab. The **Build J.A.R.V.I.S. OS APK** workflow runs on every push (or start it with **Run workflow**).
3. When it finishes, open the run and download **jarvis-os-release-apk** from **Artifacts**. Inside is `app-release.apk`.
4. Copy it to the phone and install it (allow installs from unknown sources when asked).

The workflow generates the Gradle scaffolding with `flutter create`, keeps the hand-written `AndroidManifest.xml` and `MainActivity.kt`, sets the application ID to `com.jarvis.hud` and minSdk to 26, then runs `flutter build apk --release`. The APK is signed with the debug key, which is fine for installing on your own phone.

## First launch

1. Open **CONFIG**, paste your Anthropic API key, and tap **TEST LINK**. The key is stored in Android Keystore-backed encrypted storage.
2. Optional: set your default country code (for example `91`) so local phone numbers work with WhatsApp, and choose the model (Haiku is fastest, Sonnet and Opus are smarter).
3. Allow the microphone, location, camera and contacts prompts as features need them.

## Controls

| Control | Action |
| --- | --- |
| Tap the reactor core | Push-to-talk. Tap again to finish early. Tap while it is thinking or speaking to interrupt. |
| Hold the reactor core, or **WAKE** | Arm the wake-word loop. Say "Jarvis, ..." while the app is open and on screen. |
| **TYPE** | Enter a command by keyboard. |
| **SCAN** | Camera scanner: analyse, read text or identify objects with Claude Vision. |
| **VAULT** | Browse, add and erase saved memory. |
| **CONFIG** | API key, model, address style, country code, direct dial. |

## Things to say

- "Open Spotify." / "Navigate to the airport." / "Search YouTube for lo-fi beats."
- "Message Priya on WhatsApp that I'm running ten minutes late." (opens a draft; you press send)
- "Call Mum." / "Text Rahul that I'll call back."
- "Torch on." / "Set brightness to forty percent." / "Volume to sixty."
- "Wake me at six thirty." / "Timer for twelve minutes."
- "What am I looking at?" or "Read this." (opens the scanner)
- "Remember that my gym days are Monday, Wednesday and Friday."
- "Create a macro called movie mode: set brightness to ten percent, volume to seventy and open Netflix." Then just say "movie mode".

## Android limits worth knowing

- Speech recognition and the wake-word loop only run while the app is in the foreground. Android does not allow ordinary apps to keep the microphone in the background.
- Some phones play a system beep each time speech recognition restarts, which is more noticeable in wake-word mode.
- Screen brightness changes apply while J.A.R.V.I.S. is open; the phone's own brightness setting is left alone.
- WhatsApp and SMS messages open pre-filled. The final send tap stays with you.
- Calls open the dialer by default. Turn on **DIRECT DIAL** in CONFIG to place them immediately.
- The language model receives your question, a one-line device status (battery, network, location rounded to roughly 100 m) and your saved memory with each request.
