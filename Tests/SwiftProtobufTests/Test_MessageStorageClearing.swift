// Tests/SwiftProtobufTests/Test_MessageStorageClearing.swift - Tests for MessageStorage field clearing
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that clearing message, repeated, map, and enum fields in `MessageStorage`
/// releases referenced storage without leaking or overwriting adjacent fields.
///
// -----------------------------------------------------------------------------

import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

@Suite struct Test_MessageStorageClearing {
    @Test func clearSingularMessageFieldReleasesSubmessageStorage() {
        var message = SwiftProtoTesting_TestAllTypes()
        weak var childStorage: AnyObject?
        do {
            var nested = SwiftProtoTesting_TestAllTypes.NestedMessage()
            nested.bb = 42
            childStorage = nested._protobuf_messageStorage(accessToken: MessageStorageToken())
            message.optionalNestedMessage = nested
        }
        #expect(childStorage != nil)

        let field = SwiftProtoTesting_TestAllTypes.messageSchema[fieldNumber: 18]!
        message.storageForRuntime.clearSingularMessageField(field)

        #expect(!message.hasOptionalNestedMessage)
        #expect(childStorage == nil)
    }

    @Test func clearRepeatedMessageFieldReleasesElementStorage() {
        var message = SwiftProtoTesting_TestAllTypes()
        weak var elemStorage: AnyObject?
        do {
            var nested = SwiftProtoTesting_TestAllTypes.NestedMessage()
            nested.bb = 99
            elemStorage = nested._protobuf_messageStorage(accessToken: MessageStorageToken())
            message.repeatedNestedMessage = [nested]
        }
        #expect(elemStorage != nil)

        let field = SwiftProtoTesting_TestAllTypes.messageSchema[fieldNumber: 48]!
        message.storageForRuntime.clearRepeatedOrMapField(field)

        #expect(message.repeatedNestedMessage.isEmpty)
        #expect(elemStorage == nil)
    }

    @Test func clearMapFieldReleasesValueStorage() {
        var message = SwiftProtoTesting_TestMap()
        weak var valStorage: AnyObject?
        do {
            var foreign = SwiftProtoTesting_ForeignMessage()
            foreign.c = 7
            valStorage = foreign._protobuf_messageStorage(accessToken: MessageStorageToken())
            message.mapInt32ForeignMessage = [1: foreign]
        }
        #expect(valStorage != nil)

        let field = SwiftProtoTesting_TestMap.messageSchema[fieldNumber: 17]!
        message.storageForRuntime.clearRepeatedOrMapField(field)

        #expect(message.mapInt32ForeignMessage.isEmpty)
        #expect(valStorage == nil)
    }

    @Test func clearOpenEnumValueDoesNotOverwriteAdjacentFields() {
        var message = SwiftProtoTesting_Proto3_TestAllTypes()
        // Populate all stable scalar fields around the open enum field so any stride
        // overshoot beyond 4 bytes clobbers a neighboring field.
        message.optionalInt32 = 0x1122_3344
        message.optionalUint32 = 0x5566_7788
        message.optionalSint32 = 0x1234_5678
        message.optionalFixed32 = 0x9ABC_DEF0
        message.optionalSfixed32 = 0x0FED_CBA9
        message.optionalFloat = 123.5
        message.optionalInt64 = 0x0102_0304_0506_0708
        message.optionalUint64 = 0x1112_1314_1516_1718
        message.optionalDouble = 987.25
        message.optionalBool = true
        message.optionalNestedEnum = .UNRECOGNIZED(12345)

        let enumField = SwiftProtoTesting_Proto3_TestAllTypes.messageSchema[fieldNumber: 21]!
        message.storageForRuntime.clearValue(
            of: enumField,
            type: SwiftProtoTesting_Proto3_TestAllTypes.NestedEnum.self
        )

        #expect(message.optionalNestedEnum == .zero)
        #expect(message.optionalInt32 == 0x1122_3344)
        #expect(message.optionalUint32 == 0x5566_7788)
        #expect(message.optionalSint32 == 0x1234_5678)
        #expect(message.optionalFixed32 == 0x9ABC_DEF0)
        #expect(message.optionalSfixed32 == 0x0FED_CBA9)
        #expect(message.optionalFloat == 123.5)
        #expect(message.optionalInt64 == 0x0102_0304_0506_0708)
        #expect(message.optionalUint64 == 0x1112_1314_1516_1718)
        #expect(message.optionalDouble == 987.25)
        #expect(message.optionalBool == true)
    }
}
