// Tests/SwiftProtobufTests/Test_ExtensionStorage.swift - Tests for extension storage internals
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that extension values are kept sorted by field number and that extension storage is only
/// allocated once an extension is set or decoded.
///
// -----------------------------------------------------------------------------

import Foundation
@_spi(ForGeneratedCodeOnly) import SwiftProtobuf
import Testing

private typealias MessageType = SwiftProtoTesting_TestAllExtensions

/// Returns the field numbers of the extensions stored in the given message, in storage order.
private func storedFieldNumbers(_ message: MessageType) -> [UInt32] {
    message._protobuf_extensionStorage().fieldNumbers
}

/// Returns a value indicating whether the given message still uses the shared empty extension
/// storage (i.e., it has never allocated its own).
private func usesSharedEmptyExtensionStorage(_ message: MessageType) -> Bool {
    message._protobuf_extensionStorage() === MessageType()._protobuf_extensionStorage()
}

@Suite struct Test_ExtensionStorage {
    @Test func outOfOrderInsertsAreKeptSorted() throws {
        var outOfOrder = MessageType()
        outOfOrder.SwiftProtoTesting_optionalStringExtension = "a"
        outOfOrder.SwiftProtoTesting_repeatedInt32Extension = [1, 2]
        outOfOrder.SwiftProtoTesting_optionalInt32Extension = 5
        outOfOrder.SwiftProtoTesting_optionalFixed32Extension = 7
        outOfOrder.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 3 }
        #expect(storedFieldNumbers(outOfOrder) == [1, 7, 14, 18, 31])

        var inOrder = MessageType()
        inOrder.SwiftProtoTesting_optionalInt32Extension = 5
        inOrder.SwiftProtoTesting_optionalFixed32Extension = 7
        inOrder.SwiftProtoTesting_optionalStringExtension = "a"
        inOrder.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 3 }
        inOrder.SwiftProtoTesting_repeatedInt32Extension = [1, 2]
        #expect(storedFieldNumbers(inOrder) == [1, 7, 14, 18, 31])

        // Serialization emits fields in field number order regardless of insertion order.
        let outOfOrderBytes: [UInt8] = try outOfOrder.serializedBytes()
        let inOrderBytes: [UInt8] = try inOrder.serializedBytes()
        #expect(outOfOrderBytes == inOrderBytes)
        #expect(outOfOrderBytes.first == 8)  // Field 1, varint.
        #expect(outOfOrder.textFormatString() == inOrder.textFormatString())
        #expect(try outOfOrder.jsonString() == inOrder.jsonString())

        // Equality and hashing don't depend on insertion order.
        #expect(outOfOrder == inOrder)
        #expect(outOfOrder.hashValue == inOrder.hashValue)

        let decoded = try MessageType(
            serializedBytes: outOfOrderBytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(storedFieldNumbers(decoded) == [1, 7, 14, 18, 31])
        #expect(decoded == outOfOrder)
    }

    @Test func overwritingAValueReplacesIt() {
        var message = MessageType()
        message.SwiftProtoTesting_optionalInt32Extension = 1
        message.SwiftProtoTesting_optionalStringExtension = "first"
        message.SwiftProtoTesting_repeatedStringExtension = ["x"]

        // Overwrite the last, first, and middle entries.
        message.SwiftProtoTesting_repeatedStringExtension = ["y", "z"]
        message.SwiftProtoTesting_optionalInt32Extension = 2
        message.SwiftProtoTesting_optionalStringExtension = "second"
        message.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 1 }
        message.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 2 }

        #expect(storedFieldNumbers(message) == [1, 14, 18, 44])
        #expect(message.SwiftProtoTesting_optionalInt32Extension == 2)
        #expect(message.SwiftProtoTesting_optionalStringExtension == "second")
        #expect(message.SwiftProtoTesting_optionalNestedMessageExtension.bb == 2)
        #expect(message.SwiftProtoTesting_repeatedStringExtension == ["y", "z"])
    }

    @Test func clearingValuesRemovesThem() {
        var message = MessageType()
        message.SwiftProtoTesting_optionalInt32Extension = 1
        message.SwiftProtoTesting_optionalStringExtension = "a"
        message.SwiftProtoTesting_repeatedInt32Extension = [1]
        message.SwiftProtoTesting_optionalBoolExtension = true

        message.clearSwiftProtoTesting_optionalStringExtension()
        #expect(storedFieldNumbers(message) == [1, 13, 31])
        #expect(!message.hasSwiftProtoTesting_optionalStringExtension)

        // Clearing a value that isn't present is a no-op.
        message.clearSwiftProtoTesting_optionalStringExtension()
        #expect(storedFieldNumbers(message) == [1, 13, 31])

        // Setting a repeated extension to an empty array clears it.
        message.SwiftProtoTesting_repeatedInt32Extension = []
        #expect(storedFieldNumbers(message) == [1, 13])

        message.clearSwiftProtoTesting_optionalInt32Extension()
        message.clearSwiftProtoTesting_optionalBoolExtension()
        #expect(storedFieldNumbers(message).isEmpty)
        #expect(message == MessageType())

        // Re-inserting after clearing everything works.
        message.SwiftProtoTesting_optionalStringExtension = "b"
        message.SwiftProtoTesting_optionalInt32Extension = 3
        #expect(storedFieldNumbers(message) == [1, 14])
    }

    @Test func manyOutOfOrderInsertsAndRemovalsKeepValuesSorted() {
        // Insert enough values in descending field number order that the storage grows several
        // times and every insert shifts the existing values.
        var message = MessageType()
        message.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]
        message.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 1 }]
        message.SwiftProtoTesting_repeatedStringExtension = ["a", "b"]
        message.SwiftProtoTesting_repeatedInt32Extension = [1, 2, 3]
        message.SwiftProtoTesting_optionalNestedEnumExtension = .baz
        message.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 2 }
        message.SwiftProtoTesting_optionalBytesExtension = Data([1, 2])
        message.SwiftProtoTesting_optionalStringExtension = "s"
        message.SwiftProtoTesting_optionalBoolExtension = true
        message.SwiftProtoTesting_optionalDoubleExtension = 1.5
        message.SwiftProtoTesting_optionalFixed64Extension = 8
        message.SwiftProtoTesting_optionalFixed32Extension = 7
        message.SwiftProtoTesting_optionalUint32Extension = 3
        message.SwiftProtoTesting_optionalInt32Extension = 1
        let allFieldNumbers: [UInt32] = [1, 3, 7, 8, 12, 13, 14, 15, 18, 21, 31, 44, 48, 51]
        #expect(storedFieldNumbers(message) == allFieldNumbers)

        // Removing values from the front, middle, and end of a copy doesn't affect the original.
        var copy = message
        copy.clearSwiftProtoTesting_optionalInt32Extension()
        copy.clearSwiftProtoTesting_optionalStringExtension()
        copy.SwiftProtoTesting_repeatedNestedEnumExtension = []
        copy.SwiftProtoTesting_repeatedNestedMessageExtension[0].bb = 3
        copy.SwiftProtoTesting_optionalBytesExtension = Data([3])
        #expect(storedFieldNumbers(copy) == [3, 7, 8, 12, 13, 15, 18, 21, 31, 44, 48])
        #expect(storedFieldNumbers(message) == allFieldNumbers)
        #expect(message.SwiftProtoTesting_optionalInt32Extension == 1)
        #expect(message.SwiftProtoTesting_optionalStringExtension == "s")
        #expect(message.SwiftProtoTesting_repeatedNestedEnumExtension == [.foo, .bar])
        #expect(message.SwiftProtoTesting_repeatedNestedMessageExtension[0].bb == 1)
        #expect(message.SwiftProtoTesting_optionalBytesExtension == Data([1, 2]))

        // The values that remain in the copy are intact.
        #expect(copy.SwiftProtoTesting_optionalUint32Extension == 3)
        #expect(copy.SwiftProtoTesting_optionalDoubleExtension == 1.5)
        #expect(copy.SwiftProtoTesting_optionalNestedMessageExtension.bb == 2)
        #expect(copy.SwiftProtoTesting_optionalNestedEnumExtension == .baz)
        #expect(copy.SwiftProtoTesting_repeatedInt32Extension == [1, 2, 3])
        #expect(copy.SwiftProtoTesting_repeatedStringExtension == ["a", "b"])
        #expect(copy.SwiftProtoTesting_repeatedNestedMessageExtension[0].bb == 3)

        // Re-inserting removed values puts them back in order.
        copy.SwiftProtoTesting_optionalStringExtension = "t"
        copy.SwiftProtoTesting_optionalInt32Extension = 4
        #expect(storedFieldNumbers(copy) == [1, 3, 7, 8, 12, 13, 14, 15, 18, 21, 31, 44, 48])
        #expect(copy != message)
    }

    @Test func unallocatedAndEmptyAllocatedStorageAreEqual() {
        let unallocated = MessageType()
        var emptyAllocated = MessageType()
        emptyAllocated.SwiftProtoTesting_optionalInt32Extension = 1
        emptyAllocated.clearSwiftProtoTesting_optionalInt32Extension()
        #expect(usesSharedEmptyExtensionStorage(unallocated))
        #expect(!usesSharedEmptyExtensionStorage(emptyAllocated))

        #expect(unallocated == emptyAllocated)
        #expect(emptyAllocated == unallocated)
        #expect(unallocated.hashValue == emptyAllocated.hashValue)
        #expect(Set([unallocated, emptyAllocated]).count == 1)

        var nonEmpty = MessageType()
        nonEmpty.SwiftProtoTesting_optionalInt32Extension = 1
        #expect(unallocated != nonEmpty)
        #expect(nonEmpty != unallocated)
        #expect(emptyAllocated != nonEmpty)
    }

    @Test func storagesWithDifferentFieldNumbersAreNotEqual() {
        var lhs = MessageType()
        lhs.SwiftProtoTesting_optionalInt32Extension = 1
        lhs.SwiftProtoTesting_optionalInt64Extension = 2
        var rhs = MessageType()
        rhs.SwiftProtoTesting_optionalInt32Extension = 1
        rhs.SwiftProtoTesting_optionalUint32Extension = 2
        #expect(lhs != rhs)

        rhs.clearSwiftProtoTesting_optionalUint32Extension()
        rhs.SwiftProtoTesting_optionalInt64Extension = 3
        #expect(lhs != rhs)
        rhs.SwiftProtoTesting_optionalInt64Extension = 2
        #expect(lhs == rhs)
        #expect(lhs.hashValue == rhs.hashValue)
    }

    @Test func repeatedMessageAndEnumExtensionsCompareAndHash() {
        var lhs = MessageType()
        lhs.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 1 }, .with { $0.bb = 2 }]
        lhs.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]
        lhs.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 3 }
        lhs.SwiftProtoTesting_optionalNestedEnumExtension = .baz

        var rhs = MessageType()
        rhs.SwiftProtoTesting_optionalNestedEnumExtension = .baz
        rhs.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 3 }
        rhs.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]
        rhs.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 1 }, .with { $0.bb = 2 }]
        #expect(lhs == rhs)
        #expect(lhs.hashValue == rhs.hashValue)

        var differentMessageElement = rhs
        differentMessageElement.SwiftProtoTesting_repeatedNestedMessageExtension[1].bb = 4
        #expect(lhs != differentMessageElement)

        var differentEnumElement = rhs
        differentEnumElement.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .baz]
        #expect(lhs != differentEnumElement)

        var differentEnumCount = rhs
        differentEnumCount.SwiftProtoTesting_repeatedNestedEnumExtension.append(.foo)
        #expect(lhs != differentEnumCount)

        var differentSubmessage = rhs
        differentSubmessage.SwiftProtoTesting_optionalNestedMessageExtension.bb = 5
        #expect(lhs != differentSubmessage)
    }

    @Test func messagesWithoutExtensionsDoNotAllocateStorage() throws {
        let fresh = MessageType()
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Reading extensions doesn't allocate.
        #expect(fresh.SwiftProtoTesting_optionalInt32Extension == 0)
        #expect(!fresh.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(fresh.SwiftProtoTesting_repeatedInt32Extension.isEmpty)
        #expect(fresh.SwiftProtoTesting_optionalNestedMessageExtension.bb == 0)
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Serializing, comparing, and hashing a message with no extensions doesn't allocate either.
        let bytes: [UInt8] = try fresh.serializedBytes()
        #expect(bytes.isEmpty)
        _ = fresh.textFormatString()
        _ = try fresh.jsonString()
        _ = fresh.hashValue
        #expect(fresh == MessageType())
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Decoding fields that aren't known extensions keeps them as unknown fields without
        // allocating extension storage.
        let unknownOnly = try MessageType(serializedBytes: [8, 1])
        #expect(usesSharedEmptyExtensionStorage(unknownOnly))
        #expect(unknownOnly.unknownFields.data == Data([8, 1]))

        // Decoding a known extension allocates the storage.
        let decoded = try MessageType(serializedBytes: [8, 1], extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(!usesSharedEmptyExtensionStorage(decoded))
        #expect(decoded.SwiftProtoTesting_optionalInt32Extension == 1)

        let fromText = try MessageType(
            textFormatString: "[swift_proto_testing.optional_int32_extension]: 2",
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(fromText.SwiftProtoTesting_optionalInt32Extension == 2)

        // Messages without extension ranges never allocate extension storage.
        var plain = SwiftProtoTesting_TestAllTypes()
        plain.optionalInt32 = 1
        let plainCopy = try SwiftProtoTesting_TestAllTypes(serializedBytes: try plain.serializedBytes() as [UInt8])
        #expect(plainCopy == plain)
    }

    @Test func copyOnWriteIsolatesExtensionStorage() {
        // Copy of a message whose storage was never allocated.
        let original = MessageType()
        var copy = original
        copy.SwiftProtoTesting_optionalInt32Extension = 1
        #expect(!original.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(usesSharedEmptyExtensionStorage(original))
        #expect(copy.SwiftProtoTesting_optionalInt32Extension == 1)
        #expect(MessageType().SwiftProtoTesting_optionalInt32Extension == 0)

        // Copy of a message with allocated storage.
        var populated = MessageType()
        populated.SwiftProtoTesting_optionalStringExtension = "a"
        populated.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 1 }]
        var populatedCopy = populated
        populatedCopy.SwiftProtoTesting_optionalStringExtension = "b"
        populatedCopy.SwiftProtoTesting_repeatedNestedMessageExtension[0].bb = 2
        populatedCopy.SwiftProtoTesting_optionalInt32Extension = 3
        #expect(populated.SwiftProtoTesting_optionalStringExtension == "a")
        #expect(populated.SwiftProtoTesting_repeatedNestedMessageExtension[0].bb == 1)
        #expect(!populated.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(storedFieldNumbers(populated) == [14, 48])
        #expect(storedFieldNumbers(populatedCopy) == [1, 14, 48])

        // Clearing in a copy doesn't affect the original.
        var clearedCopy = populated
        clearedCopy.clearSwiftProtoTesting_optionalStringExtension()
        #expect(populated.hasSwiftProtoTesting_optionalStringExtension)
        #expect(!clearedCopy.hasSwiftProtoTesting_optionalStringExtension)

        // Copy of a message whose storage is allocated but empty.
        var emptyAllocated = MessageType()
        emptyAllocated.SwiftProtoTesting_optionalInt32Extension = 1
        emptyAllocated.clearSwiftProtoTesting_optionalInt32Extension()
        var emptyCopy = emptyAllocated
        emptyCopy.SwiftProtoTesting_optionalInt32Extension = 2
        #expect(!emptyAllocated.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(emptyCopy.SwiftProtoTesting_optionalInt32Extension == 2)
    }

    @Test func mergingExtensionsKeepsThemSorted() throws {
        var dest = MessageType()
        dest.SwiftProtoTesting_optionalStringExtension = "a"
        dest.SwiftProtoTesting_repeatedInt32Extension = [1]

        var source = MessageType()
        source.SwiftProtoTesting_optionalInt32Extension = 5
        source.SwiftProtoTesting_optionalFixed32Extension = 6
        source.SwiftProtoTesting_repeatedInt32Extension = [2]
        let sourceBytes: [UInt8] = try source.serializedBytes()

        try dest.merge(serializedBytes: sourceBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(storedFieldNumbers(dest) == [1, 7, 14, 31])
        #expect(dest.SwiftProtoTesting_repeatedInt32Extension == [1, 2])
        #expect(dest.SwiftProtoTesting_optionalInt32Extension == 5)
    }
}
