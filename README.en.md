<img src="docs/icon.png" width="64" height="64" alt="PhraseFlow icon">

# PhraseFlow

[简体中文](README.md) · English

**Offline dictation that learns your vocabulary.**

PhraseFlow brings offline Chinese and English voice typing to macOS and Windows. Start speaking at the cursor with a shortcut, then insert your words immediately or review them first. Context-aware corrections, a personal vocabulary, and dictation memory help PhraseFlow become familiar with the names and specialized terms you use, reducing repeated corrections.

From everyday messages and emails to work documents, academic writing, and coding assistance, recognition, text refinement, and personalized memory all run locally.

| Platform | Download | Guide |
| --- | --- | --- |
| macOS 14+ · Apple silicon and Intel | [Mac disk image (DMG)](https://github.com/BurntRoses/PhraseFlow/releases/download/v1.2.3/PhraseFlow.dmg) | [Release notes](https://github.com/BurntRoses/PhraseFlow/releases/tag/v1.2.3) |
| Windows 11 · x64 | [Windows portable ZIP](https://github.com/BurntRoses/PhraseFlow/releases/download/windows-v1.2.3/PhraseFlow-Windows-x64-portable.zip) | Extract the entire ZIP and open `PhraseFlow.exe`. [Windows guide (中文)](Windows/README.md) |

Both editions include the bilingual offline model. The shortcuts, permissions and installation steps below are for macOS.

<img src="docs/frost.png" width="472" alt="PhraseFlow floating dictation window">

## Features

### Dictation memory that adapts to your vocabulary

Names, places, project titles, and specialist terms are often difficult for general-purpose speech recognition models. PhraseFlow provides three complementary personalization mechanisms:

- **Remember corrections:** Correct a recognition error in the floating window or history, and PhraseFlow can learn from the confirmed edit. The first correction becomes a candidate spelling; automatic application requires confirmation in separate recordings and a matching context. For example, correcting the Chinese homophone for an algal bloom can help PhraseFlow recognize the intended technical term in later discussions about algae.
- **Collect frequently used words:** Build a personal vocabulary from distinctive words in saved dictation. Ordinary candidates need support from at least three independent dictation sessions, while deliberately confirmed words can be collected sooner. Recent usage and explicit confirmations receive higher priority.
- **Connect consecutive dictations:** When transcript retention and context linking are enabled, consecutive dictations in the same application within three minutes can refer to the preceding passage, helping maintain consistent names and terminology.

Each mechanism can be configured independently. Review, delete, or clear learned corrections, and remove collected words from your personal vocabulary.

### Context-aware corrections and vocabulary

PhraseFlow uses recognition results, pronunciation, context, and vocabulary to help distinguish homophones, proper names, and specialist terms. When the evidence is insufficient, it offers alternative spellings for review. Apply individual or multiple suggestions, or undo a correction. Spelled-out abbreviations such as `P D F` are combined into `PDF`.

- **Built-in vocabulary:** Everyday life, place names, natural sciences, engineering and technology, humanities and arts, and civic affairs.
- **Personal vocabulary:** Add names, project titles, specialist terms, and their pronunciations.
- **Vocabulary import:** Import common text and tabular dictionaries, Rime dictionaries, and macOS text replacement files, with a preview before importing.
- **Blocklist:** Reduce the likelihood of recognizing specified terms without deleting them from existing text.

### Global dictation and floating review

Start dictating directly in a supported text field without switching to PhraseFlow. The floating window displays recognition results as you speak. Right Command (⌘) is the default shortcut.

| Mode | How to use |
| --- | --- |
| Direct insertion | Tap Right Command to start dictation. Tap again to stop and insert the text at the original cursor. |
| Review before insertion | Hold Right Command while speaking. Release to review, edit the text or choose alternative spellings, then tap Right Command to insert or click × to discard. |

Customize the shortcut, key behavior, and automatic insertion. In messaging apps, PhraseFlow fills the draft without sending it. You can also revise a finalized passage: PhraseFlow attempts to replace text in the original field only when the original location and passage can be verified; otherwise, it updates only its own finalized text.

Start in a text field and PhraseFlow remembers it, even if you click into another window before stopping. Supported native editors can receive text in the background. For supported web editors, PhraseFlow restores the original window and field. If you start without a field, click into one before pressing the stop key. If the original window closes or the field cannot be verified, you can copy the draft from PhraseFlow.

### Four text refinement modes

Turn speech into writing while keeping control over how much the wording changes.

| Mode | Purpose |
| --- | --- |
| Verbatim | Preserve the original words, fillers, repetitions, and self-corrections. |
| Light cleanup | Remove hesitations and unintended repetition for smoother prose. |
| Concise speech | Further remove redundant conversational phrases. |
| Structured lists | Number spoken steps or format several complete statements as a list. |

Context-aware vocabulary correction can be disabled independently of text refinement.

### Enhanced recognition and history review

With audio retention enabled, replay current or past recordings and run enhanced recognition. Deeper decoding and acoustic evidence help recheck a passage without dictating it again.

Choose a refinement level per history entry. Reformat saved text or regenerate it from retained audio, then compare and save the result. New entries retain the text before formatting. Older entries start from the text they still hold.

Edit transcripts, choose alternative spellings, and undo corrections in History. Red strikethroughs and green additions show exactly what changed before you save. Eligible corrections can also contribute to dictation memory.

<img src="docs/history-review.png" width="720" alt="Transcript review with highlighted deletions and additions">

### Customizable floating window

Turn off the floating window in Settings → Floating Window to dictate directly with your usual shortcut. Turning it back on restores your review preferences.

Preview and adjust the palette, gradient, material, transparency, width, font size, corner radius, and screen position. Customize the waveform, glow, animated edge, revision marks, and how long finalized text remains visible.

### Five local recognition models

The balanced model is bundled. Download other models as needed and switch according to latency, sentence length, recognition requirements, and device performance.

| Model | Characteristics |
| --- | --- |
| Balanced dictation | Bundled bilingual model balancing responsiveness and recognition. |
| Fast dictation | Bilingual model prioritizing responsiveness. |
| Long-utterance dictation | Bilingual model that processes longer speech segments before displaying text. |
| Full-precision bilingual dictation | Full-precision Chinese and English model with higher memory usage. |
| Large Mandarin model | Zipformer XL for Mandarin; more computationally demanding and not intended for mixed Chinese-English speech. |

<img src="docs/models.png" width="670" alt="Local recognition model management">

## Installation

1. Download the DMG from the link above.
2. Open the disk image and drag the app into Applications.
3. Eject the disk image and open PhraseFlow from Applications.
4. Follow the onboarding instructions to grant the necessary permissions.

When upgrading, quit the running app before replacing it in Applications.

You can also give your coding agent the following instruction:

```text
Download and install PhraseFlow for Mac from https://github.com/BurntRoses/PhraseFlow.
```

## System permissions and updates

On first launch, grant Microphone (record speech), Accessibility (insert text in other apps), and Input Monitoring (detect the global shortcut). The practice field in onboarding does not record audio or insert text into other apps.

If macOS asks you to quit and reopen the app, follow the prompt. If Accessibility or Input Monitoring stops working after an update, use the option to request permissions again in the update notes or under Settings → Permissions and History. There is no need to remove the old entry manually.

<img src="docs/update-permissions.png" width="720" alt="Permissions and history settings">

Check for updates, visit the repository, or share the project from Settings → About.

<img src="docs/about.png" width="720" alt="About and software update settings">

## Local processing and privacy

PhraseFlow uses sherpa-onnx to recognize speech on your Mac. Text refinement, personal vocabulary, and dictation memory are also processed locally. Daily dictation works without an internet connection or a cloud speech recognition account. Network access is needed for tasks such as model downloads and update checks.

Transcript and audio retention can be configured independently, including retention limits. Long recordings are saved in sections; optionally shorten extended silence in saved recordings while recognition continues to use the complete audio. You remain in control of your vocabulary and learned corrections.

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
