# Development

## Voice turns

HearZork uses one audio engine for the library and the game.
The engine requests acoustic echo cancellation when the audio route supports voice processing.
The engine keeps the microphone tap active. Only the current recognition request receives samples.

1. The interpreter sends screen updates in order. The console applies the updates at each prompt and at exit.
2. HearZork reads the response. The transcript includes the player command, but the narration omits the command.
3. HearZork waits for the end of synthesis and all playback callbacks from `AVAudioPlayerNode` (`.dataPlayedBack`).
4. The recognizer receives a new request. HearZork removes older samples from the first microphone buffer.
5. A short tone signals that the microphone accepts commands.
6. A final result ends the request. If the partial text stays the same, HearZork asks for a final result.
7. Silence returns to the same prompt. After a recognition error, HearZork tries once more without the custom model. A second error restores the console and keyboard.

The recognizer requires on-device US English for every request, including the library and diagnostics.
HearZork supplies dictionary words as hints while Apple prepares a custom language model.
If preparation fails, the hints remain available. The parser truncates each word for dictionary lookup.
HearZork passes full words to the parser without automatic correction.

A canceled turn discards partial text. Each recognition and playback callback identifies a specific request.
A late callback cannot finish a new turn. Voice mode also supports single-key input and the final game message.

## Limitations

- Speak after the tone. Speech during narration cannot interrupt playback.
  Use **Skip narration** or the VoiceOver two-finger double-tap.
- Save and restore to disk, timed input interrupts and V6 graphics remain unavailable.
  The interpreter implements the separate undo instructions.
- The app reads Z-code from Blorb archives. The app ignores images and other media.
  Extract ZIP archives before import.
- Echo cancellation, speech accuracy and VoiceOver behavior need tests on a physical device.
  See [Voice play](voice-play.md) for the device checks.

## Build and test

Install Xcode and XcodeGen. Run the commands from the HearZork directory.
Use the installed simulator name in place of `SIMULATOR_NAME`.

```bash
xcodegen generate
xcrun simctl list devices available
xcodebuild test -project HearZork.xcodeproj -scheme HearZork_iOS \
  -destination 'platform=iOS Simulator,name=SIMULATOR_NAME'
xcodebuild build -project HearZork.xcodeproj -scheme HearZork_iOS \
  -destination 'platform=macOS,variant=Mac Catalyst' CODE_SIGNING_ALLOWED=NO
```

The iOS scheme includes the test target. The test bundle contains the fixtures in `Tests/Fixtures`.
Some tests also read files from `../zwalker/games/zcode`. XCTest skips absent optional stories.

The tests cover Czech V3, V4, V5 and V8, Praxix, StrictZ, memory, text and input.
The voice tests supply commands as text. A separate test connects a real speech synthesizer to a simulated speaker.
The Adventure test runs from the initial question through quit and return to the library.

## Test related projects

Place [Zorkie](https://github.com/avwohl/zorkie) and [ZWalker](https://github.com/avwohl/zwalker) next to HearZork.
Run the replay tool with Python 3 and `swiftc` available.

```bash
python3 Tools/check_stories.py
```

The tool builds the Swift interpreter in a temporary directory.
Zorkie compiles Microquest, Mazekey and Reactor from ZWalker sources.
HearZork replays the walkthrough for each game and checks each `WIN_TEXT` expression.

The second check runs the ZWalker command sequence against local stories in separate processes.
Each run must produce text and stop at input or exit within five seconds.
The tool reads the story inside a ZIP file if the archive contains one story.
A successful probe does not establish that the player can finish a game.

## Results on 2026-12-22

The iOS release build and Mac Catalyst build passed without code signing.
All 46 simulator tests passed with the local ZWalker checkout.
All 161 story probes passed. The three Zorkie builds reached the expected wins.

The simulator could not initialize the custom speech model.
The tests did not measure microphone input, speaker echo or VoiceOver on a physical device.

## Project structure

- `HearZork/App` starts the SwiftUI app.
- `HearZork/Model` handles the catalog, downloads, SHA-256 checks and storage.
- `HearZork/UI` contains the library, console, VoiceOver actions and interpreter interface.
- `HearZork/Voice` handles audio, recognition, narration, voice commands and diagnostics.
- `HearZork/ZMachine` contains the interpreter and the scripted input interface.
- `Tests/ZMachineTests` contains the XCTest suite.
- `Tools` contains the replay tool and the Swift entry point.
- `games.xml` supplies the local catalog before the network request finishes.
- `project.yml` defines the Xcode project and microphone entitlement.
