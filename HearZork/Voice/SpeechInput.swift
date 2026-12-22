import AVFoundation
@preconcurrency import Speech

/// Only the active request can submit a command or disconnect the microphone.
@MainActor
@Observable
final class SpeechInput {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored weak var audio: AudioGraph?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var continuation: CheckedContinuation<String?, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var endpoint: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var vocab: VocabularyModel?
    @ObservationIgnored private var preparation: Task<Void, Never>?

    private(set) var isListening = false
    private(set) var isAuthorized = false
    private(set) var partialResult = ""
    var errorMessage: String?
    var hints: [String] = []

    func setVocabulary(_ words: [String], version: Int = 3) {
        preparation?.cancel()
        vocab = nil
        guard !words.isEmpty else { return }
        let model = VocabularyModel(words: words, version: version)
        vocab = model
        preparation = Task { await model.prepareLanguageModel() }
    }

    func requestAuthorization() async -> Bool {
        errorMessage = nil
        #if os(iOS)
        let micGranted = await AVAudioApplication.requestRecordPermission()
        #else
        let micGranted = await AVCaptureDevice.requestAccess(for: .audio)
        #endif
        guard micGranted else {
            errorMessage = "Allow microphone access in Settings."
            return false
        }
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status)
            }
        }
        guard status == .authorized else {
            errorMessage = "Allow speech recognition in Settings."
            return false
        }
        isAuthorized = true
        return true
    }

    func prepare() -> Bool {
        guard isAuthorized, let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            errorMessage = "On-device English speech recognition is unavailable."
            return false
        }
        guard let audio else { return false }
        do {
            try audio.configureIfNeeded()
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Cannot start audio. Check the microphone and try again."
            return false
        }
    }

    /// An empty result means silence. Cancellation or failure returns nil.
    func listen(onReady: (() -> Void)? = nil) async -> String? {
        guard !Task.isCancelled, continuation == nil, prepare(), let recognizer, let audio else { return nil }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = false
        req.taskHint = .dictation
        req.contextualStrings = Array(hints.prefix(100))
        vocab?.apply(to: req)
        generation += 1
        let id = generation
        partialResult = ""
        request = req
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                task = recognizer.recognitionTask(with: req) { @Sendable [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    let failure = error as NSError?
                    DispatchQueue.main.async {
                        self?.receive(text, final: final, error: failure, id: id)
                    }
                }
                audio.microphone.connect { [weak req] buffer in req?.append(buffer) }
                isListening = true
                if let onReady { onReady() } else { audio.readyTone() }
                setDeadline(.seconds(30), id: id)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(nil, id: id) }
        }
    }

    private func setDeadline(_ delay: Duration, id: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.endAudio(id: id)
        }
    }

    private func receive(_ text: String?, final: Bool, error: NSError?, id: Int) {
        guard id == generation, continuation != nil else { return }
        if let text, !text.isEmpty, text != partialResult {
            // A player can start a sentence just before the idle timeout.
            if partialResult.isEmpty && isListening { setDeadline(.seconds(15), id: id) }
            partialResult = text
            if isListening {
                endpoint?.cancel()
                endpoint = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(950))
                    guard !Task.isCancelled else { return }
                    self?.endAudio(id: id)
                }
            }
        }
        if final {
            finish(text ?? "", id: id)
        } else if let error {
            if error.domain == "kAFAssistantErrorDomain" && error.code == 1110 {
                finish("", id: id)
            } else {
                errorMessage = "Speech recognition stopped. Turn on voice mode to try again."
                finish(nil, id: id)
            }
        }
    }

    func endCapture() { endAudio(id: generation) }

    private func endAudio(id: Int) {
        guard id == generation, isListening else { return }
        isListening = false
        audio?.microphone.connect(nil)
        request?.endAudio()
        // Some audio routes never deliver a final callback.
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.finish(self.partialResult, id: id)
        }
    }

    private func finish(_ text: String?, id: Int) {
        guard id == generation, let continuation else { return }
        self.continuation = nil
        endpoint?.cancel()
        deadline?.cancel()
        audio?.microphone.connect(nil)
        isListening = false
        task?.cancel()
        task = nil
        request = nil
        continuation.resume(returning: text)
    }

    func stopListening() {
        finish(nil, id: generation)
    }
}
