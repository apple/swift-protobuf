// Tests/SwiftProtobufTests/Test_EqualityAndHashing.swift - Tests for Message equality and hashing
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests equality and hashing fast paths in `Message` and `MessageStorage`,
/// including shared-storage identity, non-trivial fields, repeated enums and
/// messages, unknown fields, and extension storage.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import Testing

@Suite struct Test_EqualityAndHashing {
    @Test func sharedStorageAndEqualCopiesMatch() {
        var original = SwiftProtoTesting_TestAllTypes()
        original.optionalInt32 = 42
        original.optionalString = "hello"
        original.optionalBytes = Data([1, 2, 3])
        original.optionalNestedMessage = .with { $0.bb = 7 }
        original.repeatedNestedEnum = [.foo, .bar, .baz]
        original.repeatedNestedMessage = [.with { $0.bb = 1 }, .with { $0.bb = 2 }]

        // Shared storage (CoW copy) hits identity fast-path.
        let sharedCopy = original
        #expect(original == sharedCopy)
        #expect(original.hashValue == sharedCopy.hashValue)

        // Distinct storage with identical values exercises full comparison.
        var distinctCopy = original
        distinctCopy.optionalInt32 = 99
        distinctCopy.optionalInt32 = 42
        #expect(original == distinctCopy)
        #expect(original.hashValue == distinctCopy.hashValue)

        // Mutating repeated enum element breaks equality.
        var diffEnum = distinctCopy
        diffEnum.repeatedNestedEnum[1] = .foo
        #expect(original != diffEnum)

        // Mutating repeated message element breaks equality.
        var diffMsg = distinctCopy
        diffMsg.repeatedNestedMessage[1].bb = 99
        #expect(original != diffMsg)

        // Mutating repeated length breaks equality.
        var shorterMsg = distinctCopy
        shorterMsg.repeatedNestedMessage.removeLast()
        #expect(original != shorterMsg)
    }

    @Test func unknownFieldsAndEmptyExtensionsEqualityAndHash() throws {
        var msg1 = SwiftProtoTesting_TestAllExtensions()
        var msg2 = SwiftProtoTesting_TestAllExtensions()

        // Allocate extension storage on msg2 and then clear it so msg1 has nil extensionStorage
        // while msg2 has an allocated-but-empty ExtensionStorage.
        msg2.SwiftProtoTesting_optionalInt32Extension = 10
        msg2.clearSwiftProtoTesting_optionalInt32Extension()
        #expect(msg1 == msg2)
        #expect(msg1.hashValue == msg2.hashValue)

        // Unknown fields difference is detected in both directions.
        msg1.unknownFields.append(protobufData: Data([0x08, 0x01]))
        #expect(msg1 != msg2)
        #expect(msg2 != msg1)

        msg2.unknownFields.append(protobufData: Data([0x08, 0x01]))
        #expect(msg1 == msg2)
        #expect(msg1.hashValue == msg2.hashValue)
    }

    @Test func mapEqualityAndHashing() {
        var m1 = SwiftProtoTesting_TestMap()
        m1.mapStringString = ["a": "1", "b": "2"]
        m1.mapInt32ForeignMessage = [1: .with { $0.c = 10 }, 2: .with { $0.c = 20 }]

        var m2 = SwiftProtoTesting_TestMap()
        m2.mapStringString = ["b": "2", "a": "1"]
        m2.mapInt32ForeignMessage = [2: .with { $0.c = 20 }, 1: .with { $0.c = 10 }]

        #expect(m1 == m2)
        #expect(m1.hashValue == m2.hashValue)

        m2.mapInt32ForeignMessage[2]?.c = 21
        #expect(m1 != m2)
    }
}
