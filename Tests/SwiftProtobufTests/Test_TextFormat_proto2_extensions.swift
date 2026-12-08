// Tests/SwiftProtobufTests/Test_TextFormat_proto2_extensions.swift - Exercise proto3 text format coding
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

final class Test_TextFormat_proto2_extensions: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllExtensions

    func test_duplicateSingularExtensions() throws {
        for field in [
            "[swift_proto_testing.optional_int32_extension]: 0",
            "[swift_proto_testing.optional_nested_message_extension] {}",
            "[swift_proto_testing.optionalgroup_extension] {}",
        ] {
            XCTAssertThrowsError(
                try MessageTestType(
                    textFormatString: "\(field) \(field)",
                    extensions: SwiftProtoTesting_Unittest_Extensions
                )
            ) {
                guard let error = $0 as? SwiftProtobufError,
                    self.isSwiftProtobufErrorEqual(error, .TextFormatDecoding.duplicateSingularField())
                else {
                    return XCTFail("Unexpected error: \($0)")
                }
            }
        }
        let message = try MessageTestType(
            textFormatString:
                "[swift_proto_testing.repeated_int32_extension]: 1 [swift_proto_testing.repeated_int32_extension]: [2, 3]"
                + " [swift_proto_testing.repeated_nested_message_extension] {} [swift_proto_testing.repeated_nested_message_extension] [{}]"
                + " [swift_proto_testing.repeatedgroup_extension] {a: 1} [swift_proto_testing.repeatedgroup_extension] [{a: 2}]",
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        XCTAssertEqual(message.SwiftProtoTesting_repeatedInt32Extension, [1, 2, 3])
        XCTAssertEqual(message.SwiftProtoTesting_repeatedNestedMessageExtension.count, 2)
        XCTAssertEqual(message.SwiftProtoTesting_repeatedGroupExtension.map { $0.a }, [1, 2])
    }

    func test_file_level_extension() {
        assertTextFormatEncode(
            "[swift_proto_testing.optional_int32_extension]: 789\n",
            extensions: SwiftProtoTesting_Unittest_Extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalInt32Extension = 789
        }
        // Fails if we don't provide the extensions to the decoder:
        assertTextFormatDecodeFails("[swift_proto_testing.optional_int32_extension]: 789\n")

        assertTextFormatEncode(
            "[swift_proto_testing.optionalgroup_extension] {\n  a: 789\n}\n",
            extensions: SwiftProtoTesting_Unittest_Extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalGroupExtension.a = 789
        }
        // Fails if we don't provide the extensions to the decoder:
        assertTextFormatDecodeFails("[swift_proto_testing.optionalgroup_extension] {\n  a: 789\n}\n")

        assertTextFormatEncode(
            "[swift_proto_testing.optional_nested_enum_extension]: BAZ\n",
            extensions: SwiftProtoTesting_Unittest_Extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalNestedEnumExtension = .baz
        }

        assertTextFormatEncode(
            "[swift_proto_testing.repeated_nested_enum_extension]: FOO\n[swift_proto_testing.repeated_nested_enum_extension]: BAR\n",
            extensions: SwiftProtoTesting_Unittest_Extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]
        }
    }

    func test_nested_extension() {
        assertTextFormatEncode(
            "[swift_proto_testing.TestNestedExtension.test]: \"foo\"\n",
            extensions: SwiftProtoTesting_Unittest_Extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_TestNestedExtension_test = "foo"
        }
        // Fails if we don't provide the extensions to the decoder:
        assertTextFormatDecodeFails("[swift_proto_testing.TestNestedExtension.test]: \"foo\"\n")
    }

    func test_fieldOrdering_normalThenExtensionsThenUnknown() throws {
        // Unlike C++, we follow upb's behavior which does not interleave extension fields with
        // normal fields in numeric order (see `Test_FieldOrdering`). Instead, we emit all normal
        // fields first in numeric order, then all extension fields in numeric order, and finally
        // any unknown fields.
        var m = SwiftProtoTesting_Order_TestFieldOrderings()
        m.myString = "abc"
        m.myInt = 1
        m.myFloat = 1.0
        m.oneofInt32 = 7
        m.optionalNestedMessage.oo = 1
        m.optionalNestedMessage.bb = 2
        m.SwiftProtoTesting_Order_myExtensionInt = 12
        m.SwiftProtoTesting_Order_myExtensionString = "def"
        // Unknown fields 3 (inside an extension range, below the extension field numbers) and 300
        // (above every known field number).
        let unknownBytes: [UInt8] = [24, 99, 224, 18, 7]
        try m.merge(serializedBytes: unknownBytes)

        // By default, unknown fields are printed, and they come after the extensions.
        XCTAssertEqual(
            m.textFormatString(),
            """
            my_int: 1
            oneof_int32: 7
            my_string: "abc"
            my_float: 1.0
            optional_nested_message {
              bb: 2
              oo: 1
            }
            [swift_proto_testing.order.my_extension_int]: 12
            [swift_proto_testing.order.my_extension_string]: "def"
            3: 99
            300: 7

            """
        )

        // With `printUnknownFields` disabled, the unknown fields are left out but the normal fields
        // and extensions are still printed in the same order.
        var options = TextFormatEncodingOptions()
        options.printUnknownFields = false
        XCTAssertEqual(
            m.textFormatString(options: options),
            """
            my_int: 1
            oneof_int32: 7
            my_string: "abc"
            my_float: 1.0
            optional_nested_message {
              bb: 2
              oo: 1
            }
            [swift_proto_testing.order.my_extension_int]: 12
            [swift_proto_testing.order.my_extension_string]: "def"

            """
        )
    }
}
