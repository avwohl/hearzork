# HearZork

A voice-controlled Z-machine interpreter for iOS and macOS, designed for visually impaired players. Play classic interactive fiction games like Zork entirely by voice.

## Overview

HearZork is a full Z-machine interpreter with on-device speech recognition and text-to-speech. No touch, keyboard, or screen required — though a large-text console is available when you want it.

The app includes a built-in game catalog with 20 classic and community games ready to download and play. You can also import your own `.z3`, `.z5`, `.z8` files from the local file system or a URL.

## Features

- **Full voice control**: Speak commands, hear the game read aloud. On-device speech recognition via Apple's Neural Engine — no data leaves your device.
- **Game vocabulary boosting**: Extracts the Z-machine dictionary table and feeds it to the speech recognizer, dramatically improving recognition of game-specific words.
- **Edit-distance correction**: Post-processes recognized speech against the game vocabulary to fix near-misses.
- **Adjustable large-text console**: Monospaced text output with font sizes up to 72pt.
- **Voice-only mode**: Hide the console entirely for a fully audio experience.
- **Meta voice commands**: "repeat", "louder", "quieter", "faster", "slower", "bigger text", "smaller text", "show console", "hide console".
- **Built-in game catalog**: Browse and download 20 games (Zork I–III, Enchanter, Planetfall, Curses, Photopia, and more).
- **Import from anywhere**: Local file picker or paste a URL.
- **Z-machine versions 1–5, 7, 8**: All versions except V6 (graphics-dependent).

## Status

**Interpreter (solid):**
- Passes the Czech compliance test suite on all four versions (V3/V4/V5/V8) — 0 failures
- Runs Zork I, Curses, Anchorhead, Dreamhold, and many other games
- Full opcode coverage: arithmetic, logic, objects, text, I/O, indirect references, undo
- Correct Z-text decoding with abbreviations, custom alphabets, and ZSCII escapes

**Voice (working):**
- SFSpeechRecognizer with `requiresOnDeviceRecognition` (A12+ Neural Engine)
- AVSpeechSynthesizer with configurable rate, pitch, and volume
- Dictionary-boosted `contextualStrings` for game vocabulary
- Levenshtein edit-distance post-correction

**UI (complete):**
- SwiftUI, cross-platform iOS 17+ and macOS 14+
- Game catalog with one-tap download and SHA-256 verification
- Status bar, upper window, scrollable output, text input
- Full VoiceOver accessibility labels and hints throughout

## Building

### Prerequisites

```bash
# Xcode 15+ with iOS 17 / macOS 14 SDK
xcode-select --install

# XcodeGen (project generation)
brew install xcodegen
```

### Build

```bash
git clone https://github.com/avwohl/hearzork.git
cd hearzork
xcodegen generate
open HearZork.xcodeproj
```

Select **HearZork_iOS** or **HearZork_macOS** and build. The first build takes about a minute.

## Documentation

- [docs/development.md](docs/development.md): implementation status, running the tests, and the project structure.
- [docs/game-catalog.md](docs/game-catalog.md): the games in the built-in catalog.
- [docs/plan.md](docs/plan.md): the original project plan.
- [docs/recognition-system.md](docs/recognition-system.md): the speech recognition pipeline.
- [docs/voice-redesign.md](docs/voice-redesign.md): the voice system redesign.

## Related Projects

- [zorkie](https://github.com/avwohl/zorkie) — Python compiler for the Infocom ZIL language and the ZILF dialect. It writes Z-machine story files.
- [z2js](https://github.com/avwohl/z2js) — Python compiler for interactive fiction. It compiles Z-machine story files to JavaScript, and it supports versions 1 through 8.
- [zwalker](https://github.com/avwohl/zwalker) — Walkthrough generator and test runner for Z-machine interactive fiction. It has a CZECH-compliant interpreter, an AI solver, and a replay harness.

## License

GPL-3.0 — see [LICENSE](LICENSE).

## Privacy

HearZork does not collect any personal data. Speech recognition runs entirely on-device. See [PRIVACY.md](PRIVACY.md).

## Acknowledgments

- Z-Machine Standards Document v1.1 by Graham Nelson
- Czech test suite by Amir Karger
- Games sourced from the [Interactive Fiction Archive](https://ifarchive.org)
- The Interactive Fiction community at [intfiction.org](https://intfiction.org)
