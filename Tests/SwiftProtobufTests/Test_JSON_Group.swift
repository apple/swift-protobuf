// Tests/SwiftProtobufTests/Test_JSON_Group.swift - Exercise JSON coding for groups
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Groups are encoded in JSON like any other message field, using the field's
/// JSON name (or its proto name, which is the lowercased name of the group).
/// The name of the group's message type is only used by text format.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_JSON_Group: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllTypes

    func testOptionalGroup() {
        assertJSONEncode("{\"optionalgroup\":{\"a\":3}}") { (o: inout MessageTestType) in
            o.optionalGroup.a = 3
        }
    }

    func testRepeatedGroup() {
        assertJSONEncode("{\"repeatedgroup\":[{\"a\":1},{\"a\":2}]}") { (o: inout MessageTestType) in
            let one = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with {
                $0.a = 1
            }
            let two = SwiftProtoTesting_TestAllTypes.RepeatedGroup.with {
                $0.a = 2
            }
            o.repeatedGroup = [one, two]
        }
    }

    func testGroupTextNamesRejected() {
        for json in [
            #"{"OptionalGroup":{"a":3}}"#,
            #"{"RepeatedGroup":[{"a":3}]}"#,
            #"{"optionalGroup":{"a":3}}"#,
        ] {
            XCTAssertThrowsError(try MessageTestType(jsonString: json), json)
        }
    }

    func testGroupProtoNamesWithPreserveProtoFieldNames() throws {
        var options = JSONEncodingOptions()
        options.preserveProtoFieldNames = true
        let msg = MessageTestType.with {
            $0.optionalGroup.a = 3
            $0.repeatedGroup = [SwiftProtoTesting_TestAllTypes.RepeatedGroup.with { $0.a = 4 }]
        }
        let json = try msg.jsonString(options: options)
        XCTAssertEqual(json, #"{"optionalgroup":{"a":3},"repeatedgroup":[{"a":4}]}"#)
        XCTAssertEqual(try MessageTestType(jsonString: json), msg)
    }

    func testGroupDistinctNames() throws {
        typealias M = SwiftProtoTesting_GroupNamesMessage
        let msg = M.with {
            $0.myGroup.a = 1
            $0.optGroup.a = 2
            $0.emptyJsonGroup.a = 3
        }
        let json = try msg.jsonString()
        XCTAssertEqual(json, #"{"myGroup":{"a":1},"customGroup":{"a":2},"":{"a":3}}"#)
        XCTAssertEqual(try M(jsonString: json), msg)

        var options = JSONEncodingOptions()
        options.preserveProtoFieldNames = true
        let protoNamesJSON = try msg.jsonString(options: options)
        XCTAssertEqual(protoNamesJSON, #"{"my_group":{"a":1},"optgroup":{"a":2},"emptyjsongroup":{"a":3}}"#)
        XCTAssertEqual(try M(jsonString: protoNamesJSON), msg)

        for json in [
            #"{"My_Group":{"a":1}}"#,
            #"{"OptGroup":{"a":1}}"#,
            #"{"optGroup":{"a":1}}"#,
            #"{"EmptyJsonGroup":{"a":1}}"#,
        ] {
            XCTAssertThrowsError(try M(jsonString: json), json)
        }
    }

    func testGroupJSONNameCollisions() throws {
        // A json_name that matches another field's name resolves to the json_name owner, even when
        // the other field is a group.
        typealias M = SwiftProtoTesting_GroupJSONNameCollisions
        XCTAssertEqual(try M(jsonString: #"{"OptionalGroup":7}"#), M.with { $0.other = 7 })
        XCTAssertEqual(try M(jsonString: #"{"optionalgroup":{"a":1}}"#), M.with { $0.optionalGroup.a = 1 })
        XCTAssertEqual(try M(jsonString: #"{"my_group":7}"#), M.with { $0.other2 = 7 })
        XCTAssertEqual(try M(jsonString: #"{"myGroup":{"a":1}}"#), M.with { $0.myGroup.a = 1 })

        let msg = M.with {
            $0.optionalGroup.a = 1
            $0.myGroup.a = 2
            $0.other = 3
            $0.other2 = 4
        }
        let json = try msg.jsonString()
        XCTAssertEqual(json, #"{"optionalgroup":{"a":1},"myGroup":{"a":2},"OptionalGroup":3,"my_group":4}"#)
        XCTAssertEqual(try M(jsonString: json), msg)
    }

    func testDelimitedNames() throws {
        typealias M = SwiftProtoTesting_Delimited_DelimitedNamesMessage
        let msg = M.with {
            $0.groupLike.a = 1
            $0.delimitedField.a = 2
            $0.notgrouplike.a = 3
            $0.delimitedGroup.a = 4
            $0.customJson.a = 5
        }
        let json = try msg.jsonString()
        XCTAssertEqual(
            json,
            #"{"grouplike":{"a":1},"delimitedField":{"a":2},"notgrouplike":{"a":3},"delimitedGroup":{"a":4},"#
                + #""renamed":{"a":5}}"#
        )
        XCTAssertEqual(try M(jsonString: json), msg)

        var options = JSONEncodingOptions()
        options.preserveProtoFieldNames = true
        let protoNamesJSON = try msg.jsonString(options: options)
        XCTAssertEqual(
            protoNamesJSON,
            #"{"grouplike":{"a":1},"delimited_field":{"a":2},"notgrouplike":{"a":3},"delimited_group":{"a":4},"#
                + #""customjson":{"a":5}}"#
        )
        XCTAssertEqual(try M(jsonString: protoNamesJSON), msg)

        for json in [
            #"{"GroupLike":{"a":1}}"#,
            #"{"GroupLikeType":{"a":2}}"#,
            #"{"Delimited_Group":{"a":4}}"#,
            #"{"CustomJson":{"a":5}}"#,
        ] {
            XCTAssertThrowsError(try M(jsonString: json), json)
        }
    }
}
