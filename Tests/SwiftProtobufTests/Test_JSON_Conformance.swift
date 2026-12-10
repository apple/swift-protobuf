// Tests/SwiftProtobufTests/Test_JSON_Conformance.swift - Various JSON tests
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// A very few of the conformance tests have been transcribed here to
/// ease debugging of these cases.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_JSON_Conformance: XCTestCase {
    func assertEmptyDecode(_ json: String, file: XCTestFileArgType = #filePath, line: UInt = #line) {
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json)
            XCTAssertEqual(
                decoded,
                SwiftProtoTesting_Test3_TestAllTypesProto3(),
                "Decoded object should be equal to empty object: \(decoded)",
                file: file,
                line: line
            )
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{}", file: file, line: line)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(protobuf, [], file: file, line: line)
        } catch let e {
            XCTFail("Decode failed with error \(e)", file: file, line: line)
        }
    }

    func testNullSupport_regularTypes() throws {
        // All types should permit explicit 'null'
        // 'null' for (almost) any field behaves as though the field had been omitted
        // (But see 'Value' below)
        assertEmptyDecode("{\"optionalInt32\": null}")
        assertEmptyDecode("{\"optionalInt64\": null}")
        assertEmptyDecode("{\"optionalUint32\": null}")
        assertEmptyDecode("{\"optionalUint64\": null}")
        assertEmptyDecode("{\"optionalBool\": null}")
        assertEmptyDecode("{\"optionalString\": null}")
        assertEmptyDecode("{\"optionalBytes\": null}")
        assertEmptyDecode("{\"optionalNestedEnum\": null}")
        assertEmptyDecode("{\"optionalNestedMessage\": null}")
        assertEmptyDecode("{\"repeatedInt32\": null}")
        assertEmptyDecode("{\"repeatedInt64\": null}")
        assertEmptyDecode("{\"repeatedUint32\": null}")
        assertEmptyDecode("{\"repeatedUint64\": null}")
        assertEmptyDecode("{\"repeatedBool\": null}")
        assertEmptyDecode("{\"repeatedString\": null}")
        assertEmptyDecode("{\"repeatedBytes\": null}")
        assertEmptyDecode("{\"repeatedNestedEnum\": null}")
        assertEmptyDecode("{\"repeatedNestedMessage\": null}")
        assertEmptyDecode("{\"mapInt32Int32\": null}")
        assertEmptyDecode("{\"mapBoolBool\": null}")
        assertEmptyDecode("{\"mapStringNestedMessage\": null}")
    }

    func testNullSupport_wellKnownTypes() throws {
        // Including well-known types
        // (But see 'Value' below)
        assertEmptyDecode("{\"optionalFieldMask\": null}")
        assertEmptyDecode("{\"optionalTimestamp\": null}")
        assertEmptyDecode("{\"optionalDuration\": null}")
        assertEmptyDecode("{\"optionalBoolWrapper\": null}")
        assertEmptyDecode("{\"optionalInt32Wrapper\": null}")
        assertEmptyDecode("{\"optionalUint32Wrapper\": null}")
        assertEmptyDecode("{\"optionalInt64Wrapper\": null}")
        assertEmptyDecode("{\"optionalUint64Wrapper\": null}")
        assertEmptyDecode("{\"optionalFloatWrapper\": null}")
        assertEmptyDecode("{\"optionalDoubleWrapper\": null}")
        assertEmptyDecode("{\"optionalStringWrapper\": null}")
        assertEmptyDecode("{\"optionalBytesWrapper\": null}")
        assertEmptyDecode("{\"repeatedBoolWrapper\": null}")
        assertEmptyDecode("{\"repeatedInt32Wrapper\": null}")
        assertEmptyDecode("{\"repeatedUint32Wrapper\": null}")
        assertEmptyDecode("{\"repeatedInt64Wrapper\": null}")
        assertEmptyDecode("{\"repeatedUint64Wrapper\": null}")
        assertEmptyDecode("{\"repeatedFloatWrapper\": null}")
        assertEmptyDecode("{\"repeatedDoubleWrapper\": null}")
        assertEmptyDecode("{\"repeatedStringWrapper\": null}")
        assertEmptyDecode("{\"repeatedBytesWrapper\": null}")
    }

    func testNullSupport_Value() throws {
        // BUT: Value fields treat null as a regular value
        let valueNull = "{\"optionalValue\": null}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: valueNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }

        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{\"optionalValue\":null}")
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }

        do {
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(protobuf, [146, 19, 2, 8, 0])
        } catch let e {
            XCTFail("Protobuf encode failed with error: \(e)")
        }
    }

    func testNullSupport_optionalNullValue() throws {
        // BUT: NullValue fields treat null as a regular value
        let valueNull = "{\"optionalNullValue\": null}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: valueNull)
            // Since NullValue is a single-value enum, the decoded
            // value is already the default...
            XCTAssertEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }

        // Recoding doesn't encode the default value...
        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{}")
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }

        do {
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(protobuf, [])
        } catch let e {
            XCTFail("Protobuf encode failed with error: \(e)")
        }
    }

    func testNullSupport_oneofNullValue() throws {
        // In a oneof, parsing a null value changes the oneof,
        // so there are observable effects...
        let valueNull = "{\"oneofNullValue\": null}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: valueNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
            XCTAssertNotNil(decoded.oneofNullValue)
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }

        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{\"oneofNullValue\":null}")
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }

        do {
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(protobuf, [192, 7, 0])
        } catch let e {
            XCTFail("Protobuf encode failed with error: \(e)")
        }
    }

    func testNullSupport_oneofNullValue_alternate() throws {
        // As above, except verify that we decode the enum
        // value name like any other enum.
        let valueNull = "{\"oneofNullValue\": \"NULL_VALUE\"}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: valueNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
            XCTAssertNotNil(decoded.oneofNullValue)
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }
    }

    func testNullSupport_oneofNullValue_numeric() throws {
        // As above, except verify that we decode the enum
        // numeric value like any other enum.
        let valueNull = "{\"oneofNullValue\": 0}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: valueNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
            XCTAssertNotNil(decoded.oneofNullValue)
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }
    }

    func testNullSupport_oneofNullConflicts() {
        // `null` is a real value for `NullValue` and `Value` fields, so it conflicts with any other
        // member of the same oneof.
        typealias M = SwiftProtoTesting_SwiftJSONOneofNullTest
        for json in [
            "{\"oneofInt32\": 1, \"oneofNullValue\": null}",
            "{\"oneofNullValue\": null, \"oneofInt32\": 1}",
            "{\"oneofInt32\": 1, \"oneofValue\": null}",
            "{\"oneofValue\": null, \"oneofInt32\": 1}",
            "{\"oneofNullValue\": null, \"oneofValue\": null}",
            "{\"oneofValue\": null, \"oneofNullValue\": null}",
        ] {
            XCTAssertThrowsError(try M(jsonString: json), json) { error in
                XCTAssertEqual((error as? SwiftProtobufError)?.code, .jsonDecodingError, "\(json): \(error)")
            }
        }
    }

    func testNullSupport_oneofNullWithOtherNullMember() throws {
        // A `null` for an ordinary member just means that member is absent, so it doesn't conflict
        // with a `NullValue` or `Value` member set to `null`.
        typealias M = SwiftProtoTesting_SwiftJSONOneofNullTest
        for json in [
            "{\"oneofNullValue\": null, \"oneofInt32\": null}",
            "{\"oneofInt32\": null, \"oneofNullValue\": null}",
        ] {
            let decoded = try M(jsonString: json)
            XCTAssertEqual(decoded.o, .oneofNullValue(.nullValue), json)
        }
        for json in [
            "{\"oneofValue\": null, \"oneofInt32\": null}",
            "{\"oneofInt32\": null, \"oneofValue\": null}",
        ] {
            let decoded = try M(jsonString: json)
            XCTAssertEqual(decoded.o, .oneofValue(nil), json)
        }
    }

    func testNullSupport_repeatedNullValue() throws {
        let valueNull = "{\"repeatedNullValue\": [0, \"NULL_VALUE\", null]}"
        let decoded: SwiftProtoTesting_SwiftJSONTest
        do {
            decoded = try SwiftProtoTesting_SwiftJSONTest(jsonString: valueNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_SwiftJSONTest())
            XCTAssertEqual(3, decoded.repeatedNullValue.count)
        } catch let e {
            XCTFail("Decode failed with error \(e): \(valueNull)")
            return
        }

        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{\"repeatedNullValue\":[null,null,null]}")
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }
    }

    func testNullSupport_Repeated() throws {
        // Nulls within repeated lists are errors
        let json1 = "{\"repeatedBoolWrapper\":[true, null, false]}"
        XCTAssertThrowsError(try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json1))
        let json2 = "{\"repeatedNestedMessage\":[{}, null]}"
        XCTAssertThrowsError(try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json2))
        // Make sure the above is failing for the right reason:
        let json3 = "{\"repeatedNestedMessage\":[{}]}"
        let _ = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json3)
        let json4 = "{\"repeatedNestedMessage\":[null]}"
        XCTAssertThrowsError(try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json4))
    }

    func testNullSupport_RepeatedValue() throws {
        // BUT: null is valid within repeated Value fields
        let repeatedValueWithNull = "{\"repeatedValue\": [1, null]}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: repeatedValueWithNull)
            XCTAssertNotEqual(decoded, SwiftProtoTesting_Test3_TestAllTypesProto3())
            XCTAssertEqual(
                decoded.repeatedValue,
                [Google_Protobuf_Value(numberValue: 1), nil as Google_Protobuf_Value]
            )
        } catch {
            XCTFail("Decode failed with error \(error): \(repeatedValueWithNull)")
            return
        }
        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, "{\"repeatedValue\":[1.0,null]}")
        } catch {
            XCTFail("Re-encode failed with error: \(repeatedValueWithNull)")
        }
        do {
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(protobuf, [226, 19, 9, 17, 0, 0, 0, 0, 0, 0, 240, 63, 226, 19, 2, 8, 0])
        } catch {
            XCTFail("Protobuf encoding failed with error: \(repeatedValueWithNull)")
        }
    }

    func testNullConformance() {
        let start =
            "{\n        \"optionalBoolWrapper\": null,\n        \"optionalInt32Wrapper\": null,\n        \"optionalUint32Wrapper\": null,\n        \"optionalInt64Wrapper\": null,\n        \"optionalUint64Wrapper\": null,\n        \"optionalFloatWrapper\": null,\n        \"optionalDoubleWrapper\": null,\n        \"optionalStringWrapper\": null,\n        \"optionalBytesWrapper\": null,\n        \"repeatedBoolWrapper\": null,\n        \"repeatedInt32Wrapper\": null,\n        \"repeatedUint32Wrapper\": null,\n        \"repeatedInt64Wrapper\": null,\n        \"repeatedUint64Wrapper\": null,\n        \"repeatedFloatWrapper\": null,\n        \"repeatedDoubleWrapper\": null,\n        \"repeatedStringWrapper\": null,\n        \"repeatedBytesWrapper\": null\n      }"
        do {
            let t = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            XCTAssertEqual(try t.jsonString(), "{}")
        } catch {
            XCTFail()
        }
    }

    func testValueList() {
        let start = "{\"optionalValue\":[0.0,\"hello\"]}"
        let t: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            t = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
        } catch {
            XCTFail("Failed to decode: \(start)")
            return
        }
        XCTAssertEqual(try t.jsonString(), start)
    }

    func testValue_DoubleNonFinite() {
        XCTAssertThrowsError(try Google_Protobuf_Value(numberValue: .nan).jsonString()) {
            XCTAssertEqual(
                $0 as? JSONEncodingError,
                JSONEncodingError.valueNumberNotFinite,
                "Wrong error? - \($0)"
            )
        }

        XCTAssertThrowsError(try Google_Protobuf_Value(numberValue: .infinity).jsonString()) {
            XCTAssertEqual(
                $0 as? JSONEncodingError,
                JSONEncodingError.valueNumberNotFinite,
                "Wrong error? - \($0)"
            )
        }

        XCTAssertThrowsError(try Google_Protobuf_Value(numberValue: -.infinity).jsonString()) {
            XCTAssertEqual(
                $0 as? JSONEncodingError,
                JSONEncodingError.valueNumberNotFinite,
                "Wrong error? - \($0)"
            )
        }
    }

    func testNestedAny() {
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_Test3_TestAllTypesProto3.self)
        let start =
            ("{\n"
                + "        \"optionalAny\": {\n"
                + "          \"@type\": \"type.googleapis.com/google.protobuf.Any\",\n"
                + "          \"value\": {\n"
                + "            \"@type\": \"type.googleapis.com/swift_proto_testing.test3.TestAllTypesProto3\",\n"
                + "            \"optionalInt32\": 12345\n"
                + "          }\n"
                + "        }\n"
                + "      }")
        do {
            _ = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
        } catch {
            XCTFail("Failed to decode: \(start)")
            return
        }
    }

    func testHTMLEscape() {
        let m1 = SwiftProtoTesting_TestMessage.with {
            $0.stringValue = "</script>"
        }
        do {
            let encoded = try m1.jsonString()
            XCTAssertEqual(encoded, "{\"stringValue\":\"</script>\"}")
            // Reparse it to confirm parsing deals with the escapes and matching things up.
            do {
                let decoded = try SwiftProtoTesting_TestMessage(jsonString: encoded)
                XCTAssertEqual(decoded, m1)
            } catch let e {
                XCTFail("Failed to re-decode: \(e)")
            }
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }
        // The upstream version of this use "always_print_primitive_fields" to avoid setting any
        // fields.
        let m2 = SwiftProtoTesting_TestEvilJson.with {
            $0.regularValue = 1
            $0.script = 1
            $0.quotes = 1
            $0.scriptAndQuotes = 1
            $0.emptyString = 1
            $0.backslash = 1
            $0.lowCodepoint = 1
            $0.nonAscii = 1
        }
        do {
            let encoded = try m2.jsonString()
            XCTAssertEqual(
                encoded,
                ##"{"regular_name":1,"</script>":1,"unbalanced\"quotes":1,"\"<script>alert('hello!);</script>":1,"":1,"\\":1,"\u0001":1,"日本語":1}"##
            )
            // Reparse it to confirm parsing deals with the escapes and matching things up.
            do {
                let decoded = try SwiftProtoTesting_TestEvilJson(jsonString: encoded)
                XCTAssertEqual(decoded, m2)
            } catch let e {
                XCTFail("Failed to re-decode: \(e)")
            }
        } catch let e {
            XCTFail("JSON encode failed with error: \(e)")
        }
    }

    func testJSONNameMatchingAnotherFieldsProtoName() {
        typealias M = SwiftProtoTesting_TestJSONNameCollision

        // A json_name is allowed to be the proto name of another field in the
        // same message, and such a name resolves to the json_name owner
        // regardless of the two field numbers. That is what Go protojson,
        // Python, C# and upb do (protocolbuffers/protobuf#11987), and it is
        // what keeps the default JSON output round-tripping.
        func assertDecodes(
            _ json: String,
            _ expected: M,
            file: XCTestFileArgType = #filePath,
            line: UInt = #line
        ) {
            XCTAssertEqual(try M(jsonString: json), expected, json, file: file, line: line)
        }

        // "a" is field 2's json_name and field 1's proto name.
        assertDecodes(#"{"a":1}"#, M.with { $0.b = 1 })
        assertDecodes(#"{"first":1}"#, M.with { $0.a = 1 })
        assertDecodes(#"{"b":1}"#, M.with { $0.b = 1 })

        // "c_d" is field 4's json_name and field 3's proto name.
        assertDecodes(#"{"c_d":1}"#, M.with { $0.e = 1 })
        assertDecodes(#"{"second":1}"#, M.with { $0.cD = 1 })
        assertDecodes(#"{"e":1}"#, M.with { $0.e = 1 })

        // "g" is field 5's json_name and field 6's proto name, i.e. the two are
        // declared in the opposite order from the cases above.
        assertDecodes(#"{"g":1}"#, M.with { $0.f = 1 })
        assertDecodes(#"{"third":1}"#, M.with { $0.g = 1 })
        assertDecodes(#"{"f":1}"#, M.with { $0.f = 1 })

        // Field 7 has no json_name of its own, so "x_y" is only its proto name
        // while also being field 8's json_name; "xY" is field 7's default JSON
        // name and stays unambiguous.
        assertDecodes(#"{"x_y":1}"#, M.with { $0.z = 1 })
        assertDecodes(#"{"xY":1}"#, M.with { $0.xY = 1 })
        assertDecodes(#"{"z":1}"#, M.with { $0.z = 1 })
    }

    func testJSONNameMatchingAnotherFieldsProtoName_roundTrip() {
        typealias M = SwiftProtoTesting_TestJSONNameCollision

        func assertRoundTrips(
            _ original: M,
            _ expectedJSON: String,
            file: XCTestFileArgType = #filePath,
            line: UInt = #line
        ) {
            do {
                let json = try original.jsonString()
                XCTAssertEqual(json, expectedJSON, file: file, line: line)
                XCTAssertEqual(try M(jsonString: json), original, json, file: file, line: line)
            } catch let e {
                XCTFail("Round trip failed with error: \(e)", file: file, line: line)
            }
        }

        // Encoding writes json_names, so every colliding name that can be
        // emitted has to decode back into the field it came from.
        assertRoundTrips(M.with { $0.b = 1 }, #"{"a":1}"#)
        assertRoundTrips(M.with { $0.e = 1 }, #"{"c_d":1}"#)
        assertRoundTrips(M.with { $0.f = 1 }, #"{"g":1}"#)
        assertRoundTrips(M.with { $0.z = 1 }, #"{"x_y":1}"#)

        // Both sides of each collision populated at once, which is the case
        // that produced a duplicate-field failure when the proto name won.
        assertRoundTrips(
            M.with {
                $0.a = 1
                $0.b = 2
                $0.cD = 3
                $0.e = 4
                $0.f = 5
                $0.g = 6
                $0.xY = 7
                $0.z = 8
            },
            #"{"first":1,"a":2,"second":3,"c_d":4,"g":5,"third":6,"xY":7,"x_y":8}"#
        )
    }

    func testFieldNameDuplicate() {
        typealias M = SwiftProtoTesting_Test3_TestAllTypesProto3
        func assertDuplicate(_ json: String, file: XCTestFileArgType = #filePath, line: UInt = #line) {
            XCTAssertThrowsError(try M(jsonString: json), file: file, line: line) { error in
                XCTAssertEqual(
                    (error as? SwiftProtobufError)?.code,
                    .jsonDecodingError,
                    "\(json): \(error)",
                    file: file,
                    line: line
                )
            }
        }
        // Upstream conformance: Recommended.*.JsonInput.FieldNameDuplicate*
        assertDuplicate(#"{"optionalNestedMessage": {"a": 1}, "optionalNestedMessage": {}}"#)
        assertDuplicate(#"{"optional_nested_message": {"a": 1}, "optionalNestedMessage": {}}"#)
        assertDuplicate(#"{"optionalNestedMessage": {"a": 1}, "optional_nested_message": {}}"#)
        assertDuplicate(#"{"optionalInt32": 1, "optionalInt32": 2}"#)
        assertDuplicate(#"{"optionalString": "a", "optional_string": "b"}"#)
        assertDuplicate(#"{"repeatedInt32": [1], "repeatedInt32": [2]}"#)
        assertDuplicate(#"{"mapInt32Int32": {"1": 1}, "mapInt32Int32": {"2": 2}}"#)
        assertDuplicate(#"{"optionalValue": 1, "optionalValue": 2}"#)
        assertDuplicate(#"{"optionalValue": null, "optionalValue": 1}"#)
        assertDuplicate(#"{"optionalNullValue": null, "optionalNullValue": null}"#)
        assertDuplicate(#"{"optionalNestedMessage": {"a": 1, "a": 2}}"#)

        // 'null' counts as an occurrence, before or after a value.
        assertDuplicate(#"{"optionalInt32": null, "optionalInt32": 5}"#)
        assertDuplicate(#"{"optionalInt32": 5, "optionalInt32": null}"#)
        assertDuplicate(#"{"optionalInt32": null, "optionalInt32": null}"#)
        assertDuplicate(#"{"optionalNestedMessage": null, "optionalNestedMessage": {"a": 1}}"#)
        assertDuplicate(#"{"optionalNestedMessage": {"a": 1}, "optionalNestedMessage": null}"#)
        assertDuplicate(#"{"repeatedInt32": null, "repeatedInt32": [1]}"#)
        assertDuplicate(#"{"repeatedInt32": [1], "repeatedInt32": null}"#)
        assertDuplicate(#"{"mapInt32Int32": null, "mapInt32Int32": {"1": 1}}"#)
        assertDuplicate(#"{"mapInt32Int32": {"1": 1}, "mapInt32Int32": null}"#)
        assertDuplicate(#"{"optionalValue": 1, "optionalValue": null}"#)

        // Tracking is per JSON object.
        do {
            let decoded = try M(
                jsonString: #"{"optionalNestedMessage": {"a": 1, "corecursive": {"optionalNestedMessage": {"a": 2}}}}"#
            )
            XCTAssertEqual(decoded.optionalNestedMessage.a, 1)
            XCTAssertEqual(decoded.optionalNestedMessage.corecursive.optionalNestedMessage.a, 2)
        } catch let e {
            XCTFail("Decode failed with error \(e)")
        }
    }
}
