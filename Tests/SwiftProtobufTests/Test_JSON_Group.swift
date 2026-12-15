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
/// Google has not specified a JSON coding for groups. The C++ implementation
/// fails when decoding a JSON string that contains a group, so we verify that
/// we do the same for consistency.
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

    func testGroupFieldNameAccepted() {
        assertJSONDecodeSucceeds("{\"optionalgroup\":{\"a\":3}}") {
            $0.optionalGroup.a == 3
        }
        assertJSONDecodeSucceeds("{\"repeatedgroup\":[{\"a\":1}]}") {
            $0.repeatedGroup.count == 1 && $0.repeatedGroup[0].a == 1
        }
    }

    func testGroupTypeNameRejected() {
        // The message type name is only the field name in TextFormat; JSON
        // uses the lowercased field name.
        assertJSONDecodeFails("{\"OptionalGroup\":{\"a\":3}}")
        assertJSONDecodeFails("{\"RepeatedGroup\":[{\"a\":1}]}")
        // Escaped keys take a different lookup path.
        assertJSONDecodeFails("{\"Optional\\u0047roup\":{\"a\":3}}")

        var options = JSONDecodingOptions()
        options.ignoreUnknownFields = true
        assertJSONDecodeSucceeds("{\"OptionalGroup\":{\"a\":3}}", options: options) {
            !$0.hasOptionalGroup
        }
        assertJSONDecodeSucceeds("{\"RepeatedGroup\":[{\"a\":1}]}", options: options) {
            $0.repeatedGroup.isEmpty
        }
    }

    func testPreserveProtoFieldNames() throws {
        var options = JSONEncodingOptions()
        options.preserveProtoFieldNames = true
        let msg = MessageTestType.with {
            $0.optionalGroup.a = 3
            $0.repeatedGroup = [.with { $0.a = 1 }]
        }
        let json = try msg.jsonString(options: options)
        XCTAssertEqual(json, "{\"optionalgroup\":{\"a\":3},\"repeatedgroup\":[{\"a\":1}]}")
        XCTAssertEqual(try MessageTestType(jsonString: json), msg)
    }

    func testTextFormatStillUsesTypeName() throws {
        let msg = try MessageTestType(textFormatString: "OptionalGroup {a: 3}")
        XCTAssertEqual(msg.optionalGroup.a, 3)
        XCTAssertEqual(msg.textFormatString(), "OptionalGroup {\n  a: 3\n}\n")
    }
}
