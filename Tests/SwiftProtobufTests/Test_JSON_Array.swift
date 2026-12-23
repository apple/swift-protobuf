// Tests/SwiftProtobufTests/Test_JSON_Array.swift - Exercise JSON flat array coding
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// JSON is a major new feature for Proto3.  This test suite exercises
/// the JSON coding for all primitive types, including boundary and error
/// cases.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_JSON_Array: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_Proto3_TestAllTypes

    private func configureTwoObjects(_ o: inout [MessageTestType]) {
        var o1 = MessageTestType()
        o1.optionalInt32 = 1
        o1.optionalInt64 = 2
        o1.optionalUint32 = 3
        o1.optionalUint64 = 4
        o1.optionalSint32 = 5
        o1.optionalSint64 = 6
        o1.optionalFixed32 = 7
        o1.optionalFixed64 = 8
        o1.optionalSfixed32 = 9
        o1.optionalSfixed64 = 10
        o1.optionalFloat = 11
        o1.optionalDouble = 12
        o1.optionalBool = true
        o1.optionalString = "abc"
        o1.optionalBytes = Data([65, 66])
        var nested = MessageTestType.NestedMessage()
        nested.bb = 7
        o1.optionalNestedMessage = nested
        var foreign = SwiftProtoTesting_Proto3_ForeignMessage()
        foreign.c = 88
        o1.optionalForeignMessage = foreign
        var importMessage = SwiftProtoTesting_Import_ImportMessage()
        importMessage.d = -9
        o1.optionalImportMessage = importMessage
        o1.optionalNestedEnum = .baz
        o1.optionalForeignEnum = .foreignBaz
        //        o1.optionalImportEnum = .importBaz
        var publicImportMessage = SwiftProtoTesting_Import_PublicImportMessage()
        publicImportMessage.e = -999999
        o1.optionalPublicImportMessage = publicImportMessage
        o1.repeatedInt32 = [1, 2]
        o1.repeatedInt64 = [3, 4]
        o1.repeatedUint32 = [5, 6]
        o1.repeatedUint64 = [7, 8]
        o1.repeatedSint32 = [9, 10]
        o1.repeatedSint64 = [11, 12]
        o1.repeatedFixed32 = [13, 14]
        o1.repeatedFixed64 = [15, 16]
        o1.repeatedSfixed32 = [17, 18]
        o1.repeatedSfixed64 = [19, 20]
        o1.repeatedFloat = [21, 22]
        o1.repeatedDouble = [23, 24]
        o1.repeatedBool = [true, false]
        o1.repeatedString = ["abc", "def"]
        o1.repeatedBytes = [Data(), Data([65, 66])]
        var nested2 = nested
        nested2.bb = -7
        o1.repeatedNestedMessage = [nested, nested2]
        var foreign2 = foreign
        foreign2.c = -88
        o1.repeatedForeignMessage = [foreign, foreign2]
        var importMessage2 = importMessage
        importMessage2.d = 999999
        o1.repeatedNestedEnum = [.bar, .baz]
        o1.repeatedForeignEnum = [.foreignBar, .foreignBaz]
        var publicImportMessage2 = publicImportMessage
        publicImportMessage2.e = 999999
        o1.oneofUint32 = 99
        o.append(o1)

        let o2 = MessageTestType()
        o.append(o2)
    }

    func testTwoObjectsWithMultipleFields() {
        let expected: String =
            ("[{"
                + "\"optionalInt32\":1,"
                + "\"optionalInt64\":\"2\","
                + "\"optionalUint32\":3,"
                + "\"optionalUint64\":\"4\","
                + "\"optionalSint32\":5,"
                + "\"optionalSint64\":\"6\","
                + "\"optionalFixed32\":7,"
                + "\"optionalFixed64\":\"8\","
                + "\"optionalSfixed32\":9,"
                + "\"optionalSfixed64\":\"10\","
                + "\"optionalFloat\":11.0,"
                + "\"optionalDouble\":12.0,"
                + "\"optionalBool\":true,"
                + "\"optionalString\":\"abc\","
                + "\"optionalBytes\":\"QUI=\","
                + "\"optionalNestedMessage\":{\"bb\":7},"
                + "\"optionalForeignMessage\":{\"c\":88},"
                + "\"optionalImportMessage\":{\"d\":-9},"
                + "\"optionalNestedEnum\":\"BAZ\","
                + "\"optionalForeignEnum\":\"FOREIGN_BAZ\","
                //            + "\"optionalImportEnum\":\"IMPORT_BAZ\","
                + "\"optionalPublicImportMessage\":{\"e\":-999999},"
                + "\"repeatedInt32\":[1,2],"
                + "\"repeatedInt64\":[\"3\",\"4\"],"
                + "\"repeatedUint32\":[5,6],"
                + "\"repeatedUint64\":[\"7\",\"8\"],"
                + "\"repeatedSint32\":[9,10],"
                + "\"repeatedSint64\":[\"11\",\"12\"],"
                + "\"repeatedFixed32\":[13,14],"
                + "\"repeatedFixed64\":[\"15\",\"16\"],"
                + "\"repeatedSfixed32\":[17,18],"
                + "\"repeatedSfixed64\":[\"19\",\"20\"],"
                + "\"repeatedFloat\":[21.0,22.0],"
                + "\"repeatedDouble\":[23.0,24.0],"
                + "\"repeatedBool\":[true,false],"
                + "\"repeatedString\":[\"abc\",\"def\"],"
                + "\"repeatedBytes\":[\"\",\"QUI=\"],"
                + "\"repeatedNestedMessage\":[{\"bb\":7},{\"bb\":-7}],"
                + "\"repeatedForeignMessage\":[{\"c\":88},{\"c\":-88}],"
                + "\"repeatedNestedEnum\":[\"BAR\",\"BAZ\"],"
                + "\"repeatedForeignEnum\":[\"FOREIGN_BAR\",\"FOREIGN_BAZ\"],"
                + "\"oneofUint32\":99"
                + "},{}]")
        assertJSONArrayEncode(expected, configure: configureTwoObjects)
    }

    func testRepeatedNestedMessage() {
        assertJSONArrayEncode(
            "[{\"repeatedNestedMessage\":[{\"bb\":1}]},{\"repeatedNestedMessage\":[{\"bb\":1},{\"bb\":2}]}]"
        ) { (o: inout [MessageTestType]) in
            var o1 = MessageTestType()
            var sub1 = SwiftProtoTesting_Proto3_TestAllTypes.NestedMessage()
            sub1.bb = 1
            o1.repeatedNestedMessage = [sub1]
            o.append(o1)

            var o2 = MessageTestType()
            var sub2 = SwiftProtoTesting_Proto3_TestAllTypes.NestedMessage()
            sub2.bb = 1
            var sub3 = SwiftProtoTesting_Proto3_TestAllTypes.NestedMessage()
            sub3.bb = 2
            o2.repeatedNestedMessage = [sub2, sub3]
            o.append(o2)
        }

        assertJSONArrayDecodeSucceeds("[{\"repeatedNestedMessage\": []}]") {
            $0[0].repeatedNestedMessage == []
        }

        assertJSONArrayDecodeFails("{\"repeatedNestedMessage\": []}")
    }

    func testWellKnownTypeArrayRoundTrip() throws {
        let durations = [Google_Protobuf_Duration(seconds: 1), Google_Protobuf_Duration(seconds: 2)]
        let durationJSON = try Google_Protobuf_Duration.jsonString(from: durations)
        XCTAssertEqual(durationJSON, "[\"1s\",\"2s\"]")
        XCTAssertEqual(try Google_Protobuf_Duration.array(fromJSONString: durationJSON), durations)

        let wrappers = [Google_Protobuf_Int32Value(5), Google_Protobuf_Int32Value(6)]
        let wrapperJSON = try Google_Protobuf_Int32Value.jsonString(from: wrappers)
        XCTAssertEqual(wrapperJSON, "[5,6]")
        XCTAssertEqual(try Google_Protobuf_Int32Value.array(fromJSONString: wrapperJSON), wrappers)

        let values = [Google_Protobuf_Value(stringValue: "foo"), Google_Protobuf_Value(numberValue: 1)]
        let valueJSON = try Google_Protobuf_Value.jsonString(from: values)
        XCTAssertEqual(valueJSON, "[\"foo\",1.0]")
        XCTAssertEqual(try Google_Protobuf_Value.array(fromJSONString: valueJSON), values)

        let anys = [try Google_Protobuf_Any(packing: Google_Protobuf_Int32Value(1))]
        let anyJSON = try Google_Protobuf_Any.jsonString(from: anys)
        XCTAssertEqual(
            anyJSON,
            "[{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":1}]"
        )
        let decodedAnys = try Google_Protobuf_Any.array(fromJSONString: anyJSON)
        XCTAssertEqual(decodedAnys.count, 1)
        XCTAssertEqual(decodedAnys[0].typeURL, anys[0].typeURL)
        XCTAssertEqual(try Google_Protobuf_Int32Value(unpackingAny: decodedAnys[0]), Google_Protobuf_Int32Value(1))
        XCTAssertEqual(try Google_Protobuf_Any.jsonString(from: decodedAnys), anyJSON)

        XCTAssertEqual(try Google_Protobuf_Duration.jsonString(from: [Google_Protobuf_Duration]()), "[]")
    }

    func testWellKnownTypeArrayOptionsAndValidation() throws {
        var options = JSONEncodingOptions()
        options.alwaysPrintInt64sAsNumbers = true
        let wrappers = [Google_Protobuf_Int64Value(5)]
        XCTAssertEqual(
            try Google_Protobuf_Int64Value.jsonString(from: wrappers, options: options),
            "[5]"
        )

        let invalid = [Google_Protobuf_Duration(seconds: 315_576_000_001)]
        XCTAssertThrowsError(try Google_Protobuf_Duration.jsonString(from: invalid))
    }

    func testJSONString_emptyAndUTF8() throws {
        XCTAssertThrowsError(try MessageTestType.array(fromJSONString: "")) { error in
            let pbError = error as? SwiftProtobufError
            XCTAssertEqual(pbError?.code, .jsonDecodingError)
            XCTAssertEqual(pbError?.message, "1:1: JSON string must be nonempty")
        }

        XCTAssertEqual(try MessageTestType.array(fromJSONUTF8Bytes: [UInt8]()), [])

        let utf8Value = "hello 世界 🌍 café 𝄞"
        let json = "[{\"optionalString\":\"\(utf8Value)\"},{\"optionalInt32\":42}]"
        let decoded = try MessageTestType.array(fromJSONString: json)
        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].optionalString, utf8Value)
        XCTAssertEqual(decoded[1].optionalInt32, 42)

        #if canImport(ObjectiveC)
        let utf16 = Array(json.utf16)
        let bridged = NSString(characters: utf16, length: utf16.count) as String
        XCTAssertNil(bridged.utf8.withContiguousStorageIfAvailable { _ in true })
        let decodedBridged = try MessageTestType.array(fromJSONString: bridged)
        XCTAssertEqual(decodedBridged, decoded)
        #endif
    }
}
