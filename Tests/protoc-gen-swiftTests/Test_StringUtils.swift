// Tests/protoc-gen-swiftTests/Test_StringUtils.swift - Tests for StringUtils.swift
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import Testing
import protoc_gen_swift

@Suite struct StringUtilsTests {
    @Test func emptyString() {
        #expect(stringToEscapedStringLiteral("") == "String()")
    }

    @Test func printableASCII() {
        #expect(stringToEscapedStringLiteral("Hello, world! 0123 ~") == "\"Hello, world! 0123 ~\"")
        #expect(stringToEscapedStringLiteral(" ") == "\" \"")
    }

    @Test func quotesAndBackslashes() {
        #expect(stringToEscapedStringLiteral("\"") == "\"\\\"\"")
        #expect(stringToEscapedStringLiteral("\\") == "\"\\\\\"")
        #expect(stringToEscapedStringLiteral("a\"b\\c") == "\"a\\\"b\\\\c\"")
    }

    @Test func nulScalar() {
        #expect(stringToEscapedStringLiteral("\0") == "\"\\0\"")
        #expect(stringToEscapedStringLiteral("a\0b") == "\"a\\0b\"")
    }

    @Test func c0ControlCharacters() throws {
        let hexDigits = Array("0123456789abcdef")
        for value: UInt32 in 1..<32 {
            let scalar = try #require(UnicodeScalar(value))
            let hi = hexDigits[Int((value >> 4) & 0xf)]
            let lo = hexDigits[Int(value & 0xf)]
            let expected = "\"\\u{\(hi)\(lo)}\""
            #expect(stringToEscapedStringLiteral(String(scalar)) == expected)
        }
    }

    @Test func delControlCharacter() {
        #expect(stringToEscapedStringLiteral("\u{7f}") == "\"\\u{7f}\"")
        #expect(stringToEscapedStringLiteral("prefix\u{7f}suffix") == "\"prefix\\u{7f}suffix\"")
    }

    @Test func adjacentBoundariesAroundDEL() {
        // 0x7e ('~') is printable ASCII; 0x7f (DEL) must be escaped; 0x80 is outside ASCII.
        #expect(stringToEscapedStringLiteral("~\u{7f}\u{80}") == "\"~\\u{7f}\u{80}\"")
    }
}
