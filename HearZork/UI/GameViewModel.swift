import Foundation
import SwiftUI

/// Bridges the Z-machine processor and the SwiftUI console view.
/// Implements IOSystem so the processor can print text and request input.
@MainActor
@Observable
final class GameViewModel: IOSystem, @unchecked Sendable {
    // MARK: - Published state for the UI

    var outputLines: [OutputLine] = []
    var statusLeft: String = ""
    var statusRight: String = ""
    var isWaitingForInput: Bool { inputContinuation != nil }
    var isWaitingForChar: Bool { charContinuation != nil }
    var isRunning = false
    var gameName: String = ""
    /// Game-text size. Defaults large (28pt) for low-vision readers and persists
    /// adjustments across games/launches.
    var fontSize: CGFloat = CGFloat(UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 28) {
        didSet { UserDefaults.standard.set(Double(fontSize), forKey: "fontSize") }
    }

    // Upper window state
    var upperWindowLines: Int = 0
    var upperWindowContent: [[Character]] = []
    var upperCursorLine: Int = 0
    var upperCursorCol: Int = 0

    // Voice state
    var voiceMode = false
    var showConsole = true
    var speechInput: SpeechInput { voice.speechInput }
    var speechOutput: SpeechOutput { voice.speechOutput }
    var onReturnToLibrary: (() -> Void)?
    private let voice: VoiceCoordinator
    private let channel: any VoiceChannel
    private var turnTask: Task<Void, Never>?
    private var vocabulary: [String] = []
    private var version = 3
    private var narration = ""
    private var lastResponse = ""
    private nonisolated let updates = ScreenUpdates()
    private var inputContinuation: CheckedContinuation<String, Never>?
    private var charContinuation: CheckedContinuation<UInt8, Never>?
    private var currentWindow: Int = 0
    private var pendingText: String = ""
    private var gameTask: Task<Void, Never>?

    struct OutputLine: Identifiable {
        let id = UUID()
        let text: String
        let style: TextStyle
    }

    enum TextStyle {
        case normal, bold, italic, fixed, reverse
    }

    // MARK: - Game lifecycle

    init(voice: VoiceCoordinator, channel: (any VoiceChannel)? = nil) {
        self.voice = voice
        self.channel = channel ?? voice
    }

    func loadGame(from url: URL) throws {
        let memory = try Memory(storyData: Data(contentsOf: url))
        gameName = url.deletingPathExtension().lastPathComponent
        let processor = Processor(memory: memory, io: self)
        vocabulary = processor.dictionary.allWords(decoder: processor.textDecoder)
        version = memory.version
        if voiceMode { configureVocabulary() }
        isRunning = true
        gameTask = Task { [weak self] in
            await processor.start()
            guard !Task.isCancelled, let self else { return }
            flushOutput()
            isRunning = false
            gameTask = nil
            if voiceMode { startTurn() }
        }
    }

    func stopGame() {
        gameTask?.cancel()
        gameTask = nil
        isRunning = false
        voiceMode = false
        cancelTurn()
        inputContinuation?.resume(returning: "")
        inputContinuation = nil
        charContinuation?.resume(returning: 13)
        charContinuation = nil
    }

    func submitInput(_ text: String) {
        guard let inputContinuation else { return }
        self.inputContinuation = nil
        cancelTurn()
        appendOutput(text + "\n")
        inputContinuation.resume(returning: text.lowercased())
    }

    func submitChar(_ char: UInt8) {
        guard let charContinuation else { return }
        self.charContinuation = nil
        cancelTurn()
        charContinuation.resume(returning: char)
    }

    // MARK: - Voice mode

    func setVoiceMode(_ enabled: Bool) async {
        cancelTurn()
        if enabled {
            guard await voice.enableVoice(), !Task.isCancelled else { return }
            voiceMode = true
            configureVocabulary()
            if isWaitingForInput || isWaitingForChar || (!isRunning && !gameName.isEmpty) {
                startTurn()
            }
        } else {
            voiceMode = false
            showConsole = true
            voice.disableVoice()
        }
    }

    private func configureVocabulary() {
        guard speechInput.isAuthorized else { return }
        speechInput.hints = ["voice help", "repeat", "voice status", "back to library", "enter", "space"]
        speechInput.setVocabulary(vocabulary, version: version)
    }

    private func cancelTurn() {
        guard let turnTask else { return }
        turnTask.cancel()
        self.turnTask = nil
        channel.cancelTurn()
    }

    /// Skip narration without a second task or a second microphone request.
    func skipNarration() {
        if speechOutput.isSpeaking { speechOutput.stop() }
    }

    private var upperText: String {
        upperWindowContent.map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: ". ")
    }

    private func startTurn() {
        guard voiceMode, turnTask == nil else { return }
        turnTask = Task { [weak self] in await self?.runTurn() }
    }

    private func runTurn() async {
        var prompt = lastResponse
        if isWaitingForChar {
            prompt = [upperText, prompt, "Say a key, such as space, enter, or a letter."]
                .filter { !$0.isEmpty }.joined(separator: ". ")
        } else if !isRunning {
            prompt += " Game over. Say repeat or back to library."
        }
        let repeatText = prompt
        var confirmExit = false
        while !Task.isCancelled && voiceMode {
            guard let command = await channel.nextCommand(after: prompt) else {
                if !Task.isCancelled {
                    voiceMode = false
                    showConsole = true
                    turnTask = nil
                }
                return
            }
            prompt = ""
            if confirmExit {
                if command == "yes" {
                    stopGame()
                    onReturnToLibrary?()
                    return
                }
                confirmExit = false
                prompt = "Continue the game."
                continue
            }
            switch command {
            case "back to library", "return to library":
                if !isRunning {
                    stopGame()
                    onReturnToLibrary?()
                    return
                }
                confirmExit = true
                prompt = "Leave the game and lose progress? Say yes to leave, or no to continue."
            case "voice off", "stop voice":
                await setVoiceMode(false)
                return
            case "speech on":
                speechOutput.isEnabled = true
                prompt = repeatText
            case "voice help":
                prompt = "Say repeat, voice status, faster, slower, louder, quieter, or back to library. Say game command before a reserved command."
            case "repeat", "say again", "read again":
                prompt = repeatText.isEmpty ? "No new text." : repeatText
            case "voice status":
                prompt = [statusLeft, statusRight, upperText].filter { !$0.isEmpty }.joined(separator: ". ")
                if prompt.isEmpty { prompt = "No status." }
            case "louder", "volume up": speechOutput.volume = min(speechOutput.volume + 0.2, 1)
            case "quieter", "volume down": speechOutput.volume = max(speechOutput.volume - 0.2, 0.1)
            case "faster": speechOutput.increaseRate()
            case "slower": speechOutput.decreaseRate()
            case "show console", "show text": showConsole = true
            case "hide console", "hide text":
                speechOutput.isEnabled = true
                showConsole = false
            case "bigger text", "bigger font": fontSize = min(fontSize + 4, 72)
            case "smaller text", "smaller font": fontSize = max(fontSize - 4, 12)
            case "stop talking", "shut up", "silence": break
            default:
                if isWaitingForChar {
                    guard let key = VoiceCommand.key(command) else {
                        prompt = "Say one key. For example, say space, enter, yes, no, or letter A."
                        continue
                    }
                    submitChar(key)
                    return
                }
                guard isWaitingForInput else {
                    prompt = "Game over. Say repeat or back to library."
                    continue
                }
                if command.hasPrefix("game command ") {
                    submitInput(String(command.dropFirst("game command ".count)))
                } else {
                    submitInput(["enter", "return"].contains(command) ? "" : command)
                }
                return
            }
        }
    }

    // MARK: - IOSystem implementation

    /// Apply all output in interpreter order before the prompt becomes visible.
    private func flushOutput() {
        for update in updates.take() { update(self) }
        flushPendingText()
        lastResponse = narration.replacingOccurrences(of: ">", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        narration = ""
    }

    nonisolated func print(_ text: String) {
        updates.append { view in
            if view.currentWindow == 0 {
                view.pendingText += text
                view.narration += text
            } else {
                view.writeToUpperWindow(text)
            }
        }
    }

    nonisolated func printToUpper(_ text: String) {
        updates.append { $0.writeToUpperWindow(text) }
    }

    func readLine(maxChars: Int) async -> String {
        guard !Task.isCancelled else { return "" }
        flushOutput()
        return await withCheckedContinuation { continuation in
            inputContinuation = continuation
            startTurn()
        }
    }

    func readChar() async -> UInt8 {
        guard !Task.isCancelled else { return 13 }
        flushOutput()
        return await withCheckedContinuation { continuation in
            charContinuation = continuation
            startTurn()
        }
    }

    nonisolated func showStatusBar(location: String, rightSide: String) {
        updates.append { view in
            view.statusLeft = location
            view.statusRight = rightSide
        }
    }

    nonisolated func splitWindow(lines: Int) {
        updates.append { view in
            view.upperWindowLines = lines
            // Initialize upper window grid
            if lines > 0 {
                let cols = 80
                view.upperWindowContent = Array(repeating: Array(repeating: Character(" "), count: cols), count: lines)
            } else {
                view.upperWindowContent = []
            }
            view.upperCursorLine = 0
            view.upperCursorCol = 0
        }
    }

    nonisolated func setWindow(_ window: Int) {
        updates.append { view in
            if view.currentWindow == 0 {
                view.flushPendingText()
            }
            view.currentWindow = window
            if window == 1 {
                view.upperCursorLine = 0
                view.upperCursorCol = 0
            }
        }
    }

    nonisolated func eraseWindow(_ window: Int) {
        updates.append { view in
            if window == -1 || window == -2 || window == 0 {
                view.outputLines = []
                view.pendingText = ""
            }
            if window == -1 || window == -2 || window == 1 {
                for row in 0..<view.upperWindowContent.count {
                    for col in 0..<view.upperWindowContent[row].count {
                        view.upperWindowContent[row][col] = " "
                    }
                }
            }
            if window == -1 {
                view.currentWindow = 0
                view.upperWindowLines = 0
                view.upperWindowContent = []
            }
        }
    }

    nonisolated func setCursor(line: Int, column: Int) {
        updates.append { view in
            view.upperCursorLine = max(0, line - 1)
            view.upperCursorCol = max(0, column - 1)
        }
    }

    nonisolated func setTextStyle(_ style: Int) {
        // TODO: track current style for styled output
    }

    nonisolated func setColor(foreground: Int, background: Int) {
        // TODO: track colors
    }

    nonisolated func setBufferMode(_ flag: Bool) {
        if !flag {
            updates.append { view in
                view.flushPendingText()
            }
        }
    }

    nonisolated func soundEffect(number: Int, effect: Int, volume: Int) {
        // TODO: sound support
    }

    nonisolated func showMore() async {
        // For now, just continue. Voice mode will handle this differently.
    }

    // MARK: - Private helpers

    private func flushPendingText() {
        guard !pendingText.isEmpty else { return }
        // Split by newlines and append as output lines
        let text = pendingText
        pendingText = ""
        // Append to last line or create new ones
        let parts = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (i, part) in parts.enumerated() {
            if i == 0 && !outputLines.isEmpty {
                // Append to last line
                let last = outputLines.removeLast()
                outputLines.append(OutputLine(text: last.text + String(part), style: .normal))
            } else {
                outputLines.append(OutputLine(text: String(part), style: .normal))
            }
        }
    }

    private func appendOutput(_ text: String) {
        pendingText += text
        flushPendingText()
    }

    private func writeToUpperWindow(_ text: String) {
        for ch in text {
            guard upperCursorLine < upperWindowContent.count else { break }
            if ch == "\n" || upperCursorCol >= upperWindowContent[upperCursorLine].count {
                upperCursorLine += 1
                upperCursorCol = 0
                guard upperCursorLine < upperWindowContent.count else { break }
                if ch == "\n" { continue }
            }
            upperWindowContent[upperCursorLine][upperCursorCol] = ch
            upperCursorCol += 1
        }
    }

}

/// The interpreter writes on a worker thread. The main actor drains each batch.
private final class ScreenUpdates: @unchecked Sendable {
    typealias Update = @MainActor @Sendable (GameViewModel) -> Void
    private let lock = NSLock()
    private var pending: [Update] = []

    func append(_ update: @escaping Update) {
        lock.withLock { pending.append(update) }
    }

    func take() -> [Update] {
        lock.withLock {
            defer { pending = [] }
            return pending
        }
    }
}
