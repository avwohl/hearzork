import XCTest
@testable import HearZork

enum TestFixtures {
    private static let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    /// Prefer the test bundle. Optional stories stay in the local ZWalker checkout.
    static func url(_ name: String) -> URL {
        if let bundled = Bundle(for: IntegrationTests.self)
            .url(forResource: name, withExtension: nil, subdirectory: "Fixtures") {
            return bundled
        }
        let local = source.appendingPathComponent("Fixtures/\(name)")
        if FileManager.default.fileExists(atPath: local.path) ||
            ["advent.", "czech.", "praxix.", "strictz.", "gntests."].contains(where: name.hasPrefix) {
            return local
        }
        return source.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("zwalker/games/zcode/\(name)")
    }

    static func load(_ name: String) throws -> Data {
        let file = url(name)
        if file.path.contains("/zwalker/") {
            try XCTSkipUnless(FileManager.default.fileExists(atPath: file.path), "Optional story \(name) is absent.")
        }
        return try Data(contentsOf: file)
    }

    /// Stop on the next input prompt or quit. Wait for cancellation before access to the output.
    static func run(_ name: String, inputs: [String] = [], seconds: Double = 5) async throws -> String {
        let memory = try Memory(storyData: load(name))
        let io = TestIO()
        io.inputLines = inputs
        let proc = Processor(memory: memory, io: io)
        io.onInputExhausted = { [weak proc] in proc?.running = false }
        let task = Task { @Sendable in await proc.start() }
        let timeout = Task {
            try await Task.sleep(for: .seconds(seconds))
            task.cancel()
        }
        await task.value
        timeout.cancel()
        XCTAssertFalse(task.isCancelled, "Timeout in \(name)")
        return io.transcript
    }
}
