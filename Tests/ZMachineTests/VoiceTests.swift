import AVFoundation
import XCTest
@testable import HearZork

@MainActor
private final class ScriptedVoice: VoiceChannel {
    var answers: [String] = []
    var spoken: [String] = []
    var holdSpeech = false
    var held: CheckedContinuation<Void, Never>?
    var requests = 0
    var cancellations = 0

    func speak(_ text: String) async {
        spoken.append(text)
        if holdSpeech {
            await withCheckedContinuation { held = $0 }
        }
    }

    func listen() async -> String? {
        requests += 1
        return answers.isEmpty ? nil : answers.removeFirst()
    }

    func cancelTurn() {
        cancellations += 1
        held?.resume()
        held = nil
    }
}

@MainActor
private final class BufferedPlayer: SpeechPlayer {
    let isConfigured = true
    let playerFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    var callbacks: [@Sendable () -> Void] = []
    var frames = 0

    func play(_ buffer: AVAudioPCMBuffer, onPlayback: @escaping @Sendable () -> Void) {
        XCTAssertEqual(buffer.format, playerFormat)
        frames += Int(buffer.frameLength)
        callbacks.append(onPlayback)
    }

    func stopPlayback() { callbacks.removeAll() }
}

@MainActor
final class VoiceTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition())
    }

    func testNeverListenDuringNarrationOrAfterCancellation() async throws {
        let channel = ScriptedVoice()
        channel.holdSpeech = true
        channel.answers = ["north"]
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.isRunning = true
        vm.print("Go north.")
        let line = Task { await vm.readLine(maxChars: 64) }
        try await waitUntil { channel.held != nil }
        XCTAssertEqual(channel.requests, 0)
        vm.stopGame()
        let result = await line.value
        XCTAssertEqual(result, "")
        XCTAssertFalse(vm.isWaitingForInput)
        XCTAssertEqual(channel.requests, 0)
        XCTAssertEqual(channel.cancellations, 1)
    }

    func testSilenceRepeatStatusAndReservedWords() async throws {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.isRunning = true
        channel.answers = ["", "", "", "", "Repeat.", "voice status", "slower", "Game command Repeat."]
        vm.showStatusBar(location: "Cave", rightSide: "Score 1")
        vm.print("A room.\nSecond line.\n3\n4\n5\n6\n>")
        let line = await vm.readLine(maxChars: 64)
        XCTAssertEqual(line, "repeat")
        XCTAssertEqual(channel.requests, 8)
        XCTAssertEqual(channel.spoken[0], channel.spoken[5])
        XCTAssertEqual(channel.spoken.last, "Cave. Score 1")
        channel.answers = ["LOOK"]
        vm.eraseWindow(0)
        vm.print("A short prompt>")
        let next = await vm.readLine(maxChars: 64)
        XCTAssertEqual(next, "look")
        XCTAssertEqual(channel.spoken.last, "A short prompt")
    }

    func testSingleKeyMenuNeedsNoTouch() async throws {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.isRunning = true
        vm.splitWindow(lines: 1)
        vm.printToUpper("A. Start")
        channel.answers = ["open door", "letter A", "space", "Yes", "enter"]
        for code: UInt8 in [97, 32, 121, 13] {
            let key = await vm.readChar()
            XCTAssertEqual(key, code)
        }
        XCTAssertTrue(channel.spoken.first?.contains("A. Start") == true)
        XCTAssertEqual(channel.requests, 5)
        XCTAssertNil(VoiceCommand.key("open door"))
        XCTAssertEqual(VoiceCommand.key("Bravo"), 98)
        XCTAssertEqual(VoiceCommand.key("three"), 51)
        XCTAssertEqual(VoiceCommand.key("down arrow"), 130)
        XCTAssertEqual(VoiceCommand.key("no"), 110)
    }

    func testDeclineExitKeepsPromptAndConfirmationConsumesNoGameCommand() async {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.isRunning = true
        channel.answers = ["back to library", "no", "north", "back to library", "yes"]
        var returned = false
        vm.onReturnToLibrary = { returned = true }
        let line = await vm.readLine(maxChars: 64)
        XCTAssertEqual(line, "north")
        XCTAssertFalse(returned)
        _ = await vm.readChar()
        XCTAssertTrue(returned)
        XCTAssertFalse(vm.isWaitingForChar)
        XCTAssertFalse(vm.isRunning)
    }

    func testUpperMenuSurvivesClearWithoutUnsplit() async {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.isRunning = true
        channel.answers = ["one", "enter"]
        vm.splitWindow(lines: 2)
        vm.eraseWindow(-2)
        vm.printToUpper("First\nSecond")
        _ = await vm.readChar()
        XCTAssertTrue(channel.spoken.first?.contains("First. Second") == true)
        vm.eraseWindow(-1)
        _ = await vm.readChar()
        XCTAssertEqual(vm.upperWindowLines, 0)
        XCTAssertFalse(channel.spoken.last?.contains("First") == true)
    }

    func testFailureRestoresTextAtSamePrompt() async throws {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        vm.showConsole = false
        vm.isRunning = true
        let line = Task { await vm.readLine(maxChars: 64) }
        try await waitUntil { !vm.voiceMode }
        XCTAssertTrue(vm.isWaitingForInput)
        XCTAssertTrue(vm.showConsole)
        vm.submitInput("East")
        let result = await line.value
        XCTAssertEqual(result, "east")
    }

    func testAdventureFromFirstQuestionToQuit() async throws {
        let channel = ScriptedVoice()
        let vm = GameViewModel(voice: VoiceCoordinator(), channel: channel)
        vm.voiceMode = true
        channel.answers = ["No", "East.", "look", "Quit", "Yes", "back to library"]
        var returned = false
        vm.onReturnToLibrary = { returned = true }
        try vm.loadGame(from: TestFixtures.url("advent.z3"))
        defer { vm.stopGame() }
        try await waitUntil { returned }
        let speech = channel.spoken.joined(separator: "\n").lowercased()
        XCTAssertTrue(speech.contains("instructions"))
        XCTAssertTrue(speech.contains("inside building") || speech.contains("well house"))
        XCTAssertTrue(speech.contains("game over"))
        XCTAssertTrue(channel.answers.isEmpty)
    }

    func testSynthesisWaitsForSpeakerAndIgnoresOldCallbacks() async throws {
        let player = BufferedPlayer()
        let output = SpeechOutput()
        output.audio = player
        let first = Task { await output.speakAndWait("Open the door.") }
        try await waitUntil { player.frames > 1000 }
        let stale = try XCTUnwrap(player.callbacks.first)
        XCTAssertTrue(output.isSpeaking)
        output.stop()
        await first.value
        let next = Task { await output.speakAndWait("Go north.") }
        try await waitUntil { !player.callbacks.isEmpty }
        stale()
        await Task.yield()
        XCTAssertTrue(output.isSpeaking)
        let deadline = ContinuousClock.now + .seconds(5)
        while output.isSpeaking && ContinuousClock.now < deadline {
            for callback in player.callbacks { callback() }
            player.callbacks.removeAll()
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(output.isSpeaking)
        output.stop()
        await next.value
    }

    func testPlaybackWaitsForAllBuffersAndEndMarker() {
        var progress = PlaybackProgress()
        progress.scheduled()
        progress.scheduled()
        progress.endSynthesis()
        XCTAssertFalse(progress.complete)
        progress.played()
        XCTAssertFalse(progress.complete)
        progress.played()
        XCTAssertTrue(progress.complete)

        progress = PlaybackProgress()
        progress.scheduled()
        progress.played()
        XCTAssertFalse(progress.complete)
        progress.endSynthesis()
        XCTAssertTrue(progress.complete)
    }

    func testMicrophoneRetainsFirstCommandSamples() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 5))
        buffer.frameLength = 5
        for i in 0..<5 { buffer.floatChannelData?[0][i] = Float(i) }
        let tail = try XCTUnwrap(MicrophoneTap.suffix(of: buffer, dropping: 3))
        XCTAssertEqual(tail.frameLength, 2)
        XCTAssertEqual(tail.floatChannelData?[0][0], 3)
        XCTAssertEqual(tail.floatChannelData?[0][1], 4)
        XCTAssertNil(MicrophoneTap.suffix(of: buffer, dropping: 5))
    }

    func testDiagnosticsRequireAnIntactCommand() {
        XCTAssertEqual(AECProbe.classify("Open window.", openMic: false), .clear)
        XCTAssertEqual(AECProbe.classify("", openMic: false), .inconclusive)
        XCTAssertEqual(AECProbe.classify("window", openMic: false), .inconclusive)
        XCTAssertEqual(AECProbe.classify("white house open window", openMic: false), .leaked)
        XCTAssertEqual(AECProbe.classify("", openMic: true), .inconclusive)
    }

    func testSpokenNumbersAndAmbiguousTitles() {
        XCTAssertEqual(VoiceCoordinator.gameIndex("eight"), 7)
        XCTAssertEqual(VoiceCoordinator.gameIndex("12"), 11)
        XCTAssertNil(VoiceCoordinator.gameIndex("0"))
        let games = ["Adventure (Colossal Cave)", "Adventureland"]
        XCTAssertEqual(VoiceCoordinator.match("adventure", in: games, title: \.self), games[0])
        let titles = ["Zork I: One", "Zork II: Two", "Zork III: Three"]
        XCTAssertEqual(VoiceCoordinator.match("Zork two", in: titles, title: \.self), titles[1])
        XCTAssertNil(VoiceCoordinator.match("Zork", in: titles, title: \.self))
        XCTAssertNil(VoiceCoordinator.match("...", in: titles, title: \.self))
    }
}
