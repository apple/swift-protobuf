// Tests/SwiftProtobufTests/Test_MessageSet.swift - Test MessageSet behaviors
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Test all behaviors around the message option message_set_wire_format.
///
// -----------------------------------------------------------------------------

import Foundation
// TODO: Remove SPI when we have a real reflection API and use that instead.
@_spi(ForGeneratedCodeOnly) import SwiftProtobuf
import XCTest

extension SwiftProtoTesting_RawMessageSet.Item {
    fileprivate init(typeID: Int, message: Data) {
        self.init()
        self.typeID = Int32(typeID)
        self.message = message
    }
}

final class Test_MessageSet: XCTestCase {

    // wireformat_unittest.cc: TEST(WireFormatTest, SerializeMessageSet)
    func testSerialize() throws {
        let msg = SwiftProtoTesting_WireFormat_TestMessageSet.with {
            $0.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i = 123
            $0.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = "foo"
        }

        let serialized: [UInt8]
        do {
            serialized = try msg.serializedBytes()
        } catch let e {
            XCTFail("Failed to serialize: \(e)")
            return
        }

        // Read it back in with the RawMessageSet to validate it.

        let raw: SwiftProtoTesting_RawMessageSet
        do {
            raw = try SwiftProtoTesting_RawMessageSet(serializedBytes: serialized)
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }

        XCTAssertTrue(raw.unknownFields.data.isEmpty)

        XCTAssertEqual(raw.item.count, 2)

        XCTAssertEqual(
            Int(raw.item[0].typeID),
            Int(SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber)
        )
        XCTAssertEqual(
            Int(raw.item[1].typeID),
            Int(SwiftProtoTesting_TestMessageSetExtension2.Extensions.message_set_extension.fieldNumber)
        )

        let extMsg1 = try SwiftProtoTesting_TestMessageSetExtension1(serializedBytes: raw.item[0].message)
        XCTAssertEqual(extMsg1.i, 123)
        XCTAssertTrue(extMsg1.unknownFields.data.isEmpty)
        let extMsg2 = try SwiftProtoTesting_TestMessageSetExtension2(serializedBytes: raw.item[1].message)
        XCTAssertEqual(extMsg2.str, "foo")
        XCTAssertTrue(extMsg2.unknownFields.data.isEmpty)
    }

    // wireformat_unittest.cc: TEST(WireFormatTest, ParseMessageSet)
    func testParse() throws {
        let msg1 = SwiftProtoTesting_TestMessageSetExtension1.with { $0.i = 123 }
        let msg2 = SwiftProtoTesting_TestMessageSetExtension2.with { $0.str = "foo" }
        var raw = SwiftProtoTesting_RawMessageSet()
        raw.item = [
            // Two known extensions.
            SwiftProtoTesting_RawMessageSet.Item(
                typeID: SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber,
                message: try msg1.serializedBytes()
            ),
            SwiftProtoTesting_RawMessageSet.Item(
                typeID: SwiftProtoTesting_TestMessageSetExtension2.Extensions.message_set_extension.fieldNumber,
                message: try msg2.serializedBytes()
            ),
            // One unknown extension.
            SwiftProtoTesting_RawMessageSet.Item(typeID: 7, message: Data([1, 2, 3])),
        ]
        // Add some unknown data into one of the groups to ensure it gets stripped when parsing.
        raw.item[1].unknownFields.append(protobufData: Data([40, 2]))  // Field 5, varint of 2

        let serialized: Data
        do {
            serialized = try raw.serializedBytes()
        } catch let e {
            XCTFail("Failed to serialize: \(e)")
            return
        }

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }

        // Ensure the extensions showed up, but with nothing extra.
        XCTAssertEqual(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i,
            123
        )
        XCTAssertTrue(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.unknownFields.data.isEmpty
        )
        XCTAssertEqual(
            msg.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str,
            "foo"
        )
        XCTAssertTrue(
            msg.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.unknownFields.data.isEmpty
        )

        // Ensure the unknown shows up as a group.
        let expectedUnknowns = Data([
            11,  // Start group
            16, 7,  // typeID = 7
            26, 3, 1, 2, 3,  // message data = 3 bytes: 1, 2, 3
            12,  // End Group
        ])
        XCTAssertEqual(msg.unknownFields.data, expectedUnknowns)

        assertMessage(
            msg,
            hasExtensions: [
                SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber,
                SwiftProtoTesting_TestMessageSetExtension2.Extensions.message_set_extension.fieldNumber,
            ],
            expectedUnknowns: expectedUnknowns
        )
    }

    static let canonicalTextFormat: String =
        ("message_set {\n" + "  [swift_proto_testing.TestMessageSetExtension1] {\n" + "    i: 23\n" + "  }\n"
            + "  [swift_proto_testing.TestMessageSetExtension2] {\n" + "    str: \"foo\"\n" + "  }\n" + "}\n")

    func testParseOrder1() throws {
        let serialized = Data([
            11,
            16, 176, 166, 94,  // Extension ID
            26, 2, 120, 123,  // Payload message
            12,
        ])

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }
        XCTAssertEqual(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i,
            123
        )
    }

    func testParseOrder2() throws {
        let serialized = Data([
            11,
            26, 2, 120, 123,  // Payload message
            16, 176, 166, 94,  // Extension ID
            12,
        ])

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }
        XCTAssertEqual(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i,
            123
        )
    }

    func testParse_MissingItemEnd() {
        // Same as testParseOrder1, but without the item end group tag.
        let truncated = Data([
            11,
            16, 176, 166, 94,  // Extension ID
            26, 2, 120, 123,  // Payload message
        ])
        XCTAssertThrowsError(
            try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: truncated,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .truncated)
        }

        // The missing end tag must not let the item swallow the next item.
        let unterminated = Data([
            11,
            16, 176, 166, 94,  // Extension ID
            26, 2, 120, 123,  // Payload message
            11,
            16, 249, 187, 94,  // Extension ID
            26, 3, 202, 1, 0,  // Payload message
            12,
        ])
        XCTAssertThrowsError(
            try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: unterminated,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .truncated)
        }

        // Same as testParseOrder2, but without the item end group tag. The
        // payload comes before the type id, so this hits the buffered path
        // of decodeMessageSetItem.
        let truncatedReversed = Data([
            11,
            26, 2, 120, 123,  // Payload message
            16, 176, 166, 94,  // Extension ID
        ])
        XCTAssertThrowsError(
            try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: truncatedReversed,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .truncated)
        }
    }

    // text_format_unittest.cc: TEST_F(TextFormatMessageSetTest, Serialize)
    func testTextFormat_Serialize() {
        let msg = SwiftProtoTesting_TestMessageSetContainer.with {
            $0.messageSet.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i = 23
            $0.messageSet.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str = "foo"
        }

        XCTAssertEqual(msg.textFormatString(), Test_MessageSet.canonicalTextFormat)
    }

    // text_format_unittest.cc: TEST_F(TextFormatMessageSetTest, Deserialize)
    func testTextFormat_Parse() {
        let msg: SwiftProtoTesting_TestMessageSetContainer
        do {
            msg = try SwiftProtoTesting_TestMessageSetContainer(
                textFormatString: Test_MessageSet.canonicalTextFormat,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Shouldn't have failed: \(e)")
            return
        }

        XCTAssertEqual(
            msg.messageSet.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i,
            23
        )
        XCTAssertEqual(
            msg.messageSet.SwiftProtoTesting_TestMessageSetExtension2_messageSetExtension.str,
            "foo"
        )

        // Ensure nothing else showed up.
        XCTAssertTrue(msg.unknownFields.data.isEmpty)
        XCTAssertTrue(msg.messageSet.unknownFields.data.isEmpty)

        assertMessage(msg, hasExtensions: [], expectedUnknowns: Data())
        assertMessage(
            msg.messageSet,
            hasExtensions: [
                SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber,
                SwiftProtoTesting_TestMessageSetExtension2.Extensions.message_set_extension.fieldNumber,
            ],
            expectedUnknowns: Data()
        )
    }

    func testParse_FirstValueSticks() throws {
        let extMsg1 = SwiftProtoTesting_TestMessageSetExtension1.with { $0.i = 123 }
        let extMsg2 = SwiftProtoTesting_TestMessageSetExtension2.with { $0.str = "foo" }

        var rawItem = SwiftProtoTesting_RawBreakableMessageSet.Item()
        rawItem.typeID = [
            Int32(SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber),
            Int32(SwiftProtoTesting_TestMessageSetExtension2.Extensions.message_set_extension.fieldNumber),
        ]
        rawItem.message = [
            try extMsg1.serializedBytes(),
            try extMsg2.serializedBytes(),
        ]
        let raw = SwiftProtoTesting_RawBreakableMessageSet.with { $0.item = [rawItem] }

        let serialized: Data
        do {
            serialized = try raw.serializedBytes()
        } catch let e {
            XCTFail("Failed to serialize: \(e)")
            return
        }

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }

        // Only the first extension shows up and with only the expected data.
        XCTAssertTrue(msg.hasSwiftProtoTesting_TestMessageSetExtension1_messageSetExtension)
        XCTAssertFalse(msg.hasSwiftProtoTesting_TestMessageSetExtension2_messageSetExtension)
        XCTAssertEqual(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i,
            123
        )
        XCTAssertTrue(
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.unknownFields.data.isEmpty
        )

        XCTAssertTrue(msg.unknownFields.data.isEmpty)

        assertMessage(
            msg,
            hasExtensions: [
                SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber
            ],
            expectedUnknowns: Data()
        )
    }

    func testParse_PartialValuesDropped() {
        var raw = SwiftProtoTesting_RawBreakableMessageSet()

        do {
            // No payload
            let rawItem = SwiftProtoTesting_RawBreakableMessageSet.Item.with {
                $0.typeID = [
                    Int32(SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber)
                ]
            }
            raw.item.append(rawItem)
        }

        do {
            // No typeID
            let rawItem = SwiftProtoTesting_RawBreakableMessageSet.Item.with {
                $0.message = [Data()]  // Empty message is zero length data.
            }
            raw.item.append(rawItem)
        }

        do {
            // Neither field.
            let rawItem = SwiftProtoTesting_RawBreakableMessageSet.Item()
            raw.item.append(rawItem)
        }

        let serialized: Data
        do {
            serialized = try raw.serializedBytes()
        } catch let e {
            XCTFail("Failed to serialize: \(e)")
            return
        }

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }

        // All are partials, so nothing show show up.
        XCTAssertFalse(msg.hasSwiftProtoTesting_TestMessageSetExtension1_messageSetExtension)
        XCTAssertFalse(msg.hasSwiftProtoTesting_TestMessageSetExtension2_messageSetExtension)
        XCTAssertTrue(msg.unknownFields.data.isEmpty)

        assertMessage(msg, hasExtensions: [], expectedUnknowns: Data())
    }

    func testParse_FieldEncoding() {
        let extMsg1 = SwiftProtoTesting_TestMessageSetExtension1.with { $0.i = 123 }
        let extMsg3 = SwiftProtoTesting_TestMessageSetExtension3.with { $0.x = 10 }

        let msgEx = SwiftProtoTesting_MessageEx.with {
            $0.SwiftProtoTesting_TestMessageSetExtension1_doppelgangerMessageSetExtension = extMsg1
            $0.SwiftProtoTesting_TestMessageSetExtension3_doppelgangerMessageSetExtension = extMsg3
        }

        let serialized: Data
        do {
            serialized = try msgEx.serializedBytes()
        } catch let e {
            XCTFail("Failed to serialize: \(e)")
            return
        }

        let msg: SwiftProtoTesting_WireFormat_TestMessageSet
        do {
            msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
        } catch let e {
            XCTFail("Failed to parse: \(e)")
            return
        }

        // One comes in as a known field, other comes in as unknown field (not promoted to the
        // group form).
        XCTAssertTrue(msg.hasSwiftProtoTesting_TestMessageSetExtension1_messageSetExtension)
        XCTAssertFalse(msg.hasSwiftProtoTesting_TestMessageSetExtension2_messageSetExtension)

        let expectedUnknowns = Data([
            210, 223, 243, 5,  // Length delimted field 1547770
            3,  // Length (varint)
            208, 1,  // Varint field 26 ("x") in message
            10,  // Value of X
        ])
        XCTAssertEqual(msg.unknownFields.data, expectedUnknowns)

        assertMessage(
            msg,
            hasExtensions: [
                SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber
            ],
            expectedUnknowns: expectedUnknowns
        )
    }

    func testParse_NonCanonicalItemFieldWireTypes() throws {
        let cases: [[UInt8]] = [
            // type_id as length-delimited, with payload bytes that look like tags.
            [0x0b, 0x12, 0x08, 0x00, 0x0c, 0x18, 0x00, 0x18, 0x80, 0x00, 0x0b, 0x0c],
            [0x0b, 0x12, 0x02, 0x0c, 0x63, 0x0c],
            // type_id as length-delimited, with a payload that looks like an end-group tag
            // followed by a valid item for TestMessageSetExtension1.
            [
                0x0b,
                0x12, 0x0c,  // type_id, length-delimited, 12 bytes
                0x0b,
                0x10, 0xb0, 0xa6, 0x5e,  // Extension ID
                0x1a, 0x02, 0x78, 0x7b,  // Payload message
                0x28, 0x00,
                0x0c,
                0x0c,
            ],
            // message as varint, with a value that looks like an end-group tag.
            [0x0b, 0x18, 0x0c, 0x0c],
        ]
        for bytes in cases {
            let serialized = Data(bytes)

            let msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions
            )
            XCTAssertFalse(msg.hasSwiftProtoTesting_TestMessageSetExtension1_messageSetExtension, "\(bytes)")
            assertMessage(msg, hasExtensions: [], expectedUnknowns: serialized)
            XCTAssertFalse(msg.textFormatString().isEmpty, "\(bytes)")
            XCTAssertFalse(msg.debugDescription.isEmpty, "\(bytes)")
            XCTAssertEqual(try msg.serializedBytes() as [UInt8], bytes)

            var options = BinaryDecodingOptions()
            options.discardUnknownFields = true
            let discarded = try SwiftProtoTesting_WireFormat_TestMessageSet(
                serializedBytes: serialized,
                extensions: SwiftProtoTesting_UnittestMset_Extensions,
                options: options
            )
            assertMessage(discarded, hasExtensions: [], expectedUnknowns: Data())
        }
    }

    func testParse_NonCanonicalItemFieldWireTypesFollowedByItem() throws {
        // The bad item is preserved as an unknown field and the following item still parses.
        let serialized = Data([
            0x0b, 0x18, 0x0c, 0x0c,
            0x0b,
            0x10, 0xb0, 0xa6, 0x5e,  // Extension ID
            0x1a, 0x02, 0x78, 0x7b,  // Payload message
            0x0c,
        ])
        let msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: serialized,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        XCTAssertEqual(msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i, 123)
        assertMessage(
            msg,
            hasExtensions: [
                SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension.fieldNumber
            ],
            expectedUnknowns: Data([0x0b, 0x18, 0x0c, 0x0c])
        )
    }

    func testParse_UnknownTypeIDAfterMessage() throws {
        let serialized = Data([
            0x0b,
            0x1a, 0x02, 0x78, 0x7b,  // Payload message
            0x10, 0x07,  // Unknown extension ID
            0x0c,
        ])
        let msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: serialized,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        assertMessage(msg, hasExtensions: [], expectedUnknowns: serialized)

        var options = BinaryDecodingOptions()
        options.discardUnknownFields = true
        let discarded = try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: serialized,
            extensions: SwiftProtoTesting_UnittestMset_Extensions,
            options: options
        )
        assertMessage(discarded, hasExtensions: [], expectedUnknowns: Data())
    }

    func testParse_NonCanonicalItemFieldWireTypesInBrokenGroup() {
        let cases: [([UInt8], BinaryDecodingError)] = [
            // Missing end-group tag.
            ([0x0b, 0x12, 0x02, 0x0c, 0x63], .truncated),
            ([0x0b, 0x18, 0x0c], .truncated),
            // Mismatched end-group tag.
            ([0x0b, 0x18, 0x00, 0x14], .malformedProtobuf),
            ([0x0b, 0x12, 0x01, 0x0c, 0x14], .malformedProtobuf),
        ]
        for (bytes, expectedError) in cases {
            XCTAssertThrowsError(
                try SwiftProtoTesting_WireFormat_TestMessageSet(
                    serializedBytes: Data(bytes),
                    extensions: SwiftProtoTesting_UnittestMset_Extensions
                ),
                "\(bytes)"
            ) { error in
                XCTAssertEqual(error as? BinaryDecodingError, expectedError, "\(bytes)")
            }
        }
    }

    /// Builds a chain of `TestMessageSet` -> `TestMessageSetExtension1` -> `recursive` -> ... that is
    /// `depth` messages deep (counting the outermost `TestMessageSet` as 1).
    private func makeNestedMessageSet(depth: Int) -> SwiftProtoTesting_WireFormat_TestMessageSet {
        precondition(depth >= 1)
        var msg = SwiftProtoTesting_WireFormat_TestMessageSet()
        if depth >= 2 {
            msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension = .with {
                $0.i = Int32(depth)
                if depth >= 3 {
                    $0.recursive = makeNestedMessageSet(depth: depth - 2)
                }
            }
        }
        return msg
    }

    private func decodeNestedMessageSet(
        _ bytes: [UInt8],
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws -> SwiftProtoTesting_WireFormat_TestMessageSet {
        try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: bytes,
            extensions: SwiftProtoTesting_UnittestMset_Extensions,
            options: options
        )
    }

    // MessageSet extensions can use field numbers that don't fit in a regular wire format tag
    // (> 536,870,911), because the number is encoded as the item's `type_id` instead.
    func testExtensionsWithLargeTypeIDs() throws {
        let smallExt = SwiftProtoTesting_TestMessageSetExtension1.Extensions.message_set_extension
        let largeExt1 = SwiftProtoTesting_TestMessageSetExtensionLargeTypeID1.Extensions.message_set_extension
        let largeExt2 = SwiftProtoTesting_TestMessageSetExtensionLargeTypeID2.Extensions.message_set_extension
        XCTAssertEqual(largeExt1.fieldNumber, 0x2000_0000)
        XCTAssertEqual(largeExt2.fieldNumber, Int(Int32.max) - 1)
        let expectedFieldNumbers = [smallExt.fieldNumber, largeExt1.fieldNumber, largeExt2.fieldNumber]

        let msg = SwiftProtoTesting_TestMessageSetContainer.with {
            $0.messageSet.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.i = 23
            $0.messageSet.SwiftProtoTesting_TestMessageSetExtensionLargeTypeID1_messageSetExtension.i = 123
            $0.messageSet.SwiftProtoTesting_TestMessageSetExtensionLargeTypeID2_messageSetExtension.str = "foo"
        }
        XCTAssertTrue(msg.messageSet.hasSwiftProtoTesting_TestMessageSetExtensionLargeTypeID1_messageSetExtension)
        XCTAssertTrue(msg.messageSet.hasSwiftProtoTesting_TestMessageSetExtensionLargeTypeID2_messageSetExtension)
        assertMessage(msg.messageSet, hasExtensions: expectedFieldNumbers, expectedUnknowns: Data())

        // Binary: each extension is written as an item with its full field number as the type ID.
        let messageSetBytes: [UInt8] = try msg.messageSet.serializedBytes()
        let raw = try SwiftProtoTesting_RawMessageSet(serializedBytes: messageSetBytes)
        XCTAssertTrue(raw.unknownFields.data.isEmpty)
        XCTAssertEqual(raw.item.map { Int($0.typeID) }, expectedFieldNumbers)
        XCTAssertEqual(
            try SwiftProtoTesting_TestMessageSetExtensionLargeTypeID1(serializedBytes: raw.item[1].message).i,
            123
        )
        XCTAssertEqual(
            try SwiftProtoTesting_TestMessageSetExtensionLargeTypeID2(serializedBytes: raw.item[2].message).str,
            "foo"
        )

        let bytes: [UInt8] = try msg.serializedBytes()
        let fromBinary = try SwiftProtoTesting_TestMessageSetContainer(
            serializedBytes: bytes,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        XCTAssertEqual(fromBinary, msg)
        XCTAssertEqual(fromBinary.hashValue, msg.hashValue)
        assertMessage(fromBinary.messageSet, hasExtensions: expectedFieldNumbers, expectedUnknowns: Data())

        // Without the extensions, the items are kept as unknown fields and written back unchanged.
        let withoutExtensions = try SwiftProtoTesting_WireFormat_TestMessageSet(serializedBytes: messageSetBytes)
        assertMessage(withoutExtensions, hasExtensions: [], expectedUnknowns: Data(messageSetBytes))
        XCTAssertEqual(try withoutExtensions.serializedBytes() as [UInt8], messageSetBytes)
        XCTAssertNotEqual(withoutExtensions, msg.messageSet)

        // Text format.
        let text = msg.textFormatString()
        XCTAssertEqual(
            text,
            """
            message_set {
              [swift_proto_testing.TestMessageSetExtension1] {
                i: 23
              }
              [swift_proto_testing.TestMessageSetExtensionLargeTypeID1] {
                i: 123
              }
              [swift_proto_testing.TestMessageSetExtensionLargeTypeID2] {
                str: "foo"
              }
            }

            """
        )
        let fromText = try SwiftProtoTesting_TestMessageSetContainer(
            textFormatString: text,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        XCTAssertEqual(fromText, msg)
        assertMessage(fromText.messageSet, hasExtensions: expectedFieldNumbers, expectedUnknowns: Data())

        // JSON.
        let json = try msg.jsonString()
        XCTAssertEqual(
            json,
            #"{"messageSet":{"[swift_proto_testing.TestMessageSetExtension1]":{"i":23},"#
                + #""[swift_proto_testing.TestMessageSetExtensionLargeTypeID1]":{"i":123},"#
                + #""[swift_proto_testing.TestMessageSetExtensionLargeTypeID2]":{"str":"foo"}}}"#
        )
        let fromJSON = try SwiftProtoTesting_TestMessageSetContainer(
            jsonString: json,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        XCTAssertEqual(fromJSON, msg)
        assertMessage(fromJSON.messageSet, hasExtensions: expectedFieldNumbers, expectedUnknowns: Data())
    }

    func testParse_MessageDepthLimit() throws {
        // Each message in the chain counts once against the limit, the same as regular message
        // fields and extensions.
        for depth in [2, 3, 4, 5, 10, 11, 50, 51] {
            let msg = makeNestedMessageSet(depth: depth)
            let bytes: [UInt8] = try msg.serializedBytes()

            var options = BinaryDecodingOptions()
            options.messageDepthLimit = depth
            XCTAssertEqual(try decodeNestedMessageSet(bytes, options: options), msg, "depth: \(depth)")

            options.messageDepthLimit = depth - 1
            XCTAssertThrowsError(try decodeNestedMessageSet(bytes, options: options), "depth: \(depth)") { error in
                XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit, "depth: \(depth)")
            }
        }
    }

    func testParse_MessageDepthLimitDefault() throws {
        let defaultLimit = BinaryDecodingOptions().messageDepthLimit

        let atLimit = makeNestedMessageSet(depth: defaultLimit)
        XCTAssertEqual(try decodeNestedMessageSet(try atLimit.serializedBytes()), atLimit)

        for depth in [defaultLimit + 1, defaultLimit + 2] {
            let tooDeep = makeNestedMessageSet(depth: depth)
            XCTAssertThrowsError(try decodeNestedMessageSet(try tooDeep.serializedBytes()), "depth: \(depth)") {
                error in
                XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit, "depth: \(depth)")
            }
        }
    }

    func assertMessage<M: Message>(
        _ message: M,
        hasExtensions expectedFieldNumbers: [Int],
        expectedUnknowns: Data,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let storage = message._protobuf_extensionStorage()
        let presentFieldNumbers = storage.fieldNumbers.map { Int($0) }
        XCTAssertEqual(
            presentFieldNumbers,
            expectedFieldNumbers.sorted(),
            "Extensions mismatch",
            file: file,
            line: line
        )
        XCTAssertEqual(message.unknownFields.data, expectedUnknowns, "Unknowns mismatch", file: file, line: line)
    }
}
