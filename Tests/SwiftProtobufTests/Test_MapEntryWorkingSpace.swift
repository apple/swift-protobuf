// Tests/SwiftProtobufTests/Test_MapEntryWorkingSpace.swift - Tests for MapEntryWorkingSpace
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that `MapEntryWorkingSpace` allocates, resets, and deinitializes temporary map entry views cleanly without
/// leaking or retaining stale values.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

@Suite struct Test_MapEntryWorkingSpace {
    @Test func resetForReuseClearsAndReleasesSubmessageStorage() throws {
        let schema = SwiftProtoTesting_Fuzz_Message.messageSchema
        let mapField = try #require(schema[fieldNumber: 116])  // map_int32_Message (heap-backed value)

        weak var childStorage: AnyObject?
        let ran: Void? = MapEntryWorkingSpace.withWorkingSpace(
            for: mapField.submessageIndex,
            in: schema
        ) { workingSpace in
            let keyField = KnownField.mapEntryKey(in: workingSpace.schema)
            let valueField = KnownField.mapEntryValue(in: workingSpace.schema)

            do {
                workingSpace.updateValue(of: keyField, to: Int32(7))
                var dummy: UInt8 = 0
                withUnsafeMutablePointer(to: &dummy) { dummyPtr in
                    workingSpace.visitMutableSingularMessageField(
                        valueField,
                        context: UnsafeMutableRawPointer(dummyPtr),
                        visitor: { _, _ in true }
                    )
                }
                childStorage = workingSpace.readOnly.heapStorage(forAssumedPresentSingularMessageField: valueField)?
                    .takeUnretainedValue()
                workingSpace.uniqueRareStorage().unknownFields.append(protobufData: Data([0x08, 0x01]))
                #expect(workingSpace.isPresent(keyField))
                #expect(workingSpace.isPresent(valueField))
                #expect(!(workingSpace.rareStorage?.unknownFields.data.isEmpty ?? true))
            }
            #expect(childStorage != nil)

            workingSpace.resetForReuse()
            #expect(!workingSpace.isPresent(keyField))
            #expect(!workingSpace.isPresent(valueField))
            #expect(workingSpace.rareStorage?.unknownFields.data.isEmpty ?? true)
            #expect(childStorage == nil)
        }
        #expect(ran != nil)

        // Verify boxed inline map value (`ForeignMessage`) also resets cleanly for reuse.
        let inlineSchema = SwiftProtoTesting_TestMap.messageSchema
        let inlineMapField = try #require(inlineSchema[fieldNumber: 18])  // map_string_foreign_message
        let ranInline: Void? = MapEntryWorkingSpace.withWorkingSpace(
            for: inlineMapField.submessageIndex,
            in: inlineSchema
        ) { workingSpace in
            let keyField = KnownField.mapEntryKey(in: workingSpace.schema)
            let valueField = KnownField.mapEntryValue(in: workingSpace.schema)
            workingSpace.updateValue(of: keyField, to: "stale-key")
            var dummy: UInt8 = 0
            withUnsafeMutablePointer(to: &dummy) { dummyPtr in
                workingSpace.visitMutableSingularMessageField(
                    valueField,
                    context: UnsafeMutableRawPointer(dummyPtr),
                    visitor: { subView, _ in
                        subView.pointee.updateValue(of: subView.pointee.schema[fieldNumber: 1]!, to: Int32(42))
                        return true
                    }
                )
            }
            #expect(workingSpace.isPresent(keyField))
            #expect(workingSpace.isPresent(valueField))
            workingSpace.resetForReuse()
            #expect(!workingSpace.isPresent(keyField))
            #expect(!workingSpace.isPresent(valueField))
        }
        #expect(ranInline != nil)
    }

    @Test func deinitializesNonTrivialFieldsOnScopeExit() throws {
        let schema = SwiftProtoTesting_Fuzz_Message.messageSchema
        let mapField = try #require(schema[fieldNumber: 116])  // map_int32_Message (heap-backed value)

        weak var childStorage: AnyObject?
        let ran: Void? = MapEntryWorkingSpace.withWorkingSpace(
            for: mapField.submessageIndex,
            in: schema
        ) { workingSpace in
            let keyField = KnownField.mapEntryKey(in: workingSpace.schema)
            let valueField = KnownField.mapEntryValue(in: workingSpace.schema)

            workingSpace.updateValue(of: keyField, to: Int32(42))
            var dummy: UInt8 = 0
            withUnsafeMutablePointer(to: &dummy) { dummyPtr in
                workingSpace.visitMutableSingularMessageField(
                    valueField,
                    context: UnsafeMutableRawPointer(dummyPtr),
                    visitor: { _, _ in true }
                )
            }
            childStorage = workingSpace.readOnly.heapStorage(forAssumedPresentSingularMessageField: valueField)?
                .takeUnretainedValue()
            #expect(childStorage != nil)
        }
        #expect(ran != nil)
        #expect(childStorage == nil)
    }

    @Test func binaryDecodeWithOmittedKeyOrValueDoesNotLeakAcrossEntries() throws {
        // Entry 1: key = "first", value = "val1"
        // Entry 2: key = "second" (value omitted -> must default to "", not "val1")
        // Entry 3: value = "val3" (key omitted -> must default to "", not "second")
        func lengthDelimited(fieldNumber: UInt8, bytes: [UInt8]) -> [UInt8] {
            [(fieldNumber << 3) | 2, UInt8(bytes.count)] + bytes
        }
        let entry1 =
            lengthDelimited(fieldNumber: 1, bytes: Array("first".utf8))
            + lengthDelimited(fieldNumber: 2, bytes: Array("val1".utf8))
        let entry2 = lengthDelimited(fieldNumber: 1, bytes: Array("second".utf8))
        let entry3 = lengthDelimited(fieldNumber: 2, bytes: Array("val3".utf8))

        // Field 14 (map_string_string) wire tag: (14 << 3) | 2 = 0x72
        let wire: [UInt8] =
            lengthDelimited(fieldNumber: 14, bytes: entry1)
            + lengthDelimited(fieldNumber: 14, bytes: entry2)
            + lengthDelimited(fieldNumber: 14, bytes: entry3)

        let decoded = try SwiftProtoTesting_TestMap(serializedBytes: wire)
        #expect(decoded.mapStringString == ["first": "val1", "second": "", "": "val3"])
    }
}
