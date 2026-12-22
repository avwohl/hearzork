import XCTest
@testable import HearZork

final class MemoryTests: XCTestCase {

    func testHeaderParsing() throws {
        // Minimal V3 story file: 64-byte header
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 3  // version
        data[0x04] = 0x00; data[0x05] = 0x40 // high memory base = 64
        data[0x06] = 0x00; data[0x07] = 0x40 // initial PC = 64
        data[0x0E] = 0x00; data[0x0F] = 0x40 // static memory base = 64

        let memory = try Memory(storyData: data)
        XCTAssertEqual(memory.version, 3)
        XCTAssertEqual(memory.staticBase, 64)
        XCTAssertEqual(memory.highBase, 64)

        let header = Header(memory)
        XCTAssertEqual(header.version, 3)
        XCTAssertEqual(header.initialPC, 0x40)
    }

    func testReadWriteByte() throws {
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 3
        data[0x0E] = 0x00; data[0x0F] = 0x40 // static base = 64

        let memory = try Memory(storyData: data)
        memory.writeByte(0x20, value: 0xAB)
        XCTAssertEqual(memory.readByte(0x20), 0xAB)

        // Writes to static memory should be ignored
        memory.writeByte(0x50, value: 0xCD)
        XCTAssertEqual(memory.readByte(0x50), 0)
    }

    func testReadWriteWord() throws {
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 3
        data[0x0E] = 0x00; data[0x0F] = 0x40

        let memory = try Memory(storyData: data)
        memory.writeWord(0x20, value: 0xABCD)
        XCTAssertEqual(memory.readWord(0x20), 0xABCD)
        XCTAssertEqual(memory.readByte(0x20), 0xAB) // big-endian high byte
        XCTAssertEqual(memory.readByte(0x21), 0xCD) // big-endian low byte
    }

    func testPackedAddresses() throws {
        // V3: packed * 2
        var data3 = Data(repeating: 0, count: 128)
        data3[0x00] = 3; data3[0x0E] = 0x00; data3[0x0F] = 0x40
        let mem3 = try Memory(storyData: data3)
        XCTAssertEqual(mem3.unpackRoutineAddress(0x100), 0x200)

        // V5: packed * 4
        var data5 = Data(repeating: 0, count: 128)
        data5[0x00] = 5; data5[0x0E] = 0x00; data5[0x0F] = 0x40
        let mem5 = try Memory(storyData: data5)
        XCTAssertEqual(mem5.unpackRoutineAddress(0x100), 0x400)

        // V8: packed * 8
        var data8 = Data(repeating: 0, count: 128)
        data8[0x00] = 8; data8[0x0E] = 0x00; data8[0x0F] = 0x40
        let mem8 = try Memory(storyData: data8)
        XCTAssertEqual(mem8.unpackRoutineAddress(0x100), 0x800)
    }

    func testDynamicSnapshot() throws {
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 3; data[0x0E] = 0x00; data[0x0F] = 0x40
        let memory = try Memory(storyData: data)

        memory.writeByte(0x20, value: 0xFF)
        let snapshot = memory.dynamicSnapshot()
        memory.writeByte(0x20, value: 0x00)
        XCTAssertEqual(memory.readByte(0x20), 0x00)

        memory.restoreDynamic(snapshot)
        XCTAssertEqual(memory.readByte(0x20), 0xFF)
    }

    func testRestart() throws {
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 3; data[0x0E] = 0x00; data[0x0F] = 0x40
        let memory = try Memory(storyData: data)

        memory.writeByte(0x20, value: 0xFF)
        XCTAssertEqual(memory.readByte(0x20), 0xFF)

        memory.restart()
        XCTAssertEqual(memory.readByte(0x20), 0x00)
    }

    func testUnsupportedVersion() {
        var data = Data(repeating: 0, count: 128)
        data[0x00] = 6 // V6 not supported
        data[0x0E] = 0x00; data[0x0F] = 0x40
        XCTAssertThrowsError(try Memory(storyData: data))
    }

    func testUnsignedArrayAddressesWrapAt64K() async throws {
        var story = Data(repeating: 0, count: 65536)
        story[0] = 5
        story[6] = 0
        story[7] = 64
        story[12] = 1
        story[14] = 255
        story[15] = 255
        let code: [UInt8] = [
            0xe2, 0x47, 0, 0x85, 0x22, 42,    // storeb 0 $8522 42
            0xd0, 0x4f, 0, 0x85, 0x22, 16,    // loadb 0 $8522 -> global 0
            0xe1, 0x13, 0xff, 0xfe, 2, 0x12, 0x34, // storew $fffe 2 $1234
            0xcf, 0x1f, 0xff, 0xfe, 2, 17,    // loadw $fffe 2 -> global 1
            0xba
        ]
        story.replaceSubrange(64..<(64 + code.count), with: code)
        let memory = try Memory(storyData: story)
        await Processor(memory: memory, io: TestIO()).start()
        XCTAssertEqual(memory.readByte(0x8522), 42)
        XCTAssertEqual(memory.readWord(256), 42)
        XCTAssertEqual(memory.readWord(2), 0x1234)
        XCTAssertEqual(memory.readWord(258), 0x1234)
    }

    func testBlorbPaddingAndTruncation() throws {
        var payload = Data(repeating: 0, count: 64)
        payload[0] = 5
        var archive = Data("FORM".utf8) + Data([0, 0, 0, 86]) + Data("IFRS".utf8)
        archive += Data("JUNK".utf8) + Data([0, 0, 0, 1, 42, 0])
        archive += Data("ZCOD".utf8) + Data([0, 0, 0, 64]) + payload
        let memory = try Memory(storyData: archive)
        XCTAssertEqual(memory.bytes, Array(payload))
        XCTAssertThrowsError(try Memory(storyData: archive.dropLast()))
        archive[26] = 255
        XCTAssertThrowsError(try Memory(storyData: archive))
    }

    func testUnterminatedTextStopsAtEndOfMemory() throws {
        var story = Data(repeating: 0, count: 64)
        story[0] = 5
        let decoder = TextDecoder(memory: try Memory(storyData: story))
        XCTAssertEqual(decoder.decode(at: 62).1, 2)
        XCTAssertEqual(decoder.decode(at: 64).1, 0)
    }

    func testReplayKeyStreamStopsAtNextLine() async {
        let io = TestIO()
        io.inputLines = ["x", "go", "return", "north", "east"]
        for expected: UInt8 in [120, 103, 111, 13, 13, 110] {
            let key = await io.readChar()
            XCTAssertEqual(key, expected)
        }
        let line = await io.readLine(maxChars: 10)
        XCTAssertEqual(line, "east")
    }
}
