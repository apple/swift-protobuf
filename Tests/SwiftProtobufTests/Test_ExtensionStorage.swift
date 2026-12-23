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
/// Tests that extension values are kept sorted by field number and that extension storage is only allocated once an
/// extension is set or decoded.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

private typealias MessageType = SwiftProtoTesting_TestAllExtensions

/// Returns the field numbers of the extensions stored in the given message, in storage order.
private func storedFieldNumbers(_ message: MessageType) -> [UInt32] {
    message._protobuf_extensionStorage().fieldNumbers
}

/// Returns a value indicating whether the given message still uses the shared empty extension storage (i.e., it has
/// never allocated its own).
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

        // Decoding fields that aren't known extensions keeps them as unknown fields in rare storage
        // without allocating an extension entries buffer.
        let unknownOnly = try MessageType(serializedBytes: [8, 1])
        #expect(!unknownOnly._protobuf_extensionStorage().hasAllocatedExtensionEntries)
        #expect(storedFieldNumbers(unknownOnly).isEmpty)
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

    @Test func clearingUnsetExtensionDoesNotAllocateStorageOrCopy() {
        var fresh = MessageType()
        let initialStorage = fresh._protobuf_messageStorage(accessToken: MessageStorageToken())
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Clearing an unset extension leaves both default MessageStorage and shared empty
        // ExtensionStorage untouched.
        fresh.clearSwiftProtoTesting_optionalInt32Extension()
        fresh.clearSwiftProtoTesting_optionalStringExtension()
        fresh.clearSwiftProtoTesting_optionalNestedMessageExtension()
        #expect(
            ObjectIdentifier(fresh._protobuf_messageStorage(accessToken: MessageStorageToken()))
                == ObjectIdentifier(initialStorage)
        )
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Clearing an unset extension on a shared message with another extension set avoids CoW.
        var populated = MessageType()
        populated.SwiftProtoTesting_optionalInt32Extension = 42
        let populatedStorage = populated._protobuf_messageStorage(accessToken: MessageStorageToken())
        var sharedCopy = populated
        sharedCopy.clearSwiftProtoTesting_optionalStringExtension()
        #expect(
            ObjectIdentifier(sharedCopy._protobuf_messageStorage(accessToken: MessageStorageToken()))
                == ObjectIdentifier(populatedStorage)
        )
        #expect(sharedCopy.SwiftProtoTesting_optionalInt32Extension == 42)

        // Clearing an actually-set extension triggers CoW and removes only from the copy.
        sharedCopy.clearSwiftProtoTesting_optionalInt32Extension()
        #expect(
            ObjectIdentifier(sharedCopy._protobuf_messageStorage(accessToken: MessageStorageToken()))
                != ObjectIdentifier(populatedStorage)
        )
        #expect(!sharedCopy.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(populated.SwiftProtoTesting_optionalInt32Extension == 42)
    }

    @Test func autoclosureDefaultIsNotEvaluatedWhenExtensionIsSet() {
        var message = MessageType()
        message.SwiftProtoTesting_optionalStringExtension = "present"
        message.SwiftProtoTesting_optionalInt32Extension = 7
        message.SwiftProtoTesting_optionalNestedEnumExtension = .bar
        message.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 99 }

        let storage = message._protobuf_extensionStorage()
        var evalCount = 0

        let str = storage.value(
            of: SwiftProtoTesting_Extensions_optional_string_extension,
            default: {
                evalCount += 1
                return "fallback"
            }()
        )
        let intVal = storage.value(
            of: SwiftProtoTesting_Extensions_optional_int32_extension,
            default: {
                evalCount += 1
                return Int32(-1)
            }()
        )
        let enumVal: SwiftProtoTesting_TestAllTypes.NestedEnum = storage.value(
            of: SwiftProtoTesting_Extensions_optional_nested_enum_extension,
            default: {
                evalCount += 1
                return .foo
            }()
        )
        let msgVal: SwiftProtoTesting_TestAllTypes.NestedMessage = storage.value(
            of: SwiftProtoTesting_Extensions_optional_nested_message_extension,
            default: {
                evalCount += 1
                return SwiftProtoTesting_TestAllTypes.NestedMessage()
            }()
        )
        #expect(str == "present")
        #expect(intVal == 7)
        #expect(enumVal == .bar)
        #expect(msgVal.bb == 99)
        #expect(evalCount == 0)

        // Unset extension evaluates the default closure exactly once.
        let unsetVal = storage.value(
            of: SwiftProtoTesting_Extensions_optional_bytes_extension,
            default: {
                evalCount += 1
                return Data([0xAA])
            }()
        )
        #expect(unsetVal == Data([0xAA]))
        #expect(evalCount == 1)
    }

    @Test func inlineStorageHandlesHeapAllocatedStringsDataMessagesAndArrays() throws {
        let longString = String(repeating: "SwiftProtobufInlineStorage!", count: 10)
        let longData = Data(repeating: 0x5A, count: 128)

        var message = MessageType()
        message.SwiftProtoTesting_optionalStringExtension = longString
        message.SwiftProtoTesting_optionalBytesExtension = longData
        message.SwiftProtoTesting_optionalNestedMessageExtension.bb = 123
        message.SwiftProtoTesting_repeatedInt32Extension.append(contentsOf: [10, 20, 30])
        message.SwiftProtoTesting_repeatedStringExtension.append(longString)
        message.SwiftProtoTesting_repeatedBytesExtension.append(longData)
        message.SwiftProtoTesting_repeatedNestedMessageExtension.append(.with { $0.bb = 456 })
        message.SwiftProtoTesting_repeatedNestedEnumExtension.append(.baz)

        // Mutate in place via `_modify` after inline storage.
        message.SwiftProtoTesting_optionalStringExtension.append("!")
        message.SwiftProtoTesting_optionalBytesExtension.append(0xFF)
        message.SwiftProtoTesting_optionalNestedMessageExtension.bb = 124

        let bytes: [UInt8] = try message.serializedBytes()
        let decoded = try MessageType(serializedBytes: bytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(decoded == message)
        #expect(decoded.SwiftProtoTesting_optionalStringExtension == longString + "!")
        #expect(decoded.SwiftProtoTesting_optionalBytesExtension == longData + Data([0xFF]))
        #expect(decoded.SwiftProtoTesting_optionalNestedMessageExtension.bb == 124)
        #expect(decoded.SwiftProtoTesting_repeatedInt32Extension == [10, 20, 30])
        #expect(decoded.SwiftProtoTesting_repeatedStringExtension == [longString])
        #expect(decoded.SwiftProtoTesting_repeatedBytesExtension == [longData])
        #expect(decoded.SwiftProtoTesting_repeatedNestedMessageExtension.map(\.bb) == [456])
        #expect(decoded.SwiftProtoTesting_repeatedNestedEnumExtension == [.baz])
    }

    @Test func allSubmessagesAreInitializedChecksRequiredExtensions() {
        var message = MessageType()
        // Non-required submessage extension keeps the message initialized.
        message.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 1 }
        #expect(message.isInitialized)

        // Uninitialized singular required submessage extension fails `isInitialized`.
        message.SwiftProtoTesting_TestRequired_single = SwiftProtoTesting_TestRequired()
        #expect(!message.isInitialized)

        message.SwiftProtoTesting_TestRequired_single = .with {
            $0.a = 1
            $0.b = 2
            $0.c = 3
        }
        #expect(message.isInitialized)

        // Uninitialized element in repeated required submessage extension fails `isInitialized`.
        message.SwiftProtoTesting_TestRequired_multi = [
            .with {
                $0.a = 1
                $0.b = 2
                $0.c = 3
            },
            SwiftProtoTesting_TestRequired(),
        ]
        #expect(!message.isInitialized)

        message.SwiftProtoTesting_TestRequired_multi[1] = .with {
            $0.a = 4
            $0.b = 5
            $0.c = 6
        }
        #expect(message.isInitialized)
    }

    @Test func heapFallbackHandlesOversizedNonPODAndPODValues() {
        final class DeinitTracker {
            let onDeinit: () -> Void
            init(onDeinit: @escaping () -> Void) { self.onDeinit = onDeinit }
            deinit { onDeinit() }
        }

        struct OversizedNonPOD {
            var a: String
            var b: String
            var tracker: DeinitTracker
        }

        struct OversizedPOD: BitwiseCopyable, Equatable {
            var a: UInt64
            var b: UInt64
            var c: UInt64
            var d: UInt64
        }

        // Pointer storage must always fit within `InlineStorage` on both 32-bit and 64-bit targets.
        #expect(MemoryLayout<UnsafeMutableRawPointer>.size <= MemoryLayout<ExtensionValueStorage.InlineStorage>.size)
        #expect(
            MemoryLayout<UnsafeMutableRawPointer>.alignment
                <= MemoryLayout<ExtensionValueStorage.InlineStorage>.alignment
        )

        // Standard protobuf extension value types fit inline; oversized types take the heap fallback.
        #expect(ExtensionValueStorage.isStoredInline(Int64.self))
        #expect(ExtensionValueStorage.isStoredInline(String.self))
        #expect(ExtensionValueStorage.isStoredInline(Data.self))
        #expect(ExtensionValueStorage.isStoredInline([Int32].self))
        #expect(ExtensionValueStorage.isStoredInline(SwiftProtoTesting_TestAllTypes.self))
        #expect(!ExtensionValueStorage.isStoredInline(OversizedNonPOD.self))
        #expect(!ExtensionValueStorage.isStoredInline(OversizedPOD.self))

        let schema = SwiftProtoTesting_Extensions_optional_int32_extension

        // Exercise POD oversized value through init, read, and clean deallocation.
        let podInput = OversizedPOD(a: 1, b: 2, c: 3, d: 4)
        var podBox = ExtensionValueStorage(schema: schema, value: podInput)
        #expect(podBox.value(as: OversizedPOD.self) == podInput)
        let podTaken = podBox.takeAndDeallocateForTesting(as: OversizedPOD.self)
        #expect(podTaken == podInput)

        // Exercise non-POD oversized value through init, read, in-place mutation, take/put, and ARC cleanup.
        var tracker1Freed = false
        var tracker2Freed = false
        do {
            var box = ExtensionValueStorage(
                schema: schema,
                value: OversizedNonPOD(
                    a: String(repeating: "alpha", count: 8),
                    b: String(repeating: "beta", count: 8),
                    tracker: DeinitTracker { tracker1Freed = true }
                )
            )
            #expect(box.value(as: OversizedNonPOD.self).a == String(repeating: "alpha", count: 8))
            box.withUnsafeMutablePointerToValue(as: OversizedNonPOD.self) { ptr in
                ptr.pointee.a.append("!")
            }
            #expect(box.value(as: OversizedNonPOD.self).a == String(repeating: "alpha", count: 8) + "!")

            var moved = box.takeValue(as: OversizedNonPOD.self)
            #expect(!tracker1Freed)
            moved.b.append("?")
            moved.tracker = DeinitTracker { tracker2Freed = true }
            #expect(tracker1Freed)
            box.putValue(moved)

            let final = box.takeAndDeallocateForTesting(as: OversizedNonPOD.self)
            #expect(final.a == String(repeating: "alpha", count: 8) + "!")
            #expect(final.b == String(repeating: "beta", count: 8) + "?")
            #expect(!tracker2Freed)
        }
        #expect(tracker2Freed)
    }

    @Test func messageStorageHeaderFitsInTwoWords() {
        #expect(MemoryLayout<MessageStorageHeader>.size == 2 * MemoryLayout<AnyObject>.stride)
    }

    @Test func nestedCopyOnWriteSharesRareStorageAcrossRegularFieldMutations() {
        var original = SwiftProtoTesting_TestAllTypes()
        original.optionalInt32 = 1
        original.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x01]))

        var copy = original
        let originalRareID = ObjectIdentifier(original._protobuf_extensionStorage())
        // Mutating a regular field copies `MessageStorage` but shares `RareStorage`.
        copy.optionalInt32 = 2
        #expect(
            ObjectIdentifier(copy._protobuf_messageStorage(accessToken: MessageStorageToken()))
                != ObjectIdentifier(original._protobuf_messageStorage(accessToken: MessageStorageToken()))
        )
        #expect(ObjectIdentifier(copy._protobuf_extensionStorage()) == originalRareID)
        #expect(copy.unknownFields.data == original.unknownFields.data)

        // Mutating `unknownFields` on `copy` triggers nested CoW on `RareStorage` without affecting `original`.
        copy.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x02]))
        let copyRareID = ObjectIdentifier(copy._protobuf_extensionStorage())
        #expect(copyRareID != originalRareID)
        #expect(original.unknownFields.data == Data([0xF8, 0x07, 0x01]))
        #expect(copy.unknownFields.data == Data([0xF8, 0x07, 0x01, 0xF8, 0x07, 0x02]))

        // Subsequent mutations to a uniquely referenced `RareStorage` happen in place without reallocation.
        copy.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x03]))
        #expect(ObjectIdentifier(copy._protobuf_extensionStorage()) == copyRareID)
        #expect(!copy._protobuf_extensionStorage().hasAllocatedExtensionEntries)
    }

    @Test func nestedCopyOnWriteSharesExtensionsAndIsolatesOnExtensionMutation() {
        var original = SwiftProtoTesting_TestFieldOrderings()
        original.myInt = 10
        original.SwiftProtoTesting_myExtensionInt = 42
        original.SwiftProtoTesting_myExtensionString = "shared"
        original.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x01]))

        let originalRareID = ObjectIdentifier(original._protobuf_extensionStorage())
        var copy = original
        copy.myInt = 20

        // `MessageStorage` diverged, but `RareStorage` is still shared with zero allocations.
        #expect(
            ObjectIdentifier(copy._protobuf_messageStorage(accessToken: MessageStorageToken()))
                != ObjectIdentifier(original._protobuf_messageStorage(accessToken: MessageStorageToken()))
        )
        #expect(ObjectIdentifier(copy._protobuf_extensionStorage()) == originalRareID)

        // Equal regular fields restore O(1) equality with shared `RareStorage`.
        copy.myInt = 10
        #expect(copy == original)
        #expect(copy.hashValue == original.hashValue)

        // Mutating an extension on `copy` triggers nested CoW on `RareStorage`.
        copy.SwiftProtoTesting_myExtensionInt = 99
        let copyRareID = ObjectIdentifier(copy._protobuf_extensionStorage())
        #expect(copyRareID != originalRareID)
        #expect(original.SwiftProtoTesting_myExtensionInt == 42)
        #expect(copy.SwiftProtoTesting_myExtensionInt == 99)
        #expect(copy.SwiftProtoTesting_myExtensionString == "shared")
        #expect(copy.unknownFields.data == Data([0xF8, 0x07, 0x01]))

        // Subsequent extension mutations on unique `RareStorage` reuse it in place.
        copy.SwiftProtoTesting_myExtensionString = "updated"
        #expect(ObjectIdentifier(copy._protobuf_extensionStorage()) == copyRareID)
    }

    @Test func emptyUnknownFieldsAssignmentIsNoOpOnFreshMessage() {
        var fresh = MessageType()
        let initialStorageID = ObjectIdentifier(fresh._protobuf_messageStorage(accessToken: MessageStorageToken()))
        fresh.unknownFields = UnknownStorage()
        #expect(
            ObjectIdentifier(fresh._protobuf_messageStorage(accessToken: MessageStorageToken())) == initialStorageID
        )
        #expect(usesSharedEmptyExtensionStorage(fresh))

        // Clearing non-empty unknown fields via assignment isolates and equals an unallocated message.
        var populated = MessageType()
        populated.unknownFields.append(protobufData: Data([8, 1]))
        var cleared = populated
        cleared.unknownFields = UnknownStorage()
        #expect(populated.unknownFields.data == Data([8, 1]))
        #expect(cleared.unknownFields.data.isEmpty)
        #expect(cleared == fresh)
        #expect(cleared.hashValue == fresh.hashValue)
    }

    @Test func decodingUnknownEnumExtensionValuesReusesUniqueRareStorage() throws {
        var msg = MessageType()
        msg.SwiftProtoTesting_optionalInt32Extension = 1
        let rareID = ObjectIdentifier(msg._protobuf_extensionStorage())

        // Field 21 (optional_nested_enum_extension, varint tag 0xA8 0x01) with unknown values 99, 100
        // and field 51 (repeated_nested_enum_extension, packed tag 0x9A 0x03) with valid .foo (1) and unknown 101.
        let wire: [UInt8] = [0xA8, 0x01, 0x63, 0xA8, 0x01, 0x64, 0x9A, 0x03, 0x02, 0x01, 0x65]
        try msg.merge(serializedBytes: wire, extensions: SwiftProtoTesting_Unittest_Extensions)

        #expect(ObjectIdentifier(msg._protobuf_extensionStorage()) == rareID)
        #expect(msg.SwiftProtoTesting_optionalInt32Extension == 1)
        #expect(msg.SwiftProtoTesting_repeatedNestedEnumExtension == [.foo])
        #expect(msg.unknownFields.data == Data([0xA8, 0x01, 0x63, 0xA8, 0x01, 0x64, 0x9A, 0x03, 0x01, 0x65]))
    }
}
