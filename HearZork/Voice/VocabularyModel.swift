@preconcurrency import Speech
import Foundation
import CryptoKit

/// Use the game dictionary for on-device speech recognition.
/// The parser truncates words to six or nine Z-characters at lookup.
@MainActor
final class VocabularyModel {
    let words: [String]
    let version: Int
    private let wordSet: Set<String>

    /// Up to ~100 of the most unusual words, for the no-custom-LM fallback.
    let contextualStrings: [String]

    /// Use the model only after preparation succeeds.
    private var preparedConfiguration: SFSpeechLanguageModel.Configuration?
    private let identifier: String

    var significantChars: Int { version <= 3 ? 6 : 9 }

    init(words rawWords: [String], version: Int, identifier: String = "com.awohl.hearzork.game") {
        self.version = version
        // Different games must not share the same cached language model.
        let digest = SHA256.hash(data: Data(rawWords.joined(separator: "\0").utf8))
        self.identifier = identifier + "." + digest.map { String(format: "%02x", $0) }.joined()
        // Clean: lowercase, drop empties and pure separators/punctuation.
        let cleaned = rawWords
            .map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
            .filter { w in !w.isEmpty && w.contains(where: { $0.isLetter }) }
        self.words = cleaned
        self.wordSet = Set(cleaned)
        // Rank the fallback contextual strings by "unusualness": longer / less
        // common words first; cap at 100 (the documented contextualStrings limit).
        self.contextualStrings = Array(
            cleaned.filter { $0.count >= 4 }
                   .sorted { $0.count > $1.count }
                   .prefix(100)
        )
    }

    // MARK: - Matching

    /// Truncate a recognised token the way the Z-machine will, for membership.
    func truncated(_ token: String) -> String {
        String(token.lowercased().prefix(significantChars))
    }

    /// True if a recognised token resolves to a dictionary word.
    func contains(_ token: String) -> Bool {
        let t = truncated(token)
        if wordSet.contains(token.lowercased()) { return true }
        return words.contains { truncated($0) == t }
    }

    // MARK: - Custom language model

    /// Keep contextual hints available until the on-device model is ready.
    func prepareLanguageModel() async {
        guard #available(iOS 17.0, macOS 14.0, *), !words.isEmpty else { return }
        do {
            let data = SFCustomLanguageModelData(
                locale: Locale(identifier: "en_US"),
                identifier: identifier,
                version: "1.0"
            ) {
                for w in words.prefix(2000) {
                    SFCustomLanguageModelData.PhraseCount(phrase: w, count: 10)
                }
            }
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            let assetURL = caches.appendingPathComponent("hz-lm-\(identifier).bin")
            try await data.export(to: assetURL)

            try Task.checkCancellation()
            let lmURL = caches.appendingPathComponent("hz-lm-\(identifier).prepared")
            let config = SFSpeechLanguageModel.Configuration(languageModel: lmURL)
            try await SFSpeechLanguageModel.prepareCustomLanguageModel(
                for: assetURL, clientIdentifier: identifier, configuration: config)
            try Task.checkCancellation()
            self.preparedConfiguration = config
        } catch {
            self.preparedConfiguration = nil
        }
    }

    /// Apply biasing to a recognition request: the custom LM if prepared,
    /// otherwise the contextual-strings fallback.
    func apply(to request: SFSpeechRecognitionRequest) {
        if let preparedConfiguration {
            request.customizedLanguageModel = preparedConfiguration
        } else {
            request.contextualStrings = Array((request.contextualStrings + contextualStrings).prefix(100))
        }
    }
}
