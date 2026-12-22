//
//  DataStreamAlign.swift
//  
//
//  Created by Hugh Bellamy on 03/12/2020.
//

import DataStream

internal extension DataStream {
    /// Throws if the stream ends before the record does. Call this straight after reading the Type and Size fields. Offsets and counts that
    /// fit in the record then also fit in the stream.
    func checkRecordSize(_ size: UInt32) throws {
        guard size >= 8 && Int64(size) - 8 <= Int64(remainingCount) else {
            throw EmfReadError.corrupted
        }
    }

    /// Moves to the end of the record, past any alignment padding and undefined space.
    mutating func finishRecord(startPosition: Int, size: UInt32) throws {
        let end = Int64(startPosition) + Int64(size)
        guard end >= Int64(position) && end <= Int64(count) else {
            throw EmfReadError.corrupted
        }

        position = Int(end)
    }

    /// Reads `count` UTF-16 code units. Surrogates without a partner become U+FFFD.
    mutating func readUTF16String(count: Int) throws -> String {
        guard count >= 0 && count <= remainingCount / 2 else {
            throw EmfReadError.corrupted
        }

        return String(decoding: try readArray(count: count, endianess: .littleEndian) as [UInt16], as: UTF16.self)
    }

    /// Reads a field of `count` UTF-16 code units that holds a string up to its first null character. What follows that is undefined.
    mutating func readFixedUTF16String(count: Int) throws -> String {
        let units: [UInt16] = try readArray(count: count, endianess: .littleEndian)
        return String(decoding: units.prefix { $0 != 0 }, as: UTF16.self)
    }
}

internal extension String {
    /// Decodes each byte as the Unicode character with the same value (ISO 8859-1).
    init(latin1 bytes: [UInt8]) {
        self = String(decoding: bytes.map(UInt16.init), as: UTF16.self)
    }
}
