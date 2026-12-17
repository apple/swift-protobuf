// Tests/SwiftProtobufTests/Test_BinarySize.swift - Tests for binary size calculation
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Unit tests verifying `MessageStorage.serializedBytesSize()`, `ExtensionStorage.serializedBytesSize()`, and
/// `Varint.encode(_:to:)`.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

@Suite struct Test_BinarySize {
    private func expectSerializedSizeMatchesWireBytes<M: Message>(
        _ message: M,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let bytes: [UInt8] = try message.serializedBytes()
        #expect(message.storageForRuntime.serializedBytesSize() == bytes.count, sourceLocation: sourceLocation)
    }

    @Test func emptyMessage() throws {
        let emptyProto2 = SwiftProtoTesting_TestEmptyMessage()
        #expect(emptyProto2.storageForRuntime.serializedBytesSize() == 0)
        try expectSerializedSizeMatchesWireBytes(emptyProto2)

        let emptyAllTypes = SwiftProtoTesting_TestAllTypes()
        #expect(emptyAllTypes.storageForRuntime.serializedBytesSize() == 0)
        try expectSerializedSizeMatchesWireBytes(emptyAllTypes)

        let emptyExtensions = SwiftProtoTesting_TestAllExtensions()
        #expect(emptyExtensions._protobuf_extensionStorage().serializedBytesSize() == 0)
        #expect(emptyExtensions.storageForRuntime.serializedBytesSize() == 0)
        try expectSerializedSizeMatchesWireBytes(emptyExtensions)
    }

    @Test func singularScalars() throws {
        // Zero / minimum positive values.
        var zeroMsg = SwiftProtoTesting_TestAllTypes()
        zeroMsg.optionalInt32 = 0
        zeroMsg.optionalInt64 = 0
        zeroMsg.optionalUint32 = 0
        zeroMsg.optionalUint64 = 0
        zeroMsg.optionalSint32 = 0
        zeroMsg.optionalSint64 = 0
        zeroMsg.optionalFixed32 = 0
        zeroMsg.optionalFixed64 = 0
        zeroMsg.optionalSfixed32 = 0
        zeroMsg.optionalSfixed64 = 0
        zeroMsg.optionalFloat = 0
        zeroMsg.optionalDouble = 0
        zeroMsg.optionalBool = false
        zeroMsg.optionalNestedEnum = .foo
        try expectSerializedSizeMatchesWireBytes(zeroMsg)

        // Negative values (10-byte varints for int32/int64/enum, small zigzag for sint32/sint64).
        var negMsg = SwiftProtoTesting_TestAllTypes()
        negMsg.optionalInt32 = -1
        negMsg.optionalInt64 = Int64.min
        negMsg.optionalUint32 = UInt32.max
        negMsg.optionalUint64 = UInt64.max
        negMsg.optionalSint32 = -1
        negMsg.optionalSint64 = Int64.min
        negMsg.optionalFixed32 = UInt32.max
        negMsg.optionalFixed64 = UInt64.max
        negMsg.optionalSfixed32 = Int32.min
        negMsg.optionalSfixed64 = Int64.min
        negMsg.optionalFloat = -3.25
        negMsg.optionalDouble = -1e100
        negMsg.optionalBool = true
        negMsg.optionalNestedEnum = .neg
        try expectSerializedSizeMatchesWireBytes(negMsg)

        // Extreme zigzag & varint boundary values.
        for int32Value in [Int32.min, -128, -1, 0, 1, 127, 128, 16383, 16384, Int32.max] {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalInt32 = int32Value
            msg.optionalSint32 = int32Value
            try expectSerializedSizeMatchesWireBytes(msg)
        }
        for int64Value in [Int64.min, -1, 0, 1, 0x7f, 0x80, 0x3fff, 0x4000, Int64.max] {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalInt64 = int64Value
            msg.optionalSint64 = int64Value
            try expectSerializedSizeMatchesWireBytes(msg)
        }

        // 5-byte field tag (field number 268435455 = 2^28 - 1).
        var largeTag = SwiftProtoTesting_TestReallyLargeTagNumber()
        largeTag.a = 1
        largeTag.bb = -1
        #expect(largeTag.storageForRuntime.serializedBytesSize() == (1 + 1) + (5 + 10))
        try expectSerializedSizeMatchesWireBytes(largeTag)
    }

    @Test func strings() throws {
        let shortASCII = "hello"
        let multiByteUTF8 = "héllo 🌍 こんにちは"
        let longASCII = String(repeating: "a", count: 128)
        let longUTF8 = String(repeating: "🌍", count: 40)  // 160 UTF-8 bytes

        for value in ["", shortASCII, multiByteUTF8, longASCII, longUTF8] {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalString = value
            try expectSerializedSizeMatchesWireBytes(msg)
        }

        var repeated = SwiftProtoTesting_TestAllTypes()
        repeated.repeatedString = ["", shortASCII, multiByteUTF8, longASCII, longUTF8]
        try expectSerializedSizeMatchesWireBytes(repeated)

        #if canImport(ObjectiveC)
        // Bridged UTF-16 NSString without contiguous UTF-8 storage.
        for base in ["", multiByteUTF8, longUTF8] {
            let utf16 = Array(base.utf16)
            let bridged = NSString(characters: utf16, length: utf16.count) as String
            if !base.isEmpty {
                #expect(bridged.utf8.withContiguousStorageIfAvailable { _ in true } == nil)
            }
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalString = bridged
            msg.repeatedString = [bridged, "ascii"]
            try expectSerializedSizeMatchesWireBytes(msg)
        }
        #endif
    }

    @Test func bytesFields() throws {
        let empty = Data()
        let short = Data([0x01, 0x02, 0x03])
        let boundary127 = Data(repeating: 0xab, count: 127)
        let boundary128 = Data(repeating: 0xcd, count: 128)

        for value in [empty, short, boundary127, boundary128] {
            var msg = SwiftProtoTesting_TestAllTypes()
            msg.optionalBytes = value
            try expectSerializedSizeMatchesWireBytes(msg)
        }

        var repeated = SwiftProtoTesting_TestAllTypes()
        repeated.repeatedBytes = [empty, short, boundary127, boundary128]
        try expectSerializedSizeMatchesWireBytes(repeated)
    }

    @Test func messagesAndGroups() throws {
        // Empty singular submessage and empty singular group.
        var emptyNested = SwiftProtoTesting_TestAllTypes()
        emptyNested.optionalNestedMessage = SwiftProtoTesting_TestAllTypes.NestedMessage()
        emptyNested.optionalGroup = SwiftProtoTesting_TestAllTypes.OptionalGroup()
        try expectSerializedSizeMatchesWireBytes(emptyNested)

        // Populated singular and repeated submessages and groups, including nested >= 128B payloads.
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.optionalNestedMessage = .with { $0.bb = -42 }
        msg.optionalForeignMessage = .with { $0.c = 123_456 }
        msg.optionalGroup = .with { $0.a = -7 }
        msg.repeatedNestedMessage = [
            SwiftProtoTesting_TestAllTypes.NestedMessage(),
            .with { $0.bb = 1 },
            .with { $0.bb = -1 },
        ]
        msg.repeatedGroup = [
            SwiftProtoTesting_TestAllTypes.RepeatedGroup(),
            .with { $0.a = 42 },
            .with { $0.a = Int32.min },
        ]
        try expectSerializedSizeMatchesWireBytes(msg)

        // Deeply nested message crossing the 128-byte length-prefix boundary.
        var container = SwiftProtoTesting_TestAllTypes()
        container.optionalString = String(repeating: "x", count: 150)
        var outer = SwiftProtoTesting_NestedTestAllTypes()
        outer.payload = container
        outer.child = .with {
            $0.payload = msg
            $0.repeatedChild = [
                .with { $0.payload = container },
                SwiftProtoTesting_NestedTestAllTypes(),
            ]
        }
        try expectSerializedSizeMatchesWireBytes(outer)
    }

    @Test func packedAndUnpackedNumericArrays() throws {
        // Packed numeric arrays (including multi-byte packed lengths >= 128 bytes).
        var packed = SwiftProtoTesting_TestPackedTypes()
        packed.packedInt32 = [0, 1, 127, 128, -1, Int32.min, Int32.max]
        packed.packedInt64 = [0, 1, 0x3fff, 0x4000, -1, Int64.min, Int64.max]
        packed.packedUint32 = [0, 1, 0x7f, 0x80, UInt32.max]
        packed.packedUint64 = [0, 1, 0x7f, 0x80, UInt64.max]
        packed.packedSint32 = [0, -1, 1, -64, 64, Int32.min, Int32.max]
        packed.packedSint64 = [0, -1, 1, -64, 64, Int64.min, Int64.max]
        packed.packedFixed32 = Array(repeating: 0x1234_5678, count: 40)  // 160 bytes packed payload
        packed.packedFixed64 = [0, 1, UInt64.max]
        packed.packedSfixed32 = [Int32.min, -1, 0, 1, Int32.max]
        packed.packedSfixed64 = Array(repeating: Int64.min, count: 20)  // 160 bytes packed payload
        packed.packedFloat = [-1.5, 0.0, 2.5]
        packed.packedDouble = [-1e50, 0.0, 3.14159]
        packed.packedBool = Array(repeating: true, count: 130) + [false]  // 131 bytes packed payload
        try expectSerializedSizeMatchesWireBytes(packed)

        // Unpacked numeric arrays.
        var unpacked = SwiftProtoTesting_TestUnpackedTypes()
        unpacked.unpackedInt32 = [0, 1, 127, 128, -1, Int32.min, Int32.max]
        unpacked.unpackedInt64 = [0, 1, 0x3fff, 0x4000, -1, Int64.min, Int64.max]
        unpacked.unpackedUint32 = [0, 1, 0x7f, 0x80, UInt32.max]
        unpacked.unpackedUint64 = [0, 1, 0x7f, 0x80, UInt64.max]
        unpacked.unpackedSint32 = [0, -1, 1, -64, 64, Int32.min, Int32.max]
        unpacked.unpackedSint64 = [0, -1, 1, -64, 64, Int64.min, Int64.max]
        unpacked.unpackedFixed32 = [0, 1, UInt32.max]
        unpacked.unpackedFixed64 = [0, 1, UInt64.max]
        unpacked.unpackedSfixed32 = [Int32.min, -1, 0, 1, Int32.max]
        unpacked.unpackedSfixed64 = [Int64.min, -1, 0, 1, Int64.max]
        unpacked.unpackedFloat = [-1.5, 0.0, 2.5]
        unpacked.unpackedDouble = [-1e50, 0.0, 3.14159]
        unpacked.unpackedBool = [false, true, false]
        try expectSerializedSizeMatchesWireBytes(unpacked)
    }

    @Test func packedAndUnpackedEnums() throws {
        // Proto2 packed enum (short and >= 128-byte payload).
        var packed = SwiftProtoTesting_TestPackedTypes()
        packed.packedEnum = [.foreignFoo, .foreignBar, .foreignBaz]
        try expectSerializedSizeMatchesWireBytes(packed)

        packed.packedEnum = Array(repeating: .foreignBaz, count: 140)
        try expectSerializedSizeMatchesWireBytes(packed)

        // Proto2 unpacked enums (including negative enum value).
        var unpacked = SwiftProtoTesting_TestUnpackedTypes()
        unpacked.unpackedEnum = [.foreignFoo, .foreignBar, .foreignBaz]
        try expectSerializedSizeMatchesWireBytes(unpacked)

        var unpackedWithNeg = SwiftProtoTesting_TestAllTypes()
        unpackedWithNeg.repeatedNestedEnum = [.foo, .bar, .baz, .neg]
        try expectSerializedSizeMatchesWireBytes(unpackedWithNeg)

        // Proto3 singular & packed enums with negative and unrecognized raw values.
        var proto3Default = SwiftProtoTesting_Test3_TestAllTypesProto3()
        proto3Default.optionalNestedEnum = .foo
        #expect(proto3Default.storageForRuntime.serializedBytesSize() == 0)
        try expectSerializedSizeMatchesWireBytes(proto3Default)

        var proto3Enums = SwiftProtoTesting_Test3_TestAllTypesProto3()
        proto3Enums.optionalNestedEnum = .UNRECOGNIZED(-42)
        proto3Enums.repeatedNestedEnum = [
            .foo,
            .bar,
            .neg,
            .UNRECOGNIZED(-1),
            .UNRECOGNIZED(Int(Int32.min)),
            .UNRECOGNIZED(128),
            .UNRECOGNIZED(Int(Int32.max)),
        ]
        try expectSerializedSizeMatchesWireBytes(proto3Enums)

        // Packed proto3 enum exceeding 128 bytes due to 10-byte negative varints.
        var proto3LargePacked = SwiftProtoTesting_Test3_TestAllTypesProto3()
        proto3LargePacked.repeatedNestedEnum = Array(repeating: .UNRECOGNIZED(-1), count: 20)
        try expectSerializedSizeMatchesWireBytes(proto3LargePacked)
    }

    @Test func mapFields() throws {
        var mapMsg = SwiftProtoTesting_TestMap()
        mapMsg.mapInt32Int32 = [0: 0, -1: Int32.min, 127: 128, Int32.max: -42]
        mapMsg.mapInt64Int64 = [Int64.min: Int64.max, 0: 1]
        mapMsg.mapUint32Uint32 = [0: 0, UInt32.max: 128]
        mapMsg.mapUint64Uint64 = [0: 0, UInt64.max: 0x4000]
        mapMsg.mapSint32Sint32 = [-1: -64, 64: Int32.min]
        mapMsg.mapSint64Sint64 = [-1: Int64.max, Int64.min: 0]
        mapMsg.mapFixed32Fixed32 = [1: 2, UInt32.max: 0]
        mapMsg.mapFixed64Fixed64 = [1: 2, UInt64.max: 0]
        mapMsg.mapSfixed32Sfixed32 = [-1: 1]
        mapMsg.mapSfixed64Sfixed64 = [Int64.min: Int64.max]
        mapMsg.mapInt32Float = [1: -2.5]
        mapMsg.mapInt32Double = [1: 3.14]
        mapMsg.mapBoolBool = [false: true, true: false]
        mapMsg.mapStringString = [
            "": "",
            "k": "v",
            "long-key": String(repeating: "m", count: 140),
        ]
        mapMsg.mapInt32Bytes = [
            1: Data(),
            2: Data(repeating: 0x55, count: 135),
        ]
        mapMsg.mapInt32Enum = [
            1: .foo,
            2: .bar,
            3: .UNRECOGNIZED(-7),
            4: .UNRECOGNIZED(100_000),
        ]
        mapMsg.mapInt32ForeignMessage = [
            1: SwiftProtoTesting_ForeignMessage(),
            2: .with { $0.c = -1 },
        ]
        mapMsg.mapStringForeignMessage = [
            "empty": SwiftProtoTesting_ForeignMessage(),
            String(repeating: "k", count: 130): .with { $0.c = 42 },
        ]
        mapMsg.mapInt32AllTypes = [
            1: SwiftProtoTesting_TestAllTypes(),
            2: .with { $0.optionalString = String(repeating: "s", count: 150) },
        ]
        try expectSerializedSizeMatchesWireBytes(mapMsg)
    }

    @Test func extensions() throws {
        var ext = SwiftProtoTesting_TestAllExtensions()
        ext.SwiftProtoTesting_optionalInt32Extension = -1
        ext.SwiftProtoTesting_optionalInt64Extension = Int64.min
        ext.SwiftProtoTesting_optionalUint32Extension = UInt32.max
        ext.SwiftProtoTesting_optionalUint64Extension = UInt64.max
        ext.SwiftProtoTesting_optionalSint32Extension = -123
        ext.SwiftProtoTesting_optionalSint64Extension = Int64.min
        ext.SwiftProtoTesting_optionalFixed32Extension = 42
        ext.SwiftProtoTesting_optionalFixed64Extension = 42
        ext.SwiftProtoTesting_optionalSfixed32Extension = -42
        ext.SwiftProtoTesting_optionalSfixed64Extension = -42
        ext.SwiftProtoTesting_optionalFloatExtension = 1.5
        ext.SwiftProtoTesting_optionalDoubleExtension = -2.5
        ext.SwiftProtoTesting_optionalBoolExtension = true
        ext.SwiftProtoTesting_optionalStringExtension = String(repeating: "e", count: 135)
        ext.SwiftProtoTesting_optionalBytesExtension = Data(repeating: 0xfe, count: 130)
        ext.SwiftProtoTesting_optionalGroupExtension = .with { $0.a = -9 }
        ext.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 99 }
        ext.SwiftProtoTesting_optionalNestedEnumExtension = .neg
        ext.SwiftProtoTesting_repeatedInt32Extension = [0, -1, 128, Int32.max]
        ext.SwiftProtoTesting_repeatedStringExtension = ["", "abc", String(repeating: "r", count: 130)]
        ext.SwiftProtoTesting_repeatedBytesExtension = [Data(), Data([1, 2, 3])]
        ext.SwiftProtoTesting_repeatedGroupExtension = [
            SwiftProtoTesting_RepeatedGroup_extension(),
            .with { $0.a = 7 },
        ]
        ext.SwiftProtoTesting_repeatedNestedMessageExtension = [
            SwiftProtoTesting_TestAllTypes.NestedMessage(),
            .with { $0.bb = -1 },
        ]
        ext.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar, .neg]

        let extBytes: [UInt8] = try ext.serializedBytes()
        #expect(ext.storageForRuntime.serializedBytesSize() == extBytes.count)
        #expect(ext._protobuf_extensionStorage().serializedBytesSize() == extBytes.count)

        // Packed extensions (including >= 128-byte packed payloads).
        var packedExt = SwiftProtoTesting_TestPackedExtensions()
        packedExt.SwiftProtoTesting_packedInt32Extension = [0, 127, 128, -1, Int32.min]
        packedExt.SwiftProtoTesting_packedInt64Extension = [0, -1, Int64.max]
        packedExt.SwiftProtoTesting_packedUint32Extension = [0, UInt32.max]
        packedExt.SwiftProtoTesting_packedUint64Extension = [0, UInt64.max]
        packedExt.SwiftProtoTesting_packedSint32Extension = [-1, 1, Int32.min]
        packedExt.SwiftProtoTesting_packedSint64Extension = [-1, 1, Int64.max]
        packedExt.SwiftProtoTesting_packedFixed32Extension = Array(repeating: 7, count: 40)
        packedExt.SwiftProtoTesting_packedFixed64Extension = [1, 2, 3]
        packedExt.SwiftProtoTesting_packedSfixed32Extension = [-1, 0, 1]
        packedExt.SwiftProtoTesting_packedSfixed64Extension = [-1, 0, 1]
        packedExt.SwiftProtoTesting_packedFloatExtension = [1.0, 2.0]
        packedExt.SwiftProtoTesting_packedDoubleExtension = [3.0, 4.0]
        packedExt.SwiftProtoTesting_packedBoolExtension = Array(repeating: true, count: 130)
        packedExt.SwiftProtoTesting_packedEnumExtension = [.foreignFoo, .foreignBar, .foreignBaz]

        let packedExtBytes: [UInt8] = try packedExt.serializedBytes()
        #expect(packedExt.storageForRuntime.serializedBytesSize() == packedExtBytes.count)
        #expect(packedExt._protobuf_extensionStorage().serializedBytesSize() == packedExtBytes.count)
    }

    @Test func messageSetItems() throws {
        // Small type IDs with short (< 128B) payloads and nested recursive MessageSet.
        var mset = SwiftProtoTesting_WireFormat_TestMessageSet()
        mset.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension = .with {
            $0.i = -123
            $0.recursive.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = "nested"
        }
        mset.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = "short"

        let shortBytes: [UInt8] = try mset.serializedBytes()
        #expect(mset.storageForRuntime.serializedBytesSize() == shortBytes.count)
        #expect(mset._protobuf_extensionStorage().serializedBytesSize() == shortBytes.count)

        // Large type IDs (> 2^29) and >= 128B payloads.
        var largeMset = SwiftProtoTesting_WireFormat_TestMessageSet()
        largeMset.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = String(
            repeating: "a",
            count: 150
        )
        largeMset.SwiftProtoTesting_TestMessageSetExtensionLargeTypeID1_messageSetExtension.i = Int32.min
        largeMset.SwiftProtoTesting_TestMessageSetExtensionLargeTypeID2_messageSetExtension.str = String(
            repeating: "b",
            count: 200
        )

        let largeBytes: [UInt8] = try largeMset.serializedBytes()
        #expect(largeMset.storageForRuntime.serializedBytesSize() == largeBytes.count)
        #expect(largeMset._protobuf_extensionStorage().serializedBytesSize() == largeBytes.count)

        // MessageSet embedded inside a container message.
        var container = SwiftProtoTesting_TestMessageSetContainer()
        container.messageSet = largeMset
        try expectSerializedSizeMatchesWireBytes(container)
    }

    @Test func unknownFields() throws {
        // Unknown fields alone.
        var onlyUnknown = SwiftProtoTesting_TestEmptyMessage()
        onlyUnknown.unknownFields.append(protobufData: Data([0x08, 0x96, 0x01, 0x12, 0x03, 0x61, 0x62, 0x63]))
        #expect(onlyUnknown.storageForRuntime.serializedBytesSize() == 8)
        try expectSerializedSizeMatchesWireBytes(onlyUnknown)

        // Unknown fields combined with regular fields.
        var regularPlusUnknown = SwiftProtoTesting_TestAllTypes()
        regularPlusUnknown.optionalInt32 = 42
        regularPlusUnknown.optionalString = "hello"
        regularPlusUnknown.unknownFields.append(protobufData: Data([0xf8, 0x06, 0x01]))
        try expectSerializedSizeMatchesWireBytes(regularPlusUnknown)

        // Unknown fields combined with extensions.
        var extPlusUnknown = SwiftProtoTesting_TestAllExtensions()
        extPlusUnknown.SwiftProtoTesting_optionalInt32Extension = 7
        extPlusUnknown.unknownFields.append(protobufData: Data([0xf8, 0x06, 0x02]))
        let extPlusUnknownBytes: [UInt8] = try extPlusUnknown.serializedBytes()
        #expect(extPlusUnknown.storageForRuntime.serializedBytesSize() == extPlusUnknownBytes.count)
        #expect(extPlusUnknown._protobuf_extensionStorage().serializedBytesSize() == extPlusUnknownBytes.count - 3)
    }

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
