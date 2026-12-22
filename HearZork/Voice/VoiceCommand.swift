import Foundation

enum VoiceCommand {
    static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Map spoken key names to the ZSCII codes for read_char.
    static func key(_ text: String) -> UInt8? {
        let word = normalize(text)
        switch word {
        case "yes": return 121
        case "no": return 110
        case "enter", "return": return 13
        case "space", "space bar", "spacebar", "continue", "any key": return 32
        case "escape": return 27
        case "delete", "backspace": return 8
        case "up", "up arrow": return 129
        case "down", "down arrow": return 130
        case "left", "left arrow": return 131
        case "right", "right arrow": return 132
        default: break
        }
        let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        if let index = digits.firstIndex(of: word) { return 48 + UInt8(index) }
        let letters = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india",
                       "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo",
                       "sierra", "tango", "uniform", "victor", "whiskey", "x-ray", "yankee", "zulu"]
        if let index = letters.firstIndex(of: word) { return 97 + UInt8(index) }
        let key = word.hasPrefix("letter ") ? String(word.dropFirst(7)) : word
        guard key.count == 1, let value = key.first?.asciiValue, (32...126).contains(value) else { return nil }
        return value
    }
}
