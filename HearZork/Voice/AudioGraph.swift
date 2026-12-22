import AVFoundation
import CoreAudio

/// The tap and the main actor share only the current microphone connection.
final class MicrophoneTap: @unchecked Sendable {
    typealias Sink = @Sendable (AVAudioPCMBuffer) -> Void
    private let lock = NSLock()
    private var connection: (start: UInt64, sink: Sink)?

    func connect(_ sink: Sink?) {
        lock.withLock { connection = sink.map { (mach_absolute_time(), $0) } }
    }

    func receive(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        lock.withLock {
            guard let connection else { return }
            // The first callback can include samples from before the prompt ended.
            guard time.isHostTimeValid, time.hostTime < connection.start else {
                connection.sink(buffer)
                return
            }
            let seconds = AVAudioTime.seconds(forHostTime: connection.start - time.hostTime)
            let skip = ceil(seconds * buffer.format.sampleRate)
            guard skip < Double(buffer.frameLength),
                  let tail = Self.suffix(of: buffer, dropping: Int(skip)) else { return }
            connection.sink(tail)
        }
    }

    static func suffix(of buffer: AVAudioPCMBuffer, dropping count: Int) -> AVAudioPCMBuffer? {
        guard count >= 0, count < buffer.frameLength else { return nil }
        let frames = buffer.frameLength - AVAudioFrameCount(count)
        guard let result = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: frames) else { return nil }
        result.frameLength = frames
        let stride = Int(buffer.format.streamDescription.pointee.mBytesPerFrame)
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let target = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
        for channel in source.indices {
            guard let from = source[channel].mData, let to = target[channel].mData else { return nil }
            to.copyMemory(from: from.advanced(by: count * stride), byteCount: Int(frames) * stride)
        }
        return result
    }
}

/// Keep the input tap and the playback reference active between commands.
@MainActor
final class AudioGraph: SpeechPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    let microphone = MicrophoneTap()
    private(set) var isConfigured = false
    private(set) var playerFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!

    func configureIfNeeded() throws {
        if isConfigured && engine.isRunning { return }
        if isConfigured { shutdown() }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        #endif

        let input = engine.inputNode
        // Turn boundaries also protect routes without voice processing.
        try? input.setVoiceProcessingEnabled(true)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw CocoaError(.featureUnsupported)
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable [microphone] buffer, time in
            microphone.receive(buffer, at: time)
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playerFormat)
        isConfigured = true
        do {
            engine.prepare()
            try engine.start()
        } catch {
            shutdown()
            throw error
        }
    }

    func play(_ buffer: AVAudioPCMBuffer, onPlayback: @escaping @Sendable () -> Void) {
        guard engine.isRunning else { onPlayback(); return }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable _ in
            onPlayback()
        }
        if !player.isPlaying { player.play() }
    }

    /// A short tone signals that the request already accepts microphone samples.
    func readyTone() {
        let rate = playerFormat.sampleRate
        let count = Int(rate * 0.09)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: playerFormat, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<count {
            let envelope = sin(.pi * Double(i) / Double(count))
            samples[i] = Float(0.18 * envelope * sin(2 * .pi * 880 * Double(i) / rate))
        }
        play(buffer) {}
    }

    func stopPlayback() {
        if isConfigured { player.stop() }
    }

    func shutdown() {
        microphone.connect(nil)
        if isConfigured {
            player.stop()
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine.detach(player)
            isConfigured = false
        }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
