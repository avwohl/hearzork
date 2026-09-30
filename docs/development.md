# Development: Status, Tests, and Project Structure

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

## Running tests

```bash
xcodebuild test -project HearZork.xcodeproj -scheme HearZorkTests \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

25 tests covering memory, text encoding, dictionary lookup, game execution, and the Czech compliance suite.

## Project Structure

```
hearzork/
├── HearZork/
│   ├── App/              Entry point (HearZorkApp.swift)
│   ├── ZMachine/         Z-machine interpreter core
│   │   ├── Memory.swift       Memory model, packed addresses, save/restore
│   │   ├── Header.swift       64-byte header parsing
│   │   ├── TextDecoder.swift  Z-text decoding and encoding
│   │   ├── ObjectTable.swift  Object tree, attributes, properties
│   │   ├── Dictionary.swift   Dictionary parsing, tokenization, lookup
│   │   ├── Instruction.swift  Instruction decoder (all four forms)
│   │   ├── Processor.swift    Execution engine, all opcodes
│   │   └── IOSystem.swift     I/O protocol and test harness
│   ├── Voice/            Speech recognition and text-to-speech
│   │   ├── SpeechInput.swift  SFSpeechRecognizer, vocabulary boosting
│   │   └── SpeechOutput.swift AVSpeechSynthesizer, rate/pitch control
│   ├── Model/            Game catalog, downloader, storage
│   └── UI/               SwiftUI views
│       ├── LibraryView.swift  Catalog browser, import, game list
│       ├── ConsoleView.swift  Game console, voice indicator
│       ├── AboutView.swift    About screen with GitHub link
│       └── GameViewModel.swift Bridges Z-machine, UI, and voice
├── Tests/                Unit and compliance tests
├── games.xml             Game catalog manifest (20 games)
├── project.yml           XcodeGen project definition
├── PRIVACY.md            Privacy policy
└── LICENSE               GPL-3.0
```
