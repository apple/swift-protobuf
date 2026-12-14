// Tests/SwiftProtobufTests/Test_TextFormat_WKT_proto3.swift - Exercise proto3 text format coding
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// This is a set of tests for text format protobuf files.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_TextFormat_WKT_proto3: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestWellKnownTypes

    func testAny_duplicateSingularFields() throws {
        for text in [
            "any_field {type_url: \"\" type_url: \"\"}",
            "any_field {value: \"\" value: \"\"}",
            "any_field {[type.googleapis.com/google.protobuf.Duration] {seconds: 0 seconds: 0}}",
            "any_field {} any_field {type_url: 1}",
            "any_field {[type.googleapis.com/google.protobuf.Duration] {}} any_field {}",
        ] {
            XCTAssertThrowsError(try MessageTestType(textFormatString: text)) {
                guard let error = $0 as? SwiftProtobufError,
                    self.isSwiftProtobufErrorEqual(error, .TextFormatDecoding.duplicateSingularField())
                else {
                    return XCTFail("Unexpected error: \($0)")
                }
            }
        }
        let message = try SwiftProtoTesting_TestAny(
            textFormatString:
                "repeated_any_value {type_url: \"a\"}"
                + " repeated_any_value {[type.googleapis.com/google.protobuf.Duration] {seconds: 0}}"
        )
        XCTAssertEqual(
            message.repeatedAnyValue.map { $0.typeURL },
            ["a", "type.googleapis.com/google.protobuf.Duration"]
        )
    }

    func assertAnyTest<M: Message & Equatable>(
        _ message: M,
        expected: String,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        let empty = MessageTestType()
        var configured = empty
        do {
            configured.anyField = try Google_Protobuf_Any(packing: message)
        } catch {
            XCTFail("Assigning to any field failed: \(error)", file: file, line: line)
        }
        XCTAssert(configured != empty, "Object should not be equal to empty object", file: file, line: line)
        let encoded = configured.textFormatString()
        XCTAssert(expected == encoded, "Did not encode correctly: got \(encoded)", file: file, line: line)
        do {
            let decoded = try MessageTestType(textFormatString: encoded)
            let decodedMessage = try M(unpackingAny: decoded.anyField)
            let r = (message == decodedMessage)
            XCTAssert(
                r,
                "Encode/decode cycle should generate equal object: \(decoded) != \(configured)",
                file: file,
                line: line
            )
        } catch {
            XCTFail("Encode/decode cycle should not throw error, decoding: \(error)", file: file, line: line)
        }
    }

    // Any equality is a little tricky, so this directly tests the inner
    // contained object after unpacking the Any.
    func testAny() throws {
        assertAnyTest(
            Google_Protobuf_Duration(seconds: 123, nanos: 123_456_789),
            expected:
                "any_field {\n  [type.googleapis.com/google.protobuf.Duration] {\n    seconds: 123\n    nanos: 123456789\n  }\n}\n"
        )
        assertAnyTest(
            Google_Protobuf_Empty(),
            expected: "any_field {\n  [type.googleapis.com/google.protobuf.Empty] {\n  }\n}\n"
        )

        // Nested any
        let a = try SwiftProtoTesting_TestWellKnownTypes.with {
            $0.anyField = try Google_Protobuf_Any(
                packing: Google_Protobuf_Any(packing: Google_Protobuf_Duration(seconds: 123, nanos: 234_567_890))
            )
        }
        let a_encoded = a.textFormatString()
        XCTAssertEqual(
            a_encoded,
            "any_field {\n  [type.googleapis.com/google.protobuf.Any] {\n    [type.googleapis.com/google.protobuf.Duration] {\n      seconds: 123\n      nanos: 234567890\n    }\n  }\n}\n"
        )

        let a_decoded = try SwiftProtoTesting_TestWellKnownTypes(textFormatString: a_encoded)
        let a_decoded_any = a_decoded.anyField
        let a_decoded_any_any = try Google_Protobuf_Any(unpackingAny: a_decoded_any)
        let a_decoded_any_any_duration = try Google_Protobuf_Duration(unpackingAny: a_decoded_any_any)
        XCTAssertEqual(a_decoded_any_any_duration.seconds, 123)
        XCTAssertEqual(a_decoded_any_any_duration.nanos, 234_567_890)
    }

    // Any supports a "verbose" text encoding that uses the URL as the key
    // and then encloses the serialization of the object.
    func testAny_verbose() {
        let a: SwiftProtoTesting_TestWellKnownTypes
        do {
            a = try SwiftProtoTesting_TestWellKnownTypes(
                textFormatString:
                    "any_field {[type.googleapis.com/google.protobuf.Duration] {seconds:77,nanos:123456789}}"
            )
        } catch let e {
            XCTFail("Decoding failed: \(e)")
            return
        }
        do {
            let a_any = a.anyField
            let a_duration = try Google_Protobuf_Duration(unpackingAny: a_any)
            XCTAssertEqual(a_duration.seconds, 77)
            XCTAssertEqual(a_duration.nanos, 123_456_789)
        } catch let e {
            XCTFail("Any field doesn't hold a duration?: \(e)")
        }

        // Nested Any is a particularly tricky decode problem
        let b: SwiftProtoTesting_TestWellKnownTypes
        do {
            b = try SwiftProtoTesting_TestWellKnownTypes(
                textFormatString:
                    "any_field {[type.googleapis.com/google.protobuf.Any]{[type.googleapis.com/google.protobuf.Duration] {seconds:88,nanos:987654321}}}"
            )
        } catch let e {
            XCTFail("Decoding failed: \(e)")
            return
        }
        let b_any: Google_Protobuf_Any
        do {
            b_any = try Google_Protobuf_Any(unpackingAny: b.anyField)
        } catch let e {
            XCTFail("Any field doesn't hold an Any?: \(e)")
            return
        }
        do {
            let b_duration = try Google_Protobuf_Duration(unpackingAny: b_any)
            XCTAssertEqual(b_duration.seconds, 88)
            XCTAssertEqual(b_duration.nanos, 987_654_321)
        } catch let e {
            XCTFail("Inner Any field doesn't hold a Duration: \(e)")
        }
    }

    private enum ExpectedAnyTextFormatError {
        case malformedText
        case unknownField
    }

    private func assertAnyTextFormatFails(
        _ inner: String,
        options: TextFormatDecodingOptions = TextFormatDecodingOptions(),
        expected: ExpectedAnyTextFormatError,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        let check: (any Error, String) -> Void = { error, input in
            guard let spbError = error as? SwiftProtobufError,
                spbError.code == .textFormatDecodingError
            else {
                XCTFail("Expected textFormatDecodingError for \(input): \(error)", file: file, line: line)
                return
            }
            let isUnknownField = spbError.message.contains(": Unknown field")
            switch expected {
            case .malformedText:
                XCTAssertFalse(
                    isUnknownField,
                    "Expected malformed text error for \(input), got: \(spbError)",
                    file: file,
                    line: line
                )
            case .unknownField:
                XCTAssertTrue(
                    isUnknownField,
                    "Expected unknown field error for \(input), got: \(spbError)",
                    file: file,
                    line: line
                )
            }
        }
        XCTAssertThrowsError(
            try Google_Protobuf_Any(textFormatString: inner, options: options),
            "Expected top-level failure for: \(inner)",
            file: file,
            line: line
        ) { check($0, inner) }
        let nested = "any_field { \(inner) }"
        XCTAssertThrowsError(
            try MessageTestType(textFormatString: nested, options: options),
            "Expected nested failure for: \(nested)",
            file: file,
            line: line
        ) { check($0, nested) }
    }

    private func assertAnyTextFormatDuplicate(
        _ inner: String,
        options: TextFormatDecodingOptions = TextFormatDecodingOptions(),
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        let check: (any Error, String) -> Void = { error, input in
            guard let spbError = error as? SwiftProtobufError,
                self.isSwiftProtobufErrorEqual(spbError, .TextFormatDecoding.duplicateSingularField())
            else {
                XCTFail("Unexpected error for \(input): \(error)", file: file, line: line)
                return
            }
        }
        XCTAssertThrowsError(
            try Google_Protobuf_Any(textFormatString: inner, options: options),
            "Expected top-level duplicate error for: \(inner)",
            file: file,
            line: line
        ) { check($0, inner) }
        let nested = "any_field { \(inner) }"
        XCTAssertThrowsError(
            try MessageTestType(textFormatString: nested, options: options),
            "Expected nested duplicate error for: \(nested)",
            file: file,
            line: line
        ) { check($0, nested) }
    }

    private func assertAnyDecodesDuration(
        _ inner: String,
        expectedSeconds: Int64,
        options: TextFormatDecodingOptions = TextFormatDecodingOptions(),
        typeURL: String = "type.googleapis.com/google.protobuf.Duration",
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) throws {
        let topLevel = try Google_Protobuf_Any(textFormatString: inner, options: options)
        XCTAssertEqual(topLevel.typeURL, typeURL, "Input: \(inner)", file: file, line: line)
        XCTAssertEqual(
            try Google_Protobuf_Duration(unpackingAny: topLevel).seconds,
            expectedSeconds,
            "Input: \(inner)",
            file: file,
            line: line
        )

        let nested = try MessageTestType(textFormatString: "any_field { \(inner) }", options: options)
        XCTAssertEqual(nested.anyField.typeURL, typeURL, "Nested input: \(inner)", file: file, line: line)
        XCTAssertEqual(
            try Google_Protobuf_Duration(unpackingAny: nested.anyField).seconds,
            expectedSeconds,
            "Nested input: \(inner)",
            file: file,
            line: line
        )
    }

    func testAny_verbose_optionalColonAndSeparators() throws {
        let durationURL = "type.googleapis.com/google.protobuf.Duration"
        let validInputs = [
            "[\(durationURL)]: { seconds: 1 }",
            "[\(durationURL)] : { seconds: 1 }",
            "[\(durationURL)]:{seconds: 1}",
            "[\(durationURL)]: < seconds: 1 >",
            "[\(durationURL)] < seconds: 1 >",
            "[\(durationURL)]: # comment\n { seconds: 1 }",
            "[\(durationURL)] { seconds: 1 };",
            "[\(durationURL)] { seconds: 1 },",
            "[\(durationURL)]: { seconds: 1 };",
            "[\(durationURL)]: < seconds: 1 >,",
            "[\(durationURL)] { seconds: 1 } # comment\n ;",
        ]
        for input in validInputs {
            try assertAnyDecodesDuration(input, expectedSeconds: 1)
        }

        let angleWrapper = try MessageTestType(textFormatString: "any_field < [\(durationURL)]: < seconds: 1 >; >")
        XCTAssertEqual(try Google_Protobuf_Duration(unpackingAny: angleWrapper.anyField).seconds, 1)

        for sep in [";", ","] {
            let wrapped = try MessageTestType(
                textFormatString: "any_field { [\(durationURL)] { seconds: 1 }\(sep) }\(sep)"
            )
            XCTAssertEqual(try Google_Protobuf_Duration(unpackingAny: wrapped.anyField).seconds, 1)
        }

        let nestedAny = try MessageTestType(
            textFormatString:
                "any_field { [type.googleapis.com/google.protobuf.Any]: { [\(durationURL)]: < seconds: 2 >, }; }"
        )
        let innerAny = try Google_Protobuf_Any(unpackingAny: nestedAny.anyField)
        XCTAssertEqual(try Google_Protobuf_Duration(unpackingAny: innerAny).seconds, 2)

        let invalidInputs = [
            "[\(durationURL)]:: {}",
            "[\(durationURL)]:",
            "[\(durationURL)]: \"x\"",
            "[\(durationURL)] {};;",
            "[\(durationURL)] {},,",
            "[\(durationURL)] {},;",
            "; [\(durationURL)] {}",
            ", [\(durationURL)] {}",
        ]
        for input in invalidInputs {
            assertAnyTextFormatFails(input, expected: .malformedText)
        }

        for nested in [
            "any_field { [\(durationURL)] {};",
            "any_field { [\(durationURL)] {} >",
        ] {
            XCTAssertThrowsError(try MessageTestType(textFormatString: nested), "Input: \(nested)") {
                XCTAssertEqual(
                    ($0 as? SwiftProtobufError)?.code,
                    .textFormatDecodingError,
                    "Input: \(nested), error: \($0)"
                )
            }
        }
    }

    func testAny_verbose_unknownFields() throws {
        let durationURL = "type.googleapis.com/google.protobuf.Duration"
        var ignoreUnknown = TextFormatDecodingOptions()
        ignoreUnknown.ignoreUnknownFields = true

        let validInputs = [
            "unknown_field: 1 [\(durationURL)] { seconds: 1 }",
            "unknown_field: 1; [\(durationURL)] { seconds: 1 }",
            "unknown_field: 1, [\(durationURL)] { seconds: 1 }",
            "u1: 1 u2 { nested: \"x\" } 99: [1, 2] [\(durationURL)]: < seconds: 1 >",
            "[\(durationURL)] { seconds: 1 } unknown_field: 1",
            "[\(durationURL)] { seconds: 1 }; unknown_field: 1;",
            "[\(durationURL)] { seconds: 1 }, unknown_field: 1,",
            "unknown_before: 1 [\(durationURL)] { seconds: 1 } unknown_after: 2",
            "unknown_before: 1; [\(durationURL)]: { seconds: 1 }, u2: true; u3 { a: 3 }",
        ]
        for input in validInputs {
            try assertAnyDecodesDuration(input, expectedSeconds: 1, options: ignoreUnknown)
        }

        for input in ["unknown_field: 1", "unknown_field: 1;"] {
            let topLevel = try Google_Protobuf_Any(textFormatString: input, options: ignoreUnknown)
            XCTAssertEqual(topLevel.typeURL, "")
            XCTAssertTrue(topLevel.value.isEmpty)
            let nested = try MessageTestType(textFormatString: "any_field { \(input) }", options: ignoreUnknown)
            XCTAssertEqual(nested.anyField.typeURL, "")
            XCTAssertTrue(nested.anyField.value.isEmpty)
        }

        let standardWithUnknowns = try Google_Protobuf_Any(
            textFormatString: "unknown_field: 1 type_url: \"type.googleapis.com/foo\" value: \"bar\" unknown_after: 2",
            options: ignoreUnknown
        )
        XCTAssertEqual(standardWithUnknowns.typeURL, "type.googleapis.com/foo")
        XCTAssertEqual(standardWithUnknowns.value, Data("bar".utf8))

        let nestedAny = try MessageTestType(
            textFormatString:
                "any_field { u1: 1 [type.googleapis.com/google.protobuf.Any] { u2: 2 [\(durationURL)] { seconds: 3 } u3: 4 } u4: 5 }",
            options: ignoreUnknown
        )
        let innerAny = try Google_Protobuf_Any(unpackingAny: nestedAny.anyField)
        XCTAssertEqual(try Google_Protobuf_Duration(unpackingAny: innerAny).seconds, 3)

        for input in [
            "unknown_field: 1;; [\(durationURL)] {}",
            "[\(durationURL)] {};; unknown_field: 1",
        ] {
            assertAnyTextFormatFails(input, options: ignoreUnknown, expected: .malformedText)
        }

        for input in [
            "unknown_field: 1 [\(durationURL)] { seconds: 1 }",
            "[\(durationURL)] { seconds: 1 } unknown_field: 1",
            "[\(durationURL)] { seconds: 1 }; unknown_field: 1",
            "99: 1 [\(durationURL)] { seconds: 1 }",
        ] {
            assertAnyTextFormatFails(input, expected: .unknownField)
        }
    }

    func testAny_verbose_mixedAndDuplicate() throws {
        let durationURL = "type.googleapis.com/google.protobuf.Duration"
        var ignoreBoth = TextFormatDecodingOptions()
        ignoreBoth.ignoreUnknownFields = true
        ignoreBoth.ignoreUnknownExtensionFields = true

        let duplicateInputs = [
            "[\(durationURL)] {} type_url: \"\(durationURL)\"",
            "[\(durationURL)] {} type_url: \"\"",
            "[\(durationURL)] {} value: \"\"",
            "[\(durationURL)] {} 1: \"\"",
            "[\(durationURL)] {} 2: \"\"",
            "type_url: \"\(durationURL)\" [\(durationURL)] {}",
            "type_url: \"\" [\(durationURL)] {}",
            "value: \"\" [\(durationURL)] {}",
            "1: \"\" [\(durationURL)] {}",
            "2: \"\" [\(durationURL)] {}",
            "type_url: \"\" value: \"\" [\(durationURL)] {}",
            "[\(durationURL)] {} [\(durationURL)] {}",
            "[\(durationURL)] {}; [\(durationURL)] {}",
            "[\(durationURL)] {}, [type.googleapis.com/google.protobuf.Empty] {}",
        ]
        for input in duplicateInputs {
            assertAnyTextFormatDuplicate(input)
            assertAnyTextFormatDuplicate(input, options: ignoreBoth)
        }

        let duplicateWithUnknowns = [
            "type_url: \"\" unknown_field: 1 [\(durationURL)] {}",
            "[\(durationURL)] {} unknown_field: 1 type_url: \"\"",
            "[\(durationURL)] {} unknown_field: 1 [\(durationURL)] {}",
            "[\(durationURL)] {} [some.ext]: 1",
        ]
        for input in duplicateWithUnknowns {
            assertAnyTextFormatDuplicate(input, options: ignoreBoth)
        }
    }

    func testAny_verbose_typeURLSlashValidation() throws {
        var ignoreUnknownExt = TextFormatDecodingOptions()
        ignoreUnknownExt.ignoreUnknownExtensionFields = true

        let invalidDecodeInputs = [
            "[google.protobuf.Duration] {}",
            "[/google.protobuf.Duration] {}",
            "[/] {}",
            "[type.googleapis.com/] {}",
            "[type.googleapis.com%2Fgoogle.protobuf.Duration] {}",
            "[some.ext]: 1",
        ]
        for input in invalidDecodeInputs {
            assertAnyTextFormatFails(input, expected: .malformedText)
            assertAnyTextFormatFails(input, options: ignoreUnknownExt, expected: .malformedText)
        }

        let duration = Google_Protobuf_Duration(seconds: 1)
        let durationBytes: Data = try duration.serializedBytes()
        for url in [
            "google.protobuf.Duration",
            "type.googleapis.com/",
            "/google.protobuf.Duration",
            "/",
        ] {
            let expected = "type_url: \"\(url)\"\nvalue: \"\\b\\001\"\n"

            var packed = try Google_Protobuf_Any(packing: duration)
            packed.typeURL = url
            let packedText = packed.textFormatString()
            XCTAssertEqual(packedText, expected, "Packed URL: \(url)")
            let packedRoundTrip = try Google_Protobuf_Any(textFormatString: packedText)
            XCTAssertEqual(packedRoundTrip.typeURL, url)
            XCTAssertEqual(packedRoundTrip.value, durationBytes)

            var raw = Google_Protobuf_Any()
            raw.typeURL = url
            raw.value = durationBytes
            let rawText = raw.textFormatString()
            XCTAssertEqual(rawText, expected, "Raw URL: \(url)")
            let rawRoundTrip = try Google_Protobuf_Any(textFormatString: rawText)
            XCTAssertEqual(rawRoundTrip.typeURL, url)
            XCTAssertEqual(rawRoundTrip.value, durationBytes)
        }

        var emptyTrailingSlash = try Google_Protobuf_Any(packing: Google_Protobuf_Duration())
        emptyTrailingSlash.typeURL = "type.googleapis.com/"
        XCTAssertEqual(emptyTrailingSlash.textFormatString(), "type_url: \"type.googleapis.com/\"\n")

        try assertAnyDecodesDuration(
            "[example.com/a/google.protobuf.Duration]: { seconds: 1 }",
            expectedSeconds: 1,
            typeURL: "example.com/a/google.protobuf.Duration"
        )
    }

    func testApi() {
    }

    func testDuration() {
        assertTextFormatEncode(
            "duration_field {\n  seconds: 123\n  nanos: 123456789\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.durationField = Google_Protobuf_Duration(seconds: 123, nanos: 123_456_789)
        }
    }

    func testEmpty() {
        assertTextFormatEncode(
            "empty_field {\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.emptyField = Google_Protobuf_Empty()
        }
    }

    #if FieldMaskUtilities

    func testFieldMask() {
        assertTextFormatEncode(
            "field_mask_field {\n  paths: \"foo\"\n  paths: \"bar.baz\"\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.fieldMaskField = Google_Protobuf_FieldMask(protoPaths: "foo", "bar.baz")
        }
    }

    #endif

    func tesetSourceContext() {
    }

    func testStruct() {
    }

    func testTimestamp() {
        assertTextFormatEncode(
            "timestamp_field {\n  seconds: 123\n  nanos: 123456789\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.timestampField = Google_Protobuf_Timestamp(seconds: 123, nanos: 123_456_789)
        }
    }

    func testType() {
    }

    func testDoubleValue() {
        assertTextFormatEncode(
            "double_field {\n  value: 1.125\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.doubleField = Google_Protobuf_DoubleValue(1.125)
        }
        assertTextFormatEncode(
            "double_field {\n  value: inf\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.doubleField = Google_Protobuf_DoubleValue(Double.infinity)
        }
        assertTextFormatEncode(
            "double_field {\n  value: -inf\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.doubleField = Google_Protobuf_DoubleValue(-Double.infinity)
        }
    }

    func testFloatValue() {
        assertTextFormatEncode(
            "float_field {\n  value: 1.125\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.floatField = Google_Protobuf_FloatValue(1.125)
        }
        assertTextFormatEncode(
            "float_field {\n  value: inf\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.floatField = Google_Protobuf_FloatValue(Float.infinity)
        }
        assertTextFormatEncode(
            "float_field {\n  value: -inf\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.floatField = Google_Protobuf_FloatValue(-Float.infinity)
        }
    }

    func testInt64Value() {
        assertTextFormatEncode(
            "int64_field {\n  value: 9223372036854775807\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.int64Field = Google_Protobuf_Int64Value(Int64.max)
        }
        assertTextFormatEncode(
            "int64_field {\n  value: -9223372036854775808\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.int64Field = Google_Protobuf_Int64Value(Int64.min)
        }
    }

    func testUInt64Value() {
        assertTextFormatEncode(
            "uint64_field {\n  value: 18446744073709551615\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.uint64Field = Google_Protobuf_UInt64Value(UInt64.max)
        }
    }

    func testInt32Value() {
        assertTextFormatEncode(
            "int32_field {\n  value: 2147483647\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.int32Field = Google_Protobuf_Int32Value(Int32.max)
        }
        assertTextFormatEncode(
            "int32_field {\n  value: -2147483648\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.int32Field = Google_Protobuf_Int32Value(Int32.min)
        }
    }

    func testUInt32Value() {
        assertTextFormatEncode(
            "uint32_field {\n  value: 4294967295\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.uint32Field = Google_Protobuf_UInt32Value(UInt32.max)
        }
    }

    func testBoolValue() {
        assertTextFormatEncode(
            "bool_field {\n  value: true\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.boolField = Google_Protobuf_BoolValue(true)
        }
        // false is the default, so encodes as empty (verified against C++ implementation)
        assertTextFormatEncode(
            "bool_field {\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.boolField = Google_Protobuf_BoolValue(false)
        }
    }

    func testStringValue() {
        assertTextFormatEncode(
            "string_field {\n  value: \"abc\"\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.stringField = Google_Protobuf_StringValue("abc")
        }
    }

    func testBytesValue() {
        assertTextFormatEncode(
            "bytes_field {\n  value: \"abc\"\n}\n"
        ) {
            (o: inout MessageTestType) in
            o.bytesField = Google_Protobuf_BytesValue(Data([97, 98, 99]))
        }
    }

    func testValue() {
    }
}
