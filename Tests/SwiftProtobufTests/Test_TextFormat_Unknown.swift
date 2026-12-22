// Tests/SwiftProtobufTests/Test_TextFormat_Unknown.swift - Exercise unknown field text format coding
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

final class Test_TextFormat_Unknown: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestEmptyMessage

    var encodeWithoutUnknowns: TextFormatEncodingOptions {
        var options = TextFormatEncodingOptions()
        options.printUnknownFields = false
        return options
    }

    var decodeIgnoreAllUnknowns: TextFormatDecodingOptions {
        var options = TextFormatDecodingOptions()
        options.ignoreUnknownFields = true
        options.ignoreUnknownExtensionFields = true
        return options
    }

    func test_unknown_varint() throws {
        let bytes: [UInt8] = [8, 0]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 0\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_fixed64() throws {
        let bytes: [UInt8] = [9, 0, 1, 2, 3, 4, 5, 6, 7]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 0x0706050403020100\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_string() throws {
        let bytes: [UInt8] = [10, 3, 97, 98, 99]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: \"abc\"\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_message() throws {
        // If inner data looks like a message, display it as such:
        let bytes: [UInt8] = [10, 6, 8, 1, 18, 2, 97, 98]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1 {\n  1: 1\n  2: \"ab\"\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_notmessage() throws {
        // Inner data is almost a message, but has an error at the end...
        // This should cause it to be displayed as a string.
        let bytes: [UInt8] = [10, 6, 8, 1, 18, 3, 97, 98]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: \"\\b\\001\\022\\003ab\"\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_not_nested_message() throws {
        let bytes: [UInt8] = [8, 1, 18, 6, 65, 66, 67, 68, 69, 70]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2: \"ABCDEF\"\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_zero_length() throws {
        let bytes: [UInt8] = [8, 1, 18, 0]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2: \"\"\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_nested_message() throws {
        let bytes: [UInt8] = [8, 1, 18, 6, 8, 2, 18, 2, 8, 3]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2 {\n  1: 2\n  2 {\n    1: 3\n  }\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_nested_message_zero_length() throws {
        let bytes: [UInt8] = [8, 1, 18, 4, 8, 2, 18, 0]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2 {\n  1: 2\n  2: \"\"\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_nested_message_recursion_limits() throws {
        let kNestingDepth = 10000
        let kTag = FieldTag(fieldNumber: 1, wireFormat: .lengthDelimited)
        let kTagSize = Int32(kTag.encodedSize)

        var lengths: [Int32] = []
        lengths.reserveCapacity(kNestingDepth)
        lengths.append(0)
        for _ in 0..<(kNestingDepth - 1) {
            lengths.append(
                kTagSize + Int32(Varint.encodedSize(of: lengths.last!)) + lengths.last!
            )
        }

        var bytes = Data()
        for len in lengths.lazy.reversed() {
            bytes.appendStartField(tag: kTag)
            bytes.appendVarInt(value: len)
        }

        let msg = try MessageTestType(serializedBytes: Array(bytes))
        let text = msg.textFormatString()
        // Internally, the limit is 10, so we'll get 10 objects and then a
        // string for the bytes.
        let expectedPrefix =
            "1 {\n  1 {\n    1 {\n      1 {\n        1 {\n          1 {\n            1 {\n              1 {\n                1 {\n                  1 {\n                    1: \""
        let expectedSuffix =
            "\"\n                  }\n                }\n              }\n            }\n          }\n        }\n      }\n    }\n  }\n}\n"
        XCTAssertTrue(text.hasPrefix(expectedPrefix))
        XCTAssertTrue(text.hasSuffix(expectedSuffix))

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        // Since unknowns are limited to a depth of 10, we should be able to since the inner most
        // messages are just a string (bytes) blob.
        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        // Since unknowns are limited to depth of 10, lower the depth limit on to confirm we stop
        // within the unknowns correctly.
        do {
            var decodeIgnoreAllUnknownsWithDepthLimit = decodeIgnoreAllUnknowns
            decodeIgnoreAllUnknownsWithDepthLimit.messageDepthLimit = 5
            let _ = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknownsWithDepthLimit)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.hasSuffix(": Message is too deep"))
        }

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_message_with_group() throws {
        // Length-delimited field 999 containing group field 2 with varint field 1 = 7.
        let bytes: [UInt8] = [0xBA, 0x3E, 0x04, 0x13, 0x08, 0x07, 0x14]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "999 {\n  2 {\n    1: 7\n  }\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_lengthDelimited_message_with_nested_group_recursion_limits() throws {
        let kOuterTag = FieldTag(fieldNumber: 1, wireFormat: .lengthDelimited)
        let kGroupStart = FieldTag(fieldNumber: 2, wireFormat: .startGroup)
        let kGroupEnd = FieldTag(fieldNumber: 2, wireFormat: .endGroup)

        func makeMessageBytes(groupNestingDepth: Int) -> Data {
            var inner = Data(capacity: groupNestingDepth * 2)
            for _ in 0..<groupNestingDepth {
                inner.appendStartField(tag: kGroupStart)
            }
            for _ in 0..<groupNestingDepth {
                inner.appendStartField(tag: kGroupEnd)
            }
            var bytes = Data()
            bytes.appendStartField(tag: kOuterTag)
            bytes.appendVarInt(value: Int32(inner.count))
            bytes.append(inner)
            return bytes
        }

        // Internally, the recursion budget starts at 10 and entering a group
        // requires `recursionBudget > 1`, so 9 nested groups fit within the
        // budget while 10 or more fall back to escaped bytes.
        let withinBudgetMsg = try MessageTestType(serializedBytes: makeMessageBytes(groupNestingDepth: 9))
        let withinBudgetText = withinBudgetMsg.textFormatString()
        var expectedStructured = "1 {\n"
        var indent = "  "
        for _ in 0..<9 {
            expectedStructured.append(indent)
            expectedStructured.append("2 {\n")
            indent.append("  ")
        }
        for _ in 0..<9 {
            indent.removeLast(2)
            expectedStructured.append(indent)
            expectedStructured.append("}\n")
        }
        expectedStructured.append("}\n")
        XCTAssertEqual(withinBudgetText, expectedStructured)

        for depth in [10, 1000] {
            let msg = try MessageTestType(serializedBytes: makeMessageBytes(groupNestingDepth: depth))
            let text = msg.textFormatString()
            let expectedBytesText =
                "1: \""
                + String(repeating: "\\023", count: depth)
                + String(repeating: "\\024", count: depth)
                + "\"\n"
            XCTAssertEqual(text, expectedBytesText)

            do {
                let _ = try MessageTestType(textFormatString: text)
                XCTFail("Shouldn't get here")
            } catch let error as SwiftProtobufError {
                // This is what should have happened.
                XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
            }

            let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
            XCTAssertEqual(try msg2.serializedBytes(), [])

            let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
            XCTAssertEqual(textWithoutUnknowns, "")
        }
    }

    func test_unknown_group() throws {
        let bytes: [UInt8] = [8, 1, 19, 26, 2, 8, 1, 20]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2 {\n  3 {\n    1: 1\n  }\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_nested_group() throws {
        let bytes: [UInt8] = [8, 1, 19, 26, 2, 8, 1, 35, 40, 7, 36, 20]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 1\n2 {\n  3 {\n    1: 1\n  }\n  4 {\n    5: 7\n  }\n}\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_nested_group_no_recursion_limits() throws {
        let kNestingDepth = 10000
        let kFieldNum = 1
        let kTagStart = FieldTag(fieldNumber: kFieldNum, wireFormat: .startGroup)
        let kTagEnd = FieldTag(fieldNumber: kFieldNum, wireFormat: .endGroup)

        var bytes = Data(
            capacity: kNestingDepth
                * (Varint.encodedSize(of: kTagStart.rawValue) + Varint.encodedSize(of: kTagEnd.rawValue))
        )
        for _ in 0..<kNestingDepth {
            bytes.appendStartField(tag: kTagStart)
        }
        for _ in 0..<kNestingDepth {
            bytes.appendStartField(tag: kTagEnd)
        }

        // If we try to parse `data`, the binary decode recursion budget will
        // come into play, instead directly add the data into the unknown fields
        var msg = MessageTestType()
        msg.unknownFields.append(protobufData: bytes)

        let text = msg.textFormatString()
        // Internally, groups don't use recursion, so this will be fully nested.
        var expected = ""
        var indent = ""
        for _ in 0..<kNestingDepth {
            expected.append(indent)
            expected.append("1 {\n")
            indent.append("  ")
        }
        for _ in 0..<kNestingDepth {
            indent.removeLast(2)
            expected.append(indent)
            expected.append("}\n")
        }
        XCTAssertEqual(text, expected)

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        do {
            let _ = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.hasSuffix(": Message is too deep"))
        }

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_fixed32() throws {
        let bytes: [UInt8] = [13, 0, 1, 2, 3]
        let msg = try MessageTestType(serializedBytes: bytes)
        let text = msg.textFormatString()
        XCTAssertEqual(text, "1: 0x03020100\n")

        do {
            let _ = try MessageTestType(textFormatString: text)
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(error.message.contains(#/: Unknown (field|extension)/#))
        }

        let msg2 = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)  // Shouldn't throw
        XCTAssertEqual(try msg2.serializedBytes(), [])

        let textWithoutUnknowns = msg.textFormatString(options: encodeWithoutUnknowns)
        XCTAssertEqual(textWithoutUnknowns, "")
    }

    func test_unknown_leading_underscore_names() throws {
        // A leading underscore is valid in an identifier, so an unknown name is
        // reported as an unknown field rather than as malformed text.
        do {
            let _ = try MessageTestType(textFormatString: "_unknown_field: 1")
            XCTFail("Shouldn't get here")
        } catch let error as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertEqual(error.code, .textFormatDecodingError)
            XCTAssertTrue(error.message.contains("Unknown field"))
        }

        let text = "_unknown_field: 1\n_unknown_msg { _nested: 1 }\n_unknown_enum: _SOME_VAL\n"
        let msg = try MessageTestType(textFormatString: text, options: decodeIgnoreAllUnknowns)
        XCTAssertEqual(try msg.serializedBytes(), [])
    }

    func test_unknown_fieldnum_too_big() {
        // The max field number is 536,870,911, so anything that takes more digits, should
        // fail as malformed.

        var opts = TextFormatDecodingOptions()
        opts.ignoreUnknownFields = true

        // Max value, will pass becuase of ignoring unknowns.
        do {
            let _ = try MessageTestType(textFormatString: "536870911: 1", options: opts)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // One more digit, should fail as malformed
        do {
            let _ = try MessageTestType(textFormatString: "1536870911: 1", options: opts)
            XCTFail("Shouldn't get here")
        } catch let e as SwiftProtobufError {
            // This is what should have happened.
            XCTAssertTrue(e.message.contains(#/: Expected an integer no larger than /#))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
