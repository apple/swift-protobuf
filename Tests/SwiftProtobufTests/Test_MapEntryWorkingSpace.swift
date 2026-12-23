// Tests/SwiftProtobufTests/Test_MapEntryWorkingSpace.swift - Tests for MapEntryWorkingSpace caching
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that `MapEntryWorkingSpace` caches and resets temporary map entry
/// `MessageStorage` instances across repeated lookups without leaking or
/// retaining stale values.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

@Suite struct Test_MapEntryWorkingSpace {
    @Test func reusesAndResetsStorageForSameMapField() throws {
        let schema = SwiftProtoTesting_TestMap.messageSchema
        let mapField = try #require(schema[fieldNumber: 18])  // map_string_foreign_message
        var workingSpace = MapEntryWorkingSpace(ownerSchema: schema)

        let firstOpt = workingSpace.storage(for: mapField.submessageIndex)
        let first = try #require(firstOpt)
        let keyField = KnownField.mapEntryKey(in: first.schema)
        let valueField = KnownField.mapEntryValue(in: first.schema)

        weak var childStorage: AnyObject?
        do {
            first.updateValue(of: keyField, to: "stale-key")
            let submessage = first.uniqueMessageStorage(forSingularMessageField: valueField)
            childStorage = submessage
            first.uniqueRareStorage().unknownFields.append(protobufData: Data([0x08, 0x01]))
            #expect(first.isPresent(keyField))
            #expect(first.isPresent(valueField))
            #expect(!(first.rareStorage?.unknownFields.data.isEmpty ?? true))
        }
        #expect(childStorage != nil)

        let secondOpt = workingSpace.storage(for: mapField.submessageIndex)
        let second = try #require(secondOpt)
        #expect(first === second)
        #expect(!second.isPresent(keyField))
        #expect(!second.isPresent(valueField))
        #expect(second.rareStorage?.unknownFields.data.isEmpty ?? true)
        #expect(childStorage == nil)
    }

    @Test func cachesMultipleDistinctMapFields() throws {
        let schema = SwiftProtoTesting_TestMap.messageSchema
        let intMapField = try #require(schema[fieldNumber: 1])  // map_int32_int32
        let stringMapField = try #require(schema[fieldNumber: 14])  // map_string_string
        let messageMapField = try #require(schema[fieldNumber: 17])  // map_int32_foreign_message

        var workingSpace = MapEntryWorkingSpace(ownerSchema: schema)

        let intOpt1 = workingSpace.storage(for: intMapField.submessageIndex)
        let stringOpt1 = workingSpace.storage(for: stringMapField.submessageIndex)
        let msgOpt1 = workingSpace.storage(for: messageMapField.submessageIndex)
        let intStorage1 = try #require(intOpt1)
        let stringStorage1 = try #require(stringOpt1)
        let msgStorage1 = try #require(msgOpt1)

        #expect(intStorage1 !== stringStorage1)
        #expect(stringStorage1 !== msgStorage1)
        #expect(intStorage1 !== msgStorage1)

        intStorage1.updateValue(of: KnownField.mapEntryKey(in: intStorage1.schema), to: Int32(42))
        stringStorage1.updateValue(of: KnownField.mapEntryKey(in: stringStorage1.schema), to: "hello")

        let intOpt2 = workingSpace.storage(for: intMapField.submessageIndex)
        let stringOpt2 = workingSpace.storage(for: stringMapField.submessageIndex)
        let msgOpt2 = workingSpace.storage(for: messageMapField.submessageIndex)
        let intStorage2 = try #require(intOpt2)
        let stringStorage2 = try #require(stringOpt2)
        let msgStorage2 = try #require(msgOpt2)

        #expect(intStorage1 === intStorage2)
        #expect(stringStorage1 === stringStorage2)
        #expect(msgStorage1 === msgStorage2)
        #expect(!intStorage2.isPresent(KnownField.mapEntryKey(in: intStorage2.schema)))
        #expect(!stringStorage2.isPresent(KnownField.mapEntryKey(in: stringStorage2.schema)))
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
