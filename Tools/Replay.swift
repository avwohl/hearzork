import Foundation

/// Run the interpreter in a separate process for each story.
@main
enum Replay {
    static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let memory = try Memory(storyData: Data(contentsOf: url))
        let io = TestIO()
        io.inputLines = Array(CommandLine.arguments.dropFirst(2))
        let processor = Processor(memory: memory, io: io)
        io.onInputExhausted = { [weak processor] in processor?.running = false }
        await processor.start()
        print(io.transcript)
        if io.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            exit(1)
        }
    }
}
