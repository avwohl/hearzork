import Foundation

/// Check both sides of a turn with the same audio path as the game.
@MainActor
@Observable
final class AECProbe {
    enum Verdict: Equatable {
        case idle, running, clear, leaked, inconclusive
        case failed(String)
    }

    static let phrase = "The quick brown fox jumps over the lazy dog beside the white house."
    var status = "Use a real device. Select Run test and follow the spoken instructions."
    var heard = ""
    var verdict: Verdict = .idle
    var testOpenMic = false
    var isRunning: Bool { verdict == .running }

    private let voice: VoiceCoordinator
    private var test: Task<Void, Never>?
    private var narration: Task<Void, Never>?

    init(voice: VoiceCoordinator) { self.voice = voice }

    func run() {
        guard !isRunning else { return }
        heard = ""
        verdict = .running
        voice.stopLibraryLoop()
        test = Task { [weak self] in await self?.measure() }
    }

    func stop() {
        test?.cancel()
        narration?.cancel()
        voice.cancelTurn()
        if !voice.voiceEnabled { voice.audio.shutdown() }
    }

    private func measure() async {
        let input = voice.speechInput
        status = "Check microphone and speech permissions."
        if !input.isAuthorized {
            _ = await input.requestAuthorization()
        }
        guard !Task.isCancelled else { return }
        guard input.prepare(), voice.speechOutput.isEnabled else {
            status = input.errorMessage ?? "Turn on speech output and try again."
            verdict = .failed(status)
            return
        }

        let result: String?
        if testOpenMic {
            status = "Stay silent until the test ends."
            await voice.speak(status)
            guard !Task.isCancelled else { return }
            result = await input.listen(onReady: { [weak self] in
                self?.narration = Task { [weak self] in
                    guard let self else { return }
                    await voice.speak(Self.phrase)
                    guard !Task.isCancelled else { return }
                    input.endCapture()
                }
            })
            await narration?.value
        } else {
            status = "After the tone, say open window."
            await voice.speak(status + " First, listen to the test phrase.")
            await voice.speak(Self.phrase)
            guard !Task.isCancelled else { return }
            result = await input.listen()
        }
        guard !Task.isCancelled else { return }
        guard let result else {
            status = input.errorMessage ?? "The test stopped without a result."
            verdict = .failed(status)
            await voice.speak(status)
            return
        }
        heard = result
        verdict = Self.classify(result, openMic: testOpenMic)
        switch verdict {
        case .clear: status = "Heard open window with no extra words."
        case .leaked: status = "Possible echo. Heard words from the test phrase."
        default:
            if heard.isEmpty {
                status = "No speech detected. The test cannot confirm microphone input."
            } else {
                status = "Unexpected result. Heard \(heard)."
            }
        }
        await voice.speak(status)
    }

    static func classify(_ text: String, openMic: Bool) -> Verdict {
        let command = VoiceCommand.normalize(text)
        if !openMic && command == "open window" { return .clear }
        let words = Set(command.split(whereSeparator: { !$0.isLetter }))
        return words.isDisjoint(with: ["quick", "brown", "fox", "jumps", "lazy", "dog", "white", "house"])
            ? .inconclusive : .leaked
    }
}
