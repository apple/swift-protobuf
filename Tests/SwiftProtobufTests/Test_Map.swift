// Tests/SwiftProtobufTests/Test_Map.swift - Exercise Map handling
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Maps are a new feature for both proto2 and proto3.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_Map: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestMap

    func assertMapEncode(
        _ expectedBlocks: [[UInt8]],
        file: XCTestFileArgType = #filePath,
        line: UInt = #line,
        configure: (inout MessageTestType) -> Void
    ) {
        let empty = MessageTestType()
        var configured = empty
        configure(&configured)
        XCTAssert(configured != empty, "Object should not be equal to empty object", file: file, line: line)
        do {
            let encoded: [UInt8] = try configured.serializedBytes()
            // Reorder the provided blocks to match what we were given
            var t = encoded[0..<encoded.count]
            var availableBlocks = expectedBlocks
            var matched = true  // Last check found a match
            while matched && !availableBlocks.isEmpty {
                matched = false
                for n in 0..<availableBlocks.count {
                    let e = availableBlocks[n]
                    if e.count == t.count && t == e[0..<e.count] {
                        t = []
                        availableBlocks.remove(at: n)
                        matched = true
                        break
                    } else if e.count < t.count && t[0..<e.count] == e[0..<e.count] {
                        t = t[e.count..<t.count]
                        availableBlocks.remove(at: n)
                        matched = true
                        break
                    }
                }
            }
            XCTAssert(
                availableBlocks.isEmpty && t.isEmpty,
                "Did not encode correctly: got \(encoded)",
                file: file,
                line: line
            )
            do {
                let decoded = try MessageTestType(serializedBytes: encoded)
                XCTAssert(
                    decoded == configured,
                    "Encode/decode cycle should generate equal object",
                    file: file,
                    line: line
                )
            } catch let e {
                XCTFail("Encode/decode cycle should not fail: \(e)", file: file, line: line)
            }
        } catch let e {
            XCTFail("Serialization failed for \(configured): \(e)", file: file, line: line)
        }
    }

    func test_mapInt32Int32() {
        assertMapEncode([[10, 4, 8, 1, 16, 2]]) { (o: inout MessageTestType) in
            o.mapInt32Int32 = [1: 2]
        }
        assertMapEncode([[10, 4, 8, 1, 16, 2], [10, 4, 8, 3, 16, 4]]) { (o: inout MessageTestType) in
            o.mapInt32Int32 = [1: 2, 3: 4]
        }
        assertDecodeSucceeds([10, 4, 8, 1, 16, 2]) {
            $0.mapInt32Int32 == [1: 2]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [10, 2, 8, 1], recodedBytes: [10, 4, 8, 1, 16, 0]) {
            $0.mapInt32Int32 == [1: 0]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [10, 2, 16, 2], recodedBytes: [10, 4, 8, 0, 16, 2]) {
            $0.mapInt32Int32 == [0: 2]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [10, 0], recodedBytes: [10, 4, 8, 0, 16, 0]) {
            $0.mapInt32Int32 == [0: 0]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(inputBytes: [10, 6, 8, 1, 24, 3, 16, 2], recodedBytes: [10, 4, 8, 1, 16, 2]) {
            $0.mapInt32Int32 == [1: 2]
        }
    }

    func test_mapInt64Int64() {
        assertMapEncode([
            [18, 4, 8, 0, 16, 0],
            [
                18, 21, 8, 255, 255, 255, 255, 255, 255, 255, 255, 127, 16, 128, 128, 128, 128, 128, 128, 128, 128, 128,
                1,
            ],
        ]) { (o: inout MessageTestType) in
            o.mapInt64Int64 = [Int64.max: Int64.min, 0: 0]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [18, 2, 8, 1], recodedBytes: [18, 4, 8, 1, 16, 0]) {
            $0.mapInt64Int64 == [1: 0]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [18, 2, 16, 2], recodedBytes: [18, 4, 8, 0, 16, 2]) {
            $0.mapInt64Int64 == [0: 2]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [18, 0], recodedBytes: [18, 4, 8, 0, 16, 0]) {
            $0.mapInt64Int64 == [0: 0]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(inputBytes: [18, 6, 8, 1, 24, 3, 16, 2], recodedBytes: [18, 4, 8, 1, 16, 2]) {
            $0.mapInt64Int64 == [1: 2]
        }
    }

    func test_mapUint32Uint32() {
        assertMapEncode([[26, 4, 8, 1, 16, 2], [26, 8, 8, 255, 255, 255, 255, 15, 16, 0]]) {
            (o: inout MessageTestType) in
            o.mapUint32Uint32 = [UInt32.max: UInt32.min, 1: 2]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [26, 2, 8, 1], recodedBytes: [26, 4, 8, 1, 16, 0]) {
            $0.mapUint32Uint32 == [1: 0]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [26, 2, 16, 2], recodedBytes: [26, 4, 8, 0, 16, 2]) {
            $0.mapUint32Uint32 == [0: 2]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [26, 0], recodedBytes: [26, 4, 8, 0, 16, 0]) {
            $0.mapUint32Uint32 == [0: 0]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(inputBytes: [26, 6, 8, 1, 24, 3, 16, 2], recodedBytes: [26, 4, 8, 1, 16, 2]) {
            $0.mapUint32Uint32 == [1: 2]
        }
    }

    func test_mapUint64Uint64() {
    }

    func test_mapSint32Sint32() {
    }

    func test_mapSint64Sint64() {
    }

    func test_mapFixed32Fixed32() {
    }

    func test_mapFixed64Fixed64() {
    }

    func test_mapSfixed32Sfixed32() {
    }

    func test_mapSfixed64Sfixed64() {
    }

    func test_mapInt32Float() {
    }

    func test_mapInt32Double() {
    }

    func test_mapBoolBool() {
        assertDecodeSucceeds([106, 4, 8, 1, 16, 1]) {
            $0.mapBoolBool == [true: true]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [106, 2, 8, 1], recodedBytes: [106, 4, 8, 1, 16, 0]) {
            $0.mapBoolBool == [true: false]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [106, 2, 16, 1], recodedBytes: [106, 4, 8, 0, 16, 1]) {
            $0.mapBoolBool == [false: true]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [106, 0], recodedBytes: [106, 4, 8, 0, 16, 0]) {
            $0.mapBoolBool == [false: false]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(inputBytes: [106, 6, 8, 1, 24, 3, 16, 1], recodedBytes: [106, 4, 8, 1, 16, 1]) {
            $0.mapBoolBool == [true: true]
        }
    }

    func test_mapStringString() {
        assertDecodeSucceeds([114, 8, 10, 2, 65, 66, 18, 2, 97, 98]) {
            $0.mapStringString == ["AB": "ab"]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [114, 4, 10, 2, 65, 66], recodedBytes: [114, 6, 10, 2, 65, 66, 18, 0]) {
            $0.mapStringString == ["AB": ""]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [114, 4, 18, 2, 97, 98], recodedBytes: [114, 6, 10, 0, 18, 2, 97, 98]) {
            $0.mapStringString == ["": "ab"]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [114, 0], recodedBytes: [114, 4, 10, 0, 18, 0]) {
            $0.mapStringString == ["": ""]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(
            inputBytes: [114, 10, 10, 2, 65, 66, 24, 3, 18, 2, 97, 98],
            recodedBytes: [114, 8, 10, 2, 65, 66, 18, 2, 97, 98]
        ) {
            $0.mapStringString == ["AB": "ab"]
        }
    }

    func test_mapInt32Bytes() {
        assertMapEncode([[122, 5, 8, 1, 18, 1, 1], [122, 5, 8, 2, 18, 1, 2]]) { (o: inout MessageTestType) in
            o.mapInt32Bytes = [1: Data([1]), 2: Data([2])]
        }
        assertDecodeSucceeds([122, 7, 8, 9, 18, 3, 1, 2, 3]) {
            $0.mapInt32Bytes == [9: Data([1, 2, 3])]
        }
        assertDecodeSucceeds([]) {
            $0.mapInt32Bytes == [:]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [122, 2, 8, 1], recodedBytes: [122, 4, 8, 1, 18, 0]) {
            $0.mapInt32Bytes == [1: Data()]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [122, 3, 18, 1, 1], recodedBytes: [122, 5, 8, 0, 18, 1, 1]) {
            $0.mapInt32Bytes == [0: Data([1])]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [122, 0], recodedBytes: [122, 4, 8, 0, 18, 0]) {
            $0.mapInt32Bytes == [0: Data()]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(
            inputBytes: [122, 9, 8, 9, 24, 3, 18, 3, 1, 2, 3],
            recodedBytes: [122, 7, 8, 9, 18, 3, 1, 2, 3]
        ) {
            $0.mapInt32Bytes == [9: Data([1, 2, 3])]
        }
    }

    func test_mapInt32Enum() {
        assertMapEncode([[130, 1, 4, 8, 1, 16, 2]]) { (o: inout MessageTestType) in
            o.mapInt32Enum = [1: SwiftProtoTesting_MapEnum.baz]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [130, 1, 2, 8, 1], recodedBytes: [130, 1, 4, 8, 1, 16, 0]) {
            $0.mapInt32Enum == [1: SwiftProtoTesting_MapEnum.foo]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [130, 1, 2, 16, 2], recodedBytes: [130, 1, 4, 8, 0, 16, 2]) {
            $0.mapInt32Enum == [0: SwiftProtoTesting_MapEnum.baz]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [130, 1, 0], recodedBytes: [130, 1, 4, 8, 0, 16, 0]) {
            $0.mapInt32Enum == [0: SwiftProtoTesting_MapEnum.foo]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(inputBytes: [130, 1, 6, 8, 1, 24, 3, 16, 2], recodedBytes: [130, 1, 4, 8, 1, 16, 2]) {
            $0.mapInt32Enum == [1: SwiftProtoTesting_MapEnum.baz]
        }
    }

    func test_mapInt32ForeignMessage() {
        assertMapEncode([[138, 1, 6, 8, 1, 18, 2, 8, 7]]) { (o: inout MessageTestType) in
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            o.mapInt32ForeignMessage = [1: m1]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [138, 1, 2, 8, 1], recodedBytes: [138, 1, 4, 8, 1, 18, 0]) {
            $0.mapInt32ForeignMessage == [1: SwiftProtoTesting_ForeignMessage()]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [138, 1, 4, 18, 2, 8, 7], recodedBytes: [138, 1, 6, 8, 0, 18, 2, 8, 7]) {
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            return $0.mapInt32ForeignMessage == [0: m1]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [138, 1, 0], recodedBytes: [138, 1, 4, 8, 0, 18, 0]) {
            $0.mapInt32ForeignMessage == [0: SwiftProtoTesting_ForeignMessage()]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(
            inputBytes: [138, 1, 8, 8, 1, 24, 3, 18, 2, 8, 7],
            recodedBytes: [138, 1, 6, 8, 1, 18, 2, 8, 7]
        ) {
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            return $0.mapInt32ForeignMessage == [1: m1]
        }
    }

    func test_mapStringForeignMessage() {
        assertMapEncode([[146, 1, 7, 10, 1, 97, 18, 2, 8, 7]]) { (o: inout MessageTestType) in
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            o.mapStringForeignMessage = ["a": m1]
        }
        // Missing map value on the wire.
        assertDecodeSucceeds(inputBytes: [146, 1, 3, 10, 1, 97], recodedBytes: [146, 1, 5, 10, 1, 97, 18, 0]) {
            $0.mapStringForeignMessage == ["a": SwiftProtoTesting_ForeignMessage()]
        }
        // Missing map key on the wire.
        assertDecodeSucceeds(inputBytes: [146, 1, 4, 18, 2, 8, 7], recodedBytes: [146, 1, 6, 10, 0, 18, 2, 8, 7]) {
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            return $0.mapStringForeignMessage == ["": m1]
        }
        // Missing map key and value on the wire.
        assertDecodeSucceeds(inputBytes: [146, 1, 0], recodedBytes: [146, 1, 4, 10, 0, 18, 0]) {
            $0.mapStringForeignMessage == ["": SwiftProtoTesting_ForeignMessage()]
        }
        // Skip other field numbers within map entry.
        assertDecodeSucceeds(
            inputBytes: [146, 1, 9, 10, 1, 97, 24, 3, 18, 2, 8, 7],
            recodedBytes: [146, 1, 7, 10, 1, 97, 18, 2, 8, 7]
        ) {
            var m1 = SwiftProtoTesting_ForeignMessage()
            m1.c = 7
            return $0.mapStringForeignMessage == ["a": m1]
        }
    }

    // A key/value field with the wrong wire type is skipped as unknown, its
    // payload must not be parsed as more fields of the map entry.
    func test_mapEntryWrongWireType() {
        // Key as fixed32 whose 4 byte payload looks like `key: 5, value: 7`.
        assertDecodeSucceeds(inputBytes: [10, 5, 13, 8, 5, 16, 7], recodedBytes: [10, 4, 8, 0, 16, 0]) {
            $0.mapInt32Int32 == [0: 0]
        }
        // Key as varint for a string key, the varint payload looks like a tag.
        assertDecodeSucceeds(inputBytes: [114, 6, 8, 10, 18, 2, 97, 98], recodedBytes: [114, 6, 10, 0, 18, 2, 97, 98]) {
            $0.mapStringString == ["": "ab"]
        }
        // Enum value as fixed32 whose payload looks like `key: 5, value: .baz`.
        assertDecodeSucceeds(inputBytes: [130, 1, 5, 21, 8, 5, 16, 2], recodedBytes: [130, 1, 4, 8, 0, 16, 0]) {
            $0.mapInt32Enum == [0: SwiftProtoTesting_MapEnum.foo]
        }
        // Message value as fixed32 whose payload looks like `key: 5, value: {}`.
        assertDecodeSucceeds(inputBytes: [138, 1, 5, 21, 8, 5, 18, 0], recodedBytes: [138, 1, 4, 8, 0, 18, 0]) {
            $0.mapInt32ForeignMessage == [0: SwiftProtoTesting_ForeignMessage()]
        }
    }

    // Like test_mapEntryWrongWireType, but with a closed (proto2) enum as the
    // map value, where an unknown enum value moves the whole entry into the
    // parent's unknown fields.
    func test_mapEntryWrongWireType_Proto2() throws {
        // Value as fixed32 whose 4 byte payload looks like `key: 5, value: BAZ`.
        var m = try SwiftProtoTesting_TestEnumMap(serializedBytes: [170, 6, 5, 21, 8, 5, 16, 2])
        XCTAssertEqual(m.knownMapField, [0: .foo])
        XCTAssertTrue(m.unknownFields.data.isEmpty)
        XCTAssertEqual(try m.serializedBytes(), [170, 6, 4, 8, 0, 16, 0])

        // A known value followed by an unknown enum value (999). The entry
        // belongs in unknown fields, the earlier known value must not win.
        let knownThenUnknown: [UInt8] = [170, 6, 7, 8, 1, 16, 1, 16, 231, 7]
        m = try SwiftProtoTesting_TestEnumMap(serializedBytes: knownThenUnknown)
        XCTAssertEqual(m.knownMapField.count, 0)
        XCTAssertEqual(m.unknownFields.data, Data(knownThenUnknown))
        XCTAssertEqual(try m.serializedBytes(), knownThenUnknown)

        // An unknown enum value followed by a known one goes to unknown fields too.
        let unknownThenKnown: [UInt8] = [170, 6, 7, 8, 1, 16, 231, 7, 16, 1]
        m = try SwiftProtoTesting_TestEnumMap(serializedBytes: unknownThenKnown)
        XCTAssertEqual(m.knownMapField.count, 0)
        XCTAssertEqual(m.unknownFields.data, Data(unknownThenKnown))
        XCTAssertEqual(try m.serializedBytes(), unknownThenKnown)
    }

    // Based on TEST(GeneratedMapFieldTest, Proto2UnknownEnum)
    func test_mapEnumUnknowns_Proto2() throws {
        var m1 = SwiftProtoTesting_TestEnumMapPlusExtra()
        m1.knownMapField[0] = .eProto2MapEnumFoo
        m1.unknownMapField[0] = .eProto2MapEnumExtra

        // It should be in unknowns
        let serialized: [UInt8] = try m1.serializedBytes()
        let m2 = try SwiftProtoTesting_TestEnumMap(serializedBytes: serialized)
        XCTAssertEqual(m2.knownMapField.count, 1)
        XCTAssertEqual(m2.knownMapField[0], .foo)
        XCTAssertEqual(m2.unknownMapField.count, 0)
        XCTAssertFalse(m2.unknownFields.data.isEmpty)  // Should have the entry

        // It should be back in the map.
        let serialized2: [UInt8] = try m2.serializedBytes()
        let m3 = try SwiftProtoTesting_TestEnumMapPlusExtra(serializedBytes: serialized2)
        XCTAssertEqual(m3.knownMapField.count, 1)
        XCTAssertEqual(m3.knownMapField[0], .eProto2MapEnumFoo)
        XCTAssertEqual(m3.unknownMapField.count, 1)
        XCTAssertEqual(m3.unknownMapField[0], .eProto2MapEnumExtra)
    }

    func test_mapEnumUnknownTrailingValidation_Proto2() throws {
        var discardOptions = BinaryDecodingOptions()
        discardOptions.discardUnknownFields = true

        // Field 101 (known_map_field: map<int32, Proto2MapEnum>), tag [170, 6].
        // An unknown enum value (999 -> [16, 231, 7]) must still validate the
        // remaining bytes of the map entry rather than swallowing them into
        // unknown fields or discarding them.
        let malformedEntries: [([UInt8], BinaryDecodingError)] = [
            // Tag 0.
            ([170, 6, 4, 16, 231, 7, 0x00], .malformedProtobuf),
            // Truncated multi-byte varint (field 3, continuation bit set).
            ([170, 6, 5, 16, 231, 7, 24, 0x80], .malformedProtobuf),
            // Truncated varint (field 3 tag with missing value byte).
            ([170, 6, 4, 16, 231, 7, 24], .truncated),
            // Unexpected end-group tag (field 1, endGroup).
            ([170, 6, 4, 16, 231, 7, 12], .malformedProtobuf),
            // Unknown enum value, then known enum value, then tag 0.
            ([170, 6, 6, 16, 231, 7, 16, 1, 0x00], .malformedProtobuf),
        ]
        for (bytes, expected) in malformedEntries {
            XCTAssertThrowsError(try SwiftProtoTesting_TestEnumMap(serializedBytes: bytes)) { error in
                XCTAssertEqual(error as? BinaryDecodingError, expected, "Unexpected error for \(bytes)")
            }
            XCTAssertThrowsError(
                try SwiftProtoTesting_TestEnumMap(serializedBytes: bytes, options: discardOptions)
            ) { error in
                XCTAssertEqual(error as? BinaryDecodingError, expected, "Unexpected error (discard) for \(bytes)")
            }
        }

        // Field 207 (unknown_map_field_string: map<string, Proto2MapEnum>),
        // tag [250, 12]. Unknown enum value followed by an invalid UTF-8 key
        // (field 1, length 1, 0xFF) must throw .invalidUTF8.
        let invalidUTF8Key: [UInt8] = [250, 12, 6, 16, 231, 7, 10, 1, 0xFF]
        XCTAssertThrowsError(try SwiftProtoTesting_TestEnumMap(serializedBytes: invalidUTF8Key)) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .invalidUTF8)
        }
        XCTAssertThrowsError(
            try SwiftProtoTesting_TestEnumMap(serializedBytes: invalidUTF8Key, options: discardOptions)
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .invalidUTF8)
        }

        // Valid trailing fields after an unknown enum value keep the entry in
        // unknown fields (or discard it when discardUnknownFields is true),
        // including when a later known enum value appears in the same entry.
        let validUnknownEntries: [[UInt8]] = [
            // [value = 999, key = 1] on known_map_field (field 101).
            [170, 6, 5, 16, 231, 7, 8, 1],
            // [value = 999, key = "a"] on unknown_map_field_string (field 207).
            [250, 12, 6, 16, 231, 7, 10, 1, 97],
            // [key = 1, value = 999, value = 1] on known_map_field (field 101).
            [170, 6, 7, 8, 1, 16, 231, 7, 16, 1],
        ]
        for bytes in validUnknownEntries {
            let preserved = try SwiftProtoTesting_TestEnumMap(serializedBytes: bytes)
            XCTAssertTrue(preserved.knownMapField.isEmpty)
            XCTAssertTrue(preserved.unknownMapFieldString.isEmpty)
            XCTAssertEqual(preserved.unknownFields.data, Data(bytes))
            XCTAssertEqual(try preserved.serializedBytes(), bytes)

            let discarded = try SwiftProtoTesting_TestEnumMap(serializedBytes: bytes, options: discardOptions)
            XCTAssertTrue(discarded.knownMapField.isEmpty)
            XCTAssertTrue(discarded.unknownMapFieldString.isEmpty)
            XCTAssertTrue(discarded.unknownFields.data.isEmpty)
        }
    }

    // Like test_mapEnumUnknowns_Proto2, but using the native .UNRECOGNIZED() support.
    func test_mapEnumUnknowns_Proto3() throws {
        var m1 = SwiftProtoTesting_TestMap()
        m1.mapInt32Enum[1] = .baz
        m1.mapInt32Enum[2] = .UNRECOGNIZED(999)

        // It should be in unknowns
        let serialized: [UInt8] = try m1.serializedBytes()
        let m2 = try SwiftProtoTesting_TestMap(serializedBytes: serialized)
        XCTAssertEqual(m2.mapInt32Enum.count, 2)
        XCTAssertEqual(m2.mapInt32Enum[1], .baz)
        XCTAssertEqual(m2.mapInt32Enum[2], .UNRECOGNIZED(999))
    }

    func test_hashIsIndependentOfInsertionOrder() throws {
        let keys = Array(Int32(0)..<64)
        func populate(_ m: inout MessageTestType, key k: Int32) {
            var foreign = SwiftProtoTesting_ForeignMessage()
            foreign.c = k
            m.mapInt32Int32[k] = k &* 3
            m.mapInt64Int64[Int64(k)] = Int64(k) &* 5
            m.mapStringString["key\(k)"] = "value\(k)"
            m.mapInt32Float[k] = Float(k) / 2
            m.mapInt32Double[k] = Double(k) / 4
            m.mapBoolBool[k % 2 == 0] = k % 2 != 0
            m.mapInt32Bytes[k] = Data([UInt8(truncatingIfNeeded: k), 1, 2])
            m.mapInt32Enum[k] = k % 2 == 0 ? .bar : .baz
            m.mapInt32ForeignMessage[k] = foreign
            m.mapStringForeignMessage["key\(k)"] = foreign
        }

        // Swift dictionaries are seeded per instance, so repeat a few times to make it likely that
        // equal maps iterate their entries in different orders.
        for _ in 0..<10 {
            var forward = MessageTestType()
            var reverse = MessageTestType()
            for k in keys {
                populate(&forward, key: k)
            }
            for k in keys.reversed() {
                populate(&reverse, key: k)
            }
            assertEqualWithMatchingHashes(forward, reverse)

            let bytes: [UInt8] = try forward.serializedBytes()
            let decoded = try MessageTestType(serializedBytes: bytes)
            assertEqualWithMatchingHashes(forward, decoded)
            assertEqualWithMatchingHashes(reverse, decoded)
        }
    }

    func test_hashTreatsSignedZerosAsEqual() {
        var positive = MessageTestType()
        positive.mapInt32Float = [1: 0.0, 2: 2.5]
        positive.mapInt32Double = [1: 0.0, 2: 2.5]
        var negative = MessageTestType()
        negative.mapInt32Float = [2: 2.5, 1: -0.0]
        negative.mapInt32Double = [2: 2.5, 1: -0.0]
        assertEqualWithMatchingHashes(positive, negative)
    }

    private func assertEqualWithMatchingHashes(
        _ lhs: MessageTestType,
        _ rhs: MessageTestType,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs, rhs, file: file, line: line)
        XCTAssertEqual(lhs.hashValue, rhs.hashValue, file: file, line: line)
        XCTAssertTrue(Set([lhs]).contains(rhs), file: file, line: line)
        XCTAssertEqual(Set([lhs, rhs]).count, 1, file: file, line: line)
        XCTAssertEqual([lhs: 1][rhs], 1, file: file, line: line)
    }
}
