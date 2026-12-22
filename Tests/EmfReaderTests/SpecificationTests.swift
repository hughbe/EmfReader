import DataStream
import EmfReader
import XCTest

final class SpecificationTests: XCTestCase {
    private func u32(_ values: UInt32...) -> [UInt8] {
        return values.flatMap { value in (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
    }

    private func join(_ parts: [UInt8]...) -> [UInt8] {
        return Array(parts.joined())
    }

    private func utf16(_ string: String) -> [UInt8] {
        return string.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
    }

    /// Adds the Type and Size fields and pads the record to a multiple of 4 bytes.
    private func record(_ type: UInt32, _ body: [UInt8]) -> [UInt8] {
        let padding = [UInt8](repeating: 0, count: (4 - body.count % 4) % 4)
        return join(u32(type, UInt32(8 + body.count + padding.count)), body, padding)
    }

    private func parse(_ bytes: [UInt8]) throws -> EmfRecord {
        var stream = DataStream(bytes)
        let result = try EmfRecord(dataStream: &stream)
        XCTAssertEqual(stream.remainingCount, 0)
        return result
    }

    private let bounds = [UInt8](repeating: 0, count: 16)
    private let one: UInt32 = 0x3F800000

    // MARK: - Header

    private func header(size: UInt32, nDescription: UInt32 = 0, offDescription: UInt32 = 0, tail: [UInt8] = []) -> [UInt8] {
        return join(u32(1, size), bounds, bounds, u32(0x464D4520, 0x00010000, size, 1, 1),
                    u32(nDescription, offDescription, 0, 1024, 768, 320, 240), tail)
    }

    private func pixelFormat() -> [UInt8] {
        var result = [UInt8](repeating: 0, count: 40)
        result[0] = 40
        result[2] = 1
        result[28] = 0x11
        result[29] = 0x22
        result[32] = 0x33
        result[36] = 0x44
        return result
    }

    func testOriginalHeader() throws {
        var stream = DataStream(header(size: 88))
        let header = try EMR_HEADER(dataStream: &stream)
        XCTAssertNil(header.emfHeaderExtension1)
        XCTAssertNil(header.emfHeaderExtension2)
        XCTAssertNil(header.description)
    }

    func testHeaderWithExtensionsDescriptionAndPixelFormat() throws {
        let tail = join(u32(40, 116, 1), u32(320000, 240000), utf16("a\0b\0"), pixelFormat())
        var stream = DataStream(header(size: 156, nDescription: 4, offDescription: 108, tail: tail))
        let header = try EMR_HEADER(dataStream: &stream)
        XCTAssertEqual(header.emfHeaderExtension1?.bOpenGL, 1)
        XCTAssertNotNil(header.emfHeaderExtension2)
        XCTAssertEqual(header.description, "a\0b")
        XCTAssertEqual(header.pixelFormat?.dwLayerMask, 0x2211)
        XCTAssertEqual(header.pixelFormat?.dwVisibleMask, 0x33)
        XCTAssertEqual(header.pixelFormat?.dwDamageMask, 0x44)
    }

    func testHeaderDescriptionOutsideRecordThrows() {
        var stream = DataStream(header(size: 88, nDescription: 0x80000001, offDescription: 88))
        XCTAssertThrowsError(try EMR_HEADER(dataStream: &stream))
    }

    // MARK: - Records that could never be read

    func testPixelFormat() throws {
        guard case .pixelFormat(let result) = try parse(record(0x68, pixelFormat())) else { return XCTFail() }
        XCTAssertEqual(result.pfd.dwLayerMask, 0x2211)
    }

    func testSetPaletteEntries() throws {
        let bytes = record(0x32, join(u32(1, 0, 1), [0x10, 0x20, 0x30, 0]))
        guard case .setPaletteEntries(let result) = try parse(bytes) else { return XCTFail() }
        XCTAssertEqual(result.aPalEntries.map(\.red), [0x10])
        XCTAssertEqual(result.aPalEntries.map(\.green), [0x20])
        XCTAssertEqual(result.aPalEntries.map(\.blue), [0x30])
    }

    /// EmrText without a rectangle is 24 bytes. The array starts at offset 40, so the strings of two texts start at 88.
    private func polyText(_ first: [UInt8], _ second: [UInt8], count: UInt32) -> [UInt8] {
        let options: UInt32 = 0x100
        let offset = UInt32(88 + first.count)
        return join(bounds, u32(1, one, one, 2),
                    u32(1, 2, count, 88, options, 0), u32(3, 4, count, offset, options, 0), first, second)
    }

    func testPolyTextOutW() throws {
        let bytes = record(0x61, polyText(utf16("ab"), utf16("cd"), count: 2))
        guard case .polyTextOutW(let result) = try parse(bytes) else { return XCTFail() }
        XCTAssertEqual(result.wEmrText.map(\.string), ["ab", "cd"])
        XCTAssertEqual(result.wEmrText.map(\.reference.x), [1, 3])
    }

    func testPolyTextOutA() throws {
        let bytes = record(0x60, polyText([0x61, 0xE9], [0x63, 0x64], count: 2))
        guard case .polyTextOutA(let result) = try parse(bytes) else { return XCTFail() }
        XCTAssertEqual(result.aEmrText.map(\.string), ["a\u{E9}", "cd"])
        XCTAssertEqual(result.aEmrText.map(\.stringBytes), [[0x61, 0xE9], [0x63, 0x64]])
    }

    // MARK: - Values

    /// A character outside the Basic Multilingual Plane is two of the units that Chars counts, and each has its own spacing.
    func testSpacingCountsUnitsAndNotCharacters() throws {
        let text = utf16("\u{1F600}")
        let bytes = record(0x54, join(bounds, u32(1, one, one), u32(0, 0, 2, 60, 0x100, 64), text, u32(7, 9)))
        guard case .extTextOutW(let result) = try parse(bytes) else { return XCTFail() }
        XCTAssertEqual(result.wEmrText.string, "\u{1F600}")
        XCTAssertEqual(result.wEmrText.outputDx, [7, 9])
    }

    func testSpacingOutsideRecordThrows() {
        let bytes = record(0x54, join(bounds, u32(1, one, one), u32(0, 0, 2, 60, 0x100, 0xFFFFFFFC), utf16("ab")))
        XCTAssertThrowsError(try parse(bytes))
    }

    func testPolyDrawClosesFigures() throws {
        let bytes = record(0x5C, join(bounds, u32(2), u32(0, 0), [0x06, 0x03]))
        guard case .polyDraw16(let result) = try parse(bytes) else { return XCTFail() }
        XCTAssertEqual(result.abTypes, [.moveTo, .lineToCloseFigure])
    }

    func testFixedPointFractionIsInTheLowBits() throws {
        var stream = DataStream(u32(0xFFFFFFE8))
        let value = try BitFIX28_4(dataStream: &stream)
        XCTAssertEqual(value.intValue, -2)
        XCTAssertEqual(value.fracValue, 8)
    }

    func testEofPaletteOutsideRecordThrows() {
        XCTAssertThrowsError(try parse(record(0x0E, u32(2, 16, 0, 24))))
    }

    func testEofPalette() throws {
        guard case .eof(let result) = try parse(record(0x0E, u32(1, 16, 0x00030201, 24))) else { return XCTFail() }
        XCTAssertEqual(result.paletteEntries?.map(\.red), [1])
        XCTAssertEqual(result.sizeLast, 24)
    }

    func testShortPrivateCommentIsNotEmfSpool() throws {
        guard case .comment(.comment) = try parse(record(0x46, u32(4, 0, 0))) else { return XCTFail() }
    }

    /// The counts and offsets below overflow 32 bits when they are added or multiplied.
    func testOverflowingFieldsThrow() {
        XCTAssertThrowsError(try parse(record(0x5A, join(bounds, u32(0x40000001, 0x40000001)))))
        XCTAssertThrowsError(try parse(record(0x5B, join(bounds, u32(0x40000001, 0x40000001)))))
        XCTAssertThrowsError(try parse(record(0x5C, join(bounds, u32(0xFFFFFFFF, 0)))))
        XCTAssertThrowsError(try parse(record(0x5F, join(u32(1, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF), u32(0, 1, 0, 0, 0, 0xFFFFFFFF)))))
        XCTAssertThrowsError(try parse(record(0x6C, join(u32(0, 0, 0xFFFFFFFF, 0x100, 1), u32(one, one)))))
        XCTAssertThrowsError(try parse(record(0x14, u32(0x10001))))
    }
}
