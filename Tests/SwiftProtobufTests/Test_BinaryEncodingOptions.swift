// Tests/SwiftProtobufTests/Test_BinaryEncodingOptions.swift - Tests for binary encoding options
//
// Copyright (c) 2014 - 2023 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Test for the use of BinaryEncodingOptions
///
// -----------------------------------------------------------------------------

import Foundation
import Testing
import XCTest

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

final class Test_BinaryEncodingOptions: XCTestCase {

    func testUseDeterministicOrdering() throws {
        var options = BinaryEncodingOptions()
        options.useDeterministicOrdering = true

        let message1 = SwiftProtoTesting_Message3.with {
            $0.mapStringString = [
                "b": "B",
                "a": "A",
                "0": "0",
                "UPPER": "v",
                "x": "X",
            ]
            $0.mapInt32Message = [
                5: .with { $0.optionalSint32 = 5 },
                1: .with { $0.optionalSint32 = 1 },
                3: .with { $0.optionalSint32 = 3 },
            ]
            $0.mapInt32Enum = [
                5: .foo,
                3: .bar,
                0: .baz,
                1: .extra3,
            ]
        }

        let message2 = SwiftProtoTesting_Message3.with {
            $0.mapStringString = [
                "UPPER": "v",
                "a": "A",
                "b": "B",
                "x": "X",
                "0": "0",
            ]
            $0.mapInt32Message = [
                1: .with { $0.optionalSint32 = 1 },
                3: .with { $0.optionalSint32 = 3 },
                5: .with { $0.optionalSint32 = 5 },
            ]
            $0.mapInt32Enum = [
                3: .bar,
                5: .foo,
                1: .extra3,
                0: .baz,
            ]
        }

        // Approximation that serializing models with the same data (but initialized with keys in
        // different orders) consistently produces the same outputs.
        let expectedOutput = try message1.serializedData(options: options)
        for _ in 0..<10 {
            XCTAssertEqual(try message2.serializedData(options: options), expectedOutput)
        }
    }
}

struct BinaryEncoderVarintTests: ~Copyable {
    /// All 1-byte through 10-byte varint boundary values (`2^(7k) - 1` and `2^(7k)`).
    static let varintBoundaries: [UInt64] = [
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

    /// Field numbers spanning 1-byte through 5-byte wire tags.
    static let tagFieldNumbers: [Int] = [
        1,
        15,
        16,
        2047,
        2048,
        262_143,
        262_144,
        33_554_431,
        33_554_432,
        536_870_911,
    ]

    /// Aligned and unaligned buffer offsets used to exercise multi-byte `storeBytes` writes.
    static let alignmentOffsets: [Int] = [0, 1, 2, 3, 5, 7]

    private static func referenceEncodeVarint(_ value: UInt64) -> [UInt8] {
        var v = value
        var bytes: [UInt8] = []
        while v >= 0x80 {
            bytes.append(UInt8((v & 0x7f) | 0x80))
            v >>= 7
        }
        bytes.append(UInt8(v))
        return bytes
    }

    /// Runs `encode` against an exact-sized slice positioned at `alignmentOffset`, bracketed by
    /// leading and trailing sentinel bytes to verify exact write counts and zero trailing slop.
    private static func encodeExactWithCanaries(
        exactSize: Int,
        alignmentOffset: Int,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ encode: (inout BinaryEncoder) throws -> Void
    ) throws -> [UInt8] {
        let trailingCanaryCount = 16
        let leadingSentinel: UInt8 = 0xaa
        let payloadFill: UInt8 = 0x55
        let trailingSentinel: UInt8 = 0xbb

        var storage = [UInt8](repeating: trailingSentinel, count: alignmentOffset + exactSize + trailingCanaryCount)
        for i in 0..<alignmentOffset {
            storage[i] = leadingSentinel
        }
        for i in alignmentOffset..<(alignmentOffset + exactSize) {
            storage[i] = payloadFill
        }

        try storage.withUnsafeMutableBytes { rawBuffer in
            let slice = UnsafeMutableRawBufferPointer(
                start: rawBuffer.baseAddress! + alignmentOffset,
                count: exactSize
            )
            var encoder = BinaryEncoder(forWritingInto: slice)
            try encode(&encoder)
            #expect(encoder.usedCount == exactSize, sourceLocation: sourceLocation)
            #expect(encoder.available == 0, sourceLocation: sourceLocation)
            #expect(encoder.bytes.count == exactSize, sourceLocation: sourceLocation)
        }

        for i in 0..<alignmentOffset {
            #expect(storage[i] == leadingSentinel, sourceLocation: sourceLocation)
        }
        for i in (alignmentOffset + exactSize)..<storage.count {
            #expect(storage[i] == trailingSentinel, sourceLocation: sourceLocation)
        }
        return Array(storage[alignmentOffset..<(alignmentOffset + exactSize)])
    }

    @Test(arguments: Self.varintBoundaries)
    func `prependVarInt matches reference bytes across 1B to 10B boundaries and unaligned offsets`(
        value: UInt64
    ) throws {
        let expected = Self.referenceEncodeVarint(value)
        #expect(Varint.encodedSize(of: value) == expected.count)

        for offset in Self.alignmentOffsets {
            let actual = try Self.encodeExactWithCanaries(exactSize: expected.count, alignmentOffset: offset) {
                encoder in
                try encoder.prependVarInt(value: value)
            }
            #expect(actual == expected)
        }
    }

    @Test(arguments: [Int64(0), 1, 127, 128, -1, -2, -128, Int64(Int32.min), Int64(Int32.max), Int64.min, Int64.max])
    func `prependVarInt signed and ZigZag overloads encode exact bytes at unaligned offsets`(value: Int64) throws {
        let expectedSigned = Self.referenceEncodeVarint(UInt64(bitPattern: value))
        let expectedZigZag = Self.referenceEncodeVarint(UInt64(zigZagEncoded: value))

        for offset in Self.alignmentOffsets {
            let signedActual = try Self.encodeExactWithCanaries(
                exactSize: expectedSigned.count,
                alignmentOffset: offset
            ) { encoder in
                try encoder.prependVarInt(value: value)
            }
            #expect(signedActual == expectedSigned)

            let zigZagActual = try Self.encodeExactWithCanaries(
                exactSize: expectedZigZag.count,
                alignmentOffset: offset
            ) { encoder in
                try encoder.prependZigZagVarInt(value: value)
            }
            #expect(zigZagActual == expectedZigZag)
        }
    }

    @Test(arguments: Self.tagFieldNumbers)
    func `prependFieldVarInt matches reference bytes across all tag and value quadrants`(fieldNumber: Int) throws {
        let wireFormats: [WireFormat] = [.varint, .lengthDelimited]
        let sampleValues: [UInt64] = [
            0,
            1,
            0x7f,
            0x80,
            0x3fff,
            0x4000,
            0x1f_ffff,
            0x0fff_ffff,
            0x07_ffff_ffff,
            0x03ff_ffff_ffff,
            0x01_ffff_ffff_ffff,
            0x7fff_ffff_ffff_ffff,
            0x8000_0000_0000_0000,
            0xffff_ffff_ffff_ffff,
        ]

        for wireFormat in wireFormats {
            let tag = FieldTag(fieldNumber: fieldNumber, wireFormat: wireFormat)
            let expectedTag = Self.referenceEncodeVarint(UInt64(tag.rawValue))
            #expect(tag.encodedSize == expectedTag.count)

            for value in sampleValues {
                let expected = expectedTag + Self.referenceEncodeVarint(value)
                for offset in Self.alignmentOffsets {
                    let viaFieldNumber = try Self.encodeExactWithCanaries(
                        exactSize: expected.count,
                        alignmentOffset: offset
                    ) { encoder in
                        try encoder.prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: wireFormat, value: value)
                    }
                    #expect(viaFieldNumber == expected)

                    let viaTag = try Self.encodeExactWithCanaries(
                        exactSize: expected.count,
                        alignmentOffset: offset
                    ) { encoder in
                        try encoder.prependFieldVarInt(tag: tag, value: value)
                    }
                    #expect(viaTag == expected)
                }
            }
        }
    }

    @Test func `prependFieldVarInt signed Int64 and Int overloads sign-extend negative values`() throws {
        let cases: [(Int, Int64)] = [
            (1, -1),
            (15, Int64(Int32.min)),
            (16, -1),
            (2048, Int64.min),
            (1, 0),
            (1, 0x7f),
            (1, 0x80),
            (16, 0x7f),
        ]

        for (fieldNumber, value) in cases {
            let tag = FieldTag(fieldNumber: fieldNumber, wireFormat: .varint)
            let expected =
                Self.referenceEncodeVarint(UInt64(tag.rawValue))
                + Self.referenceEncodeVarint(UInt64(bitPattern: value))

            for offset in Self.alignmentOffsets {
                let actualInt64 = try Self.encodeExactWithCanaries(
                    exactSize: expected.count,
                    alignmentOffset: offset
                ) { encoder in
                    try encoder.prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: value)
                }
                #expect(actualInt64 == expected)

                if let intValue = Int(exactly: value) {
                    let actualInt = try Self.encodeExactWithCanaries(
                        exactSize: expected.count,
                        alignmentOffset: offset
                    ) { encoder in
                        try encoder.prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: intValue)
                    }
                    #expect(actualInt == expected)

                    let actualTagInt = try Self.encodeExactWithCanaries(
                        exactSize: expected.count,
                        alignmentOffset: offset
                    ) { encoder in
                        try encoder.prependFieldVarInt(tag: tag, value: intValue)
                    }
                    #expect(actualTagInt == expected)
                }
            }
        }
    }

    @Test func `scalar varint fields serialize exact wire bytes across tag and value boundaries`() throws {
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.optionalInt32 = -1
        msg.optionalInt64 = Int64.min
        msg.optionalUint32 = 0x7f
        msg.optionalUint64 = UInt64.max
        msg.optionalSint32 = -64
        msg.optionalSint64 = Int64.max
        msg.optionalBool = true
        msg.optionalNestedEnum = .neg

        let encoded: [UInt8] = try msg.serializedBytes()
        var expected: [UInt8] = []
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 1, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64(bitPattern: Int64(-1)))
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 2, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64(bitPattern: Int64.min))
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 3, wireFormat: .varint).rawValue))
        expected += [0x7f]
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 4, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64.max)
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 5, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64(UInt32(zigZagEncoded: Int32(-64))))
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 6, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64(zigZagEncoded: Int64.max))
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 13, wireFormat: .varint).rawValue))
        expected += [1]
        expected += Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 21, wireFormat: .varint).rawValue))
        expected += Self.referenceEncodeVarint(UInt64(bitPattern: Int64(-1)))
        #expect(encoded == expected)

        let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: encoded)
        #expect(decoded == msg)

        // Exercise 5-byte tag with both small (< 0x80) and negative (10-byte) values.
        for bbValue: Int32 in [0, 127, 128, -1] {
            var large = SwiftProtoTesting_TestReallyLargeTagNumber()
            large.a = 127
            large.bb = bbValue
            let largeBytes: [UInt8] = try large.serializedBytes()
            let largeDecoded = try SwiftProtoTesting_TestReallyLargeTagNumber(serializedBytes: largeBytes)
            #expect(largeDecoded == large)
        }
    }

    @Test func `string and bytes fields fuse tag and length across UTF-8 and multi-byte length boundaries`() throws {
        let multiByteUTF8 = "héllo 🌍 日本語"
        #expect(multiByteUTF8.count < multiByteUTF8.utf8.count)
        let boundaryUTF8 = String(repeating: "é", count: 64)  // 128 UTF-8 bytes
        #expect(boundaryUTF8.utf8.count == 128)

        let strings: [String] = [
            "",
            "a",
            String(repeating: "x", count: 127),
            String(repeating: "y", count: 128),
            String(repeating: "z", count: 16_384),
            multiByteUTF8,
            boundaryUTF8,
        ]

        for stringValue in strings {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalString = stringValue  // field 14 (1-byte tag)
            msg.repeatedString = [stringValue, ""]  // field 44 (2-byte tag)
            let bytes: [UInt8] = try msg.serializedBytes()
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
            #expect(decoded == msg)
        }

        let bytePayloads: [Data] = [
            Data(),
            Data([0x42]),
            Data(repeating: 0x11, count: 127),
            Data(repeating: 0x22, count: 128),
            Data(repeating: 0x33, count: 16_384),
        ]
        for payload in bytePayloads {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalBytes = payload  // field 15 (1-byte tag)
            msg.repeatedBytes = [payload, Data()]  // field 45 (2-byte tag)
            let bytes: [UInt8] = try msg.serializedBytes()
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
            #expect(decoded == msg)
        }

        #if canImport(ObjectiveC)
        // Exercise the non-contiguous String.UTF8View fallback path on Apple platforms. When bridging, the standard
        // library's `_bridgeCocoaString` (stdlib/public/core/StringBridge.swift) calls `CFStringCreateCopy`, which just
        // retains an immutable `NSString`. A non-ASCII UTF-16 string has no fast ASCII or UTF-8 pointer, so the bridged
        // `String` has no contiguous UTF-8 storage. An `NSMutableString` has to be copied instead, and that copy can
        // provide contiguous UTF-8 storage. The standard library's own tests (test/stdlib/StringIndex.swift) also use
        // `NSString(characters:length:) as String` to get bridged UTF-16 strings. The empty string bridges to
        // contiguous storage, so it is only used for the round trip.
        for base in ["", multiByteUTF8, boundaryUTF8] {
            let utf16 = Array(base.utf16)
            let bridged = NSString(characters: utf16, length: utf16.count) as String
            if !base.isEmpty {
                #expect(
                    bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil,
                    "\(base.utf8.count)-byte input"
                )
            }
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalString = bridged
            msg.repeatedString = [bridged]
            let bytes: [UInt8] = try msg.serializedBytes()
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
            #expect(decoded.optionalString == base)
            #expect(decoded.repeatedString == [base])
        }
        #endif
    }

    @Test func `maps and submessages serialize exact bytes across 1-byte and multi-byte tags and lengths`() throws {
        var options = BinaryEncodingOptions()
        options.useDeterministicOrdering = true

        var mapMsg = SwiftProtoTesting_TestMap()
        // 1-byte map field tags (fields 1, 2, 14) with short (< 0x80) and long (>= 0x80) entries.
        mapMsg.mapInt32Int32 = [-1: Int32.min, 1: 2, 127: 128]
        mapMsg.mapInt64Int64 = [Int64.min: Int64.max, 0: 127]
        mapMsg.mapStringString = [
            "k": "v",
            "long": String(repeating: "m", count: 140),
        ]
        // 2-byte map field tags (fields 16, 17, 19) with short and long submessage values.
        mapMsg.mapInt32Enum = [1: .foo, 2: .bar]
        mapMsg.mapInt32ForeignMessage = [1: .with { $0.c = 42 }, 2: .with { $0.c = -1 }]
        mapMsg.mapInt32AllTypes = [
            1: .with { $0.optionalInt32 = 1 },
            2: .with { $0.optionalString = String(repeating: "s", count: 140) },
        ]

        let mapBytes: [UInt8] = try mapMsg.serializedBytes(options: options)
        let decodedMap = try SwiftProtoTesting_TestMap(serializedBytes: mapBytes)
        #expect(decodedMap == mapMsg)

        // Submessages: 1-byte tag (TestRecursiveMessage.a = field 1) across empty, small, and >= 0x80 lengths.
        var deep = SwiftProtoTesting_TestRecursiveMessage()
        deep.i = -1
        for i: Int32 in 0..<35 {
            var outer = SwiftProtoTesting_TestRecursiveMessage()
            outer.i = i
            outer.a = deep
            deep = outer
        }
        let recursiveBytes: [UInt8] = try deep.serializedBytes()
        #expect(recursiveBytes.count >= 128)
        let decodedRecursive = try SwiftProtoTesting_TestRecursiveMessage(serializedBytes: recursiveBytes)
        #expect(decodedRecursive == deep)

        // Submessages: 2-byte tag singular (field 18) and repeated (field 48) including empty submessage.
        var nested = SwiftProtoTesting_TestAllTypes()
        nested.optionalNestedMessage = SwiftProtoTesting_TestAllTypes.NestedMessage()
        nested.repeatedNestedMessage = [
            SwiftProtoTesting_TestAllTypes.NestedMessage(),
            .with { $0.bb = 127 },
            .with { $0.bb = -1 },
        ]
        let nestedBytes: [UInt8] = try nested.serializedBytes()
        let decodedNested = try SwiftProtoTesting_TestAllTypes(serializedBytes: nestedBytes)
        #expect(decodedNested == nested)
    }

    @Test func `packed and unpacked varints and enums preserve boundaries and negative sign-extension`() throws {
        var packed = SwiftProtoTesting_TestPackedTypes()
        packed.packedInt32 = [0, 1, 0x7f, 0x80, 0x3fff, 0x4000, Int32.max, -1, Int32.min]
        packed.packedInt64 = [
            0, 1, 0x7f, 0x80, 0x3fff, 0x4000, 0x1f_ffff, 0x0fff_ffff, 0x07_ffff_ffff, 0x03ff_ffff_ffff,
            0x01_ffff_ffff_ffff, Int64.max, -1, Int64.min,
        ]
        packed.packedUint32 = [0, 1, 0x7f, 0x80, 0x3fff, 0x4000, 0x1f_ffff, 0x0fff_ffff, UInt32.max]
        packed.packedUint64 = Self.varintBoundaries
        packed.packedSint32 = [0, -1, 1, -64, 64, -8192, 8192, Int32.min, Int32.max]
        packed.packedSint64 = [0, -1, 1, -64, 64, -8192, 8192, Int64.min, Int64.max]
        // Also push a packed fixed field past 128 bytes to exercise multi-byte packed fixed lengths.
        packed.packedFixed32 = (0..<40).map(UInt32.init)

        let packedBytes: [UInt8] = try packed.serializedBytes()
        let decodedPacked = try SwiftProtoTesting_TestPackedTypes(serializedBytes: packedBytes)
        #expect(decodedPacked == packed)

        // Packed open enums (proto3) with negative and multi-byte unknown enum raw values,
        // plus total packed length >= 0x80.
        var proto3 = SwiftProtoTesting_Test3_TestAllTypesProto3()
        let enumSample: [SwiftProtoTesting_Test3_TestAllTypesProto3.NestedEnum] = [
            .foo,
            .bar,
            .baz,
            .neg,
            .UNRECOGNIZED(0x7f),
            .UNRECOGNIZED(0x80),
            .UNRECOGNIZED(0x3fff),
            .UNRECOGNIZED(0x4000),
            .UNRECOGNIZED(Int(Int32.max)),
            .UNRECOGNIZED(Int(Int32.min)),
        ]
        proto3.repeatedNestedEnum = Array(repeating: enumSample, count: 4).flatMap { $0 }
        let proto3Bytes: [UInt8] = try proto3.serializedBytes()
        let decodedProto3 = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: proto3Bytes)
        #expect(decodedProto3 == proto3)

        // Unpacked proto2 enum field with negative raw value (.neg = -1) must sign-extend to 10 bytes.
        var unpackedEnumMsg = SwiftProtoTesting_TestAllTypes()
        unpackedEnumMsg.repeatedNestedEnum = [.foo, .neg, .baz]
        let unpackedBytes: [UInt8] = try unpackedEnumMsg.serializedBytes()
        let enumTag = Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 51, wireFormat: .varint).rawValue))
        var expectedUnpacked: [UInt8] = []
        expectedUnpacked += enumTag + [1]
        expectedUnpacked += enumTag + Self.referenceEncodeVarint(UInt64(bitPattern: Int64(-1)))
        expectedUnpacked += enumTag + [3]
        #expect(unpackedBytes == expectedUnpacked)
        let decodedUnpacked = try SwiftProtoTesting_TestAllTypes(serializedBytes: unpackedBytes)
        #expect(decodedUnpacked == unpackedEnumMsg)
    }

    @Test func `extensions and MessageSet serialize exact bytes across varint and length boundaries`() throws {
        // Singular, repeated message, and unpacked negative enum extensions.
        var extMsg = SwiftProtoTesting_TestAllExtensions()
        extMsg.SwiftProtoTesting_optionalInt32Extension = -1
        extMsg.SwiftProtoTesting_optionalInt64Extension = Int64.min
        extMsg.SwiftProtoTesting_optionalStringExtension = String(repeating: "e", count: 130)
        extMsg.SwiftProtoTesting_optionalBytesExtension = Data(repeating: 0x7a, count: 128)
        extMsg.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 127 }
        extMsg.SwiftProtoTesting_repeatedNestedMessageExtension = [
            SwiftProtoTesting_TestAllTypes.NestedMessage(),
            .with { $0.bb = -1 },
        ]
        extMsg.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .neg, .bar]

        let extBytes: [UInt8] = try extMsg.serializedBytes()
        let decodedExt = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: extBytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(decodedExt == extMsg)

        // Verify unpacked repeated negative enum extension encodes .neg (-1) as 10 bytes.
        var negEnumExt = SwiftProtoTesting_TestAllExtensions()
        negEnumExt.SwiftProtoTesting_repeatedNestedEnumExtension = [.neg]
        let negEnumExtBytes: [UInt8] = try negEnumExt.serializedBytes()
        let expectedNegExt =
            Self.referenceEncodeVarint(UInt64(FieldTag(fieldNumber: 51, wireFormat: .varint).rawValue))
            + Self.referenceEncodeVarint(UInt64(bitPattern: Int64(-1)))
        #expect(negEnumExtBytes == expectedNegExt)

        // Packed varint and packed enum extensions across 1B..10B boundaries and >= 0x80 total length.
        var packedExt = SwiftProtoTesting_TestPackedExtensions()
        packedExt.SwiftProtoTesting_packedInt32Extension = [0, 0x7f, 0x80, 0x3fff, 0x4000, Int32.max, -1, Int32.min]
        packedExt.SwiftProtoTesting_packedInt64Extension = [0, 0x7f, 0x80, 0x3fff, 0x4000, Int64.max, -1, Int64.min]
        packedExt.SwiftProtoTesting_packedUint32Extension = [0, 0x7f, 0x80, 0x3fff, 0x4000, UInt32.max]
        packedExt.SwiftProtoTesting_packedUint64Extension = Self.varintBoundaries
        packedExt.SwiftProtoTesting_packedSint32Extension = [0, -1, 1, -64, 64, Int32.min, Int32.max]
        packedExt.SwiftProtoTesting_packedSint64Extension = [0, -1, 1, -64, 64, Int64.min, Int64.max]
        packedExt.SwiftProtoTesting_packedEnumExtension = Array(
            repeating: [SwiftProtoTesting_ForeignEnum.foreignFoo, .foreignBar, .foreignBaz],
            count: 50
        ).flatMap { $0 }

        let packedExtBytes: [UInt8] = try packedExt.serializedBytes()
        let decodedPackedExt = try SwiftProtoTesting_TestPackedExtensions(
            serializedBytes: packedExtBytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(decodedPackedExt == packedExt)

        // MessageSet extensions exercising both < 0x80 and >= 0x80 payload lengths.
        var messageSet = SwiftProtoTesting_WireFormat_TestMessageSet()
        messageSet.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i = 123
        messageSet.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = String(
            repeating: "m",
            count: 140
        )

        let messageSetBytes: [UInt8] = try messageSet.serializedBytes()
        let rawMessageSet = try SwiftProtoTesting_RawMessageSet(serializedBytes: messageSetBytes)
        #expect(rawMessageSet.item.count == 2)
        #expect(rawMessageSet.item[0].message.count < 128)
        #expect(rawMessageSet.item[1].message.count >= 128)

        let decodedMessageSet = try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: messageSetBytes,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        #expect(decodedMessageSet == messageSet)
    }

    @Test func `stack-to-heap spill boundaries and multi-grow produce exact bytes`() throws {
        // Test exact serialized byte sizes right around the 256 B stack scratch buffer and
        // 1024 B / 2048 B / 4096 B heap growth thresholds.
        // For optionalBytes (field 15): 1B tag + 2B length varint (for counts 128...16383) = 3B overhead.
        let payloadSizes = [0, 1, 127, 128, 252, 253, 254, 1020, 1021, 1022, 2045, 2046, 5000]
        for payloadSize in payloadSizes {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalBytes = Data((0..<payloadSize).map { UInt8($0 & 0xff) })

            let expectedSize = msg.storageForRuntime.serializedBytesSize()
            let asArray: [UInt8] = try msg.serializedBytes()
            let asData: Data = try msg.serializedBytes()
            #expect(asArray.count == expectedSize)
            #expect(asData.count == expectedSize)
            #expect(Array(asData) == asArray)

            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: asArray)
            #expect(decoded == msg)
        }

        // Empty message returns empty [UInt8] and empty Data.
        let empty = SwiftProtoTesting_TestAllTypes()
        let emptyArray: [UInt8] = try empty.serializedBytes()
        let emptyData: Data = try empty.serializedBytes()
        #expect(emptyArray.isEmpty)
        #expect(emptyData.isEmpty)

        // Direct BinaryEncoder spill from empty and tiny scratch buffers across multiple growths.
        var emptyEncoder = BinaryEncoder(forWritingInto: UnsafeMutableRawBufferPointer(start: nil, count: 0))
        try emptyEncoder.prependVarInt(value: 0x1234_5678)
        #expect(Array(emptyEncoder.bytes) == Self.referenceEncodeVarint(0x1234_5678))

        // Enforce 2 GiB cap and integer overflow protection without allocating 2 GiB.
        var capEncoder = BinaryEncoder(forWritingInto: UnsafeMutableRawBufferPointer(start: nil, count: 0))
        try capEncoder.prependVarInt(value: 42)  // Spills to heap first (ownsBuffer = true).
        #expect(throws: BinaryEncodingError.missingRequiredFields) {
            try capEncoder.grow(needed: 0x7fff_fffe)  // 1 + 0x7fff_fffe == 0x7fff_ffff >= limit
        }
        #expect(throws: BinaryEncodingError.missingRequiredFields) {
            try capEncoder.grow(needed: Int.max)  // overflow check
        }
        // Buffer remains intact after failed grow.
        #expect(Array(capEncoder.bytes) == [42])

        // Large single-field jump (> initialHeapCapacity) keeps headroom so prepending the tag
        // and length varint does not trigger an immediate 2x reallocation.
        var scratch = [UInt8](repeating: 0, count: 256)
        try scratch.withUnsafeMutableBytes { rawBuffer in
            var bigEncoder = BinaryEncoder(forWritingInto: rawBuffer)
            let payload = Data(repeating: 0xab, count: 4096)
            try bigEncoder.serializeBytesField(payload, for: 15)
            // Tag (1 B) + length varint (2 B) + 4096 B = 4099 B.
            #expect(bigEncoder.usedCount == 4099)
            // Capacity should be 4096 + headroom (64 B), not doubled to 8192 B.
            #expect(bigEncoder.available == 61)
            // Prepending a delimited length prefix (2 B) fits in the remaining headroom.
            try bigEncoder.prependDelimitedLength()
            #expect(bigEncoder.usedCount == 4101)
            #expect(bigEncoder.available == 59)
        }
    }

    @Test func `deeply nested messages serialize in single pass with exact wire bytes`() throws {
        // Nest 120 levels deep (exceeds default decode depth limit of 100 and spills out of the
        // 256 B stack scratch buffer while unwinding length prefixes).
        let depth = 120
        var deep = SwiftProtoTesting_TestRecursiveMessage()
        deep.i = Int32(depth)
        for level in stride(from: depth - 1, through: 0, by: -1) {
            var outer = SwiftProtoTesting_TestRecursiveMessage()
            outer.i = Int32(level)
            outer.a = deep
            deep = outer
        }

        let encoded: [UInt8] = try deep.serializedBytes()
        let expectedDeepSize = deep.storageForRuntime.serializedBytesSize()
        #expect(encoded.count == expectedDeepSize)
        #expect(encoded.count > 256)

        var decodeOptions = BinaryDecodingOptions()
        decodeOptions.messageDepthLimit = depth + 10
        let decoded = try SwiftProtoTesting_TestRecursiveMessage(serializedBytes: encoded, options: decodeOptions)
        #expect(decoded == deep)
    }

    @Test func `deterministic map encoding emits keys in strictly ascending wire order`() throws {
        var options = BinaryEncodingOptions()
        options.useDeterministicOrdering = true

        // String keys (field 14): verify raw wire order is strictly ascending.
        let stringMapMsg = SwiftProtoTesting_TestMap.with {
            $0.mapStringString = [
                "z": "Z",
                "a": "A",
                "m": "M",
                "0": "0",
                "UPPER": "U",
                "": "empty",
            ]
        }
        let stringMapBytes: [UInt8] = try stringMapMsg.serializedBytes(options: options)
        let decodedStringKeys = Self.extractMapEntryStringKeys(from: stringMapBytes, expectedFieldNumber: 14)
        #expect(decodedStringKeys == ["", "0", "UPPER", "a", "m", "z"])

        // Int32 keys (field 1): verify raw wire order is strictly ascending (including negatives).
        let intMapMsg = SwiftProtoTesting_TestMap.with {
            $0.mapInt32Int32 = [100: 1, -50: 2, 0: 3, Int32.min: 4, Int32.max: 5, 7: 6]
        }
        let intMapBytes: [UInt8] = try intMapMsg.serializedBytes(options: options)
        let decodedIntKeys = Self.extractMapEntryVarintKeys(from: intMapBytes, expectedFieldNumber: 1)
            .map { Int32(truncatingIfNeeded: $0) }
        #expect(decodedIntKeys == [Int32.min, -50, 0, 7, 100, Int32.max])

        // Bool keys (field 13): false precedes true.
        let boolMapMsg = SwiftProtoTesting_TestMap.with {
            $0.mapBoolBool = [true: false, false: true]
        }
        let boolMapBytes: [UInt8] = try boolMapMsg.serializedBytes(options: options)
        let decodedBoolKeys = Self.extractMapEntryVarintKeys(from: boolMapBytes, expectedFieldNumber: 13)
        #expect(decodedBoolKeys == [0, 1])
    }

    @Test func `throwing missingRequiredFields after spilling to heap does not leak`() throws {
        // Place populated repeated messages (encoded first by backwards serialization, forcing
        // multiple heap spills) alongside an uninitialized optionalMessage (field 1, encoded last
        // so missingRequiredFields throws after spilling to heap).
        var msg = SwiftProtoTesting_TestRequiredForeign()
        var validRequired = SwiftProtoTesting_TestRequired()
        validRequired.a = 1
        validRequired.b = 2
        validRequired.c = 3
        msg.repeatedMessage = Array(repeating: validRequired, count: 200)
        msg.optionalMessage = SwiftProtoTesting_TestRequired()  // missing required fields a, b, c

        for _ in 0..<8 {
            #expect(throws: BinaryEncodingError.missingRequiredFields) {
                let _: [UInt8] = try msg.serializedBytes()
            }
        }

        // Also test uninitialized element at index 0 of repeatedMessage with large valid elements
        // at higher indices (encoded first in reverse order -> heap spill -> throw on index 0).
        var repeatedFail = SwiftProtoTesting_TestRequiredForeign()
        repeatedFail.repeatedMessage = [SwiftProtoTesting_TestRequired()] + Array(repeating: validRequired, count: 200)
        #expect(throws: BinaryEncodingError.missingRequiredFields) {
            let _: [UInt8] = try repeatedFail.serializedBytes()
        }
    }

    @Test func `packed fixed-width bulk copy and unpacked fixed-width fields round-trip across spills`() throws {
        var packed = SwiftProtoTesting_TestPackedTypes()
        packed.packedBool = [true, false, true, true, false]
        packed.packedFixed32 = (0..<100).map { UInt32($0) * 0x0102_0304 }
        packed.packedFixed64 = (0..<100).map { UInt64($0) * 0x0102_0304_0506_0708 }
        packed.packedSfixed32 = (-50..<50).map { Int32($0) * 1000 }
        packed.packedSfixed64 = (-50..<50).map { Int64($0) * 1_000_000_000 }
        packed.packedFloat = [-1.5, 0.0, 1.25, Float.pi, Float.greatestFiniteMagnitude]
        packed.packedDouble = [-2.5, 0.0, 3.141592653589793, Double.greatestFiniteMagnitude]

        let packedBytes: [UInt8] = try packed.serializedBytes()
        let expectedPackedSize = packed.storageForRuntime.serializedBytesSize()
        #expect(packedBytes.count == expectedPackedSize)
        #expect(packedBytes.count > 1024)
        let decodedPacked = try SwiftProtoTesting_TestPackedTypes(serializedBytes: packedBytes)
        #expect(decodedPacked == packed)

        var unpacked = SwiftProtoTesting_TestUnpackedTypes()
        unpacked.unpackedBool = [true, false, true]
        unpacked.unpackedFixed32 = [0, 1, 0x1234_5678, UInt32.max]
        unpacked.unpackedFixed64 = [0, 1, 0x0123_4567_89ab_cdef, UInt64.max]
        unpacked.unpackedSfixed32 = [Int32.min, -1, 0, Int32.max]
        unpacked.unpackedSfixed64 = [Int64.min, -1, 0, Int64.max]
        unpacked.unpackedFloat = [-1.0, 0.5, 42.25]
        unpacked.unpackedDouble = [-1.0, 0.5, 42.25]

        let unpackedBytes: [UInt8] = try unpacked.serializedBytes()
        let expectedUnpackedSize = unpacked.storageForRuntime.serializedBytesSize()
        #expect(unpackedBytes.count == expectedUnpackedSize)
        let decodedUnpacked = try SwiftProtoTesting_TestUnpackedTypes(serializedBytes: unpackedBytes)
        #expect(decodedUnpacked == unpacked)
    }

    #if canImport(ObjectiveC)
    @Test func `non-contiguous bridged UTF-16 NSString serializes cleanly across stack and heap spills`() throws {
        // Exercise non-contiguous UTF-8 fallback across 256 B stack spill and 1024 B heap growth.
        for repeatCount in [126, 127, 128, 129, 600] {
            let base = String(repeating: "é", count: repeatCount)  // 2 * repeatCount UTF-8 bytes
            let utf16 = Array(base.utf16)
            let bridged = NSString(characters: utf16, length: utf16.count) as String
            #expect(bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil)

            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalString = bridged
            let bytes: [UInt8] = try msg.serializedBytes()
            let expectedStringSize = msg.storageForRuntime.serializedBytesSize()
            #expect(bytes.count == expectedStringSize)
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
            #expect(decoded.optionalString == base)
        }
    }
    #endif

    private static func readVarint(from bytes: [UInt8], index: inout Int) -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 {
                return result
            }
            shift += 7
        }
        return result
    }

    private static func extractMapEntryStringKeys(
        from bytes: [UInt8],
        expectedFieldNumber: UInt64
    ) -> [String] {
        var keys: [String] = []
        var i = 0
        while i < bytes.count {
            let tag = readVarint(from: bytes, index: &i)
            #expect((tag >> 3) == expectedFieldNumber)
            #expect((tag & 0x7) == 2)
            let entryLength = Int(readVarint(from: bytes, index: &i))
            let entryEnd = i + entryLength
            var entryKey = ""
            while i < entryEnd {
                let subTag = readVarint(from: bytes, index: &i)
                let subFieldNumber = subTag >> 3
                let subLen = Int(readVarint(from: bytes, index: &i))
                if subFieldNumber == 1 {
                    entryKey = String(decoding: bytes[i..<(i + subLen)], as: UTF8.self)
                }
                i += subLen
            }
            keys.append(entryKey)
        }
        return keys
    }

    private static func extractMapEntryVarintKeys(
        from bytes: [UInt8],
        expectedFieldNumber: UInt64
    ) -> [UInt64] {
        var keys: [UInt64] = []
        var i = 0
        while i < bytes.count {
            let tag = readVarint(from: bytes, index: &i)
            #expect((tag >> 3) == expectedFieldNumber)
            #expect((tag & 0x7) == 2)
            let entryLength = Int(readVarint(from: bytes, index: &i))
            let entryEnd = i + entryLength
            var entryKey: UInt64 = 0
            while i < entryEnd {
                let subTag = readVarint(from: bytes, index: &i)
                let subFieldNumber = subTag >> 3
                let val = readVarint(from: bytes, index: &i)
                if subFieldNumber == 1 {
                    entryKey = val
                }
            }
            keys.append(entryKey)
        }
        return keys
    }
}
