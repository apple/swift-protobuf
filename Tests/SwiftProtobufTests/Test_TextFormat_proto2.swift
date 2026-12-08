// Tests/SwiftProtobufTests/Test_TextFormat_proto2.swift - Exercise proto3 text format coding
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

final class Test_TextFormat_proto2: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllTypes

    func testDecoding_duplicateMessagesAndGroups() {
        assertTextFormatDecodeFails("optional_nested_message {bb: 1} optional_nested_message {}")
        assertTextFormatDecodeFails("OptionalGroup {a: 1} optionalgroup {}")
        assertTextFormatDecodeFails("optional_nested_message {bb: 0 bb: 0}")
        assertTextFormatDecodeSucceeds("optional_int32: 1 optional_nested_message {bb: 2}") {
            $0.optionalInt32 == 1 && $0.optionalNestedMessage.bb == 2
        }
        assertTextFormatDecodeSucceeds("repeated_nested_message {bb: 1} repeated_nested_message {bb: 2}") {
            $0.repeatedNestedMessage.map { $0.bb } == [1, 2]
        }
    }

    func testDecoding_duplicateSingularFields() {
        let fields = [
            "optional_int32: 0", "optional_int64: 0", "optional_uint32: 0", "optional_uint64: 0",
            "optional_sint32: 0", "optional_sint64: 0", "optional_fixed32: 0", "optional_fixed64: 0",
            "optional_sfixed32: 0", "optional_sfixed64: 0", "optional_float: 0", "optional_double: 0",
            "optional_bool: false", "optional_string: \"\"", "optional_bytes: \"\"", "optional_nested_enum: 1",
        ]
        for field in fields {
            XCTAssertThrowsError(
                try MessageTestType(textFormatString: "\(field); optional_nested_message {}; \(field)")
            ) {
                guard let error = $0 as? SwiftProtobufError,
                    self.isSwiftProtobufErrorEqual(error, .TextFormatDecoding.duplicateSingularField())
                else {
                    return XCTFail("Unexpected error: \($0)")
                }
            }
        }
        assertTextFormatDecodeFails("optional_int32: 0, 1: 0")
        assertTextFormatDecodeSucceeds("repeated_int32: 0 repeated_int32: [0, 1]") {
            $0.repeatedInt32 == [0, 0, 1]
        }
    }

    func test_group() {
        assertTextFormatEncode("OptionalGroup {\n  a: 17\n}\n") { (o: inout MessageTestType) in
            o.optionalGroup = SwiftProtoTesting_TestAllTypes.OptionalGroup.with { $0.a = 17 }
        }
    }

    func test_group_altName() throws {
        let msg = try MessageTestType(textFormatString: "optionalgroup {a: 17}")
        XCTAssertEqual(msg.optionalGroup.a, 17)
        XCTAssertEqual(msg.textFormatString(), "OptionalGroup {\n  a: 17\n}\n")
    }

    func test_group_numbers() {
        assertTextFormatDecodeSucceeds("16 {\n  17: 17\n}\n") { (o: MessageTestType) in
            o.optionalGroup == SwiftProtoTesting_TestAllTypes.OptionalGroup.with { $0.a = 17 }
        }
    }

    func test_repeatedGroup() {
        assertTextFormatEncode("RepeatedGroup {\n  a: 17\n}\nRepeatedGroup {\n  a: 18\n}\n") {
            (o: inout MessageTestType) in
            let group17 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 17 }
            let group18 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 18 }
            o.repeatedGroup = [group17, group18]
        }
    }

    func test_repeatedGroup_altName() throws {
        let msg = try MessageTestType(textFormatString: "repeatedgroup {a: 17}\nrepeatedgroup {a: 18}")
        let group17 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 17 }
        let group18 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 18 }
        XCTAssertEqual(msg.repeatedGroup, [group17, group18])
        XCTAssertEqual(msg.textFormatString(), "RepeatedGroup {\n  a: 17\n}\nRepeatedGroup {\n  a: 18\n}\n")
    }

    func test_repeatedGroup_numbers() {
        assertTextFormatDecodeSucceeds("46 {\n  47: 17\n}\n46 {\n  47: 18\n}\n") { (o: MessageTestType) in
            let group17 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 17 }
            let group18 = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 18 }
            return o.repeatedGroup == [group17, group18]
        }
    }

    func test_group_mixedCaseNamesRejected() {
        // Only the proto name and the exact message type name are accepted for a group.
        assertTextFormatDecodeFails("OPTIONALgroup {a: 17}")
        assertTextFormatDecodeFails("oPtIoNaLgRoUp {a: 17}")
        assertTextFormatDecodeFails("OPTIONALGROUP {a: 17}")
        assertTextFormatDecodeFails("optionalGroup {a: 17}")
        assertTextFormatDecodeFails("REPEATEDGROUP {a: 17}")
        assertTextFormatDecodeFails("repeatedGroup {a: 17}")
    }

    func test_group_distinctNames() throws {
        typealias M = SwiftProtoTesting_GroupNamesMessage
        let msg = M.with {
            $0.myGroup.a = 1
            $0.optGroup.a = 2
            $0.emptyJsonGroup.a = 3
        }
        let text = msg.textFormatString()
        XCTAssertEqual(text, "My_Group {\n  a: 1\n}\nOptGroup {\n  a: 2\n}\nEmptyJsonGroup {\n  a: 3\n}\n")
        XCTAssertEqual(try M(textFormatString: text), msg)
        XCTAssertEqual(try M(textFormatString: "my_group {a: 1} optgroup {a: 2} emptyjsongroup {a: 3}"), msg)

        for text in [
            "MY_GROUP {a: 1}",
            "My_group {a: 1}",
            "myGroup {a: 1}",
            "OPTGROUP {a: 1}",
            "optGroup {a: 1}",
            "customGroup {a: 1}",
            "EMPTYJSONGROUP {a: 1}",
        ] {
            XCTAssertThrowsError(try M(textFormatString: text), text)
        }
    }

    func test_group_jsonNameCollisions() throws {
        // JSON names play no part in text format, even when they match a group's names.
        typealias M = SwiftProtoTesting_GroupJSONNameCollisions
        XCTAssertEqual(try M(textFormatString: "OptionalGroup {a: 1}"), M.with { $0.optionalGroup.a = 1 })
        XCTAssertEqual(try M(textFormatString: "optionalgroup {a: 1}"), M.with { $0.optionalGroup.a = 1 })
        XCTAssertEqual(try M(textFormatString: "My_Group {a: 1}"), M.with { $0.myGroup.a = 1 })
        XCTAssertEqual(try M(textFormatString: "my_group {a: 1}"), M.with { $0.myGroup.a = 1 })
        XCTAssertEqual(try M(textFormatString: "other: 7"), M.with { $0.other = 7 })
        XCTAssertEqual(try M(textFormatString: "other2: 7"), M.with { $0.other2 = 7 })

        let msg = M.with {
            $0.optionalGroup.a = 1
            $0.myGroup.a = 2
            $0.other = 3
            $0.other2 = 4
        }
        let text = msg.textFormatString()
        XCTAssertEqual(text, "OptionalGroup {\n  a: 1\n}\nMy_Group {\n  a: 2\n}\nother: 3\nother2: 4\n")
        XCTAssertEqual(try M(textFormatString: text), msg)
    }

    func test_group_reservedTextName() throws {
        // The message type name of the group is reserved, but the group still decodes with it.
        typealias M = SwiftProtoTesting_GroupReservedTextName
        let msg = M.with { $0.optionalGroup.a = 5 }
        XCTAssertEqual(msg.textFormatString(), "OptionalGroup {\n  a: 5\n}\n")
        XCTAssertEqual(try M(textFormatString: "OptionalGroup {a: 5}"), msg)
        XCTAssertEqual(try M(textFormatString: "optionalgroup {a: 5}"), msg)
        XCTAssertThrowsError(try M(textFormatString: "OPTIONALGROUP {a: 5}"))
    }

    func test_delimited_names() throws {
        typealias M = SwiftProtoTesting_Delimited_DelimitedNamesMessage
        let msg = M.with {
            $0.groupLike.a = 1
            $0.delimitedField.a = 2
            $0.notgrouplike.a = 3
            $0.delimitedGroup.a = 4
            $0.customJson.a = 5
        }
        let text = msg.textFormatString()
        XCTAssertEqual(
            text,
            "GroupLike {\n  a: 1\n}\ndelimited_field {\n  a: 2\n}\nnotgrouplike {\n  a: 3\n}\n"
                + "Delimited_Group {\n  a: 4\n}\nCustomJson {\n  a: 5\n}\n"
        )
        XCTAssertEqual(try M(textFormatString: text), msg)
        XCTAssertEqual(
            try M(
                textFormatString: "grouplike {a: 1} delimited_field {a: 2} notgrouplike {a: 3} "
                    + "delimited_group {a: 4} customjson {a: 5}"
            ),
            msg
        )

        // Only group-like fields accept the message type name, and only with its exact spelling.
        for text in [
            "groupLike {a: 1}",
            "GROUPLIKE {a: 1}",
            "DELIMITED_FIELD {a: 2}",
            "delimitedField {a: 2}",
            "GroupLikeType {a: 2}",
            "notGroupLike {a: 3}",
            "NotGroupLike {a: 3}",
            "DELIMITED_GROUP {a: 4}",
            "delimitedGroup {a: 4}",
            "renamed {a: 5}",
        ] {
            XCTAssertThrowsError(try M(textFormatString: text), text)
        }
    }
}
