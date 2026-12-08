// Tests/SwiftProtobufTests/Test_BinaryDecodingOptions.swift - Various Binary tests
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Test for the use of BinaryDecodingOptions
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_BinaryDecodingOptions: XCTestCase {

    func testMessageDepthLimit() throws {

        let tests: [([UInt8], any Message.Type, (any ExtensionMap)?, [(Int, Bool)])] = [
            // Input, (Limit, success/failure)

            // Messages within messages:     // outer is msg 1
            //     child {                   // sub msg 2
            //       child {                 // sub msg 3
            //         payload {             // sub msg 4
            //           optional_int32: 99
            //         }
            //       }
            //     }
            (
                [10, 6, 10, 4, 18, 2, 8, 99],
                SwiftProtoTesting_NestedTestAllTypes.self,
                nil,  // No Extensions
                [
                    (10, true),
                    (4, true),
                    (3, false),
                    (2, false),
                ]
            ),

            // Group within messages:        // outer is msg 1
            //     child {                   // sub msg 2
            //       child {                 // sub msg 3
            //         payload {             // sub msg 4
            //           OptionalGroup {     // sub msg 5
            //             a: 98
            //           }
            //         }
            //       }
            //     }
            (
                [10, 11, 10, 9, 18, 7, 131, 1, 136, 1, 98, 132, 1],
                SwiftProtoTesting_NestedTestAllTypes.self,
                nil,  // No Extensions
                [
                    (10, true),
                    (5, true),
                    (4, false),
                    (3, false),
                ]
            ),

            // Nesting of unknown groups:    // outer is msg 1
            //     4 {                       // sub msg 2
            //       4 {                     // sub msg 3
            //         4 {                   // sub msg 4
            //           1: 1
            //         }
            //       }
            //     }
            // 35 = 0b100011 -> field 4/start group
            // 8, 1 -> field 1/varint, value of 1
            // 36 = 0b100100 -> field 4/end group
            (
                [35, 35, 35, 8, 1, 36, 36, 36],
                SwiftProtoTesting_TestEmptyMessage.self,
                nil,  // No Extensions
                [
                    (10, true),
                    (4, true),
                    (3, false),
                    (2, false),
                ]
            ),

            // Nested message are on the wire as length delimited, so no depth comes into
            // play when they are unknown message fields.

            // Limit applies to message extension fields:                   // outer is msg 1
            //     [swift_proto_testing.optional_nested_message_extension] {  // sub msg 2
            //       bb: 1
            //     }
            (
                [146, 1, 2, 8, 1],
                SwiftProtoTesting_TestAllExtensions.self,
                SwiftProtoTesting_Unittest_Extensions,
                [
                    (10, true),
                    (2, true),
                    (1, false),
                ]
            ),

            // Limit applies to group extension fields:                     // outer is msg 1
            //     [swift_proto_testing.optionalgroup_extension] {            // sub msg 2
            //       a: 1
            //     }
            (
                [131, 1, 136, 1, 1, 132, 1],
                SwiftProtoTesting_TestAllExtensions.self,
                SwiftProtoTesting_Unittest_Extensions,
                [
                    (10, true),
                    (2, true),
                    (1, false),
                ]
            ),

            // Limit applies to message set extensions:                     // outer is msg 1
            //     [swift_proto_testing.TestMessageSetExtension1.message_set_extension] {  // sub msg 2
            //       i: 123
            //     }
            (
                [11, 16, 176, 166, 94, 26, 2, 120, 123, 12],
                SwiftProtoTesting_WireFormat_TestMessageSet.self,
                SwiftProtoTesting_UnittestMset_Extensions,
                [
                    (10, true),
                    (2, true),
                    (1, false),
                ]
            ),
        ]

        for (i, (binaryInput, messageType, extensions, testCases)) in tests.enumerated() {
            for (limit, expectSuccess) in testCases {
                do {
                    var options = BinaryDecodingOptions()
                    options.messageDepthLimit = limit
                    let _ = try messageType.init(
                        serializedBytes: binaryInput,
                        extensions: extensions,
                        options: options
                    )
                    if !expectSuccess {
                        XCTFail("Should not have succeed, pass: \(i), limit: \(limit)")
                    }
                } catch BinaryDecodingError.messageDepthLimit {
                    if expectSuccess {
                        XCTFail("Decode failed because of limit, but should *NOT* have, pass: \(i), limit: \(limit)")
                    } else {
                        // Nothing, this is what was expected.
                    }
                } catch let e {
                    XCTFail("Decode failed (pass: \(i), limit: \(limit) with unexpected error: \(e)")
                }
            }
        }
    }

    func testDiscardingUnknownFields() throws {
        // All tests decode once confirming things show up in unknowns, then decode
        // a second time confirming they were dropped.

        var discardOptions = BinaryDecodingOptions()
        discardOptions.discardUnknownFields = true

        // Unknown fields at the root of a message:
        //   2: 1
        //   3: 0x0000000000000002
        //   4: "\003"
        //   5 {
        //     7: 4
        //   }
        //   6: 0x00000005
        let inputCurrentLevel: [UInt8] = [
            // Field 1, varint of 1
            16, 1,
            // Field 2, fixed64 of 2
            25, 2, 0, 0, 0, 0, 0, 0, 0,
            // Field 3, length delimited of 3
            34, 1, 3,
            // Field 4, group (start, field 6 varinit of 4, end)
            43, 56, 4, 44,
            // Field 5, fixed32 of 5
            53, 5, 0, 0, 0,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestEmptyMessage(serializedBytes: inputCurrentLevel)
            XCTAssertEqual(Array(msg1.unknownFields.data), inputCurrentLevel)

            let msg2 = try SwiftProtoTesting_TestEmptyMessage(
                serializedBytes: inputCurrentLevel,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }

        // Unknown fields nested within a message field:
        //   optional_nested_message {
        //     2: 1
        //     3: 0x0000000000000002
        //     4: "\003"
        //     5 {
        //       7: 4
        //     }
        //     6: 0x00000005
        //   }
        let inputSubMessage: [UInt8] =
            [
                // Field 18, length of data, plus the data
                146, 1, UInt8(inputCurrentLevel.count),
            ] + inputCurrentLevel
        do {
            let msg1 = try SwiftProtoTesting_TestAllTypes(serializedBytes: inputSubMessage)
            XCTAssertTrue(msg1.unknownFields.data.isEmpty)
            XCTAssertEqual(Array(msg1.optionalNestedMessage.unknownFields.data), inputCurrentLevel)

            let msg2 = try SwiftProtoTesting_TestAllTypes(
                serializedBytes: inputSubMessage,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
            XCTAssertTrue(msg2.optionalNestedMessage.unknownFields.data.isEmpty)
        }

        // Unknown fields nested within a message extension field:
        //   [swift_proto_testing.optional_nested_message_extension] {
        //     2: 1
        //     3: 0x0000000000000002
        //     4: "\003"
        //     5 {
        //       7: 4
        //     }
        //     6: 0x00000005
        //   }
        do {
            let msg1 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputSubMessage,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertTrue(msg1.unknownFields.data.isEmpty)
            XCTAssertEqual(
                Array(msg1.SwiftProtoTesting_optionalNestedMessageExtension.unknownFields.data),
                inputCurrentLevel
            )

            let msg2 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputSubMessage,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
            XCTAssertTrue(msg2.SwiftProtoTesting_optionalNestedMessageExtension.unknownFields.data.isEmpty)
        }

        // Unknown fields nested within a group field:
        //   OptionalGroup {
        //     2: 1
        //     3: 0x0000000000000002
        //     4: "\003"
        //     5 {
        //       7: 4
        //     }
        //     6: 0x00000005
        //   }
        let inputGroup: [UInt8] =
            [
                // Field 16, start_group
                131, 1,
            ] + inputCurrentLevel + [
                // Field 16, end_group
                132, 1,
            ]
        do {
            let msg1 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputGroup,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertTrue(msg1.unknownFields.data.isEmpty)
            XCTAssertEqual(
                Array(msg1.SwiftProtoTesting_optionalGroupExtension.unknownFields.data),
                inputCurrentLevel
            )

            let msg2 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputGroup,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
            XCTAssertTrue(msg2.SwiftProtoTesting_optionalGroupExtension.unknownFields.data.isEmpty)
        }

        // Unknown fields nested within a group extension field:
        //   [swift_proto_testing.optionalgroup_extension] {
        //     2: 1
        //     3: 0x0000000000000002
        //     4: "\003"
        //     5 {
        //       7: 4
        //     }
        //     6: 0x00000005
        //   }
        do {
            let msg1 = try SwiftProtoTesting_TestAllTypes(serializedBytes: inputGroup)
            XCTAssertTrue(msg1.unknownFields.data.isEmpty)
            XCTAssertEqual(Array(msg1.optionalGroup.unknownFields.data), inputCurrentLevel)

            let msg2 = try SwiftProtoTesting_TestAllTypes(
                serializedBytes: inputGroup,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
            XCTAssertTrue(msg2.optionalGroup.unknownFields.data.isEmpty)
        }

        // An unknown enum value. Closed enums uses a different code path and
        // end up in unknown fields, so ensure that is honoring the option.
        // Test data:
        //   optional_nested_enum: 13
        let inputUnknownEnum: [UInt8] = [
            // Field 21, varint
            168, 1, 13,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestAllTypes(serializedBytes: inputUnknownEnum)
            XCTAssertEqual(Array(msg1.unknownFields.data), inputUnknownEnum)

            let msg2 = try SwiftProtoTesting_TestAllTypes(
                serializedBytes: inputUnknownEnum,
                options: discardOptions
            )
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }

        // A map entry whose value is an unknown value of a closed enum. The whole
        // entry goes to unknown fields, so ensure that is honoring the option and
        // that valid entries alongside it are still decoded.
        // Test data:
        //   known_map_field { key: 1 value: PROTO2_MAP_ENUM_BAR }
        //   known_map_field { key: 2 value: 999 }
        let inputValidMapEntry: [UInt8] = [
            // Field 101, length delimited, key 1, value 1
            170, 6, 4, 8, 1, 16, 1,
        ]
        let inputUnknownEnumMapEntry: [UInt8] = [
            // Field 101, length delimited, key 2, value 999
            170, 6, 5, 8, 2, 16, 231, 7,
        ]
        let inputUnknownEnumMap = inputValidMapEntry + inputUnknownEnumMapEntry
        do {
            let msg1 = try SwiftProtoTesting_TestEnumMap(serializedBytes: inputUnknownEnumMap)
            XCTAssertEqual(msg1.knownMapField, [1: .bar])
            XCTAssertEqual(Array(msg1.unknownFields.data), inputUnknownEnumMapEntry)

            let msg2 = try SwiftProtoTesting_TestEnumMap(
                serializedBytes: inputUnknownEnumMap,
                options: discardOptions
            )
            XCTAssertEqual(msg2.knownMapField, [1: .bar])
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }
    }

    func testDiscardingUnknownClosedEnumExtensionValues() throws {
        // Closed enum extensions put unknown values into unknown fields themselves (they have
        // already been read off the wire), so ensure that path honors the option too.
        var discardOptions = BinaryDecodingOptions()
        discardOptions.discardUnknownFields = true

        // Singular:
        //   [swift_proto_testing.optional_nested_enum_extension]: 13
        let inputSingular: [UInt8] = [
            // Field 21, varint
            168, 1, 13,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputSingular,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertFalse(msg1.hasSwiftProtoTesting_optionalNestedEnumExtension)
            XCTAssertEqual(Array(msg1.unknownFields.data), inputSingular)

            let msg2 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputSingular,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertFalse(msg2.hasSwiftProtoTesting_optionalNestedEnumExtension)
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }

        // Repeated (unpacked), mixing known and unknown values:
        //   [swift_proto_testing.repeated_nested_enum_extension]: FOO
        //   [swift_proto_testing.repeated_nested_enum_extension]: 13
        //   [swift_proto_testing.repeated_nested_enum_extension]: BAR
        let inputRepeated: [UInt8] = [
            // Field 51, varint
            152, 3, 1,
            152, 3, 13,
            152, 3, 2,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputRepeated,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertEqual(msg1.SwiftProtoTesting_repeatedNestedEnumExtension, [.foo, .bar])
            XCTAssertEqual(Array(msg1.unknownFields.data), [152, 3, 13])

            let msg2 = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: inputRepeated,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertEqual(msg2.SwiftProtoTesting_repeatedNestedEnumExtension, [.foo, .bar])
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }

        // Repeated (packed), mixing known and unknown values:
        //   [swift_proto_testing.packed_enum_extension]: [FOREIGN_FOO, 13, FOREIGN_BAR, 14]
        let inputPacked: [UInt8] = [
            // Field 103, length delimited
            186, 6, 4, 4, 13, 5, 14,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestPackedExtensions(
                serializedBytes: inputPacked,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertEqual(msg1.SwiftProtoTesting_packedEnumExtension, [.foreignFoo, .foreignBar])
            XCTAssertEqual(Array(msg1.unknownFields.data), [186, 6, 2, 13, 14])

            let msg2 = try SwiftProtoTesting_TestPackedExtensions(
                serializedBytes: inputPacked,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertEqual(msg2.SwiftProtoTesting_packedEnumExtension, [.foreignFoo, .foreignBar])
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }

        // Repeated (packed), only unknown values:
        //   [swift_proto_testing.packed_enum_extension]: [13, 14]
        let inputPackedAllUnknown: [UInt8] = [
            // Field 103, length delimited
            186, 6, 2, 13, 14,
        ]
        do {
            let msg1 = try SwiftProtoTesting_TestPackedExtensions(
                serializedBytes: inputPackedAllUnknown,
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
            XCTAssertTrue(msg1.SwiftProtoTesting_packedEnumExtension.isEmpty)
            XCTAssertEqual(Array(msg1.unknownFields.data), inputPackedAllUnknown)

            let msg2 = try SwiftProtoTesting_TestPackedExtensions(
                serializedBytes: inputPackedAllUnknown,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                options: discardOptions
            )
            XCTAssertTrue(msg2.SwiftProtoTesting_packedEnumExtension.isEmpty)
            XCTAssertTrue(msg2.unknownFields.data.isEmpty)
        }
    }
}
