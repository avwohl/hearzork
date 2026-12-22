# HearZork

A voice-controlled Z-machine interpreter for iOS and macOS, designed for visually impaired players.

HearZork reads game text aloud and accepts spoken commands or keyboard input.
The app runs on iOS, iPadOS and Mac Catalyst. Voice mode requires on-device
English speech recognition. The console has adjustable text up to 72 points.

## Play by voice

1. Allow access to the microphone and speech recognition.
2. Wait for the tone before each command.
3. Say “browse” or “my games.”
4. Say a game title or a number, such as “game two.”
5. After a download, say the same title or number again.
6. In the game, try “look,” “repeat” or “voice help.”

You can also import Z-machine stories from a file or URL.
HearZork accepts versions 1–5, 7 and 8, including Z-code in Blorb archives.
See [Voice play](docs/voice-play.md) for VoiceOver controls and the microphone test.

## Building

### Prerequisites

Install Xcode with Swift 6 and an iOS SDK. Install XcodeGen with Homebrew.

```bash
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

Select the **HearZork_iOS** scheme. Choose an iOS device or **My Mac (Mac Catalyst)**. Build and run the app.

## Documentation

- [Development](docs/development.md) covers tests, implementation and limitations.
- [Game catalog](docs/game-catalog.md) lists games for download.
- [Original project plan](docs/plan.md)
- [Speech recognition proposal](docs/recognition-system.md)
- [Voice redesign proposal](docs/voice-redesign.md)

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
