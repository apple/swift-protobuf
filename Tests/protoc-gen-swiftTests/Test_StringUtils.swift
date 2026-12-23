// Tests/protoc-gen-swiftTests/Test_StringUtils.swift - Tests for StringUtils.swift
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import XCTest
import protoc_gen_swift

final class Test_StringUtils: XCTestCase {
    func testEmptyString() {
        XCTAssertEqual(stringToEscapedStringLiteral(""), "String()")
    }

    func testPrintableASCII() {
        XCTAssertEqual(stringToEscapedStringLiteral("Hello, world! 0123 ~"), "\"Hello, world! 0123 ~\"")
        XCTAssertEqual(stringToEscapedStringLiteral(" "), "\" \"")
    }

    func testQuotesAndBackslashes() {
        XCTAssertEqual(stringToEscapedStringLiteral("\""), "\"\\\"\"")
        XCTAssertEqual(stringToEscapedStringLiteral("\\"), "\"\\\\\"")
        XCTAssertEqual(stringToEscapedStringLiteral("a\"b\\c"), "\"a\\\"b\\\\c\"")
    }

    func testNulScalar() {
        XCTAssertEqual(stringToEscapedStringLiteral("\0"), "\"\\0\"")
        XCTAssertEqual(stringToEscapedStringLiteral("a\0b"), "\"a\\0b\"")
    }

    func testC0ControlCharacters() throws {
        let hexDigits = Array("0123456789abcdef")
        for value: UInt32 in 1..<32 {
            let scalar = try XCTUnwrap(UnicodeScalar(value))
            let hi = hexDigits[Int((value >> 4) & 0xf)]
            let lo = hexDigits[Int(value & 0xf)]
            let expected = "\"\\u{\(hi)\(lo)}\""
            XCTAssertEqual(stringToEscapedStringLiteral(String(scalar)), expected)
        }
    }

    func testDelControlCharacter() {
        XCTAssertEqual(stringToEscapedStringLiteral("\u{7f}"), "\"\\u{7f}\"")
        XCTAssertEqual(stringToEscapedStringLiteral("prefix\u{7f}suffix"), "\"prefix\\u{7f}suffix\"")
    }

    func testAdjacentBoundariesAroundDEL() {
        // 0x7e ('~') is printable ASCII; 0x7f (DEL) must be escaped; 0x80 is outside ASCII.
        XCTAssertEqual(stringToEscapedStringLiteral("~\u{7f}\u{80}"), "\"~\\u{7f}\u{80}\"")
    }
}
