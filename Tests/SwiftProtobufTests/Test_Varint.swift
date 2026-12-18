// Tests/SwiftProtobufTests/Test_Varint.swift - Tests for Varint encoding helpers
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Unit tests verifying `Varint.encode(_:to:)` and `Varint.encodedSize(of:)`.
///
// -----------------------------------------------------------------------------

import Testing

@testable import SwiftProtobuf

@Suite struct Test_Varint {
    @Test func varintEncodeMatchesEncodedSizeAndReader() throws {
        let uint64Boundaries: [UInt64] = [
            0,
            1,
            0x7f,
            0x80,
            0x3fff,
            0x4000,
            0x1f_ffff,
            0x20_0000,
            0x0fff_ffff,
            0x1000_0000,
            0x07_ffff_ffff,
            0x08_0000_0000,
            0x03ff_ffff_ffff,
            0x0400_0000_0000,
            0x01_ffff_ffff_ffff,
            0x02_0000_0000_0000,
            0x00ff_ffff_ffff_ffff,
            0x0100_0000_0000_0000,
            0x7fff_ffff_ffff_ffff,
            0x8000_0000_0000_0000,
            0xffff_ffff_ffff_ffff,
        ]

        for value in uint64Boundaries {
            let encoded: [UInt8] = withUnsafeTemporaryAllocation(byteCount: 16, alignment: 1) { buffer in
                let base = buffer.baseAddress!
                let end = Varint.encode(value, to: base)
                return Array(UnsafeRawBufferPointer(start: base, count: base.distance(to: end)))
            }
            #expect(encoded.count == Varint.encodedSize(of: value))
            try encoded.withUnsafeBytes { rawBuffer in
                var reader = WireFormatReader(buffer: rawBuffer, recursionBudget: 0)
                let decoded = try reader.nextVarint()
                #expect(decoded == value)
                #expect(!reader.hasAvailableData)
            }
        }

        let uint32Boundaries: [UInt32] = [0, 1, 0x7f, 0x80, 0x3fff, 0x4000, 0x0fff_ffff, 0x1000_0000, UInt32.max]
        for value in uint32Boundaries {
            let encoded: [UInt8] = withUnsafeTemporaryAllocation(byteCount: 8, alignment: 1) { buffer in
                let base = buffer.baseAddress!
                let end = Varint.encode(value, to: base)
                return Array(UnsafeRawBufferPointer(start: base, count: base.distance(to: end)))
            }
            #expect(encoded.count == Varint.encodedSize(of: value))
            try encoded.withUnsafeBytes { rawBuffer in
                var reader = WireFormatReader(buffer: rawBuffer, recursionBudget: 0)
                let decoded = try reader.nextVarint()
                #expect(decoded == UInt64(value))
                #expect(!reader.hasAvailableData)
            }
        }

        let int64Values: [Int64] = [Int64.min, -128, -1, 0, 1, 127, 128, Int64.max]
        for value in int64Values {
            let encoded: [UInt8] = withUnsafeTemporaryAllocation(byteCount: 16, alignment: 1) { buffer in
                let base = buffer.baseAddress!
                let end = Varint.encode(value, to: base)
                return Array(UnsafeRawBufferPointer(start: base, count: base.distance(to: end)))
            }
            #expect(encoded.count == Varint.encodedSize(of: value))
            try encoded.withUnsafeBytes { rawBuffer in
                var reader = WireFormatReader(buffer: rawBuffer, recursionBudget: 0)
                let decoded = try reader.nextVarint()
                #expect(Int64(bitPattern: decoded) == value)
                #expect(!reader.hasAvailableData)
            }
        }
    }
}
