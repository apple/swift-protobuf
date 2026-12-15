// Tests/SwiftProtobufTests/Test_Map_JSON.swift - Verify JSON coding for maps
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Exercise JSON map handling.  In particular, JSON requires
/// that dictionary keys are quoted, so maps keyed by numeric
/// types need some attention.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

// TODO: Testing encoding needs some help, since the order of
// entries isn't well-defined.

final class Test_Map_JSON: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestMap

    func testMapInt32Int32() throws {
        assertJSONEncode("{\"mapInt32Int32\":{\"1\":2}}") { (o: inout MessageTestType) in
            o.mapInt32Int32 = [1: 2]
        }

        var o = MessageTestType()
        o.mapInt32Int32 = [1: 2, 3: 4]
        let json = try o.jsonString()
        // Must be in one of these two orders
        if json != "{\"mapInt32Int32\":{\"1\":2,\"3\":4}}"
            && json != "{\"mapInt32Int32\":{\"3\":4,\"1\":2}}"
        {
            XCTFail("Got:  \(json)")
        }

        // Decode should work same regardless of order
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"1\":2, \"3\":4}}") { $0.mapInt32Int32 == [1: 2, 3: 4] }
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"3\":4,\"1\":2}}") { $0.mapInt32Int32 == [1: 2, 3: 4] }
        // In range values succeed
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"2147483647\":2147483647}}") {
            $0.mapInt32Int32 == [2_147_483_647: 2_147_483_647]
        }
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"-2147483648\":-2147483648}}") {
            $0.mapInt32Int32 == [-2_147_483_648: -2_147_483_648]
        }
        // Out of range values fail
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"2147483647\":2147483648}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"2147483648\":2147483647}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"-2147483649\":2147483647}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"2147483647\":-2147483649}}")
        // JSON RFC does not allow trailing comma
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"3\":4,\"1\":2,}}")
        // Int values should support being quoted or unquoted
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"1\":\"2\", \"3\":4}}") { $0.mapInt32Int32 == [1: 2, 3: 4] }
        // Space should not affect result
        assertJSONDecodeSucceeds(" { \"mapInt32Int32\" : { \"1\" : \"2\" , \"3\" : 4 } } ") {
            $0.mapInt32Int32 == [1: 2, 3: 4]
        }
        // Keys must be quoted, else decode fails
        assertJSONDecodeFails("{\"mapInt32Int32\":{1:2, 3:4}}")
        // Fail on other syntax errors:
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":2,, \"3\":4}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\",\"4\"}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":, \"3\":4}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":2,,}}")
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":2}} X")
    }

    func testMapInt64Int64() throws {
        assertJSONEncode("{\"mapInt64Int64\":{\"1\":\"2\"}}") { (o: inout MessageTestType) in
            o.mapInt64Int64 = [1: 2]
        }
        assertJSONEncode("{\"mapInt64Int64\":{\"9223372036854775807\":\"-9223372036854775808\"}}") {
            (o: inout MessageTestType) in
            o.mapInt64Int64 = [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeSucceeds("{\"mapInt64Int64\":{\"9223372036854775807\":-9223372036854775808}}") {
            $0.mapInt64Int64 == [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeFails("{\"mapInt64Int64\":{\"9223372036854775807\":9223372036854775808}}")
    }

    func testMapUInt32UInt32() throws {
        assertJSONEncode("{\"mapUint32Uint32\":{\"1\":2}}") { (o: inout MessageTestType) in
            o.mapUint32Uint32 = [1: 2]
        }
        assertJSONDecodeFails("{\"mapUint32Uint32\":{\"1\":-2}}")
        assertJSONDecodeFails("{\"mapUint32Uint32\":{\"-1\":2}}")
        assertJSONDecodeFails("{\"mapUint32Uint32\":{1:2}}")
        assertJSONDecodeSucceeds("{\"mapUint32Uint32\":{\"1\":\"2\"}}") {
            $0.mapUint32Uint32 == [1: 2]
        }
    }

    func testMapUInt64UInt64() throws {
        assertJSONEncode("{\"mapUint64Uint64\":{\"1\":\"2\"}}") { (o: inout MessageTestType) in
            o.mapUint64Uint64 = [1: 2]
        }
        assertJSONEncode("{\"mapUint64Uint64\":{\"1\":\"18446744073709551615\"}}") { (o: inout MessageTestType) in
            o.mapUint64Uint64 = [1: 18_446_744_073_709_551_615 as UInt64]
        }
        assertJSONDecodeSucceeds("{\"mapUint64Uint64\":{\"1\":18446744073709551615}}") {
            $0.mapUint64Uint64 == [1: 18_446_744_073_709_551_615 as UInt64]
        }
        assertJSONDecodeFails("{\"mapUint64Uint64\":{\"1\":\"18446744073709551616\"}}")
        assertJSONDecodeFails("{\"mapUint64Uint64\":{1:\"18446744073709551615\"}}")
    }

    func testMapSInt32SInt32() throws {
        assertJSONEncode("{\"mapSint32Sint32\":{\"1\":2}}") { (o: inout MessageTestType) in
            o.mapSint32Sint32 = [1: 2]
        }
        assertJSONDecodeSucceeds("{\"mapSint32Sint32\":{\"1\":\"-2\"}}") {
            $0.mapSint32Sint32 == [1: -2]
        }
        assertJSONDecodeFails("{\"mapSint32Sint32\":{1:-2}}")
        // In range values succeed
        assertJSONDecodeSucceeds("{\"mapSint32Sint32\":{\"2147483647\":2147483647}}") {
            $0.mapSint32Sint32 == [2_147_483_647: 2_147_483_647]
        }
        assertJSONDecodeSucceeds("{\"mapSint32Sint32\":{\"-2147483648\":-2147483648}}") {
            $0.mapSint32Sint32 == [-2_147_483_648: -2_147_483_648]
        }
        // Out of range values fail
        assertJSONDecodeFails("{\"mapSint32Sint32\":{\"2147483647\":2147483648}}")
        assertJSONDecodeFails("{\"mapSint32Sint32\":{\"2147483648\":2147483647}}")
        assertJSONDecodeFails("{\"mapSint32Sint32\":{\"-2147483649\":2147483647}}")
        assertJSONDecodeFails("{\"mapSint32Sint32\":{\"2147483647\":-2147483649}}")
    }

    func testMapSInt64SInt64() throws {
        assertJSONEncode("{\"mapSint64Sint64\":{\"1\":\"2\"}}") { (o: inout MessageTestType) in
            o.mapSint64Sint64 = [1: 2]
        }
        assertJSONEncode("{\"mapSint64Sint64\":{\"9223372036854775807\":\"-9223372036854775808\"}}") {
            (o: inout MessageTestType) in
            o.mapSint64Sint64 = [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeSucceeds("{\"mapSint64Sint64\":{\"9223372036854775807\":-9223372036854775808}}") {
            $0.mapSint64Sint64 == [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeFails("{\"mapSint64Sint64\":{\"9223372036854775807\":9223372036854775808}}")
    }

    func testFixed32Fixed32() throws {
        assertJSONEncode("{\"mapFixed32Fixed32\":{\"1\":2}}") { (o: inout MessageTestType) in
            o.mapFixed32Fixed32 = [1: 2]
        }
        assertJSONEncode("{\"mapFixed32Fixed32\":{\"0\":0}}") { (o: inout MessageTestType) in
            o.mapFixed32Fixed32 = [0: 0]
        }
        // In range values succeed
        assertJSONDecodeSucceeds("{\"mapFixed32Fixed32\":{\"4294967295\":4294967295}}") {
            $0.mapFixed32Fixed32 == [4_294_967_295: 4_294_967_295]
        }
        // Out of range values fail
        assertJSONDecodeFails("{\"mapFixed32Fixed32\":{\"4294967295\":4294967296}}")
        assertJSONDecodeFails("{\"mapFixed32Fixed32\":{\"4294967296\":4294967295}}")
        assertJSONDecodeFails("{\"mapFixed32Fixed32\":{\"-1\":4294967295}}")
        assertJSONDecodeFails("{\"mapFixed32Fixed32\":{\"4294967295\":-1}}")
    }

    func testFixed64Fixed64() throws {
        assertJSONEncode("{\"mapFixed64Fixed64\":{\"1\":\"2\"}}") { (o: inout MessageTestType) in
            o.mapFixed64Fixed64 = [1: 2]
        }
        assertJSONEncode("{\"mapFixed64Fixed64\":{\"1\":\"18446744073709551615\"}}") { (o: inout MessageTestType) in
            o.mapFixed64Fixed64 = [1: 18_446_744_073_709_551_615 as UInt64]
        }
        assertJSONDecodeSucceeds("{\"mapFixed64Fixed64\":{\"1\":18446744073709551615}}") {
            $0.mapFixed64Fixed64 == [1: 18_446_744_073_709_551_615 as UInt64]
        }
        assertJSONDecodeFails("{\"mapFixed64Fixed64\":{\"1\":\"18446744073709551616\"}}")
        assertJSONDecodeFails("{\"mapFixed64Fixed64\":{1:\"18446744073709551615\"}}")
    }

    func testSFixed32SFixed32() throws {
        assertJSONEncode("{\"mapSfixed32Sfixed32\":{\"1\":2}}") { (o: inout MessageTestType) in
            o.mapSfixed32Sfixed32 = [1: 2]
        }
        // In range values succeed
        assertJSONDecodeSucceeds("{\"mapSfixed32Sfixed32\":{\"2147483647\":2147483647}}") {
            $0.mapSfixed32Sfixed32 == [2_147_483_647: 2_147_483_647]
        }
        assertJSONDecodeSucceeds("{\"mapSfixed32Sfixed32\":{\"-2147483648\":-2147483648}}") {
            $0.mapSfixed32Sfixed32 == [-2_147_483_648: -2_147_483_648]
        }
        // Out of range values fail
        assertJSONDecodeFails("{\"mapSfixed32Sfixed32\":{\"2147483647\":2147483648}}")
        assertJSONDecodeFails("{\"mapSfixed32Sfixed32\":{\"2147483648\":2147483647}}")
        assertJSONDecodeFails("{\"mapSfixed32Sfixed32\":{\"-2147483649\":2147483647}}")
        assertJSONDecodeFails("{\"mapSfixed32Sfixed32\":{\"2147483647\":-2147483649}}")
    }

    func testSFixed64SFixed64() throws {
        assertJSONEncode("{\"mapSfixed64Sfixed64\":{\"1\":\"2\"}}") { (o: inout MessageTestType) in
            o.mapSfixed64Sfixed64 = [1: 2]
        }
        assertJSONEncode("{\"mapSfixed64Sfixed64\":{\"9223372036854775807\":\"-9223372036854775808\"}}") {
            (o: inout MessageTestType) in
            o.mapSfixed64Sfixed64 = [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeSucceeds("{\"mapSfixed64Sfixed64\":{\"9223372036854775807\":-9223372036854775808}}") {
            $0.mapSfixed64Sfixed64 == [9_223_372_036_854_775_807: -9_223_372_036_854_775_808]
        }
        assertJSONDecodeFails("{\"mapSfixed64Sfixed64\":{\"9223372036854775807\":9223372036854775808}}")
    }

    func test_mapInt32Float() {
        assertJSONDecodeSucceeds("{\"mapInt32Float\":{\"1\":1}}") {
            $0.mapInt32Float == [1: Float(1.0)]
        }

        assertJSONEncode("{\"mapInt32Float\":{\"1\":1.0}}") {
            $0.mapInt32Float[1] = Float(1.0)
        }

        assertJSONDecodeSucceeds("{\"mapInt32Float\":{\"1\":3.141592}}") {
            $0.mapInt32Float[1] == 3.141592 as Float
        }
    }

    func test_mapInt32Double() {
        assertJSONDecodeSucceeds("{\"mapInt32Double\":{\"1\":1}}") {
            $0.mapInt32Double == [1: Double(1.0)]
        }

        assertJSONEncode("{\"mapInt32Double\":{\"1\":1.0}}") {
            $0.mapInt32Double[1] = Double(1.0)
        }

        assertJSONDecodeSucceeds("{\"mapInt32Double\":{\"1\":3.141592}}") {
            $0.mapInt32Double[1] == 3.141592
        }
    }

    func test_mapBoolBool() {
        assertDecodeSucceeds([106, 4, 8, 0, 16, 0]) {
            $0.mapBoolBool == [false: false]
        }
        assertJSONDecodeSucceeds("{\"mapBoolBool\": {\"true\": true, \"false\": false}}") {
            $0.mapBoolBool == [true: true, false: false]
        }
        assertJSONDecodeFails("{\"mapBoolBool\": {true: true}}")
        assertJSONDecodeFails("{\"mapBoolBool\": {false: false}}")
    }

    func testMapStringString() throws {
        assertJSONEncode("{\"mapStringString\":{\"3\":\"4\"}}") { (o: inout MessageTestType) in
            o.mapStringString = ["3": "4"]
        }

        var o = MessageTestType()
        o.mapStringString = ["foo": "bar", "baz": "quux"]
        let json = try o.jsonString()
        // Must be in one of these two orders
        if json != "{\"mapStringString\":{\"foo\":\"bar\",\"baz\":\"quux\"}}"
            && json != "{\"mapStringString\":{\"baz\":\"quux\",\"foo\":\"bar\"}}"
        {
            XCTFail("Got:  \(json)")
        }
    }

    func testMapInt32Bytes() {
        assertJSONEncode("{\"mapInt32Bytes\":{\"1\":\"\"}}") { (o: inout MessageTestType) in
            o.mapInt32Bytes = [1: Data()]
        }
        assertJSONDecodeSucceeds("{\"mapInt32Bytes\":{\"1\":\"\", \"2\":\"QUI=\", \"3\": \"AAA=\"}}") {
            $0.mapInt32Bytes == [1: Data(), 2: Data([65, 66]), 3: Data([0, 0])]
        }
    }

    func testMapInt32Enum() throws {
        assertJSONEncode("{\"mapInt32Enum\":{\"3\":\"MAP_ENUM_FOO\"}}") { (o: inout MessageTestType) in
            o.mapInt32Enum = [3: .foo]
        }

        var o = MessageTestType()
        o.mapInt32Enum = [1: .foo, 3: .baz]
        let json = try o.jsonString()
        // Must be in one of these two orders
        if json != "{\"mapInt32Enum\":{\"1\":\"MAP_ENUM_FOO\",\"3\":\"MAP_ENUM_BAZ\"}}"
            && json != "{\"mapInt32Enum\":{\"3\":\"MAP_ENUM_BAZ\",\"1\":\"MAP_ENUM_FOO\"}}"
        {
            XCTFail("Got:  \(json)")
        }

        let decoded = try MessageTestType(jsonString: json)
        XCTAssertEqual(decoded.mapInt32Enum, [1: .foo, 3: .baz])
    }

    func testMapInt32Enum_JSONdecodingOptions() {
        var options = JSONDecodingOptions()

        // Test_Enum covers the single and repeated field cases.

        let json_with_unknown_enum =
            "{\"mapInt32Enum\": {\"1\": \"MAP_ENUM_FOO\", \"2\": \"NEW_VALUE\", \"3\":\"MAP_ENUM_BAZ\"}}"

        options.ignoreUnknownFields = false
        assertJSONDecodeFails(json_with_unknown_enum)

        options.ignoreUnknownFields = true
        assertJSONDecodeSucceeds(json_with_unknown_enum, options: options) { (m: MessageTestType) -> Bool in
            m.mapInt32Enum == [1: .foo, 3: .baz]
        }
    }

    func testMapInt32Message() {
        assertJSONEncode("{\"mapInt32ForeignMessage\":{\"7\":{\"c\":999}}}") { (o: inout MessageTestType) in
            var m = SwiftProtoTesting_ForeignMessage()
            m.c = 999
            o.mapInt32ForeignMessage[7] = m
        }
        assertJSONDecodeSucceeds("{\"mapInt32ForeignMessage\":{\"7\":{\"c\":7},\"8\":{\"c\":8}}}") {
            var sub7 = SwiftProtoTesting_ForeignMessage()
            sub7.c = 7
            var sub8 = SwiftProtoTesting_ForeignMessage()
            sub8.c = 8
            return $0.mapInt32ForeignMessage == [7: sub7, 8: sub8]
        }
    }

    func testMap_duplicateKeyRejected() throws {
        // A repeated key in a JSON map is rejected rather than letting the
        // later entry silently overwrite the earlier one, matching the
        // reference parser (json/internal/parser.cc ParseMap).
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":2,\"1\":3}}")
        assertJSONDecodeFails("{\"mapStringString\":{\"a\":\"x\",\"a\":\"y\"}}")
        assertJSONDecodeFails("{\"mapBoolBool\":{\"true\":false,\"true\":true}}")
        assertJSONDecodeFails("{\"mapInt32Enum\":{\"1\":\"MAP_ENUM_FOO\",\"1\":\"MAP_ENUM_BAZ\"}}")
        assertJSONDecodeFails("{\"mapInt32ForeignMessage\":{\"1\":{\"c\":7},\"1\":{\"c\":8}}}")
        // Escaped keys that resolve to the same key are also rejected.
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":2,\"\\u0031\":3}}")
        assertJSONDecodeFails("{\"mapStringString\":{\"a\":\"x\",\"\\u0061\":\"y\"}}")
        XCTAssertThrowsError(
            try MessageTestType(jsonString: "{\"mapStringString\":{\"a\":\"x\",\"a\":\"y\"}}")
        ) { error in
            XCTAssertEqual((error as? SwiftProtobufError)?.code, .jsonDecodingError)
        }

        // Duplicate keys involving ignored unknown enum values under ignoreUnknownFields are also rejected.
        var ignoreUnknownOptions = JSONDecodingOptions()
        ignoreUnknownOptions.ignoreUnknownFields = true
        assertJSONDecodeFails(
            "{\"mapInt32Enum\":{\"1\":\"UNKNOWN_ENUM\",\"1\":\"MAP_ENUM_FOO\"}}",
            options: ignoreUnknownOptions
        )
        assertJSONDecodeFails(
            "{\"mapInt32Enum\":{\"1\":\"MAP_ENUM_FOO\",\"1\":\"UNKNOWN_ENUM\"}}",
            options: ignoreUnknownOptions
        )
        assertJSONDecodeFails(
            "{\"mapInt32Enum\":{\"1\":\"UNKNOWN_ENUM_1\",\"1\":\"UNKNOWN_ENUM_2\"}}",
            options: ignoreUnknownOptions
        )

        // Distinct keys are still accepted.
        assertJSONDecodeSucceeds("{\"mapInt32Int32\":{\"1\":2,\"2\":3}}") { $0.mapInt32Int32 == [1: 2, 2: 3] }
        assertJSONDecodeSucceeds(
            "{\"mapInt32Enum\":{\"1\":\"UNKNOWN_ENUM\",\"2\":\"MAP_ENUM_FOO\"}}",
            options: ignoreUnknownOptions
        ) {
            $0.mapInt32Enum == [2: .foo]
        }
    }

    func testMap_nullValueRejected() {
        // `null` is not a map value. The reference parser rejects it for a
        // map<*, enum> as well: json/internal/parser.cc routes that field through
        // ParseMapOfEnumsEntry -> ParseEnum, which accepts only a string or a
        // number. The enum-valued map used to accept it and drop the entry.
        assertJSONDecodeFails("{\"mapInt32Enum\":{\"1\":null}}")
        assertJSONDecodeFails("{\"mapInt32Enum\":{\"1\":\"MAP_ENUM_FOO\",\"2\":null}}")
        // Ignoring unknown enum values does not make `null` a value either.
        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true
        assertJSONDecodeFails("{\"mapInt32Enum\":{\"1\":null}}", options: options)
        // The sibling map kinds already behaved this way.
        assertJSONDecodeFails("{\"mapInt32Int32\":{\"1\":null}}")
        assertJSONDecodeFails("{\"mapStringString\":{\"a\":null}}")
        assertJSONDecodeFails("{\"mapInt32ForeignMessage\":{\"1\":null}}")
        // A whole map field set to `null` is still an empty map, not an error.
        assertJSONDecodeSucceeds("{\"mapInt32Enum\":null}") { $0.mapInt32Enum.isEmpty }
        // Real values are unaffected.
        assertJSONDecodeSucceeds("{\"mapInt32Enum\":{\"1\":\"MAP_ENUM_FOO\",\"2\":2}}") {
            $0.mapInt32Enum == [1: .foo, 2: .baz]
        }
    }
}

final class Test_Map_JSON_Proto2Enum: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestEnumMap

    func testUnknownEnumValues() {
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":\"UNKNOWN_NAME\"}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":999}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":2147483647}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":-2147483648}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":2147483648}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":-2147483649}}")

        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true

        assertJSONDecodeSucceeds(
            "{\"knownMapField\":{\"1\":\"UNKNOWN_NAME\",\"2\":\" PROTOBUF_JSON_FIELD_VALUE_FOO\"}}",
            options: options
        ) {
            $0.knownMapField.isEmpty
        }
        assertJSONDecodeSucceeds("{\"knownMapField\":{\"1\":999,\"2\":0}}", options: options) {
            $0.knownMapField == [2: .foo]
        }
        assertJSONDecodeSucceeds("{\"knownMapField\":{\"1\":2147483647,\"2\":0}}", options: options) {
            $0.knownMapField == [2: .foo]
        }
        assertJSONDecodeSucceeds("{\"knownMapField\":{\"1\":-2147483648,\"2\":0}}", options: options) {
            $0.knownMapField == [2: .foo]
        }
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":2147483648,\"2\":0}}", options: options)
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":-2147483649,\"2\":0}}", options: options)
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":99999999999999999999,\"2\":0}}", options: options)

        assertJSONDecodeFails("{\"knownMapField\":{\"1\":null}}")
        assertJSONDecodeFails("{\"knownMapField\":{\"1\":null}}", options: options)
    }

    func testUnknownEnumValues_duplicateKeysAllKeyTypes() {
        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true

        // Exercise duplicate key detection with ignored unknown enum values across all 6 map key
        // representations (bool, int32, uint32, int64, uint64, string) and all 12 wire key types.
        let cases: [(field: String, key1: String, key2: String)] = [
            ("unknownMapFieldBool", "true", "false"),
            ("unknownMapFieldInt32", "-2147483648", "2147483647"),
            ("unknownMapFieldSint32", "-1", "1"),
            ("unknownMapFieldSfixed32", "-2", "2"),
            ("unknownMapFieldUint32", "4294967295", "0"),
            ("unknownMapFieldFixed32", "4294967295", "1"),
            ("unknownMapFieldInt64", "-9223372036854775808", "9223372036854775807"),
            ("unknownMapFieldSint64", "-100", "100"),
            ("unknownMapFieldSfixed64", "-200", "200"),
            ("unknownMapFieldUint64", "18446744073709551615", "0"),
            ("unknownMapFieldFixed64", "18446744073709551615", "1"),
            ("unknownMapFieldString", "alpha", "beta"),
        ]

        for testCase in cases {
            assertJSONDecodeFails(
                "{\"\(testCase.field)\":{\"\(testCase.key1)\":\"UNKNOWN_1\",\"\(testCase.key1)\":\"PROTO2_MAP_ENUM_FOO\"}}",
                options: options
            )
            assertJSONDecodeFails(
                "{\"\(testCase.field)\":{\"\(testCase.key1)\":\"PROTO2_MAP_ENUM_FOO\",\"\(testCase.key1)\":\"UNKNOWN_1\"}}",
                options: options
            )
            assertJSONDecodeFails(
                "{\"\(testCase.field)\":{\"\(testCase.key1)\":\"UNKNOWN_1\",\"\(testCase.key1)\":\"UNKNOWN_2\"}}",
                options: options
            )
            assertJSONDecodeSucceeds(
                "{\"\(testCase.field)\":{\"\(testCase.key1)\":\"UNKNOWN_1\",\"\(testCase.key2)\":\"PROTO2_MAP_ENUM_BAR\"}}",
                options: options
            ) { decoded in
                switch testCase.field {
                case "unknownMapFieldBool": return decoded.unknownMapFieldBool == [false: .bar]
                case "unknownMapFieldInt32": return decoded.unknownMapFieldInt32 == [2_147_483_647: .bar]
                case "unknownMapFieldSint32": return decoded.unknownMapFieldSint32 == [1: .bar]
                case "unknownMapFieldSfixed32": return decoded.unknownMapFieldSfixed32 == [2: .bar]
                case "unknownMapFieldUint32": return decoded.unknownMapFieldUint32 == [0: .bar]
                case "unknownMapFieldFixed32": return decoded.unknownMapFieldFixed32 == [1: .bar]
                case "unknownMapFieldInt64": return decoded.unknownMapFieldInt64 == [9_223_372_036_854_775_807: .bar]
                case "unknownMapFieldSint64": return decoded.unknownMapFieldSint64 == [100: .bar]
                case "unknownMapFieldSfixed64": return decoded.unknownMapFieldSfixed64 == [200: .bar]
                case "unknownMapFieldUint64": return decoded.unknownMapFieldUint64 == [0: .bar]
                case "unknownMapFieldFixed64": return decoded.unknownMapFieldFixed64 == [1: .bar]
                case "unknownMapFieldString": return decoded.unknownMapFieldString == ["beta": .bar]
                default: return false
                }
            }
        }

        // Escaped string key matching an ignored unknown enum entry is also rejected.
        assertJSONDecodeFails(
            "{\"unknownMapFieldString\":{\"a\":\"UNKNOWN_1\",\"\\u0061\":\"PROTO2_MAP_ENUM_FOO\"}}",
            options: options
        )
    }
}

final class Test_Map_JSON_NullableWKT: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_SwiftJSONTest

    func testMapStringNullValue() {
        // `null` is a real value for `google.protobuf.NullValue`, so it is accepted in a map, as are
        // the enum's name and number.
        assertJSONDecodeSucceeds("{\"mapStringNullValue\":{\"a\":null,\"b\":\"NULL_VALUE\",\"c\":0}}") {
            $0.mapStringNullValue == ["a": .nullValue, "b": .nullValue, "c": .nullValue]
        }
        assertJSONEncode("{\"mapStringNullValue\":{\"a\":null}}") { (o: inout MessageTestType) in
            o.mapStringNullValue = ["a": .nullValue]
        }

        // Duplicate keys are still rejected.
        assertJSONDecodeFails("{\"mapStringNullValue\":{\"a\":null,\"a\":null}}")
        assertJSONDecodeFails("{\"mapStringNullValue\":{\"a\":null,\"a\":\"NULL_VALUE\"}}")

        // A whole map field set to `null` is an empty map.
        assertJSONDecodeSucceeds("{\"mapStringNullValue\":null}") { $0.mapStringNullValue.isEmpty }

        // An unknown enum name is dropped when ignoring unknown fields, but `null` is kept.
        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true
        assertJSONDecodeSucceeds(
            "{\"mapStringNullValue\":{\"a\":\"UNKNOWN_NAME\",\"b\":null}}",
            options: options
        ) {
            $0.mapStringNullValue == ["b": .nullValue]
        }
    }

    func testMapStringValue() {
        // `null` is a real value for `google.protobuf.Value`, so it is accepted in a map alongside
        // the other kinds of values.
        assertJSONDecodeSucceeds("{\"mapStringValue\":{\"a\":null,\"b\":1,\"c\":\"x\",\"d\":true}}") {
            guard $0.mapStringValue.count == 4,
                case .nullValue(.nullValue)? = $0.mapStringValue["a"]?.kind,
                case .numberValue(1)? = $0.mapStringValue["b"]?.kind,
                case .stringValue("x")? = $0.mapStringValue["c"]?.kind,
                case .boolValue(true)? = $0.mapStringValue["d"]?.kind
            else {
                return false
            }
            return true
        }
        assertJSONEncode("{\"mapStringValue\":{\"a\":null}}") { (o: inout MessageTestType) in
            let nullValue: Google_Protobuf_Value = nil
            o.mapStringValue = ["a": nullValue]
        }

        // Duplicate keys are still rejected.
        assertJSONDecodeFails("{\"mapStringValue\":{\"a\":null,\"a\":1}}")

        // A whole map field set to `null` is an empty map.
        assertJSONDecodeSucceeds("{\"mapStringValue\":null}") { $0.mapStringValue.isEmpty }
    }

    func testMapStringListValue_nullValueRejected() {
        // `null` is not a value for `google.protobuf.ListValue`.
        assertJSONDecodeFails("{\"mapStringListValue\":{\"a\":null}}")
        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true
        assertJSONDecodeFails("{\"mapStringListValue\":{\"a\":null}}", options: options)
    }
}

final class Test_Map_JSON_WellKnownTypes: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_MapWellKnownTypes

    func testMap_nullValueRejected() {
        // `null` is only a map value for `google.protobuf.Value` and `google.protobuf.NullValue`;
        // other well-known types reject it, like regular messages do.
        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true
        for field in [
            "int32Field", "stringField", "boolField", "doubleField", "structField", "timestampField",
            "durationField", "fieldMaskField", "anyField", "emptyField",
        ] {
            let json = "{\"\(field)\":{\"1\":null}}"
            assertJSONDecodeFails(json)
            assertJSONDecodeFails(json, options: options)
        }

        // A whole map field set to `null` is still an empty map, not an error.
        assertJSONDecodeSucceeds("{\"int32Field\":null}") { $0.int32Field.isEmpty }
    }
}
