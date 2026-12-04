// Tests/SwiftProtobufTests/Test_Required.swift - Test required field handling
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// The current Swift backend implementation:
///  * Always serializes all required fields.
///  * Does not fail deserialization if a required field is missing.
///  * Getter always returns a non-nil value (even for message and group fields)
///  * Accessor uses a non-optional type
///
/// In particular, this means that you cannot clear a required field by
/// setting it to nil as you can with an optional field.  With an
/// optional field, assigning nil clears it (after which reading it
/// will return the default value or nil if no default was specified).
///
/// Note: Google's documentation says that "...  old readers will
/// consider messages without [a required] field to be incomplete".
/// This suggests that newer readers should not reject messages that
/// are missing required fields.  It also appears that Google's
/// serializers simply omit unset required fields.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_Required: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllRequiredTypes

    func test_IsInitialized() {
        // message declared in proto2 syntax file with required fields.
        var msg = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)
        msg.a = 1
        XCTAssertFalse(msg.isInitialized)
        msg.b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.c = 3
        XCTAssertTrue(msg.isInitialized)
    }

    func test_OneOf_IsInitialized() {
        // message declared in proto2 syntax file with a message in a oneof where that message
        // has a required field.
        var msg = SwiftProtoTesting_TestRequiredOneof()
        XCTAssertTrue(msg.isInitialized)
        msg.fooMessage = SwiftProtoTesting_TestRequiredOneof.NestedMessage()
        XCTAssertFalse(msg.isInitialized)
        msg.fooInt = 1
        XCTAssertTrue(msg.isInitialized)
        msg.fooMessage = SwiftProtoTesting_TestRequiredOneof.NestedMessage()
        XCTAssertFalse(msg.isInitialized)
        msg.fooMessage.requiredDouble = 1.1
        XCTAssertTrue(msg.isInitialized)

        // group within the oneof that has a required field.
        var msg2 = SwiftProtoTesting_OneOfContainer()
        XCTAssertTrue(msg2.isInitialized)
        msg2.option3 = SwiftProtoTesting_OneOfContainer.Option3()
        XCTAssertFalse(msg2.isInitialized)
        msg2.option4 = 1
        XCTAssertTrue(msg2.isInitialized)
        msg2.option3 = SwiftProtoTesting_OneOfContainer.Option3()
        XCTAssertFalse(msg2.isInitialized)
        msg2.option3.a = 1
        XCTAssertTrue(msg2.isInitialized)
    }

    func test_NestedInProto2_IsInitialized() {
        // message declared in proto2 syntax file, with fields that are another message that has
        // required fields.
        var msg = SwiftProtoTesting_TestRequiredForeign()

        XCTAssertTrue(msg.isInitialized)

        msg.optionalMessage = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)
        msg.optionalMessage.a = 1
        msg.optionalMessage.b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.optionalMessage.c = 3
        XCTAssertTrue(msg.isInitialized)

        msg.repeatedMessage.append(SwiftProtoTesting_TestRequired())
        XCTAssertFalse(msg.isInitialized)
        msg.repeatedMessage[0].a = 1
        msg.repeatedMessage[0].b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.repeatedMessage[0].c = 3
        XCTAssertTrue(msg.isInitialized)
    }

    func test_NestedInProto3_IsInitialized() {
        // message declared in proto3 syntax file, with fields that are another message that has
        // required fields.
        var msg = SwiftProtoTesting_Proto3_TestProto2Required()

        XCTAssertTrue(msg.isInitialized)

        msg.proto2 = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)
        msg.proto2.a = 1
        msg.proto2.b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.proto2.c = 3
        XCTAssertTrue(msg.isInitialized)
    }

    func test_map_isInitialized() {
        var msg = SwiftProtoTesting_TestRequiredMessageMap()

        XCTAssertTrue(msg.isInitialized)

        msg.mapField[0] = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)

        msg.mapField[0]!.a = 1
        msg.mapField[0]!.b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.mapField[0]!.c = 3
        XCTAssertTrue(msg.isInitialized)
    }

    func test_map_encodeUninitializedValueThrows() {
        var msg = SwiftProtoTesting_TestRequiredMessageMap()
        msg.mapField[0] = SwiftProtoTesting_TestRequired()
        msg.mapField[1] = SwiftProtoTesting_TestRequired()

        var deterministicOptions = BinaryEncodingOptions()
        deterministicOptions.useDeterministicOrdering = true
        for options in [BinaryEncodingOptions(), deterministicOptions] {
            do {
                let _: [UInt8] = try msg.serializedBytes(options: options)
                XCTFail("Encoding should have failed: \(msg)")
            } catch BinaryEncodingError.missingRequiredFields {
                // Correct error!
            } catch {
                XCTFail("Encoding got wrong error: \(error)")
            }
        }
    }

    func test_Extensions_isInitialized() {
        var msg = SwiftProtoTesting_TestAllExtensions()

        XCTAssertTrue(msg.isInitialized)

        msg.SwiftProtoTesting_TestRequired_single = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)
        msg.SwiftProtoTesting_TestRequired_single.a = 1
        msg.SwiftProtoTesting_TestRequired_single.b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.SwiftProtoTesting_TestRequired_single.c = 3
        XCTAssertTrue(msg.isInitialized)

        msg.SwiftProtoTesting_TestRequired_multi.append(SwiftProtoTesting_TestRequired())
        XCTAssertFalse(msg.isInitialized)
        msg.SwiftProtoTesting_TestRequired_multi[0].a = 1
        msg.SwiftProtoTesting_TestRequired_multi[0].b = 2
        XCTAssertFalse(msg.isInitialized)
        msg.SwiftProtoTesting_TestRequired_multi[0].c = 3
        XCTAssertTrue(msg.isInitialized)
    }

    func test_IsInitialized_RepeatedMessageFollowedByUninitializedField() throws {
        // An initialized repeated message field must not short-circuit checking subsequent
        // message fields or extensions.
        var msg = SwiftProtoTesting_Fuzz_Message()
        msg.repeatedMessage = [SwiftProtoTesting_Fuzz_Message()]
        msg.singularRequiredMessage = SwiftProtoTesting_Fuzz_MessageWithRequired()
        XCTAssertFalse(msg.isInitialized)

        var partialEncode = BinaryEncodingOptions()
        partialEncode.allowPartial = true
        let encodedWithSingular: [UInt8] = try msg.serializedBytes(options: partialEncode)
        XCTAssertThrowsError(try SwiftProtoTesting_Fuzz_Message(serializedBytes: encodedWithSingular)) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .missingRequiredFields)
        }

        msg.singularRequiredMessage.reqInt32 = 1
        XCTAssertTrue(msg.isInitialized)

        msg.repeatedRequiredMessage = [SwiftProtoTesting_Fuzz_MessageWithRequired()]
        XCTAssertFalse(msg.isInitialized)
        let encodedWithRepeated: [UInt8] = try msg.serializedBytes(options: partialEncode)
        XCTAssertThrowsError(try SwiftProtoTesting_Fuzz_Message(serializedBytes: encodedWithRepeated)) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .missingRequiredFields)
        }

        msg.repeatedRequiredMessage[0].reqInt32 = 2
        XCTAssertTrue(msg.isInitialized)
    }

    func test_Extensions_isInitialized_RepeatedFollowedByUninitialized() throws {
        // An initialized repeated message extension must not short-circuit checking other
        // message extensions in ExtensionStorage.
        var initializedRequired = SwiftProtoTesting_TestRequired()
        initializedRequired.a = 1
        initializedRequired.b = 2
        initializedRequired.c = 3

        var msg = SwiftProtoTesting_TestAllExtensions()
        msg.SwiftProtoTesting_repeatedNestedMessageExtension = [SwiftProtoTesting_TestAllTypes.NestedMessage()]
        msg.SwiftProtoTesting_repeatedForeignMessageExtension = [SwiftProtoTesting_ForeignMessage()]
        msg.SwiftProtoTesting_repeatedImportMessageExtension = [SwiftProtoTesting_Import_ImportMessage()]
        msg.SwiftProtoTesting_TestRequired_multi = [initializedRequired]
        msg.SwiftProtoTesting_TestRequired_single = SwiftProtoTesting_TestRequired()
        XCTAssertFalse(msg.isInitialized)

        var partialEncode = BinaryEncodingOptions()
        partialEncode.allowPartial = true
        let encoded: [UInt8] = try msg.serializedBytes(options: partialEncode)
        XCTAssertThrowsError(
            try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: encoded,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .missingRequiredFields)
        }

        msg.SwiftProtoTesting_TestRequired_single = initializedRequired
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequired1_isNotInitialized() {
        var msg = SwiftProtoTesting_Required1()
        XCTAssertFalse(msg.isInitialized)

        msg.opt2 = 50
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequired1_isInitialized() {
        var msg = SwiftProtoTesting_Required1()
        msg.req1 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequired1_isNotInitializedAfterClear() {
        var msg = SwiftProtoTesting_Required1()
        msg.req1 = 50
        msg.clearReq1()
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequired8_isNotInitialized() {
        var msg = SwiftProtoTesting_Required8()
        XCTAssertFalse(msg.isInitialized)

        msg.req1 = 50
        XCTAssertFalse(msg.isInitialized)

        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequired8_isInitialized() {
        var msg = SwiftProtoTesting_Required8()
        msg.req1 = 50
        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        msg.req8 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequired8_isNotInitializedAfterClear() {
        var msg = SwiftProtoTesting_Required8()
        msg.req1 = 50
        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        msg.req8 = 50
        msg.clearReq1()
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequired9_isNotInitialized() {
        var msg = SwiftProtoTesting_Required9()
        XCTAssertFalse(msg.isInitialized)

        msg.req1 = 50
        XCTAssertFalse(msg.isInitialized)

        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        msg.req8 = 50
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequired9_isInitialized() {
        var msg = SwiftProtoTesting_Required9()
        msg.req1 = 50
        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        msg.req8 = 50
        msg.req9 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequired9_isNotInitializedAfterClear() {
        var msg = SwiftProtoTesting_Required9()
        msg.req1 = 50
        msg.req2 = 50
        msg.req3 = 50
        msg.req4 = 50
        msg.req5 = 50
        msg.req6 = 50
        msg.req7 = 50
        msg.req8 = 50
        msg.req9 = 50
        msg.clearReq9()
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequiredMixedOrder_isNotInitialized() {
        var msg = SwiftProtoTesting_RequiredMixedOrder()
        XCTAssertFalse(msg.isInitialized)
        msg.req1 = 50
        msg.req3 = 50
        msg.req5 = 50
        XCTAssertFalse(msg.isInitialized)
    }

    func testRequiredMixedOrder_isInitialized() {
        var msg = SwiftProtoTesting_RequiredMixedOrder()
        msg.req1 = 50
        msg.req3 = 50
        msg.req5 = 50
        msg.req7 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequiredWithSubmessage() {
        var msg = SwiftProtoTesting_RequiredWithNested()
        XCTAssertFalse(msg.isInitialized)

        msg.nested = SwiftProtoTesting_NestedRequired()
        XCTAssertFalse(msg.isInitialized)

        msg.nested.req1 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testRequiredWithRepeatedSubmessage() {
        var msg = SwiftProtoTesting_RequiredWithRepeatedNested()
        // True because the submessage field is optional.
        XCTAssertTrue(msg.isInitialized)

        msg.nested = [SwiftProtoTesting_NestedRequired(), SwiftProtoTesting_NestedRequired()]
        // Now false because we've explicitly set the submessage field but it's missing required
        // fields.
        XCTAssertFalse(msg.isInitialized)

        msg.nested[0].req1 = 50
        XCTAssertFalse(msg.isInitialized)

        msg.nested[1].req1 = 50
        XCTAssertTrue(msg.isInitialized)
    }

    func testNoneRequired() {
        let msg = SwiftProtoTesting_NoneRequired()
        XCTAssertTrue(msg.isInitialized)
    }

    func testNoneRequiredButNestedRequired() {
        var msg = SwiftProtoTesting_NoneRequiredButNestedRequired()
        // True because the submessage field is optional.
        XCTAssertTrue(msg.isInitialized)

        msg.opt1 = 50
        // Still true because the submessage field is optional.
        XCTAssertTrue(msg.isInitialized)

        msg.opt2 = SwiftProtoTesting_NestedRequired()
        // Now false because we've explicitly set the submessage field but it's missing required
        // fields.
        XCTAssertFalse(msg.isInitialized)

        msg.opt2.req1 = 50
        XCTAssertTrue(msg.isInitialized)

        msg.opt2.clearReq1()
        XCTAssertFalse(msg.isInitialized)
    }

    func testMapWithRequiredFieldsInValues() {
        var msg = SwiftProtoTesting_MapWithNestedRequiredValues()
        XCTAssertTrue(msg.isInitialized)

        msg.map1[0] = SwiftProtoTesting_NestedRequired()
        XCTAssertFalse(msg.isInitialized)

        msg.map1[0]!.req1 = 50
        XCTAssertTrue(msg.isInitialized)

        msg.map1[0] = nil
        XCTAssertTrue(msg.isInitialized)
    }

    func testMapEntryWithOmittedValueIsNotInitialized() throws {
        // A map entry with only a key, a completely empty map entry, and an entry whose value has
        // the wrong wire type (so it goes to unknown fields). In all cases the value is missing, so
        // the default value that gets inserted is missing its required field.
        let keyOnly: [UInt8] = [10, 2, 8, 1]
        let empty: [UInt8] = [10, 0]
        let wrongWireTypeValue: [UInt8] = [10, 4, 8, 1, 16, 5]
        var partialOptions = BinaryDecodingOptions()
        partialOptions.allowPartial = true
        for bytes in [keyOnly, empty, wrongWireTypeValue] {
            XCTAssertThrowsError(try SwiftProtoTesting_MapWithNestedRequiredValues(serializedBytes: bytes)) {
                XCTAssertEqual($0 as? BinaryDecodingError, .missingRequiredFields, "While decoding \(bytes)")
            }
            let msg = try SwiftProtoTesting_MapWithNestedRequiredValues(
                serializedBytes: bytes,
                options: partialOptions
            )
            XCTAssertEqual(msg.map1.count, 1)
            XCTAssertFalse(msg.isInitialized)
        }
    }

    func testMapEntryWithOmittedValueReplacedBySameKey() throws {
        // A key-only entry for key 1 followed by a complete entry for key 1 replaces the
        // uninitialized value, so the result is initialized.
        let bytes: [UInt8] = [10, 2, 8, 1, 10, 6, 8, 1, 18, 2, 8, 5]
        let msg = try SwiftProtoTesting_MapWithNestedRequiredValues(serializedBytes: bytes)
        XCTAssertEqual(msg.map1.count, 1)
        XCTAssertEqual(msg.map1[1]?.req1, 5)
        XCTAssertTrue(msg.isInitialized)
    }

    func testMapEntryWithCompleteValueReplacedByOmittedValue() throws {
        // A complete entry for key 1 followed by a key-only entry for key 1 replaces the
        // initialized value with an uninitialized default.
        let bytes: [UInt8] = [10, 6, 8, 1, 18, 2, 8, 5, 10, 2, 8, 1]
        XCTAssertThrowsError(try SwiftProtoTesting_MapWithNestedRequiredValues(serializedBytes: bytes)) {
            XCTAssertEqual($0 as? BinaryDecodingError, .missingRequiredFields)
        }
        var partialOptions = BinaryDecodingOptions()
        partialOptions.allowPartial = true
        let msg = try SwiftProtoTesting_MapWithNestedRequiredValues(serializedBytes: bytes, options: partialOptions)
        XCTAssertEqual(msg.map1.count, 1)
        XCTAssertEqual(msg.map1[1]?.hasReq1, false)
        XCTAssertFalse(msg.isInitialized)
    }

    func testMapEntryWithOmittedValueFollowedByDifferentKey() {
        // A key-only entry for key 1 followed by a complete entry for key 2 still leaves key 1
        // with an uninitialized value.
        let bytes: [UInt8] = [10, 2, 8, 1, 10, 6, 8, 2, 18, 2, 8, 5]
        XCTAssertThrowsError(try SwiftProtoTesting_MapWithNestedRequiredValues(serializedBytes: bytes)) {
            XCTAssertEqual($0 as? BinaryDecodingError, .missingRequiredFields)
        }
    }

    // Helper to assert decoding fails with a not initialized error.
    fileprivate func assertDecodeFailsNotInitialized(
        _ bytes: [UInt8],
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            let _ = try MessageTestType(serializedBytes: bytes)
            XCTFail("Swift decode should have failed: \(bytes)", file: file, line: line)
        } catch BinaryDecodingError.missingRequiredFields {
            // Correct error!
        } catch let e {
            XCTFail("Decoding \(bytes) got wrong error: \(e)", file: file, line: line)
        }
    }

    // Helper to assert decoding partial succeeds.
    fileprivate func assertPartialDecodeSucceeds(
        _ bytes: [UInt8],
        _ expectedTextFormat: String,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            var options = BinaryDecodingOptions()
            options.allowPartial = true
            let msg = try MessageTestType(serializedBytes: bytes, options: options)
            var expected = ".SwiftProtoTesting_TestAllRequiredTypes:\n"
            if !expectedTextFormat.isEmpty {
                expected += expectedTextFormat + "\n"
            }
            assertDebugDescriptionSuffix(expected, msg, fmt: "While decoding \(bytes)", file: file, line: line)
        } catch let e {
            XCTFail("Decoding \(bytes) failed with error: \(e)", file: file, line: line)
        }
    }

    func test_decodeRequired() throws {
        // Empty message.
        assertDecodeFailsNotInitialized([])
        assertPartialDecodeSucceeds([], "")

        // Test every field on its own.
        let testInputs: [([UInt8], String)] = [
            ([8, 1], "required_int32: 1"),
            ([16, 2], "required_int64: 2"),
            ([24, 3], "required_uint32: 3"),
            ([32, 4], "required_uint64: 4"),
            ([40, 10], "required_sint32: 5"),
            ([48, 12], "required_sint64: 6"),
            ([61, 7, 0, 0, 0], "required_fixed32: 7"),
            ([65, 8, 0, 0, 0, 0, 0, 0, 0], "required_fixed64: 8"),
            ([77, 9, 0, 0, 0], "required_sfixed32: 9"),
            ([81, 10, 0, 0, 0, 0, 0, 0, 0], "required_sfixed64: 10"),
            ([93, 0, 0, 48, 65], "required_float: 11.0"),
            ([97, 0, 0, 0, 0, 0, 0, 40, 64], "required_double: 12.0"),
            ([104, 1], "required_bool: true"),
            ([114, 2, 49, 52], "required_string: \"14\""),
            ([122, 1, 15], "required_bytes: \"\\017\""),
            ([131, 1, 136, 1, 16, 132, 1], "RequiredGroup {\n  a: 16\n}"),
            ([146, 1, 2, 8, 18], "required_nested_message {\n  bb: 18\n}"),
            ([154, 1, 2, 8, 19], "required_foreign_message {\n  c: 19\n}"),
            ([162, 1, 2, 8, 20], "required_import_message {\n  d: 20\n}"),
            ([168, 1, 3], "required_nested_enum: BAZ"),
            ([176, 1, 5], "required_foreign_enum: FOREIGN_BAR"),
            ([184, 1, 9], "required_import_enum: IMPORT_BAZ"),
            ([210, 1, 2, 8, 26], "required_public_import_message {\n  e: 26\n}"),
            ([232, 3, 61], "default_int32: 61"),
            ([240, 3, 62], "default_int64: 62"),
            ([248, 3, 63], "default_uint32: 63"),
            ([128, 4, 64], "default_uint64: 64"),
            ([136, 4, 130, 1], "default_sint32: 65"),
            ([144, 4, 132, 1], "default_sint64: 66"),
            ([157, 4, 67, 0, 0, 0], "default_fixed32: 67"),
            ([161, 4, 68, 0, 0, 0, 0, 0, 0, 0], "default_fixed64: 68"),
            ([173, 4, 69, 0, 0, 0], "default_sfixed32: 69"),
            ([177, 4, 70, 0, 0, 0, 0, 0, 0, 0], "default_sfixed64: 70"),
            ([189, 4, 0, 0, 142, 66], "default_float: 71.0"),
            ([193, 4, 0, 0, 0, 0, 0, 0, 82, 64], "default_double: 72.0"),
            ([200, 4, 0], "default_bool: false"),
            ([210, 4, 2, 55, 52], "default_string: \"74\""),
            ([218, 4, 1, 75], "default_bytes: \"K\""),
            ([136, 5, 3], "default_nested_enum: BAZ"),
            ([144, 5, 6], "default_foreign_enum: FOREIGN_BAZ"),
            ([152, 5, 9], "default_import_enum: IMPORT_BAZ"),
        ]
        for (bytes, textFormattedField) in testInputs {
            assertDecodeFailsNotInitialized(bytes)
            assertPartialDecodeSucceeds(bytes, textFormattedField)
        }

        // Glue it all together and it should decode ok as it will be complete.
        var allBytes: [UInt8] = []
        var allTextFormattedField = ".SwiftProtoTesting_TestAllRequiredTypes:\n"
        for (bytes, textFormattedField) in testInputs {
            allBytes.append(contentsOf: bytes)
            allTextFormattedField.append(textFormattedField)
            allTextFormattedField.append("\n")
        }
        let fullMsg = try SwiftProtoTesting_TestAllRequiredTypes(serializedBytes: allBytes)
        assertDebugDescriptionSuffix(allTextFormattedField, fullMsg)
    }

    // Helper to assert encoding fails with a not initialized error.
    fileprivate func assertEncodeFailsNotInitialized(
        _ message: MessageTestType,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            let _: [UInt8] = try message.serializedBytes()
            XCTFail("Swift encode should have failed: \(message)", file: file, line: line)
        } catch BinaryEncodingError.missingRequiredFields {
            // Correct error!
        } catch let e {
            XCTFail("Encoding got wrong error: \(e) for \(message)", file: file, line: line)
        }
    }

    // Helper to assert encoding partial succeeds.
    fileprivate func assertPartialEncodeSucceeds(
        _ message: MessageTestType,
        _ expectedBytes: [UInt8],
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            var options = BinaryEncodingOptions()
            options.allowPartial = true
            let data: [UInt8] = try message.serializedBytes(options: options)
            XCTAssertEqual(data, expectedBytes, "While encoding \(message)", file: file, line: line)
        } catch let e {
            XCTFail("Encoding failed with error: \(e) for \(message)", file: file, line: line)
        }
    }

    func test_encodeRequired() throws {
        var msg = MessageTestType()

        // Empty message.
        assertEncodeFailsNotInitialized(msg)
        assertPartialEncodeSucceeds(msg, [])

        typealias ConfigurationBlock = (inout MessageTestType) -> Void

        // Test every field on its own.
        let testInputs: [([UInt8], ConfigurationBlock)] = [
            ([8, 1], { (m) in m.requiredInt32 = 1 }),
            ([16, 2], { (m) in m.requiredInt64 = 2 }),
            ([24, 3], { (m) in m.requiredUint32 = 3 }),
            ([32, 4], { (m) in m.requiredUint64 = 4 }),
            ([40, 10], { (m) in m.requiredSint32 = 5 }),
            ([48, 12], { (m) in m.requiredSint64 = 6 }),
            ([61, 7, 0, 0, 0], { (m) in m.requiredFixed32 = 7 }),
            ([65, 8, 0, 0, 0, 0, 0, 0, 0], { (m) in m.requiredFixed64 = 8 }),
            ([77, 9, 0, 0, 0], { (m) in m.requiredSfixed32 = 9 }),
            ([81, 10, 0, 0, 0, 0, 0, 0, 0], { (m) in m.requiredSfixed64 = 10 }),
            ([93, 0, 0, 48, 65], { (m) in m.requiredFloat = 11 }),
            ([97, 0, 0, 0, 0, 0, 0, 40, 64], { (m) in m.requiredDouble = 12 }),
            ([104, 1], { (m) in m.requiredBool = true }),
            ([114, 2, 49, 52], { (m) in m.requiredString = "14" }),
            ([122, 1, 15], { (m) in m.requiredBytes = Data([15]) }),
            ([131, 1, 136, 1, 16, 132, 1], { (m) in m.requiredGroup.a = 16 }),
            ([146, 1, 2, 8, 18], { (m) in m.requiredNestedMessage.bb = 18 }),
            ([154, 1, 2, 8, 19], { (m) in m.requiredForeignMessage.c = 19 }),
            ([162, 1, 2, 8, 20], { (m) in m.requiredImportMessage.d = 20 }),
            ([168, 1, 3], { (m) in m.requiredNestedEnum = .baz }),
            ([176, 1, 5], { (m) in m.requiredForeignEnum = .foreignBar }),
            ([184, 1, 9], { (m) in m.requiredImportEnum = .importBaz }),
            ([210, 1, 2, 8, 26], { (m) in m.requiredPublicImportMessage.e = 26 }),
            ([232, 3, 61], { (m) in m.defaultInt32 = 61 }),
            ([240, 3, 62], { (m) in m.defaultInt64 = 62 }),
            ([248, 3, 63], { (m) in m.defaultUint32 = 63 }),
            ([128, 4, 64], { (m) in m.defaultUint64 = 64 }),
            ([136, 4, 130, 1], { (m) in m.defaultSint32 = 65 }),
            ([144, 4, 132, 1], { (m) in m.defaultSint64 = 66 }),
            ([157, 4, 67, 0, 0, 0], { (m) in m.defaultFixed32 = 67 }),
            ([161, 4, 68, 0, 0, 0, 0, 0, 0, 0], { (m) in m.defaultFixed64 = 68 }),
            ([173, 4, 69, 0, 0, 0], { (m) in m.defaultSfixed32 = 69 }),
            ([177, 4, 70, 0, 0, 0, 0, 0, 0, 0], { (m) in m.defaultSfixed64 = 70 }),
            ([189, 4, 0, 0, 142, 66], { (m) in m.defaultFloat = 71 }),
            ([193, 4, 0, 0, 0, 0, 0, 0, 82, 64], { (m) in m.defaultDouble = 72 }),
            ([200, 4, 0], { (m) in m.defaultBool = false }),
            ([210, 4, 2, 55, 52], { (m) in m.defaultString = "74" }),
            ([218, 4, 1, 75], { (m) in m.defaultBytes = Data([75]) }),
            ([136, 5, 3], { (m) in m.defaultNestedEnum = .baz }),
            ([144, 5, 6], { (m) in m.defaultForeignEnum = .foreignBaz }),
            ([152, 5, 9], { (m) in m.defaultImportEnum = .importBaz }),
        ]
        for (expected, configure) in testInputs {
            var message = MessageTestType()
            configure(&message)
            assertEncodeFailsNotInitialized(message)
            assertPartialEncodeSucceeds(message, expected)
        }

        // Glue it all together and it should encode ok as it will be complete.
        var allExpectedData = [UInt8]()
        msg = MessageTestType()
        for (expected, configure) in testInputs {
            allExpectedData.append(contentsOf: expected)
            configure(&msg)
        }
        let serialized: [UInt8] = try msg.serializedBytes()
        XCTAssertEqual(serialized, allExpectedData)
    }
}

final class Test_SmallRequired: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestSomeRequiredTypes
    // Check behavior of a small message (non-heap-stored) with required fields

    // Helper to assert decoding fails with a not initialized error.
    fileprivate func assertDecodeFailsNotInitialized(
        _ bytes: [UInt8],
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            let _ = try MessageTestType(serializedBytes: bytes)
            XCTFail("Swift decode should have failed: \(bytes)", file: file, line: line)
        } catch BinaryDecodingError.missingRequiredFields {
            // Correct error!
        } catch let e {
            XCTFail("Decoding \(bytes) got wrong error: \(e)", file: file, line: line)
        }
    }

    // Helper to assert decoding partial succeeds.
    fileprivate func assertPartialDecodeSucceeds(
        _ bytes: [UInt8],
        _ expectedTextFormat: String,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            var options = BinaryDecodingOptions()
            options.allowPartial = true
            let msg = try MessageTestType(serializedBytes: bytes, options: options)
            var expected = ".SwiftProtoTesting_TestSomeRequiredTypes:\n"
            if !expectedTextFormat.isEmpty {
                expected += expectedTextFormat + "\n"
            }
            assertDebugDescriptionSuffix(expected, msg, fmt: "While decoding \(bytes)", file: file, line: line)
        } catch let e {
            XCTFail("Decoding \(bytes) failed with error: \(e)", file: file, line: line)
        }
    }

    func test_decodeRequired() throws {
        // Empty message.
        assertDecodeFailsNotInitialized([])
        assertPartialDecodeSucceeds([], "")

        // Test every field on its own.
        let testInputs: [([UInt8], String)] = [
            ([8, 1], "required_int32: 1"),
            ([21, 0, 0, 0, 64], "required_float: 2.0"),
            ([24, 1], "required_bool: true"),
            ([34, 1, 52], "required_string: \"4\""),
            ([42, 1, 5], "required_bytes: \"\\005\""),
            ([48, 1], "required_nested_enum: FOO"),
        ]
        for (bytes, textFormattedField) in testInputs {
            assertDecodeFailsNotInitialized(bytes)
            assertPartialDecodeSucceeds(bytes, textFormattedField)
        }

        // Glue it all together and it should decode ok as it will be complete.
        var allBytes: [UInt8] = []
        var allTextFormattedField = ".SwiftProtoTesting_TestSomeRequiredTypes:\n"
        for (bytes, textFormattedField) in testInputs {
            allBytes.append(contentsOf: bytes)
            allTextFormattedField.append(textFormattedField)
            allTextFormattedField.append("\n")
        }
        let fullMsg = try SwiftProtoTesting_TestSomeRequiredTypes(serializedBytes: allBytes)
        assertDebugDescriptionSuffix(allTextFormattedField, fullMsg)
    }

    // Helper to assert encoding fails with a not initialized error.
    fileprivate func assertEncodeFailsNotInitialized(
        _ message: MessageTestType,
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            let _: [UInt8] = try message.serializedBytes()
            XCTFail("Swift encode should have failed: \(message)", file: file, line: line)
        } catch BinaryEncodingError.missingRequiredFields {
            // Correct error!
        } catch let e {
            XCTFail("Encoding got wrong error: \(e) for \(message)", file: file, line: line)
        }
    }

    // Helper to assert encoding partial succeeds.
    fileprivate func assertPartialEncodeSucceeds(
        _ message: MessageTestType,
        _ expectedBytes: [UInt8],
        file: XCTestFileArgType = #filePath,
        line: UInt = #line
    ) {
        do {
            var options = BinaryEncodingOptions()
            options.allowPartial = true
            let data: [UInt8] = try message.serializedBytes(options: options)
            XCTAssertEqual(data, expectedBytes, "While encoding \(message)", file: file, line: line)
        } catch let e {
            XCTFail("Encoding failed with error: \(e) for \(message)", file: file, line: line)
        }
    }

    func test_encodeRequired() throws {
        var msg = MessageTestType()

        // Empty message.
        assertEncodeFailsNotInitialized(msg)
        assertPartialEncodeSucceeds(msg, [])

        typealias ConfigurationBlock = (inout MessageTestType) -> Void

        // Test every field on its own.
        let testInputs: [([UInt8], ConfigurationBlock)] = [
            ([8, 1], { (m) in m.requiredInt32 = 1 }),
            ([21, 0, 0, 0, 64], { (m) in m.requiredFloat = 2 }),
            ([24, 1], { (m) in m.requiredBool = true }),
            ([34, 1, 52], { (m) in m.requiredString = "4" }),
            ([42, 1, 5], { (m) in m.requiredBytes = Data([5]) }),
            ([48, 1], { (m) in m.requiredNestedEnum = .foo }),
        ]
        for (expected, configure) in testInputs {
            var message = MessageTestType()
            configure(&message)
            assertEncodeFailsNotInitialized(message)
            assertPartialEncodeSucceeds(message, expected)
        }

        // Glue it all together and it should encode ok as it will be complete.
        var allExpectedData = [UInt8]()
        msg = MessageTestType()
        for (expected, configure) in testInputs {
            allExpectedData.append(contentsOf: expected)
            configure(&msg)
        }
        let serialized: [UInt8] = try msg.serializedBytes()
        XCTAssertEqual(serialized, allExpectedData)
    }
}
