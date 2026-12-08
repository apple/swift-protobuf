// Tests/SwiftProtobufTests/Test_Struct.swift - Verify Struct well-known type
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Struct, Value, ListValue are standard PRoto3 message types that support
/// general ad hoc JSON parsing and serialization.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_Struct: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_Struct

    func testStruct_pbencode() {
        assertEncode([10, 12, 10, 3, 102, 111, 111, 18, 5, 26, 3, 98, 97, 114]) { (o: inout MessageTestType) in
            var v = Google_Protobuf_Value()
            v.stringValue = "bar"
            o.fields["foo"] = v
        }
    }

    func testStruct_pbdecode() {
        assertDecodeSucceeds([10, 7, 10, 1, 97, 18, 2, 32, 1, 10, 7, 10, 1, 98, 18, 2, 8, 0]) { (m) in
            let vTrue = Google_Protobuf_Value(boolValue: true)
            let vNull: Google_Protobuf_Value = nil
            var same = Google_Protobuf_Struct()
            same.fields = ["a": vTrue, "b": vNull]
            var different = Google_Protobuf_Struct()
            different.fields = ["a": vTrue, "b": vNull, "c": vNull]

            return
                (m.fields.count == 2
                && m.fields["a"] == vTrue
                && m.fields["a"] != vNull
                && m.fields["b"] == vNull
                && m.fields["b"] != vTrue
                && m == same
                && m != different)
        }
    }

    func test_JSON() {
        assertJSONDecodeSucceeds("{}") { $0.fields == [:] }
        assertJSONDecodeFails("null")
        assertJSONDecodeFails("false")
        assertJSONDecodeFails("true")
        assertJSONDecodeFails("[]")
        assertJSONDecodeFails("{")
        assertJSONDecodeFails("}")
        assertJSONDecodeFails("{}}")
        assertJSONDecodeFails("{]")
        assertJSONDecodeFails("1")
        assertJSONDecodeFails("\"1\"")
    }

    func test_JSON_nonFiniteNumberThrows() {
        for number in [Double.infinity, -Double.infinity, Double.nan] {
            let msg = Google_Protobuf_Struct(fields: [
                "a": Google_Protobuf_Value(numberValue: 1),
                "b": Google_Protobuf_Value(numberValue: number),
            ])
            assertThrowsValueNumberNotFinite(try msg.jsonString(), "\(number)")
            assertThrowsValueNumberNotFinite(try msg.jsonUTF8Bytes() as [UInt8], "\(number)")
        }
    }

    func test_JSON_nonFiniteNumberInMapOfStructThrows() {
        var msg = SwiftProtoTesting_MapWellKnownTypes()
        msg.structField[0] = Google_Protobuf_Struct(fields: ["a": Google_Protobuf_Value(numberValue: 1)])
        msg.structField[1] = Google_Protobuf_Struct(fields: ["b": Google_Protobuf_Value(numberValue: .infinity)])

        var deterministicOptions = JSONEncodingOptions()
        deterministicOptions.useDeterministicOrdering = true
        for options in [JSONEncodingOptions(), deterministicOptions] {
            assertThrowsValueNumberNotFinite(try msg.jsonString(options: options))
            assertThrowsValueNumberNotFinite(try msg.jsonUTF8Bytes(options: options) as [UInt8])
        }
    }

    private func assertThrowsValueNumberNotFinite<T>(
        _ expression: @autoclosure () throws -> T,
        _ message: String = "",
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try expression(), message, file: file, line: line) { error in
            guard case JSONEncodingError.valueNumberNotFinite = error else {
                XCTFail("Unexpected error: \(error)", file: file, line: line)
                return
            }
        }
    }

    func test_JSON_duplicateKeyRejected() throws {
        // A Struct is a map<string, Value>, so a repeated key is rejected
        // rather than silently overwritten, matching the reference parser
        // (json/internal/parser.cc ParseStructValue routes through ParseMap).
        assertJSONDecodeFails("{\"a\":1,\"a\":2}")
        assertJSONDecodeFails("{\"a\":1,\"b\":2,\"a\":3}")
        assertJSONDecodeFails("{\"a\":1,\"\\u0061\":2}")
        assertJSONDecodeFails("{\"a\":null,\"a\":1}")
        assertJSONDecodeFails("{\"outer\":{\"a\":1,\"a\":2}}")
        XCTAssertThrowsError(try Google_Protobuf_Struct(jsonString: "{\"a\":1,\"a\":2}")) { error in
            XCTAssertEqual((error as? SwiftProtobufError)?.code, .jsonDecodingError)
        }
        assertJSONDecodeSucceeds("{\"a\":1,\"b\":2}") {
            $0.fields == ["a": Google_Protobuf_Value(numberValue: 1), "b": Google_Protobuf_Value(numberValue: 2)]
        }
    }

    func test_JSON_field() throws {
        // "null" as a field value indicates the field is missing
        // (Except for Value, where "null" indicates NullValue)
        do {
            let c1 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalStruct\":null}")
            // null here decodes to an empty field.
            // See github.com/protocolbuffers/protobuf Issue #1327
            XCTAssertEqual(try c1.jsonString(), "{}")
        } catch let e {
            XCTFail("Didn't decode c1: \(e)")
        }

        do {
            let c2 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalStruct\":{}}")
            XCTAssertNotNil(c2.optionalStruct)
            XCTAssertEqual(c2.optionalStruct.fields, [:])
        } catch let e {
            XCTFail("Didn't decode c2: \(e)")
        }
    }

    func test_equality() throws {
        let a1decoded: Google_Protobuf_Struct
        do {
            a1decoded = try Google_Protobuf_Struct(jsonString: "{\"a\":1}")
        } catch {
            XCTFail("Decode failed for {\"a\":1}")
            return
        }
        let a2decoded = try Google_Protobuf_Struct(jsonString: "{\"a\":2}")
        var a1literal = Google_Protobuf_Struct()
        a1literal.fields["a"] = Google_Protobuf_Value(numberValue: 1)
        XCTAssertEqual(a1literal, a1decoded)
        XCTAssertEqual(a1literal.hashValue, a1decoded.hashValue)
        XCTAssertNotEqual(a1decoded, a2decoded)
        // Hash inequality is not guaranteed, but a collision here would be suspicious
        let a1literalHash = a1literal.hashValue
        let a2decodedHash = a2decoded.hashValue
        XCTAssertNotEqual(a1literalHash, a2decodedHash)
    }

    func test_hashIsIndependentOfInsertionOrder() throws {
        let keys = (0..<32).map { "key\($0)" }
        func value(for index: Int) -> Google_Protobuf_Value {
            var nested = Google_Protobuf_Struct()
            nested.fields["a"] = Google_Protobuf_Value(numberValue: Double(index))
            nested.fields["b"] = Google_Protobuf_Value(numberValue: Double(index) / 2)
            var value = Google_Protobuf_Value()
            value.structValue = nested
            return value
        }

        // Swift dictionaries are seeded per instance, so repeat a few times to make it likely that
        // equal maps iterate their entries in different orders.
        for _ in 0..<10 {
            var forward = Google_Protobuf_Struct()
            var reverse = Google_Protobuf_Struct()
            for (index, key) in keys.enumerated() {
                forward.fields[key] = value(for: index)
            }
            for (index, key) in keys.enumerated().reversed() {
                reverse.fields[key] = value(for: index)
            }
            let decoded = try Google_Protobuf_Struct(jsonString: try forward.jsonString())

            for (lhs, rhs) in [(forward, reverse), (forward, decoded), (reverse, decoded)] {
                XCTAssertEqual(lhs, rhs)
                XCTAssertEqual(lhs.hashValue, rhs.hashValue)
                XCTAssertTrue(Set([lhs]).contains(rhs))
                XCTAssertEqual([lhs: 1][rhs], 1)
            }
        }
    }

    func test_JSON_nested_struct() throws {
        // Every entry in a Struct holds a Value, so the max depth is 1/2 of the limit.
        let limit = JSONDecodingOptions().messageDepthLimit / 2
        let depths = [
            1, 2, 3,
            limit - 2, limit - 1, limit,
            limit + 1, limit + 2,
            1000,
        ]
        for depth in depths {
            let s = String(repeating: "{\"a\":", count: depth - 1) + "{}" + String(repeating: "}", count: depth - 1)
            if depth <= limit {
                let decoded = try Google_Protobuf_Struct(jsonString: s)
                let binary: [UInt8] = try decoded.serializedBytes()
                let roundTripped = try Google_Protobuf_Struct(serializedBytes: binary)
                XCTAssertEqual(decoded, roundTripped)
            } else {
                assertJSONDecodeFails(s)
            }
        }

        // Leaf `null` and non-`null` values in a Struct (or a singular `Value` field) both
        // materialize a `google.protobuf.Value` submessage and count identically toward the depth
        // limit.
        var options = JSONDecodingOptions()
        options.messageDepthLimit = 1
        for json in ["{\"a\":null}", "{\"a\":1}"] {
            XCTAssertThrowsError(try Google_Protobuf_Struct(jsonString: json, options: options), json) { error in
                let pbError = error as? SwiftProtobufError
                XCTAssertEqual(pbError?.code, .jsonDecodingError)
                XCTAssertTrue(pbError?.message.hasSuffix(": Message is too deep") == true, "Unexpected error: \(error)")
            }
        }
        for json in ["{\"optionalValue\":null}", "{\"optionalValue\":1}"] {
            XCTAssertThrowsError(
                try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json, options: options),
                json
            ) { error in
                let pbError = error as? SwiftProtobufError
                XCTAssertEqual(pbError?.code, .jsonDecodingError)
                XCTAssertTrue(pbError?.message.hasSuffix(": Message is too deep") == true, "Unexpected error: \(error)")
            }
        }
        options.messageDepthLimit = 2
        let expectedNull: Google_Protobuf_Value = nil
        XCTAssertEqual(
            try Google_Protobuf_Struct(jsonString: "{\"a\":null}", options: options).fields["a"],
            expectedNull
        )
        XCTAssertEqual(try Google_Protobuf_Struct(jsonString: "{\"a\":1}", options: options).fields["a"], 1)
        XCTAssertEqual(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalValue\":null}", options: options)
                .optionalValue,
            expectedNull
        )
        XCTAssertEqual(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalValue\":1}", options: options)
                .optionalValue,
            1
        )
    }
}

final class Test_JSON_ListValue: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_ListValue

    // Since ProtobufJSONList is handbuilt rather than generated,
    // we need to verify all the basic functionality, including
    // serialization, equality, hash, etc.
    func testProtobuf() {
        assertEncode([10, 9, 17, 0, 0, 0, 0, 0, 0, 240, 63, 10, 5, 26, 3, 97, 98, 99, 10, 2, 32, 1]) {
            (o: inout MessageTestType) in
            o.values.append(Google_Protobuf_Value(numberValue: 1))
            o.values.append(Google_Protobuf_Value(stringValue: "abc"))
            o.values.append(Google_Protobuf_Value(boolValue: true))
        }
    }

    func testJSON() {
        assertJSONEncode("[1.0,\"abc\",true]") { (o: inout MessageTestType) in
            o.values.append(Google_Protobuf_Value(numberValue: 1))
            o.values.append(Google_Protobuf_Value(stringValue: "abc"))
            o.values.append(Google_Protobuf_Value(boolValue: true))
        }
        assertJSONEncode("[1.0,\"abc\",true,[1.0,null],[]]") { (o: inout MessageTestType) in
            o.values.append(Google_Protobuf_Value(numberValue: 1))
            o.values.append(Google_Protobuf_Value(stringValue: "abc"))
            o.values.append(Google_Protobuf_Value(boolValue: true))
            o.values.append(Google_Protobuf_Value(listValue: [1, nil]))
            o.values.append(Google_Protobuf_Value(listValue: []))
        }
        assertJSONDecodeSucceeds("[]") { $0.values == [] }
        assertJSONDecodeFails("")
        assertJSONDecodeFails("true")
        assertJSONDecodeFails("false")
        assertJSONDecodeFails("{}")
        assertJSONDecodeFails("1.0")
        assertJSONDecodeFails("\"a\"")
        assertJSONDecodeFails("[}")
        assertJSONDecodeFails("[,]")
        assertJSONDecodeFails("[true,]")
        assertJSONDecodeSucceeds("[true]") { $0.values == [Google_Protobuf_Value(boolValue: true)] }
    }

    func test_JSON_nested_list() throws {
        // Every element in a List is a Value, so the max depth is 1/2 of the limit.
        let limit = JSONDecodingOptions().messageDepthLimit / 2
        let depths = [
            // Small lists
            1, 2, 3, 4, 5,
            // Little less than default messageDepthLimit, should succeed
            limit - 3, limit - 2, limit - 1, limit,
            // Little bigger than default messageDepthLimit, should fail
            limit + 1, limit + 2, limit + 3, limit + 4,
            // Really big, should fail cleanly (not crash)
            1000, 10000, 100000, 1_000_000,
        ]
        for depth in depths {
            var s = ""
            for _ in 0..<(depth / 10) {
                s.append("[[[[[[[[[[")
            }
            for _ in 0..<(depth % 10) {
                s.append("[")
            }
            for _ in 0..<(depth / 10) {
                s.append("]]]]]]]]]]")
            }
            for _ in 0..<(depth % 10) {
                s.append("]")
            }
            // Recursion limits should cause this to
            // fail cleanly without crashing
            if depth <= limit {
                assertJSONDecodeSucceeds(s) { _ in true }
            } else {
                assertJSONDecodeFails(s)
            }
        }
    }

    func test_equality() throws {
        let a1decoded = try Google_Protobuf_ListValue(jsonString: "[1]")
        let a2decoded = try Google_Protobuf_ListValue(jsonString: "[2]")
        var a1literal = Google_Protobuf_ListValue()
        a1literal.values.append(Google_Protobuf_Value(numberValue: 1))
        XCTAssertEqual(a1literal, a1decoded)
        XCTAssertEqual(a1literal.hashValue, a1decoded.hashValue)
        XCTAssertNotEqual(a1decoded, a2decoded)
        // Hash inequality is not guaranteed, but a collision here would be suspicious
        XCTAssertNotEqual(a1literal.hashValue, a2decoded.hashValue)
        XCTAssertNotEqual(a1literal, a2decoded)
    }

    func test_JSON_nullArrayElements() throws {
        // `null` is not a valid `ListValue`, so it must be rejected as an array element rather than
        // decoded as an empty list.
        assertJSONArrayDecodeFails("[null]")
        assertJSONArrayDecodeFails("[[1],null]")
        assertJSONArrayDecodeSucceeds("[[1],[]]") { $0 == [[1], []] }
        XCTAssertEqual(try Google_Protobuf_ListValue.array(fromJSONString: "null"), [])

        for json in [#"{"repeatedListValue":[null]}"#, #"{"repeatedListValue":[[1],null]}"#] {
            XCTAssertThrowsError(try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json), json)
        }
        let unset = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: #"{"repeatedListValue":null}"#)
        XCTAssertEqual(unset.repeatedListValue, [])

        // `null` inside a list is still a null `Value`.
        assertJSONDecodeSucceeds("[null]") { $0.values == [nil] }
        let nested = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: #"{"optionalValue":[null]}"#)
        XCTAssertEqual(nested.optionalValue.listValue.values, [nil])

        // A `ListValue` packed in an `Any` can still be `null`.
        let any = try Google_Protobuf_Any(
            jsonString: #"{"@type":"type.googleapis.com/google.protobuf.ListValue","value":null}"#
        )
        XCTAssertEqual(try Google_Protobuf_ListValue(unpackingAny: any), Google_Protobuf_ListValue())
    }
}

final class Test_Value: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_Value

    func testValue_empty() throws {
        let empty = Google_Protobuf_Value()

        // Serializing an empty value (kind not set) in binary or text is ok;
        // it is only an error in JSON.
        XCTAssertEqual(try empty.serializedBytes(), [])
        XCTAssertEqual(empty.textFormatString(), "")

        // Make sure an empty value is not equal to a nullValue value.
        let null: Google_Protobuf_Value = nil
        XCTAssertNotEqual(empty, null)
    }
}

// TODO: Should have convenience initializers on Google_Protobuf_Value
final class Test_JSON_Value: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_Value

    func testValue_emptyShouldThrow() throws {
        let empty = Google_Protobuf_Value()
        do {
            _ = try empty.jsonString()
            XCTFail("Encoding should have thrown .missingValue, but it succeeded")
        } catch JSONEncodingError.missingValue {
            // Nothing to do here; this is the expected error.
        } catch {
            XCTFail("Encoding should have thrown .missingValue, but instead it threw: \(error)")
        }
    }

    func testValue_nullArrayElements() throws {
        // `null` is a valid `Value`, so it is accepted as an array element.
        assertJSONArrayDecodeSucceeds("[null]") { $0 == [nil] }
        assertJSONArrayDecodeSucceeds("[1,null]") { $0 == [1, nil] }
        let m = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: #"{"repeatedValue":[null,1]}"#)
        XCTAssertEqual(m.repeatedValue, [nil, 1])
    }

    func testValue_null() throws {
        let nullFromLiteral: Google_Protobuf_Value = nil
        let null: Google_Protobuf_Value = nil
        XCTAssertEqual("null", try null.jsonString())
        XCTAssertEqual([8, 0], try null.serializedBytes())
        XCTAssertEqual(nullFromLiteral, null)
        XCTAssertNotEqual(nullFromLiteral, Google_Protobuf_Value(numberValue: 1))
        assertJSONDecodeSucceeds("null") { $0.nullValue == .nullValue }
        assertJSONDecodeSucceeds("  null  ") { $0.nullValue == .nullValue }
        assertJSONDecodeFails("numb")

        do {
            let m1 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalValue\": null}")
            XCTAssertEqual(try m1.jsonString(), "{\"optionalValue\":null}")
            XCTAssertEqual(try m1.serializedBytes(), [146, 19, 2, 8, 0])
        } catch {
            XCTFail()
        }

        assertDebugDescriptionSuffix(".Google_Protobuf_Value:\nnull_value: NULL_VALUE\n", null)
    }

    func testValue_number() throws {
        let oneFromIntegerLiteral: Google_Protobuf_Value = 1
        let oneFromFloatLiteral: Google_Protobuf_Value = 1.0
        let twoFromFloatLiteral: Google_Protobuf_Value = 2.0
        XCTAssertEqual(oneFromIntegerLiteral, oneFromFloatLiteral)
        XCTAssertNotEqual(oneFromIntegerLiteral, twoFromFloatLiteral)
        XCTAssertEqual("1.0", try oneFromIntegerLiteral.jsonString())
        XCTAssertEqual([17, 0, 0, 0, 0, 0, 0, 240, 63], try oneFromIntegerLiteral.serializedBytes())
        assertJSONEncode("3.25") { (o: inout MessageTestType) in
            o.numberValue = 3.25
        }
        assertJSONDecodeSucceeds("3.25") { $0.numberValue == 3.25 }
        assertJSONDecodeSucceeds("  3.25  ") { $0.numberValue == 3.25 }
        assertJSONDecodeFails("3.2.5")

        assertDebugDescriptionSuffix(".Google_Protobuf_Value:\nnumber_value: 1.0\n", oneFromIntegerLiteral)
    }

    func testValue_string() throws {
        // Literals and equality testing
        let fromStringLiteral: Google_Protobuf_Value = "abcd"
        XCTAssertEqual(fromStringLiteral, Google_Protobuf_Value(stringValue: "abcd"))
        XCTAssertNotEqual(fromStringLiteral, Google_Protobuf_Value(stringValue: "abc"))
        XCTAssertNotEqual(fromStringLiteral, Google_Protobuf_Value())

        // JSON serialization
        assertJSONEncode("\"abcd\"") { (o: inout MessageTestType) in
            o.stringValue = "abcd"
        }
        assertJSONEncode("\"\"") { (o: inout MessageTestType) in
            o.stringValue = ""
        }
        assertJSONDecodeSucceeds("\"abcd\"") { $0.stringValue == "abcd" }
        assertJSONDecodeSucceeds("  \"abcd\"  ") { $0.stringValue == "abcd" }
        assertJSONDecodeFails("\"abcd\"  XXX")
        assertJSONDecodeFails("\"abcd")

        // JSON serializing special characters
        XCTAssertEqual("\"a\\\"b\"", try Google_Protobuf_Value(stringValue: "a\"b").jsonString())
        let valueWithEscapes = Google_Protobuf_Value(stringValue: "a\u{0008}\u{0009}\u{000a}\u{000c}\u{000d}b")
        let serializedValueWithEscapes = try valueWithEscapes.jsonString()
        XCTAssertEqual("\"a\\b\\t\\n\\f\\rb\"", serializedValueWithEscapes)
        do {
            let parsedValueWithEscapes = try Google_Protobuf_Value(jsonString: serializedValueWithEscapes)
            XCTAssertEqual(valueWithEscapes.stringValue, parsedValueWithEscapes.stringValue)
        } catch {
            XCTFail("Failed to decode \(serializedValueWithEscapes)")
        }

        // PB serialization
        XCTAssertEqual([26, 3, 97, 34, 98], try Google_Protobuf_Value(stringValue: "a\"b").serializedBytes())

        assertDebugDescriptionSuffix(".Google_Protobuf_Value:\nstring_value: \"abcd\"\n", fromStringLiteral)
    }

    func testValue_bool() {
        let trueFromLiteral: Google_Protobuf_Value = true
        let falseFromLiteral: Google_Protobuf_Value = false
        XCTAssertEqual(trueFromLiteral, Google_Protobuf_Value(boolValue: true))
        XCTAssertEqual(falseFromLiteral, Google_Protobuf_Value(boolValue: false))
        XCTAssertNotEqual(falseFromLiteral, trueFromLiteral)
        assertJSONEncode("true") { (o: inout MessageTestType) in
            o.boolValue = true
        }
        assertJSONEncode("false") { (o: inout MessageTestType) in
            o.boolValue = false
        }
        assertJSONDecodeSucceeds("true") { $0.boolValue == true }
        assertJSONDecodeSucceeds("  false  ") { $0.boolValue == false }
        assertJSONDecodeFails("yes")
        assertJSONDecodeFails("  true false   ")

        assertDebugDescriptionSuffix(".Google_Protobuf_Value:\nbool_value: true\n", trueFromLiteral)
    }

    func testValue_struct() throws {
        assertJSONEncode("{\"a\":1.0}") { (o: inout MessageTestType) in
            o.structValue = Google_Protobuf_Struct(fields: ["a": Google_Protobuf_Value(numberValue: 1)])
        }

        let structValue = try Google_Protobuf_Value(jsonString: "{\"a\":1.0}")
        assertDebugDescriptionSuffix(
            ".Google_Protobuf_Value:\nstruct_value {\n  fields {\n    key: \"a\"\n    value {\n      number_value: 1.0\n    }\n  }\n}\n",
            structValue
        )
    }

    func testValue_list() throws {
        let listValue = try Google_Protobuf_Value(jsonString: "[1, true, \"abc\"]")
        assertDebugDescriptionSuffix(
            ".Google_Protobuf_Value:\nlist_value {\n  values {\n    number_value: 1.0\n  }\n  values {\n    bool_value: true\n  }\n  values {\n    string_value: \"abc\"\n  }\n}\n",
            listValue
        )
    }

    func testValue_complex() {
        assertJSONDecodeSucceeds("{\"a\": {\"b\": 1.0}, \"c\": [ 7, true, null, {\"d\": false}]}") {
            let outer = $0.structValue.fields
            let a = outer["a"]?.structValue.fields
            let c = outer["c"]?.listValue.values
            return
                (a?["b"]?.numberValue == 1.0
                && c?.count == 4
                && c?[0].numberValue == 7
                && c?[1].boolValue == true
                && c?[2].nullValue == Google_Protobuf_NullValue()
                && c?[3].structValue.fields["d"]?.boolValue == false)
        }
    }

    func testStruct_conformance() throws {
        let json =
            ("{\n"
                + "  \"optionalStruct\": {\n"
                + "    \"nullValue\": null,\n"
                + "    \"intValue\": 1234,\n"
                + "    \"boolValue\": true,\n"
                + "    \"doubleValue\": 1234.5678,\n"
                + "    \"stringValue\": \"Hello world!\",\n"
                + "    \"listValue\": [1234, \"5678\"],\n"
                + "    \"objectValue\": {\n"
                + "      \"value\": 0\n"
                + "    }\n"
                + "  }\n"
                + "}\n")
        let m: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            m = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json)
        } catch {
            XCTFail("Decoding failed: \(json)")
            return
        }
        XCTAssertNotNil(m.optionalStruct)
        let s = m.optionalStruct
        XCTAssertNotNil(s.fields["nullValue"])
        if let nv = s.fields["nullValue"] {
            XCTAssertEqual(nv.nullValue, Google_Protobuf_NullValue())
        }
        XCTAssertNotNil(s.fields["intValue"])
        if let iv = s.fields["intValue"] {
            XCTAssertEqual(iv, Google_Protobuf_Value(numberValue: 1234))
            XCTAssertEqual(iv.numberValue, 1234)
        }
        XCTAssertNotNil(s.fields["boolValue"])
        if let bv = s.fields["boolValue"] {
            XCTAssertEqual(bv, Google_Protobuf_Value(boolValue: true))
            XCTAssertEqual(bv.boolValue, true)
        }
        XCTAssertNotNil(s.fields["doubleValue"])
        if let dv = s.fields["doubleValue"] {
            XCTAssertEqual(dv, Google_Protobuf_Value(numberValue: 1234.5678))
            XCTAssertEqual(dv.numberValue, 1234.5678)
        }
        XCTAssertNotNil(s.fields["stringValue"])
        if let sv = s.fields["stringValue"] {
            XCTAssertEqual(sv, Google_Protobuf_Value(stringValue: "Hello world!"))
            XCTAssertEqual(sv.stringValue, "Hello world!")
        }
        XCTAssertNotNil(s.fields["listValue"])
        if let lv = s.fields["listValue"] {
            XCTAssertEqual(
                lv.listValue,
                [
                    Google_Protobuf_Value(numberValue: 1234),
                    Google_Protobuf_Value(stringValue: "5678"),
                ]
            )
        }
        XCTAssertNotNil(s.fields["objectValue"])
        if let ov = s.fields["objectValue"] {
            XCTAssertNotNil(ov.structValue.fields["value"])
            if let inner = s.fields["objectValue"]?.structValue.fields["value"] {
                XCTAssertEqual(inner, Google_Protobuf_Value(numberValue: 0))
                XCTAssertEqual(inner.numberValue, 0)
            }
        }
    }

    func testStruct_null() throws {
        let json =
            ("{\n"
                + "  \"optionalStruct\": null\n"
                + "}\n")
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json)
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{}")
        } catch {
            XCTFail("Should have decoded")
        }
    }
}
