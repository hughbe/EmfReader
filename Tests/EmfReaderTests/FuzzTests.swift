//
//  FuzzTests.swift
//
//
//  Metafiles are written by other programs, so any bytes can arrive. Reading must throw, never crash.
//
//  Each run is the same. The default is short; set FUZZ_ITERATIONS for a long run, for example
//  FUZZ_ITERATIONS=100000 swift test --filter FuzzTests.
//

import DataStream
import Foundation
import EmfReader
import XCTest

final class FuzzTests: XCTestCase {
    /// SplitMix64: the same sequence on every platform, so a failure can be reproduced.
    struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static var iterations: Int {
        return ProcessInfo.processInfo.environment["FUZZ_ITERATIONS"].flatMap(Int.init) ?? 200
    }

    private static let interestingBytes: [UInt8] = [0x00, 0x01, 0x05, 0x08, 0x7F, 0x80, 0xFE, 0xFF]

    private static func damage(_ bytes: inout [UInt8], in range: Range<Int>, using g: inout Generator) {
        for _ in 0..<Int.random(in: 1...4, using: &g) {
            bytes[Int.random(in: range, using: &g)] = interestingBytes.randomElement(using: &g)!
        }
    }

    private static func samplePaths() -> [String] {
        return ["emf", "EMF"].flatMap { Bundle.module.paths(forResourcesOfType: $0, inDirectory: nil) }.sorted()
    }

    /// Every kind of record in the sample files, at most 4 KB each, with the first bytes damaged.
    func testDamagedRecords() throws {
        var samples: [UInt32: [UInt8]] = [:]
        for path in Self.samplePaths() {
            let bytes = [UInt8](try Data(contentsOf: URL(fileURLWithPath: path)))
            var stream = DataStream(bytes)
            while stream.remainingCount >= 8 {
                let start = stream.position
                let type: UInt32 = try stream.read(endianess: .littleEndian)
                let size: UInt32 = try stream.read(endianess: .littleEndian)
                guard size >= 8, start + Int(size) <= bytes.count else { break }
                if type != 1 && samples[type] == nil && size > 8 && size <= 4096 {
                    samples[type] = Array(bytes[start..<(start + Int(size))])
                }
                try stream.seek(to: start + Int(size))
            }
        }
        XCTAssertGreaterThan(samples.count, 60)

        var g = Generator(state: 0x3D70)
        for (_, sample) in samples.sorted(by: { $0.key < $1.key }) {
            for _ in 0..<Self.iterations {
                var bytes = sample
                Self.damage(&bytes, in: 8..<min(bytes.count, 160), using: &g)
                var stream = DataStream(bytes)
                _ = try? EmfRecord(dataStream: &stream)
            }
        }
    }

    /// Every record type, including the ones with no sample, from mostly small random values.
    func testRandomRecords() {
        var g = Generator(state: 0x3D71)
        for type in UInt8(1)...122 {
            for _ in 0..<Self.iterations {
                let count = Int.random(in: 2...200, using: &g) * 4
                var bytes = (0..<count).map { _ in UInt8.random(in: 0...255, using: &g) < 200 ? 0 : UInt8.random(in: 0...40, using: &g) }
                bytes.replaceSubrange(0..<8, with: [type, 0, 0, 0, UInt8(count & 0xFF), UInt8(count >> 8), 0, 0])
                if count > 8 {
                    Self.damage(&bytes, in: 8..<count, using: &g)
                }
                var stream = DataStream(bytes)
                _ = try? EmfRecord(dataStream: &stream)
            }
        }
    }

    func testDamagedHeaders() throws {
        var g = Generator(state: 0x3D72)
        for path in Self.samplePaths().prefix(40) {
            let sample = [UInt8](try Data(contentsOf: URL(fileURLWithPath: path)).prefix(400))
            for _ in 0..<Self.iterations {
                var bytes = sample
                Self.damage(&bytes, in: 4..<min(bytes.count, 112), using: &g)
                var stream = DataStream(bytes)
                _ = try? EmfFile(dataStream: &stream)
            }
        }
    }
}
