<img src="docs/icon.png" width="64" height="64" alt="PhraseFlow icon">

# PhraseFlow

[简体中文](README.md) · English

**Offline voice dictation for macOS.**

Speak naturally and turn your words into text in any supported text field. Insert your dictation immediately, or review and edit it in a floating window before returning it to the original app.

[**Download for Mac (DMG)**](https://github.com/BurntRoses/PhraseFlow/releases/download/v1.1.8/PhraseFlow.dmg) · [Release notes](https://github.com/BurntRoses/PhraseFlow/releases/tag/v1.1.8) · [All releases](https://github.com/BurntRoses/PhraseFlow/releases)

Requires macOS 14 or later. Supports both Apple silicon and Intel Macs. A bilingual speech recognition model is included, so dictation works offline after installation.

<img src="docs/frost.png" width="472" alt="PhraseFlow floating dictation window">

## Features

- **Offline dictation:** Recognizes Chinese and English on your Mac, without sending your speech to a cloud recognition service.
- **Global shortcut:** Start dictation with Right Command and insert the result into the original text field. In messaging apps, PhraseFlow fills the draft without sending it.
- **Editable drafts:** Review the recognized text, correct individual words, and choose alternative spellings before inserting it.
- **Text refinement:** Choose from verbatim transcription, light cleanup, concise speech, or structured lists.
- **Personal vocabulary:** Add names and specialist terms, import vocabulary from TXT files, and retain confirmed corrections for future dictation. Blocklisted terms are deprioritized during recognition rather than deleted from the transcript.
- **History and audio review:** Edit saved transcripts and reprocess saved recordings using enhanced recognition.
- **Optional recognition models:** Download additional models in Settings and use them offline once installed.

## Installation

1. Download the DMG from the link above.
2. Open the disk image and drag the app into Applications.
3. Eject the disk image and open PhraseFlow from Applications.
4. Follow the onboarding instructions to grant the necessary permissions.

When upgrading, quit the running app before replacing it in Applications.

You can also ask your coding agent to download and install PhraseFlow from https://github.com/BurntRoses/PhraseFlow.

## Dictation

Right Command (⌘) is the default shortcut.

| Mode | How to use |
| --- | --- |
| Direct insertion | Tap Right Command to start recording. Tap it again to stop and insert the text. |
| Review before insertion | Hold Right Command while speaking and release it to review the draft. Edit the text if needed, then tap Right Command to insert it, or click × to discard it. |

### Text refinement

Choose a processing mode that fits what you are writing:

| Mode | Purpose |
| --- | --- |
| Verbatim | Preserve the original wording and tone. |
| Light cleanup | Remove hesitations and unnecessary repetition. |
| Concise speech | Trim redundant conversational phrases. |
| Structured lists | Organize spoken instructions or ideas into points. |

PhraseFlow uses context and vocabulary to help resolve homophones, names and technical terms. Where multiple spellings are plausible, you can choose the intended one. Spelled-out abbreviations such as `P D F` are combined into `PDF`.

### History and vocabulary

If audio retention is enabled, you can run enhanced recognition on a previous recording. Edit a transcript in History to compare deletions and additions before saving your changes.

<img src="docs/history-review.png" width="720" alt="Transcript review with highlighted deletions and additions">

Add personal vocabulary manually or import a TXT file. Built-in vocabulary covers everyday life and travel, science and technology, and the humanities and society.

## Settings

### Permissions and history

PhraseFlow requests three macOS permissions:

- **Microphone:** Records speech for recognition.
- **Accessibility:** Inserts text into other applications.
- **Input Monitoring:** Detects the global dictation shortcut.

If macOS asks you to quit and reopen the app, follow the prompt. If Accessibility or Input Monitoring stops working after an update, use the option to request permissions again in the update notes or in Settings.

<img src="docs/update-permissions.png" width="720" alt="Permissions and history settings">

Transcript and audio retention can be enabled or disabled separately.

### Recognition models

The installer includes the balanced dictation model. Other models are available as optional downloads in Settings.

<img src="docs/models.png" width="670" alt="Local speech recognition models">

### About and updates

Check for updates, visit the project repository, or share the project from Settings → About.

<img src="docs/about.png" width="720" alt="About and software update settings">

## Privacy and source code

Speech recognition runs locally on your Mac. Recordings, transcripts and personal vocabulary remain on your device. Dictation does not require an internet connection; downloading additional models and checking for updates do.

The source code is publicly available for inspection and local builds.

[Source code](源码/) · [Build script](源码/构建.command) · [Third-party notices](源码/Resources/Licenses)

## If macOS prevents the app from opening

The current release has not been notarized by Apple. On first launch, macOS Gatekeeper may display a warning such as **“the app is damaged and can't be opened”** or **“the developer cannot be verified.”** These messages can result from security checks on downloaded, unnotarized software; they do not necessarily indicate that the app is damaged.

Only proceed if you obtained the app from this project's official GitHub release page and trust the download. The source code is public, and speech recognition and personal data processing take place locally.

**Option 1: Allow the app in System Settings (recommended)**

1. Try opening the installed app once and dismiss the alert.
2. Go to **System Settings → Privacy & Security**.
3. Under Security, click **Open Anyway**, if available, and confirm.

**Option 2: Use Terminal**

If the system settings option is unavailable and you have verified the download's source, open Terminal and run:

```bash
xattr -dr com.apple.quarantine "/Applications/如流.app"
```

The command assumes the app is installed in Applications under its original name, `如流.app`. It removes the quarantine attribute from this app only; it does not disable Gatekeeper system-wide. Reopen the app afterward.

If macOS still reports damage, download a fresh copy from the official release page. Do not override an explicit malware warning.

[Apple Support: Safely open apps on your Mac](https://support.apple.com/en-us/102445)
