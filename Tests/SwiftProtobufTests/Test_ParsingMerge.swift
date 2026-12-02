// Tests/SwiftProtobufTests/Test_ParsingMerge.swift - Exercise "parsing merge" behavior
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Protobuf decoding defines specific handling when
/// a singular message field appears more than once.
/// This can happen, for example, when partial messages
/// are concatenated.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_ParsingMerge: XCTestCase {

    func test_Merge() {
        // Repeated fields generator has field1
        var m = SwiftProtoTesting_TestParsingMerge.RepeatedFieldsGenerator()

        // Populate 'field1'
        var t1 = SwiftProtoTesting_TestAllTypes()
        t1.optionalInt32 = 1
        t1.optionalString = "abc"
        var t2 = SwiftProtoTesting_TestAllTypes()
        t2.optionalInt32 = 2  // Should override t1.optionalInt32
        t2.optionalInt64 = 3
        m.field1 = [t1, t2]

        // Populate 'field2'
        m.field2 = [t1, t2]

        // Populate 'field3'
        m.field3 = [t1, t2]

        // Populate group1
        var g1a = SwiftProtoTesting_TestParsingMerge.RepeatedFieldsGenerator.Group1()
        var g1b = g1a
        g1a.field1 = t1
        g1b.field1 = t2
        m.group1 = [g1a, g1b]

        // Populate group2
        var g2a = SwiftProtoTesting_TestParsingMerge.RepeatedFieldsGenerator.Group2()
        var g2b = g2a
        g2a.field1 = t1
        g2b.field1 = t2
        m.group2 = [g2a, g2b]

        // Encode/decode should merge repeated fields into non-repeated
        do {
            let encoded: [UInt8] = try m.serializedBytes()
            do {
                let decoded = try SwiftProtoTesting_TestParsingMerge(serializedBytes: encoded)

                // requiredAllTypes <== merge of field1
                let field1 = decoded.requiredAllTypes
                XCTAssertEqual(field1.optionalInt32, 2)
                XCTAssertEqual(field1.optionalInt64, 3)
                XCTAssertEqual(field1.optionalString, "abc")

                // optionalAllTypes <== merge of field2
                let field2 = decoded.optionalAllTypes
                XCTAssertEqual(field2.optionalInt32, 2)
                XCTAssertEqual(field2.optionalInt64, 3)
                XCTAssertEqual(field2.optionalString, "abc")

                // repeatedAllTypes <== field3 without merging
                XCTAssertEqual(decoded.repeatedAllTypes, [t1, t2])

                // optionalGroup <== merge of repeated group1
                let group1 = decoded.optionalGroup
                XCTAssertEqual(group1.optionalGroupAllTypes.optionalInt32, 2)
                XCTAssertEqual(group1.optionalGroupAllTypes.optionalString, "abc")
                XCTAssertEqual(group1.optionalGroupAllTypes.optionalInt64, 3)

                // repeatedGroup <== no merge from repeated group2
                XCTAssertEqual(decoded.repeatedGroup.count, 2)
                XCTAssertEqual(decoded.repeatedGroup[0].repeatedGroupAllTypes, t1)
                XCTAssertEqual(decoded.repeatedGroup[1].repeatedGroupAllTypes, t2)
            } catch {
                XCTFail("Decoding failed \(encoded)")
            }
        } catch let e {
            XCTFail("Encoding failed for \(m) with error \(e)")
        }
    }

    func test_Merge_Oneof() {
        // This is like the above, but focuses on ensuring a message within a oneof gets
        // reused to merge the submessage.

        // Each time the oneof is changed to a different subfield, the previous state
        // is cleared.

        var m = SwiftProtoTesting_Merging_TestParsingMerge.RepeatedFieldsGenerator()

        var t1 = SwiftProtoTesting_Merging_TestMessage()
        t1.oneofNestedMessage.a = 1
        t1.oneofNestedMessage.b = 1
        var t2 = SwiftProtoTesting_Merging_TestMessage()
        t2.oneofString = "string"
        m.field1 = [t1, t2]
        m.field2 = [t1, t2]

        do {
            let encoded: [UInt8] = try m.serializedBytes()
            do {
                let decoded = try SwiftProtoTesting_Merging_TestParsingMerge(serializedBytes: encoded)

                // optional_message <== merge of field1
                let field1 = decoded.optionalMessage
                XCTAssertFalse(field1.oneofNestedMessage.hasA)
                XCTAssertFalse(field1.oneofNestedMessage.hasB)
                XCTAssertEqual(field1.oneofString, "string")

                // repeated_message <== field2 without merging
                XCTAssertEqual(decoded.repeatedMessage, [t1, t2])
            } catch {
                XCTFail("Decoding failed \(encoded)")
            }
        } catch let e {
            XCTFail("Encoding failed for \(m) with error \(e)")
        }

        // Second, including if it is changed back to a message, anything from the first
        // one is lost.

        m = SwiftProtoTesting_Merging_TestParsingMerge.RepeatedFieldsGenerator()

        var t3 = SwiftProtoTesting_Merging_TestMessage()
        t3.oneofNestedMessage.b = 3
        t3.oneofNestedMessage.c = 3
        m.field1 = [t1, t2, t3]
        m.field2 = [t1, t2, t3]

        do {
            let encoded: [UInt8] = try m.serializedBytes()
            do {
                let decoded = try SwiftProtoTesting_Merging_TestParsingMerge(serializedBytes: encoded)

                // optional_message <== merge of field1
                let field1 = decoded.optionalMessage
                XCTAssertFalse(field1.oneofNestedMessage.hasA)
                XCTAssertEqual(field1.oneofNestedMessage.b, 3)
                XCTAssertEqual(field1.oneofNestedMessage.c, 3)
                XCTAssertEqual(field1.oneofString, "")

                // repeated_message <== field2 without merging
                XCTAssertEqual(decoded.repeatedMessage, [t1, t2, t3])
            } catch {
                XCTFail("Decoding failed \(encoded)")
            }
        } catch let e {
            XCTFail("Encoding failed for \(m) with error \(e)")
        }

        // But, if the oneofs are set to the message field without chaning between, just like
        // a normal opitional/required message field, the data should be merged.

        m = SwiftProtoTesting_Merging_TestParsingMerge.RepeatedFieldsGenerator()

        m.field1 = [t1, t3]
        m.field2 = [t1, t3]

        // Encode/decode should merge repeated fields into non-repeated
        do {
            let encoded: [UInt8] = try m.serializedBytes()
            do {
                let decoded = try SwiftProtoTesting_Merging_TestParsingMerge(serializedBytes: encoded)

                // optional_message <== merge of field1
                let field1 = decoded.optionalMessage
                XCTAssertEqual(field1.oneofNestedMessage.a, 1)
                XCTAssertEqual(field1.oneofNestedMessage.b, 3)  // t3 replaces the value in t1
                XCTAssertEqual(field1.oneofNestedMessage.c, 3)

                // repeated_message <== field2 without merging
                XCTAssertEqual(decoded.repeatedMessage, [t1, t3])
            } catch {
                XCTFail("Decoding failed \(encoded)")
            }
        } catch let e {
            XCTFail("Encoding failed for \(m) with error \(e)")
        }

    }
}

// MARK: - Repeated occurrences of singular message, group, and extension fields

/// Minimal wire format writer so the tests can control exactly how many times
/// a field appears and what each occurrence contains.
private struct WireWriter {
    var bytes: [UInt8] = []

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            bytes.append(UInt8(truncatingIfNeeded: v) | 0x80)
            v >>= 7
        }
        bytes.append(UInt8(v))
    }

    mutating func tag(_ fieldNumber: Int, _ wireType: UInt8) {
        varint(UInt64(fieldNumber) << 3 | UInt64(wireType))
    }

    mutating func varintField(_ fieldNumber: Int, _ value: UInt64) {
        tag(fieldNumber, 0)
        varint(value)
    }

    mutating func lengthDelimitedField(_ fieldNumber: Int, _ body: [UInt8]) {
        tag(fieldNumber, 2)
        varint(UInt64(body.count))
        bytes += body
    }

    mutating func groupField(_ fieldNumber: Int, _ body: [UInt8]) {
        tag(fieldNumber, 3)
        bytes += body
        tag(fieldNumber, 4)
    }

    static func build(_ body: (inout WireWriter) -> Void) -> [UInt8] {
        var w = WireWriter()
        body(&w)
        return w.bytes
    }
}

/// An unknown length-delimited field (number 1000, unused by every message
/// below) whose payload depends on `index`, so merged unknown fields can be
/// checked and so that the merged message grows with every occurrence.
private func unknownField(_ index: Int) -> [UInt8] {
    WireWriter.build { w in
        w.lengthDelimitedField(1000, (0..<32).map { UInt8(truncatingIfNeeded: index &+ $0) })
    }
}

extension Test_ParsingMerge {

    // MARK: Oneof message field

    func test_RepeatedOneofMessage_Merges() throws {
        let bytes = WireWriter.build { w in
            w.lengthDelimitedField(112, WireWriter.build { $0.varintField(1, 7) } + unknownField(0))
            w.lengthDelimitedField(112, unknownField(1))
            w.lengthDelimitedField(112, unknownField(2))
        }
        let msg = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
        guard case .oneofNestedMessage(let nested)? = msg.oneofField else {
            return XCTFail("Unexpected oneof value: \(String(describing: msg.oneofField))")
        }
        XCTAssertEqual(nested.bb, 7)
        XCTAssertEqual(Array(nested.unknownFields.data), unknownField(0) + unknownField(1) + unknownField(2))
        XCTAssertTrue(msg.unknownFields.data.isEmpty)
    }

    func test_RepeatedOneofMessage_WrongWireTypeKeepsValue() throws {
        let trailing = WireWriter.build { $0.varintField(112, 5) }
        let bytes =
            WireWriter.build { w in
                w.lengthDelimitedField(112, WireWriter.build { $0.varintField(1, 7) })
            } + trailing
        let msg = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
        XCTAssertEqual(msg.oneofNestedMessage.bb, 7)
        XCTAssertEqual(Array(msg.unknownFields.data), trailing)
    }

    func test_RepeatedOneofMessage_CaseSwitchDropsPreviousValue() throws {
        let bytes = WireWriter.build { w in
            w.lengthDelimitedField(112, WireWriter.build { $0.varintField(1, 7) })
            w.lengthDelimitedField(113, Array("abc".utf8))
            w.lengthDelimitedField(112, unknownField(0))
        }
        let msg = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
        XCTAssertFalse(msg.oneofNestedMessage.hasBb)
        XCTAssertEqual(Array(msg.oneofNestedMessage.unknownFields.data), unknownField(0))
    }

    func test_RepeatedOneofMessage_ErrorWhileMerging() throws {
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.oneofNestedMessage.bb = 7
        // The nested message ends in the middle of a varint.
        let bytes = WireWriter.build { $0.lengthDelimitedField(112, [0x08, 0x80]) }
        XCTAssertThrowsError(try msg.merge(serializedBytes: bytes))
        // The oneof message is merged in place, so the existing value is kept
        // when the nested message fails to decode.
        guard case .oneofNestedMessage(let nested)? = msg.oneofField else {
            return XCTFail("Unexpected oneof value: \(String(describing: msg.oneofField))")
        }
        XCTAssertEqual(nested.bb, 7)
    }

    // MARK: Oneof group field

    func test_RepeatedOneofGroup_Merges() throws {
        let bytes = WireWriter.build { w in
            w.groupField(4, WireWriter.build { $0.varintField(5, 7) } + unknownField(0))
            w.groupField(4, unknownField(1))
            w.groupField(4, WireWriter.build { $0.lengthDelimitedField(6, Array("b".utf8)) })
        }
        let msg = try SwiftProtoTesting_TestOneof(serializedBytes: bytes)
        guard case .fooGroup(let group)? = msg.foo else {
            return XCTFail("Unexpected oneof value: \(String(describing: msg.foo))")
        }
        XCTAssertEqual(group.a, 7)
        XCTAssertEqual(group.b, "b")
        XCTAssertEqual(Array(group.unknownFields.data), unknownField(0) + unknownField(1))
    }

    func test_RepeatedOneofGroup_WrongWireTypeKeepsValue() throws {
        let trailing = WireWriter.build { $0.varintField(4, 5) }
        let bytes = WireWriter.build { $0.groupField(4, WireWriter.build { $0.varintField(5, 7) }) } + trailing
        let msg = try SwiftProtoTesting_TestOneof(serializedBytes: bytes)
        XCTAssertEqual(msg.fooGroup.a, 7)
        XCTAssertEqual(Array(msg.unknownFields.data), trailing)
    }

    func test_RepeatedOneofGroup_CaseSwitchDropsPreviousValue() throws {
        let bytes = WireWriter.build { w in
            w.groupField(4, WireWriter.build { $0.varintField(5, 7) })
            w.lengthDelimitedField(2, Array("abc".utf8))
            w.groupField(4, WireWriter.build { $0.lengthDelimitedField(6, Array("b".utf8)) })
        }
        let msg = try SwiftProtoTesting_TestOneof(serializedBytes: bytes)
        XCTAssertFalse(msg.fooGroup.hasA)
        XCTAssertEqual(msg.fooGroup.b, "b")
    }

    func test_RepeatedOneofGroup_ErrorWhileMerging() throws {
        var msg = SwiftProtoTesting_TestOneof()
        msg.fooGroup.a = 7
        // The group is missing its end tag.
        var bytes = WireWriter()
        bytes.tag(4, 3)
        bytes.varintField(5, 8)
        XCTAssertThrowsError(try msg.merge(serializedBytes: bytes.bytes))
        // Like a regular singular message field, the fields decoded before the
        // error are kept.
        guard case .fooGroup(let group)? = msg.foo else {
            return XCTFail("Unexpected oneof value: \(String(describing: msg.foo))")
        }
        XCTAssertEqual(group.a, 8)
    }

    // MARK: Singular group field

    func test_RepeatedSingularGroup_Merges() throws {
        let bytes = WireWriter.build { w in
            w.groupField(16, WireWriter.build { $0.varintField(17, 7) } + unknownField(0))
            w.groupField(16, unknownField(1))
            w.groupField(16, unknownField(2))
        }
        let msg = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
        XCTAssertEqual(msg.optionalGroup.a, 7)
        XCTAssertEqual(
            Array(msg.optionalGroup.unknownFields.data),
            unknownField(0) + unknownField(1) + unknownField(2)
        )
    }

    func test_RepeatedSingularGroup_WrongWireTypeKeepsValue() throws {
        let trailing = WireWriter.build { $0.lengthDelimitedField(16, [1, 2, 3]) }
        let bytes = WireWriter.build { $0.groupField(16, WireWriter.build { $0.varintField(17, 7) }) } + trailing
        let msg = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
        XCTAssertEqual(msg.optionalGroup.a, 7)
        XCTAssertEqual(Array(msg.unknownFields.data), trailing)
    }

    func test_RepeatedSingularGroup_ErrorWhileMerging() throws {
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.optionalGroup.a = 7
        // The group is missing its end tag.
        var bytes = WireWriter()
        bytes.tag(16, 3)
        bytes.varintField(17, 8)
        XCTAssertThrowsError(try msg.merge(serializedBytes: bytes.bytes))
        // Like a regular singular message field, the fields decoded before the
        // error are kept.
        XCTAssertEqual(msg.optionalGroup.a, 8)
    }

    // MARK: Optional message and group extensions

    func test_RepeatedMessageExtension_Merges() throws {
        let bytes = WireWriter.build { w in
            w.lengthDelimitedField(18, WireWriter.build { $0.varintField(1, 7) } + unknownField(0))
            w.lengthDelimitedField(18, unknownField(1))
        }
        let msg = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: bytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        let ext = msg.SwiftProtoTesting_optionalNestedMessageExtension
        XCTAssertEqual(ext.bb, 7)
        XCTAssertEqual(Array(ext.unknownFields.data), unknownField(0) + unknownField(1))
    }

    func test_RepeatedMessageExtension_WrongWireTypeKeepsValue() throws {
        let trailing = WireWriter.build { $0.varintField(18, 5) }
        let bytes = WireWriter.build { $0.lengthDelimitedField(18, WireWriter.build { $0.varintField(1, 7) }) }
        let msg = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: bytes + trailing,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        XCTAssertEqual(msg.SwiftProtoTesting_optionalNestedMessageExtension.bb, 7)
        XCTAssertEqual(Array(msg.unknownFields.data), trailing)
    }

    func test_RepeatedMessageExtension_ErrorWhileMerging() throws {
        var msg = SwiftProtoTesting_TestAllExtensions()
        msg.SwiftProtoTesting_optionalNestedMessageExtension.bb = 7
        // The nested message ends in the middle of a varint.
        let bytes = WireWriter.build { $0.lengthDelimitedField(18, [0x08, 0x80]) }
        XCTAssertThrowsError(
            try msg.merge(serializedBytes: bytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        )
        XCTAssertTrue(msg.hasSwiftProtoTesting_optionalNestedMessageExtension)
        XCTAssertEqual(msg.SwiftProtoTesting_optionalNestedMessageExtension.bb, 7)
    }

    func test_RepeatedGroupExtension_Merges() throws {
        let bytes = WireWriter.build { w in
            w.groupField(16, WireWriter.build { $0.varintField(17, 7) } + unknownField(0))
            w.groupField(16, unknownField(1))
        }
        let msg = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: bytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        let ext = msg.SwiftProtoTesting_optionalGroupExtension
        XCTAssertEqual(ext.a, 7)
        XCTAssertEqual(Array(ext.unknownFields.data), unknownField(0) + unknownField(1))
    }

    func test_RepeatedGroupExtension_WrongWireTypeKeepsValue() throws {
        let trailing = WireWriter.build { $0.varintField(16, 5) }
        let bytes = WireWriter.build { $0.groupField(16, WireWriter.build { $0.varintField(17, 7) }) }
        let msg = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: bytes + trailing,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        XCTAssertEqual(msg.SwiftProtoTesting_optionalGroupExtension.a, 7)
        XCTAssertEqual(Array(msg.unknownFields.data), trailing)
    }

    func test_RepeatedGroupExtension_ErrorWhileMerging() throws {
        var msg = SwiftProtoTesting_TestAllExtensions()
        msg.SwiftProtoTesting_optionalGroupExtension.a = 7
        // The group is missing its end tag.
        var bytes = WireWriter()
        bytes.tag(16, 3)
        bytes.varintField(17, 8)
        XCTAssertThrowsError(
            try msg.merge(serializedBytes: bytes.bytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        )
        XCTAssertEqual(msg.SwiftProtoTesting_optionalGroupExtension.a, 8)
    }

    // MARK: MessageSet

    private func messageSetItem(_ message: [UInt8]) -> [UInt8] {
        WireWriter.build { w in
            w.groupField(
                1,
                WireWriter.build {
                    $0.varintField(2, 1_545_008)
                    $0.lengthDelimitedField(3, message)
                }
            )
        }
    }

    func test_RepeatedMessageSetItem_Merges() throws {
        let bytes =
            messageSetItem(WireWriter.build { $0.varintField(15, 7) } + unknownField(0))
            + messageSetItem(unknownField(1))
        let msg = try SwiftProtoTesting_WireFormat_TestMessageSet(
            serializedBytes: bytes,
            extensions: SwiftProtoTesting_UnittestMset_Extensions
        )
        let ext = msg.SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension
        XCTAssertEqual(ext.i, 7)
        XCTAssertEqual(Array(ext.unknownFields.data), unknownField(0) + unknownField(1))
    }

    // MARK: google.protobuf.Value

    private func stringValue(_ s: String) -> [UInt8] {
        WireWriter.build { $0.lengthDelimitedField(3, Array(s.utf8)) }
    }

    private func listValueOccurrence(_ s: String) -> [UInt8] {
        WireWriter.build { w in
            w.lengthDelimitedField(6, WireWriter.build { $0.lengthDelimitedField(1, stringValue(s)) })
        }
    }

    private func structValueOccurrence(key: String, _ s: String) -> [UInt8] {
        let entry = WireWriter.build { w in
            w.lengthDelimitedField(1, Array(key.utf8))
            w.lengthDelimitedField(2, stringValue(s))
        }
        return WireWriter.build { w in
            w.lengthDelimitedField(5, WireWriter.build { $0.lengthDelimitedField(1, entry) })
        }
    }

    func test_RepeatedValueListValue_Merges() throws {
        let bytes = listValueOccurrence("a") + listValueOccurrence("b") + listValueOccurrence("c")
        let value = try Google_Protobuf_Value(serializedBytes: bytes)
        XCTAssertEqual(value.listValue.values.map(\.stringValue), ["a", "b", "c"])
    }

    func test_RepeatedValueStructValue_Merges() throws {
        let bytes =
            structValueOccurrence(key: "x", "a") + structValueOccurrence(key: "y", "b")
            + structValueOccurrence(key: "x", "c")
        let value = try Google_Protobuf_Value(serializedBytes: bytes)
        XCTAssertEqual(value.structValue.fields.mapValues(\.stringValue), ["x": "c", "y": "b"])
    }

    func test_RepeatedValue_CaseSwitchDropsPreviousValue() throws {
        let bytes = listValueOccurrence("a") + stringValue("s") + listValueOccurrence("b")
        let value = try Google_Protobuf_Value(serializedBytes: bytes)
        XCTAssertEqual(value.listValue.values.map(\.stringValue), ["b"])
    }

    // MARK: Decoding time grows linearly with the number of occurrences

    /// Decodes `count` occurrences built by `occurrence` for a small and a large
    /// `count`, and fails if the time grows much faster than the input size.
    /// Each occurrence makes the merged value larger, so copying it on each
    /// occurrence would be quadratic.
    private func assertLinearDecoding(
        file: StaticString = #filePath,
        line: UInt = #line,
        occurrence: (Int) -> [UInt8],
        decode: ([UInt8]) throws -> Int
    ) throws {
        let small = 2_000
        let large = 20_000
        func bestTime(_ count: Int) throws -> TimeInterval {
            var input: [UInt8] = []
            for i in 0..<count {
                input += occurrence(i)
            }
            var best = TimeInterval.infinity
            for _ in 0..<3 {
                let start = ProcessInfo.processInfo.systemUptime
                let merged = try decode(input)
                best = min(best, ProcessInfo.processInfo.systemUptime - start)
                XCTAssertEqual(merged, count, file: file, line: line)
            }
            return best
        }
        let smallTime = try bestTime(small)
        let largeTime = try bestTime(large)
        // Linear decoding scales by about 10x here, quadratic by about 100x.
        // Very short runs are ignored since they are dominated by noise.
        let ratio = largeTime / max(smallTime, 1e-6)
        XCTAssert(
            largeTime < 0.25 || ratio < 30,
            "Decoding \(large) occurrences took \(largeTime)s, \(ratio)x the time for \(small)",
            file: file,
            line: line
        )
    }

    func test_RepeatedOneofMessage_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { i in WireWriter.build { w in w.lengthDelimitedField(112, unknownField(i)) } },
            decode: {
                try SwiftProtoTesting_TestAllTypes(serializedBytes: $0).oneofNestedMessage.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedOneofGroup_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { i in WireWriter.build { w in w.groupField(4, unknownField(i)) } },
            decode: {
                try SwiftProtoTesting_TestOneof(serializedBytes: $0).fooGroup.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedSingularGroup_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { i in WireWriter.build { w in w.groupField(16, unknownField(i)) } },
            decode: {
                try SwiftProtoTesting_TestAllTypes(serializedBytes: $0).optionalGroup.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedMessageExtension_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { i in WireWriter.build { w in w.lengthDelimitedField(18, unknownField(i)) } },
            decode: {
                try SwiftProtoTesting_TestAllExtensions(
                    serializedBytes: $0,
                    extensions: SwiftProtoTesting_Unittest_Extensions
                ).SwiftProtoTesting_optionalNestedMessageExtension.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedGroupExtension_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { i in WireWriter.build { w in w.groupField(16, unknownField(i)) } },
            decode: {
                try SwiftProtoTesting_TestAllExtensions(
                    serializedBytes: $0,
                    extensions: SwiftProtoTesting_Unittest_Extensions
                ).SwiftProtoTesting_optionalGroupExtension.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedMessageSetItem_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { messageSetItem(unknownField($0)) },
            decode: {
                try SwiftProtoTesting_WireFormat_TestMessageSet(
                    serializedBytes: $0,
                    extensions: SwiftProtoTesting_UnittestMset_Extensions
                ).SwiftProtoTesting_TestMessageSetExtension1_messageSetExtension.unknownFields.data.count
                    / unknownField(0).count
            }
        )
    }

    func test_RepeatedValueListValue_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { listValueOccurrence("v\($0)") },
            decode: { try Google_Protobuf_Value(serializedBytes: $0).listValue.values.count }
        )
    }

    func test_RepeatedValueStructValue_LinearTime() throws {
        try assertLinearDecoding(
            occurrence: { structValueOccurrence(key: "k\($0)", "v") },
            decode: { try Google_Protobuf_Value(serializedBytes: $0).structValue.fields.count }
        )
    }
}
