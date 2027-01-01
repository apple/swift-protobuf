// Tests/SwiftProtobufTests/Test_Duration.swift - Exercise well-known Duration type
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Duration type includes custom JSON format, some hand-implemented convenience
/// methods, and arithmetic operators.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_Duration: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_Duration

    func testJSON_encode() throws {
        assertJSONEncode("\"100s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 0
        }
        assertJSONEncode("\"-5s\"") { (o: inout MessageTestType) in
            o.seconds = -5
            o.nanos = 0
        }
        assertJSONEncode("\"-0.500s\"") { (o: inout MessageTestType) in
            o.seconds = 0
            o.nanos = -500_000_000
        }
        // Always prints exactly 3, 6, or 9 digits
        assertJSONEncode("\"100.100s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 100_000_000
        }
        assertJSONEncode("\"100.001s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 1_000_000
        }
        assertJSONEncode("\"100.000100s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 100000
        }
        assertJSONEncode("\"100.000001s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 1000
        }
        assertJSONEncode("\"100.000000100s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 100
        }
        assertJSONEncode("\"100.000000001s\"") { (o: inout MessageTestType) in
            o.seconds = 100
            o.nanos = 1
        }

        // Negative durations
        assertJSONEncode("\"-100.100s\"") { (o: inout MessageTestType) in
            o.seconds = -100
            o.nanos = -100_000_000
        }
    }

    func testJSON_decode() throws {
        assertJSONDecodeSucceeds("\"1.000000000s\"") { (o: MessageTestType) in
            o.seconds == 1 && o.nanos == 0
        }

        assertJSONDecodeSucceeds("\"-5s\"") { (o: MessageTestType) in
            o.seconds == -5 && o.nanos == 0
        }
        assertJSONDecodeSucceeds("\"-0.5s\"") { (o: MessageTestType) in
            o.seconds == 0 && o.nanos == -500_000_000
        }

        assertJSONDecodeSucceeds("\"-315576000000.999999999s\"") { (o: MessageTestType) in
            o.seconds == -315_576_000_000 && o.nanos == -999_999_999
        }
        assertJSONDecodeFails("\"-315576000001s\"")
        assertJSONDecodeSucceeds("\"315576000000.999999999s\"") { (o: MessageTestType) in
            o.seconds == 315_576_000_000 && o.nanos == 999_999_999
        }
        assertJSONDecodeFails("\"315576000001s\"")

        assertJSONDecodeFails("\"999999999999999999999.999999999s\"")
        assertJSONDecodeFails("\"\"")
        assertJSONDecodeFails("100.100s")
        assertJSONDecodeFails("\"-100.-100s\"")
        assertJSONDecodeFails("\"100.001\"")
        assertJSONDecodeFails("\"100.001sXXX\"")
    }

    func testJSON_subsecondDigits() throws {
        // A fractional part is allowed to have between 1 and 9 digits.
        assertJSONDecodeSucceeds("\"1.1s\"") { (o: MessageTestType) in
            o.seconds == 1 && o.nanos == 100_000_000
        }
        assertJSONDecodeSucceeds("\"1.123456789s\"") { (o: MessageTestType) in
            o.seconds == 1 && o.nanos == 123_456_789
        }
        // A '.' must be followed by at least one digit.
        assertJSONDecodeFails("\"1.s\"")
        // More than nanosecond precision (>9 fractional digits) is invalid and
        // must not be silently truncated.
        assertJSONDecodeFails("\"1.1234567890s\"")
        assertJSONDecodeFails("\"1.123456789012345s\"")
    }

    func testSerializationFailure() throws {
        let maxOutOfRange = Google_Protobuf_Duration(seconds: -315_576_000_001)
        XCTAssertThrowsError(try maxOutOfRange.jsonString())
        let minInRange = Google_Protobuf_Duration(seconds: -315_576_000_000, nanos: -999_999_999)
        let _ = try minInRange.jsonString()  // Assert does not throw
        let maxInRange = Google_Protobuf_Duration(seconds: 315_576_000_000, nanos: 999_999_999)
        let _ = try maxInRange.jsonString()  // Assert does not throw
        let minOutOfRange = Google_Protobuf_Duration(seconds: 315_576_000_001)
        XCTAssertThrowsError(try minOutOfRange.jsonString())
        // Signs don't match (a conformance test).
        let posNeg = Google_Protobuf_Duration(seconds: 1, nanos: -1)
        XCTAssertThrowsError(try posNeg.jsonString())
        let negPos = Google_Protobuf_Duration(seconds: -1, nanos: 1)
        XCTAssertThrowsError(try negPos.jsonString())
        // Nanos only out of range (a conformance test).
        let nanosTooSmall = Google_Protobuf_Duration(seconds: 0, nanos: -1_000_000_000)
        XCTAssertThrowsError(try nanosTooSmall.jsonString())
        let nanosTooBig = Google_Protobuf_Duration(seconds: 0, nanos: 1_000_000_001)
        XCTAssertThrowsError(try nanosTooBig.jsonString())
    }

    // Make sure durations work correctly when stored in a field
    func testJSON_durationField() throws {
        do {
            let valid = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalDuration\": \"1.001s\"}")
            XCTAssertEqual(valid.optionalDuration, Google_Protobuf_Duration(seconds: 1, nanos: 1_000_000))
        } catch {
            XCTFail("Should have decoded correctly")
        }

        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                jsonString: "{\"optionalDuration\": \"-315576000001.000000000s\"}"
            )
        )

        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                jsonString: "{\"optionalDuration\": \"315576000001.000000000s\"}"
            )
        )
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalDuration\": \"1.001\"}")
        )
    }

    func testFieldMember() throws {
        // Verify behavior when a duration appears as a field on a larger object
        let json1 = "{\"optionalDuration\": \"-315576000000.999999999s\"}"
        let m1 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json1)
        XCTAssertEqual(m1.optionalDuration.seconds, -315_576_000_000)
        XCTAssertEqual(m1.optionalDuration.nanos, -999_999_999)

        let json2 = "{\"repeatedDuration\": [\"1.5s\", \"-1.5s\"]}"
        let expected2 = [
            Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000),
            Google_Protobuf_Duration(seconds: -1, nanos: -500_000_000),
        ]
        let actual2 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json2)
        XCTAssertEqual(actual2.repeatedDuration, expected2)
    }

    func testTranscode() throws {
        let jsonMax = "{\"optionalDuration\": \"315576000000.999999999s\"}"
        let parsedMax = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: jsonMax)
        XCTAssertEqual(parsedMax.optionalDuration.seconds, 315_576_000_000)
        XCTAssertEqual(parsedMax.optionalDuration.nanos, 999_999_999)
        XCTAssertEqual(
            try parsedMax.serializedBytes(),
            [234, 18, 13, 8, 128, 188, 174, 206, 151, 9, 16, 255, 147, 235, 220, 3]
        )
        let jsonMin = "{\"optionalDuration\": \"-315576000000.999999999s\"}"
        let parsedMin = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: jsonMin)
        XCTAssertEqual(parsedMin.optionalDuration.seconds, -315_576_000_000)
        XCTAssertEqual(parsedMin.optionalDuration.nanos, -999_999_999)
        XCTAssertEqual(
            try parsedMin.serializedBytes(),
            [
                234, 18, 22, 8, 128, 196, 209, 177, 232, 246, 255, 255, 255, 1, 16, 129, 236, 148, 163, 252, 255, 255,
                255, 255, 1,
            ]
        )
    }

    func testConformance() throws {
        let tooSmall = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: [
            234, 18, 11, 8, 255, 195, 209, 177, 232, 246, 255, 255, 255, 1,
        ])
        XCTAssertEqual(tooSmall.optionalDuration.seconds, -315_576_000_001)
        XCTAssertEqual(tooSmall.optionalDuration.nanos, 0)
        XCTAssertThrowsError(try tooSmall.jsonString())

        let tooBig = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: [
            234, 18, 7, 8, 129, 188, 174, 206, 151, 9,
        ])
        XCTAssertEqual(tooBig.optionalDuration.seconds, 315_576_000_001)
        XCTAssertEqual(tooBig.optionalDuration.nanos, 0)
        XCTAssertThrowsError(try tooBig.jsonString())
    }

    func testBasicArithmetic() throws {
        let an2_n2 = Google_Protobuf_Duration(seconds: -2, nanos: -2)
        let an1_n1 = Google_Protobuf_Duration(seconds: -1, nanos: -1)
        let a0 = Google_Protobuf_Duration()
        let a1_1 = Google_Protobuf_Duration(seconds: 1, nanos: 1)
        let a2_2 = Google_Protobuf_Duration(seconds: 2, nanos: 2)
        let a3_3 = Google_Protobuf_Duration(seconds: 3, nanos: 3)
        let a4_4 = Google_Protobuf_Duration(seconds: 4, nanos: 4)
        XCTAssertEqual(a1_1, a0 + a1_1)
        XCTAssertEqual(a1_1, a1_1 + a0)
        XCTAssertEqual(a2_2, a1_1 + a1_1)
        XCTAssertEqual(a3_3, a1_1 + a2_2)
        XCTAssertEqual(a1_1, a4_4 - a3_3)
        XCTAssertEqual(an1_n1, a3_3 - a4_4)
        XCTAssertEqual(an1_n1, a3_3 + -a4_4)
        XCTAssertEqual(an1_n1, -a1_1)
        XCTAssertEqual(a2_2, -an2_n2)
        XCTAssertEqual(a2_2, -an2_n2)
    }

    func testArithmeticNormalizes() throws {
        // Addition normalizes the result
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000)
                + Google_Protobuf_Duration(seconds: 1, nanos: 500_000_001),
            Google_Protobuf_Duration(seconds: 3, nanos: 1)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: -1, nanos: -500_000_000)
                + Google_Protobuf_Duration(seconds: -1, nanos: -500_000_001),
            Google_Protobuf_Duration(seconds: -3, nanos: -1)
        )
        // Subtraction normalizes the result
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: -700_000_000)
                - Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000),
            Google_Protobuf_Duration(seconds: -2, nanos: -200_000_000)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 5, nanos: 0) - Google_Protobuf_Duration(seconds: 2, nanos: 1),
            Google_Protobuf_Duration(seconds: 2, nanos: 999_999_999)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: 0) - Google_Protobuf_Duration(seconds: 2, nanos: 1),
            Google_Protobuf_Duration(seconds: -2, nanos: -1)
        )
        // Unary minus normalizes the result (because it should match doing `Duration(0,0) - operand`.
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 0, nanos: 2_000_000_001),
            Google_Protobuf_Duration(seconds: -2, nanos: -1)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 0, nanos: -2_000_000_001),
            Google_Protobuf_Duration(seconds: 2, nanos: 1)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 1, nanos: -2_000_000_001),
            Google_Protobuf_Duration(seconds: 1, nanos: 1)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: -1, nanos: 2_000_000_001),
            Google_Protobuf_Duration(seconds: -1, nanos: -1)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: -1, nanos: -2_000_000_001),
            Google_Protobuf_Duration(seconds: 3, nanos: 1)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 1, nanos: 2_000_000_001),
            Google_Protobuf_Duration(seconds: -3, nanos: -1)
        )
    }

    func testArithmeticNanosOverflow() {
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 0, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: 2, nanos: 147_483_648)
        )
        XCTAssertEqual(
            -Google_Protobuf_Duration(seconds: 3, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: 0, nanos: -852_516_352)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: Int32.max)
                + Google_Protobuf_Duration(seconds: 0, nanos: Int32.max),
            Google_Protobuf_Duration(seconds: 4, nanos: 294_967_294)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: Int32.min)
                + Google_Protobuf_Duration(seconds: 0, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: -4, nanos: -294_967_296)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 5, nanos: Int32.min)
                + Google_Protobuf_Duration(seconds: 0, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: 0, nanos: 705_032_704)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: -5, nanos: Int32.max)
                + Google_Protobuf_Duration(seconds: 0, nanos: Int32.max),
            Google_Protobuf_Duration(seconds: 0, nanos: -705_032_706)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: Int32.max)
                - Google_Protobuf_Duration(seconds: 0, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: 4, nanos: 294_967_295)
        )
        XCTAssertEqual(
            Google_Protobuf_Duration(seconds: 0, nanos: Int32.min)
                - Google_Protobuf_Duration(seconds: 0, nanos: Int32.max),
            Google_Protobuf_Duration(seconds: -4, nanos: -294_967_295)
        )
        XCTAssertEqual(
            Google_Protobuf_Timestamp(seconds: 0, nanos: Int32.max)
                - Google_Protobuf_Timestamp(seconds: 0, nanos: Int32.min),
            Google_Protobuf_Duration(seconds: 4, nanos: 294_967_295)
        )
        XCTAssertEqual(
            Google_Protobuf_Timestamp(seconds: 0, nanos: Int32.min)
                - Google_Protobuf_Timestamp(seconds: 0, nanos: Int32.max),
            Google_Protobuf_Duration(seconds: -4, nanos: -294_967_295)
        )
    }

    func testArithmeticReportingOverflow() {
        func assertDuration(
            _ actual: (partialValue: Google_Protobuf_Duration, overflow: Bool),
            _ expectedPartialValue: Google_Protobuf_Duration,
            _ expectedOverflow: Bool,
            line: UInt = #line
        ) {
            XCTAssertEqual(actual.partialValue, expectedPartialValue, line: line)
            XCTAssertEqual(actual.overflow, expectedOverflow, line: line)
        }

        // Sums and differences that fit match the trapping operators and don't report overflow.
        assertDuration(
            Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: 2, nanos: 600_000_000)),
            Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000)
                + Google_Protobuf_Duration(seconds: 2, nanos: 600_000_000),
            false
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: 3, nanos: 100_000_000)
                .subtractingReportingOverflow(Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000)),
            Google_Protobuf_Duration(seconds: 3, nanos: 100_000_000)
                - Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000),
            false
        )
        assertDuration(
            Google_Protobuf_Timestamp(seconds: 10, nanos: 0)
                .subtractingReportingOverflow(Google_Protobuf_Timestamp(seconds: 4, nanos: 250_000_000)),
            Google_Protobuf_Timestamp(seconds: 10, nanos: 0)
                - Google_Protobuf_Timestamp(seconds: 4, nanos: 250_000_000),
            false
        )

        // The seconds wrap, like `Int64.addingReportingOverflow(_:)` does.
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 0)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: 1, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0),
            true
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: -1, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 0),
            true
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: 1, nanos: 0)
                .subtractingReportingOverflow(Google_Protobuf_Duration(seconds: Int64.min, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.min + 1, nanos: 0),
            true
        )
        assertDuration(
            Google_Protobuf_Timestamp(seconds: Int64.max, nanos: 0)
                .subtractingReportingOverflow(Google_Protobuf_Timestamp(seconds: -1, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0),
            true
        )
        // Negation is `Duration(0, 0) - operand`, so it wraps the same way `-Int64.min` would.
        assertDuration(
            Google_Protobuf_Duration()
                .subtractingReportingOverflow(Google_Protobuf_Duration(seconds: Int64.min, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0),
            true
        )

        // Overflow in the whole second carried out of the nanos is reported too, and the
        // partial value stays in the normalized same-sign form.
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 999_999_999)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: 0, nanos: 999_999_999)),
            Google_Protobuf_Duration(seconds: Int64.min + 1, nanos: -2),
            true
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.min, nanos: -999_999_999)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: 0, nanos: -999_999_999)),
            Google_Protobuf_Duration(seconds: Int64.max - 1, nanos: 2),
            true
        )

        // Intermediate seconds wraps cancelled by nanos carry/borrow fit in Int64 without overflow.
        assertDuration(
            Google_Protobuf_Timestamp(seconds: Int64.max, nanos: 0)
                .subtractingReportingOverflow(Google_Protobuf_Timestamp(seconds: -1, nanos: 500_000_000)),
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 500_000_000),
            false
        )
        assertDuration(
            Google_Protobuf_Timestamp(seconds: Int64.min, nanos: 500_000_000)
                .subtractingReportingOverflow(Google_Protobuf_Timestamp(seconds: 1, nanos: 0)),
            Google_Protobuf_Duration(seconds: Int64.min, nanos: -500_000_000),
            false
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 0)
                .addingReportingOverflow(Google_Protobuf_Duration(seconds: 1, nanos: -1_000_000_000)),
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 0),
            false
        )
        assertDuration(
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0)
                .subtractingReportingOverflow(Google_Protobuf_Duration(seconds: 1, nanos: -1_000_000_000)),
            Google_Protobuf_Duration(seconds: Int64.min, nanos: 0),
            false
        )
        assertDuration(
            Google_Protobuf_Duration()
                .subtractingReportingOverflow(Google_Protobuf_Duration(seconds: Int64.min, nanos: 500_000_000)),
            Google_Protobuf_Duration(seconds: Int64.max, nanos: 500_000_000),
            false
        )
    }

    func testFloatLiteralConvertible() throws {
        var a: Google_Protobuf_Duration = 1.5
        XCTAssertEqual(a, Google_Protobuf_Duration(seconds: 1, nanos: 500_000_000))
        a = 100.000000001
        XCTAssertEqual(a, Google_Protobuf_Duration(seconds: 100, nanos: 1))
        a = 1.9999999991
        XCTAssertEqual(a, Google_Protobuf_Duration(seconds: 1, nanos: 999_999_999))
        a = 1.9999999999
        XCTAssertEqual(a, Google_Protobuf_Duration(seconds: 2, nanos: 0))

        var c = SwiftProtoTesting_Test3_TestAllTypesProto3()
        c.optionalDuration = 100.000000001
        XCTAssertEqual([234, 18, 4, 8, 100, 16, 1], try c.serializedBytes())
        XCTAssertEqual("{\"optionalDuration\":\"100.000000001s\"}", try c.jsonString())
    }

    func testInitializationRoundingTimeIntervals() throws {
        // Negative interval
        let t1 = Google_Protobuf_Duration(rounding: -123.456)
        XCTAssertEqual(t1.seconds, -123)
        XCTAssertEqual(t1.nanos, -456_000_000)

        // Full precision
        let t2 = Google_Protobuf_Duration(rounding: -123.999999999)
        XCTAssertEqual(t2.seconds, -123)
        XCTAssertEqual(t2.nanos, -999_999_999)

        // Value past percision, default and some explicit rules
        let t3 = Google_Protobuf_Duration(rounding: -123.9999999994)
        XCTAssertEqual(t3.seconds, -123)
        XCTAssertEqual(t3.nanos, -999_999_999)
        let t3u = Google_Protobuf_Duration(rounding: -123.9999999994, rule: .up)
        XCTAssertEqual(t3u.seconds, -123)
        XCTAssertEqual(t3u.nanos, -999_999_999)
        let t3d = Google_Protobuf_Duration(rounding: -123.9999999994, rule: .down)
        XCTAssertEqual(t3d.seconds, -124)
        XCTAssertEqual(t3d.nanos, 0)

        // Value past percision, default and some explicit rules
        let t4 = Google_Protobuf_Duration(rounding: -123.9999999996)
        XCTAssertEqual(t4.seconds, -124)
        XCTAssertEqual(t4.nanos, 0)
        let t4u = Google_Protobuf_Duration(rounding: -123.9999999996, rule: .up)
        XCTAssertEqual(t4u.seconds, -123)
        XCTAssertEqual(t4u.nanos, -999_999_999)
        let t4d = Google_Protobuf_Duration(rounding: -123.9999999996, rule: .down)
        XCTAssertEqual(t4d.seconds, -124)
        XCTAssertEqual(t4d.nanos, 0)

        let t5 = Google_Protobuf_Duration(rounding: 0)
        XCTAssertEqual(t5.seconds, 0)
        XCTAssertEqual(t5.nanos, 0)

        // Positive interval
        let t6 = Google_Protobuf_Duration(rounding: 123.456)
        XCTAssertEqual(t6.seconds, 123)
        XCTAssertEqual(t6.nanos, 456_000_000)

        // Full precision
        let t7 = Google_Protobuf_Duration(rounding: 123.999999999)
        XCTAssertEqual(t7.seconds, 123)
        XCTAssertEqual(t7.nanos, 999_999_999)

        // Value past percision, default and some explicit rules
        let t8 = Google_Protobuf_Duration(rounding: 123.9999999994)
        XCTAssertEqual(t8.seconds, 123)
        XCTAssertEqual(t8.nanos, 999_999_999)
        let t8u = Google_Protobuf_Duration(rounding: 123.9999999994, rule: .up)
        XCTAssertEqual(t8u.seconds, 124)
        XCTAssertEqual(t8u.nanos, 0)
        let t8d = Google_Protobuf_Duration(rounding: 123.9999999994, rule: .down)
        XCTAssertEqual(t8d.seconds, 123)
        XCTAssertEqual(t8d.nanos, 999_999_999)

        // Value past percision, default and some explicit rules
        let t9 = Google_Protobuf_Duration(rounding: 123.9999999996)
        XCTAssertEqual(t9.seconds, 124)
        XCTAssertEqual(t9.nanos, 0)
        let t9u = Google_Protobuf_Duration(rounding: 123.9999999996, rule: .up)
        XCTAssertEqual(t9u.seconds, 124)
        XCTAssertEqual(t9u.nanos, 0)
        let t9d = Google_Protobuf_Duration(rounding: 123.9999999996, rule: .down)
        XCTAssertEqual(t9d.seconds, 123)
        XCTAssertEqual(t9d.nanos, 999_999_999)
    }

    func testGetters() throws {
        let t1 = Google_Protobuf_Duration(seconds: -123, nanos: -123_456_789)
        XCTAssertEqual(t1.timeInterval, -123.123456789)

        let t2 = Google_Protobuf_Duration(seconds: 123, nanos: 123_456_789)
        XCTAssertEqual(t2.timeInterval, 123.123456789)
    }

    func testConvertFromStdlibDuration() throws {
        guard #available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *) else {
            throw XCTSkip("Duration is not supported on this platform")
        }

        // Full precision
        do {
            let sd = Duration.seconds(123) + .nanoseconds(123_456_789)
            let pd = Google_Protobuf_Duration(rounding: sd)
            XCTAssertEqual(pd.seconds, 123)
            XCTAssertEqual(pd.nanos, 123_456_789)
        }

        // Default rounding (toNearestAwayFromZero)
        do {
            let sd = Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_499_999_999)
            let pd = Google_Protobuf_Duration(rounding: sd)
            XCTAssertEqual(pd.seconds, 123)
            XCTAssertEqual(pd.nanos, 123_456_789)
        }
        do {
            let sd = Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_500_000_000)
            let pd = Google_Protobuf_Duration(rounding: sd)
            XCTAssertEqual(pd.seconds, 123)
            XCTAssertEqual(pd.nanos, 123_456_790)
        }

        // Other rounding rules
        do {
            let sd = Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_499_999_999)
            let pd = Google_Protobuf_Duration(rounding: sd, rule: .awayFromZero)
            XCTAssertEqual(pd.seconds, 123)
            XCTAssertEqual(pd.nanos, 123_456_790)
        }
        do {
            let sd = Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_999_999_999)
            let pd = Google_Protobuf_Duration(rounding: sd, rule: .towardZero)
            XCTAssertEqual(pd.seconds, 123)
            XCTAssertEqual(pd.nanos, 123_456_789)
        }

        // Negative duration
        do {
            let sd = Duration.zero - .seconds(123) - .nanoseconds(123_456_789)
            let pd = Google_Protobuf_Duration(rounding: sd)
            XCTAssertEqual(pd.seconds, -123)
            XCTAssertEqual(pd.nanos, -123_456_789)
        }
        do {
            let sd = .zero - Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_000_000_001)
            let pd = Google_Protobuf_Duration(rounding: sd, rule: .towardZero)
            XCTAssertEqual(pd.seconds, -123)
            XCTAssertEqual(pd.nanos, -123_456_789)
        }
        do {
            let sd = .zero - Duration(secondsComponent: 123, attosecondsComponent: 123_456_789_000_000_001)
            let pd = Google_Protobuf_Duration(rounding: sd, rule: .awayFromZero)
            XCTAssertEqual(pd.seconds, -123)
            XCTAssertEqual(pd.nanos, -123_456_790)
        }

        // All six FloatingPointRoundingRule cases across exact, sub-nanosecond, even/odd halfway,
        // non-halfway, rollover, and near-second Double-precision boundary durations.
        do {
            let allRules: [FloatingPointRoundingRule] = [
                .towardZero, .awayFromZero, .up, .down, .toNearestOrAwayFromZero, .toNearestOrEven,
            ]
            // Exact values are unchanged by every rounding rule.
            let exactCases: [(Int64, Int64, Int64, Int32)] = [
                (0, 0, 0, 0),
                (1, 0, 1, 0),
                (-1, 0, -1, 0),
                (0, 1_000_000_000, 0, 1),
                (0, -1_000_000_000, 0, -1),
                (0, 2_000_000_000, 0, 2),
                (0, -2_000_000_000, 0, -2),
            ]
            for (s, a, expS, expN) in exactCases {
                let sd = Duration(secondsComponent: s, attosecondsComponent: a)
                let expected = Google_Protobuf_Duration(seconds: expS, nanos: expN)
                for rule in allRules {
                    XCTAssertEqual(
                        Google_Protobuf_Duration(rounding: sd, rule: rule),
                        expected,
                        "for \(sd) with rule \(rule)"
                    )
                }
            }

            // Strictly positive fractional durations checked as both +sd and -sd across all rules.
            typealias Parts = (Int64, Int32)
            typealias FracCase = (s: Int64, a: Int64, lo: Parts, hi: Parts, nearestAway: Parts, nearestEven: Parts)
            let fractionalCases: [FracCase] = [
                // Sub-nanosecond (+1 atto) at zero and non-zero seconds
                (0, 1, (0, 0), (0, 1), (0, 0), (0, 0)),
                (1, 1, (1, 0), (1, 1), (1, 0), (1, 0)),
                // Even and odd halfway values (0.5, 1.5, 2.5, 3.5 ns) and non-zero seconds
                (0, 500_000_000, (0, 0), (0, 1), (0, 1), (0, 0)),
                (0, 1_500_000_000, (0, 1), (0, 2), (0, 2), (0, 2)),
                (0, 2_500_000_000, (0, 2), (0, 3), (0, 3), (0, 2)),
                (0, 3_500_000_000, (0, 3), (0, 4), (0, 4), (0, 4)),
                (1, 500_000_000, (1, 0), (1, 1), (1, 1), (1, 0)),
                (1, 1_500_000_000, (1, 1), (1, 2), (1, 2), (1, 2)),
                // Non-halfway (< 0.5 odd, > 0.5 even) and non-zero seconds + 1 atto
                (0, 1_499_999_999, (0, 1), (0, 2), (0, 1), (0, 1)),
                (0, 2_500_000_001, (0, 2), (0, 3), (0, 3), (0, 3)),
                (1, 1_000_000_001, (1, 1), (1, 2), (1, 1), (1, 1)),
                // Near-second rollover and Double-precision boundaries
                (0, 999_999_998_500_000_000, (0, 999_999_998), (0, 999_999_999), (0, 999_999_999), (0, 999_999_998)),
                (0, 999_999_998_500_000_001, (0, 999_999_998), (0, 999_999_999), (0, 999_999_999), (0, 999_999_999)),
                (0, 999_999_999_000_000_001, (0, 999_999_999), (1, 0), (0, 999_999_999), (0, 999_999_999)),
                (0, 999_999_999_499_999_999, (0, 999_999_999), (1, 0), (0, 999_999_999), (0, 999_999_999)),
                (0, 999_999_999_500_000_000, (0, 999_999_999), (1, 0), (1, 0), (1, 0)),
                (0, 999_999_999_999_999_999, (0, 999_999_999), (1, 0), (1, 0), (1, 0)),
            ]
            for (s, a, lo, hi, nearestAway, nearestEven) in fractionalCases {
                let sd = Duration(secondsComponent: s, attosecondsComponent: a)
                let posChecks: [(FloatingPointRoundingRule, Parts)] = [
                    (.towardZero, lo), (.awayFromZero, hi), (.up, hi), (.down, lo),
                    (.toNearestOrAwayFromZero, nearestAway), (.toNearestOrEven, nearestEven),
                ]
                for (rule, (expS, expN)) in posChecks {
                    XCTAssertEqual(
                        Google_Protobuf_Duration(rounding: sd, rule: rule),
                        Google_Protobuf_Duration(seconds: expS, nanos: expN),
                        "for \(sd) with rule \(rule)"
                    )
                }
                let neg = .zero - sd
                let negChecks: [(FloatingPointRoundingRule, Parts)] = [
                    (.towardZero, (-lo.0, -lo.1)), (.awayFromZero, (-hi.0, -hi.1)),
                    (.up, (-lo.0, -lo.1)), (.down, (-hi.0, -hi.1)),
                    (.toNearestOrAwayFromZero, (-nearestAway.0, -nearestAway.1)),
                    (.toNearestOrEven, (-nearestEven.0, -nearestEven.1)),
                ]
                for (rule, (expS, expN)) in negChecks {
                    XCTAssertEqual(
                        Google_Protobuf_Duration(rounding: neg, rule: rule),
                        Google_Protobuf_Duration(seconds: expS, nanos: expN),
                        "for \(neg) with rule \(rule)"
                    )
                }
            }
        }
    }

    func testConvertToStdlibDuration() throws {
        guard #available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *) else {
            throw XCTSkip("Duration is not supported on this platform")
        }

        do {
            let pd = Google_Protobuf_Duration(seconds: 123, nanos: 123_456_789)
            let sd = Duration(pd)
            XCTAssertEqual(sd, .seconds(123) + .nanoseconds(123_456_789))
        }
        // Negative duration
        do {
            let pd = Google_Protobuf_Duration(seconds: -123, nanos: -123_456_789)
            let sd = Duration(pd)
            XCTAssertEqual(sd, .zero - (.seconds(123) + .nanoseconds(123_456_789)))
        }
    }
}
