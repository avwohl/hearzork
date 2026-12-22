import SwiftUI

@MainActor
protocol VoiceChannel: AnyObject {
    func speak(_ text: String) async
    func listen() async -> String?
    func cancelTurn()
}

extension VoiceChannel {
    /// Keep the prompt open through silence. Never forward a canceled result.
    func nextCommand(after prompt: String) async -> String? {
        guard !Task.isCancelled else { return nil }
        if !prompt.isEmpty { await speak(prompt) }
        while !Task.isCancelled {
            guard let result = await listen(), !Task.isCancelled else { return nil }
            let command = VoiceCommand.normalize(result)
            if !command.isEmpty { return command }
            await speak("No command. Speak after the tone.")
        }
        return nil
    }
}

/// Share one audio session between the library, the game and the diagnostic.
@MainActor
@Observable
final class VoiceCoordinator: VoiceChannel {
    let audio = AudioGraph()
    let speechInput = SpeechInput()
    let speechOutput = SpeechOutput()

    var isListening: Bool { speechInput.isListening }

    private var _voiceEnabled = true
    var voiceEnabled: Bool {
        get { _voiceEnabled }
        set { _voiceEnabled = newValue; UserDefaults.standard.set(newValue, forKey: "voiceEnabled") }
    }

    // Library loop data, set by LibraryView.
    var libraryLocalGames: [GameFile] = []
    var libraryCatalogGames: [CatalogGame] = []
    var onPlayGame: (@MainActor (GameFile) -> Void)?
    var onDownloadGame: (@MainActor (CatalogGame, @escaping (Bool) -> Void) -> Void)?
    var onSelectTab: (@MainActor (Int) -> Void)?
    var onRefreshLocalGames: (@MainActor () -> Void)?

    private var loopTask: Task<Void, Never>?

    init() {
        speechInput.audio = audio
        speechOutput.audio = audio
        if UserDefaults.standard.object(forKey: "voiceEnabled") != nil {
            _voiceEnabled = UserDefaults.standard.bool(forKey: "voiceEnabled")
        }
    }

    func enableVoice() async -> Bool {
        if !speechInput.isAuthorized {
            guard await speechInput.requestAuthorization() else {
                await reportFailure()
                return false
            }
        }
        guard !Task.isCancelled else { return false }
        guard speechInput.prepare() else {
            await reportFailure()
            return false
        }
        voiceEnabled = true
        return true
    }

    func disableVoice() {
        voiceEnabled = false
        stopLibraryLoop()
        cancelTurn()
        audio.shutdown()
    }

    private func reportFailure() async {
        guard !Task.isCancelled else { return }
        _voiceEnabled = false
        audio.shutdown()
        await speak(speechInput.errorMessage ?? "Voice mode is unavailable.")
    }

    func speak(_ text: String) async {
        await speechOutput.speakAndWait(text)
    }

    func listen() async -> String? {
        if let result = await speechInput.listen() { return result }
        guard !Task.isCancelled, speechInput.errorMessage != nil else { return nil }
        // Retry once without the custom model if the recognition service fails.
        speechInput.setVocabulary([])
        await speak("Speech recognition stopped. Try again after the tone.")
        guard !Task.isCancelled else { return nil }
        if let result = await speechInput.listen() { return result }
        await reportFailure()
        return nil
    }

    func cancelTurn() {
        speechInput.stopListening()
        speechOutput.stop()
    }

    func startLibraryLoop() {
        stopLibraryLoop()
        guard voiceEnabled, speechInput.isAuthorized else { return }
        speechOutput.isEnabled = true
        choices = libraryLocalGames.map(Choice.local)
        page = 0
        speechInput.setVocabulary([])
        speechInput.hints = libraryLocalGames.map(\.displayName) + libraryCatalogGames.map(\.title)
        loopTask = Task { [weak self] in
            guard let self else { return }
            var prompt = buildAnnouncement()
            while !Task.isCancelled && voiceEnabled {
                guard let command = await nextCommand(after: prompt) else { break }
                prompt = ""
                await handleLibraryCommand(command)
            }
        }
    }

    func stopLibraryLoop() {
        guard let loopTask else { return }
        loopTask.cancel()
        self.loopTask = nil
        cancelTurn()
    }

    // MARK: - Library command handling

    private enum Choice {
        case local(GameFile)
        case catalog(CatalogGame)

        var title: String {
            switch self {
            case .local(let game): return game.displayName
            case .catalog(let game): return game.title
            }
        }
    }

    private var choices: [Choice] = []
    private var page = 0
    private let pageSize = 5

    private func handleLibraryCommand(_ command: String) async {
        switch command {
        case "help", "commands":
            await speak("Say my games or browse. Say a game name or game and a number. Say next or previous for another page. Say voice off for touch controls.")
        case "voice off", "stop voice", "disable voice":
            disableVoice()
        case "list games", "my games", "list":
            onSelectTab?(1)
            choices = libraryLocalGames.map(Choice.local)
            page = 0
            await readPage()
        case "browse", "browse games", "catalog", "browse catalog":
            onSelectTab?(0)
            choices = libraryCatalogGames.map(Choice.catalog)
            page = 0
            await readPage()
        case "repeat", "next", "next page", "previous", "previous page":
            if command.hasPrefix("next"), page + pageSize < choices.count { page += pageSize }
            if command.hasPrefix("previous") { page = max(0, page - pageSize) }
            await readPage()
        default:
            let name = command.hasPrefix("play ") ? String(command.dropFirst(5)) : command
            if name.hasPrefix("game "), let index = Self.gameIndex(String(name.dropFirst(5))),
               choices.indices.contains(index) {
                await select(choices[index])
            } else if name.hasPrefix("download ") {
                let title = String(name.dropFirst("download ".count))
                guard let game = findCatalogGame(title, in: libraryCatalogGames) else {
                    await speak("No unique match. Say browse to hear game numbers.")
                    return
                }
                await handleDownload(game)
            } else if let game = findLocalGame(name, in: libraryLocalGames) {
                await select(.local(game))
            } else if let game = findCatalogGame(name, in: libraryCatalogGames) {
                await select(.catalog(game))
            } else {
                await speak("No unique match. Say my games or browse to hear game numbers.")
            }
        }
    }

    static func gameIndex(_ spoken: String) -> Int? {
        let numbers = NumberFormatter()
        numbers.locale = Locale(identifier: "en_US")
        numbers.numberStyle = .spellOut
        guard let number = Int(spoken) ?? numbers.number(from: spoken)?.intValue, number > 0 else { return nil }
        return number - 1
    }

    private func readPage() async {
        guard !choices.isEmpty else {
            await speak("No games in the list. Say browse for the catalog.")
            return
        }
        let end = min(page + pageSize, choices.count)
        var prompt = (page..<end).map { "Game \($0 + 1). \(choices[$0].title)." }.joined(separator: " ")
        if end < choices.count { prompt += " Say next for more games." }
        if page > 0 { prompt += " Say previous to go back." }
        prompt += " Say game and a number to download or play."
        await speak(prompt)
    }

    private func select(_ choice: Choice) async {
        switch choice {
        case .catalog(let game):
            if !game.isDownloaded {
                await handleDownload(game)
            } else if let local = libraryLocalGames.first(where: { $0.url.lastPathComponent == game.filename }) {
                await select(.local(local))
            } else {
                await speak("Cannot open the game file.")
            }
        case .local(let game):
            await speak("Start \(game.displayName). Say voice help after the tone for voice commands.")
            guard !Task.isCancelled else { return }
            onPlayGame?(game)
        }
    }

    private func handleDownload(_ catGame: CatalogGame) async {
        if catGame.isDownloaded {
            await speechOutput.speakAndWait("\(catGame.title) is already downloaded. Say \(catGame.title) to play.")
            return
        }
        await speechOutput.speakAndWait("Downloading \(catGame.title).")
        guard !Task.isCancelled else { return }
        let success = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            if let onDownloadGame {
                onDownloadGame(catGame) { cont.resume(returning: $0) }
            } else {
                cont.resume(returning: false)
            }
        }
        guard !Task.isCancelled else { return }
        if success {
            onRefreshLocalGames?()
            await speak("Download complete. Say the same game name or number to play.")
        } else {
            await speak("Download failed. Try again.")
        }
    }

    // MARK: - Announcement and title lookup

    private func buildAnnouncement() -> String {
        var greeting = "Welcome to HearZork. Speak after the tone."
        if !libraryLocalGames.isEmpty { greeting += " Say my games for your list." }
        if !libraryCatalogGames.isEmpty { greeting += " Say browse for the catalog." }
        greeting += " Say help for commands."
        return greeting
    }

    private func findLocalGame(_ name: String, in games: [GameFile]) -> GameFile? {
        Self.match(name, in: games, title: \.displayName)
    }

    private func findCatalogGame(_ name: String, in games: [CatalogGame]) -> CatalogGame? {
        Self.match(name, in: games, title: \.title)
    }

    /// Avoid a download or launch if a partial name matches several games.
    static func match<Game>(_ name: String, in games: [Game], title: KeyPath<Game, String>) -> Game? {
        func words(_ value: String) -> String {
            let numbers = ["one": "1", "two": "2", "three": "3", "i": "1", "ii": "2", "iii": "3"]
            return value.lowercased().split { !$0.isLetter && !$0.isNumber }
                .map { numbers[String($0)] ?? String($0) }.joined()
        }
        let key = words(name)
        guard !key.isEmpty else { return nil }
        let exact = games.filter { words($0[keyPath: title]) == key }
        if exact.count == 1 { return exact.first }
        let short = games.filter {
            let title = $0[keyPath: title]
            return words(String(title.prefix { $0 != "(" && $0 != ":" })) == key
        }
        if short.count == 1 { return short.first }
        guard key.count > 2 else { return nil }
        let matches = games.filter { words($0[keyPath: title]).hasPrefix(key) }
        return matches.count == 1 ? matches.first : nil
    }
}
