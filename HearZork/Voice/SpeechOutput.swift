@preconcurrency import AVFoundation

@MainActor
protocol SpeechPlayer: AnyObject {
    var isConfigured: Bool { get }
    var playerFormat: AVAudioFormat { get }
    func play(_ buffer: AVAudioPCMBuffer, onPlayback: @escaping @Sendable () -> Void)
    func stopPlayback()
}

/// Synthesis and playback can finish in either order.
struct PlaybackProgress {
    private var pending = 0
    private var synthesisEnded = false
    var complete: Bool { synthesisEnded && pending == 0 }

    mutating func scheduled() { pending += 1 }
    mutating func played() { pending -= 1 }
    mutating func endSynthesis() { synthesisEnded = true }
}

@MainActor
@Observable
final class SpeechOutput: NSObject {
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored weak var audio: (any SpeechPlayer)?
    @ObservationIgnored private var continuation: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var fallback: AVSpeechUtterance?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var progress = PlaybackProgress()
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    private(set) var isSpeaking = false
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    var pitch: Float = 1.0
    var volume: Float = 1.0
    var voiceIdentifier: String?
    var isEnabled = true {
        didSet { if !isEnabled { stop() } }
    }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Wait for the speaker to finish the last buffer before the next turn.
    func speakAndWait(_ text: String) async {
        let cleaned = text.replacingOccurrences(of: ">", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard isEnabled, !cleaned.isEmpty, !Task.isCancelled else { return }
        if isSpeaking { stop() }
        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.rate = rate
        utterance.pitchMultiplier = pitch
        utterance.volume = volume
        utterance.voice = voiceIdentifier.flatMap(AVSpeechSynthesisVoice.init(identifier:))
            ?? AVSpeechSynthesisVoice(language: "en-US")
        generation += 1
        isSpeaking = true
        progress = PlaybackProgress()
        let id = generation
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            guard let audio, audio.isConfigured else {
                fallback = utterance
                synthesizer.speak(utterance)
                return
            }
            resetWatchdog()
            // Preserve the order of PCM callbacks, including the end marker.
            synthesizer.write(utterance) { @Sendable [weak self] buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                DispatchQueue.main.async { self?.render(pcm, id: id) }
            }
        }
    }

    private func render(_ pcm: AVAudioPCMBuffer, id: Int) {
        guard generation == id, isSpeaking, let audio else { return }
        if pcm.frameLength <= 1 {
            progress.endSynthesis()
            if progress.complete { finish() }
            return
        }
        guard let converted = Self.convert(pcm, to: audio.playerFormat) else { return }
        progress.scheduled()
        audio.play(converted) { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == id, self.isSpeaking else { return }
                self.progress.played()
                if self.progress.complete { self.finish() }
                else { self.resetWatchdog() }
            }
        }
    }

    // Release a stalled turn if the device stops callbacks after a route change.
    private func resetWatchdog() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.stop() }
        }
    }

    private static func convert(_ input: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if input.format == format { return input }
        guard let converter = AVAudioConverter(from: input.format, to: format) else { return nil }
        let ratio = format.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }

    private func finish() {
        watchdog?.cancel()
        watchdog = nil
        fallback = nil
        isSpeaking = false
        continuation?.resume()
        continuation = nil
    }

    func stop() {
        finish()
        synthesizer.stopSpeaking(at: .immediate)
        audio?.stopPlayback()
    }

    func increaseRate() { rate = min(rate + 0.05, AVSpeechUtteranceMaximumSpeechRate) }
    func decreaseRate() { rate = max(rate - 0.05, AVSpeechUtteranceMinimumSpeechRate) }
}

extension SpeechOutput: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        finishFallback(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didCancel utterance: AVSpeechUtterance) {
        finishFallback(utterance)
    }

    private nonisolated func finishFallback(_ utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let fallback, ObjectIdentifier(fallback) == id else { return }
            finish()
        }
    }
}
