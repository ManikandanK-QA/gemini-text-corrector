# Gemini Text Corrector for macOS

A menu bar app that fixes spelling, grammar and punctuation in **any** text field on macOS. Select text, press `⌥⇧G`, and the corrected text is pasted back in place.

Works in Mail, Slack, Notion, VS Code, Google Docs, Xcode, Terminal — anything that supports copy and paste. There is no window to manage and no browser tab to switch to.

[![CI](https://github.com/ManikandanK-QA/gemini-text-corrector/actions/workflows/ci.yml/badge.svg)](https://github.com/ManikandanK-QA/gemini-text-corrector/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey)

## How it works

```
⌥⇧G
 ├─ save your clipboard
 ├─ copy the selected text (⌘C)
 ├─ send it to the Gemini API with an editing prompt
 ├─ paste the result over the selection (⌘V)
 └─ restore your clipboard
```

The correction keeps your tone, formatting, line breaks and Markdown — it is an editor, not a rewriter. If Gemini returns identical text, nothing is pasted and the popover tells you so.

## Features

- **Global hotkey** — `⌥⇧G` from any app, no focus stealing.
- **Menu bar only** — no Dock icon, no window (`LSUIElement`).
- **Clipboard is preserved** — whatever you had copied is put back afterwards.
- **Model fallback** — tries several Gemini flash models in order and only falls back on retryable failures (400/403/404/429/503), never on an invalid API key.
- **Editable prompt** — tune the correction instructions in the popover; the default preserves tone and Markdown.
- **Safe abort** — if you switch apps while the request is in flight, the paste is cancelled instead of landing in the wrong window.
- **Keychain storage** — your API key is stored as a Keychain item, not in a plaintext preferences file.

## Requirements

| | |
| --- | --- |
| macOS | 14 Sonoma or newer |
| Xcode | 16 or newer |
| Gemini | an API key from [Google AI Studio](https://aistudio.google.com/apikey) (free tier works) |

## Build and run

```bash
git clone https://github.com/ManikandanK-QA/gemini-text-corrector.git
cd gemini-text-corrector
open GeminiCorrector.xcodeproj
```

Press **⌘R**. The app has no Dock icon — look for the ✨ / 🪄 icon in the menu bar.

From the command line:

```bash
xcodebuild -project GeminiCorrector.xcodeproj \
           -scheme GeminiCorrector \
           -configuration Release \
           -destination 'platform=macOS' \
           build
```

## First-run setup

1. Click the wand icon in the menu bar.
2. Paste your Gemini API key (the **Paste** button reads it straight from the clipboard) and press Enter.
3. Click **Grant** next to "Accessibility access needed" and enable the app in
   **System Settings → Privacy & Security → Accessibility**. This is required to send `⌘C` / `⌘V` to other apps.
4. Select some text anywhere and press `⌥⇧G`.

The popover shows the result of the last correction, or the exact error if something failed.

## Configuration

| Setting | Where | Default |
| --- | --- | --- |
| API key | Popover → Gemini API Key | empty |
| Correction prompt | Popover → Correction Prompt | "You are a copy editor…" |
| Hotkey | `HotKeyManager.swift` | `⌥⇧G` |

The prompt and the API key survive relaunches. The key lives in the Keychain; the prompt in `UserDefaults`.

To change the hotkey, edit `HotKeyManager.register()`:

```swift
let modifiers = UInt32(optionKey | shiftKey)
RegisterEventHotKey(UInt32(kVK_ANSI_G), modifiers, ...)
```

## Project structure

```
GeminiCorrector/
├── GeminiCorrectorApp.swift   # @main, AppState, menu bar popover
├── GeminiService.swift        # Gemini REST client + model fallback
├── TextReplacer.swift         # Accessibility check, copy/paste, clipboard restore
├── HotKeyManager.swift        # Carbon global hotkey
├── KeychainStore.swift        # Keychain wrapper for the API key
└── Assets.xcassets
```

There is no third-party dependency: the API client is a small `URLSession` wrapper around `generateContent`.

## Privacy

- The selected text is sent to `generativelanguage.googleapis.com` and nowhere else.
- Nothing is logged, stored or analysed locally; the app keeps no history.
- The API key is sent in the `x-goog-api-key` header over HTTPS and stored in the Keychain.
- The app is unsandboxed because it needs Accessibility access to simulate `⌘C` / `⌘V`.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| "Accessibility permission is required" | Enable the app under Privacy & Security → Accessibility, then relaunch. |
| "No selected text was found" | The focused app did not respond to `⌘C`; select text in a normal editable field. |
| "Gemini API error: API key not valid" | Re-paste the key — it is validated before any model fallback happens. |
| Nothing happens on `⌥⇧G` | Another app may own that shortcut. Change it in `HotKeyManager.swift`. |
| Correction is pasted into the wrong app | The app aborts if the frontmost app changes mid-request; try again without switching windows. |

## License

MIT © Manikandan Kandasamy
