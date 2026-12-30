// Tests/SwiftProtobufTests/Test_ExtensionSchemaCompatibility.swift - Extension schema checks
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that `RareStorage` validates `ExtensionSchema` compatibility on reads, mutations, `_modify` slots, clears,
/// equality comparisons, and decode merges when two distinct extensions share a field number on the same extendee.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

private typealias ExtMessage = SwiftProtoTesting_TestAllExtensions
private typealias NestedMessage = SwiftProtoTesting_TestAllTypes.NestedMessage
private typealias NestedEnum = SwiftProtoTesting_TestAllTypes.NestedEnum

// MARK: - Conflicting ExtensionSchema fixtures

// Field 1 (`SwiftProtoTesting_Extensions_optional_int32_extension` is optional int32):
// - Structurally identical duplicate `optional int32`
private let ext1DuplicateInt32 = ExtensionSchema(
    schema: "\0\u{01}\0\0\0\u{40}\0\0\0\0\0\0\0\u{05}\u{0c}\0dup_ext1_i32",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting `optional string`
private let ext1String = ExtensionSchema(
    schema: "\0\u{01}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0c}\0alt_ext1_str",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting `optional sint32` (same Swift `Int32` representation, different wire type)
private let ext1SInt32 = ExtensionSchema(
    schema: "\0\u{01}\0\0\0\u{40}\0\0\0\0\0\0\0\u{11}\u{0d}\0alt_ext1_si32",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting `repeated int32` (same scalar type, different cardinality)
private let ext1RepeatedInt32 = ExtensionSchema(
    schema: "\0\u{01}\0\0\0\u{48}\0\0\0\0\0\0\0\u{05}\u{0c}\0alt_ext1_rep",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Structurally compatible `repeated int32 [packed = true]` at field 1
private let ext1PackedInt32 = ExtensionSchema(
    schema: "\0\u{01}\0\0\0\u{68}\0\0\0\0\0\0\0\u{05}\u{0d}\0alt_ext1_pack",
    extendedMessageResolver: { ExtMessage.messageSchema }
)

// Field 18 (`SwiftProtoTesting_Extensions_optional_nested_message_extension` is optional NestedMessage):
// - Conflicting `optional string`
private let ext18String = ExtensionSchema(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0d}\0alt_ext18_str",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting inline-backed submessage (`Google_Protobuf_Duration`)
private let ext18Duration = ExtensionSchema(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0b}\u{0d}\0alt_ext18_dur",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(Google_Protobuf_Duration.messageSchema) }
)
// - Conflicting heap-backed submessage (`SwiftProtoTesting_TestAllTypes`)
private let ext18HeapMessage = ExtensionSchema(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0b}\u{0d}\0alt_ext18_all",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllTypes.messageSchema) }
)
// - Conflicting group with the same `NestedMessage` schema
private let ext18Group = ExtensionSchema(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0a}\u{0d}\0alt_ext18_grp",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(NestedMessage.messageSchema) }
)
// - Structurally identical duplicate `optional NestedMessage`
private let ext18DuplicateNestedMessage = ExtensionSchema(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0b}\u{0d}\0dup_ext18_msg",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(NestedMessage.messageSchema) }
)

// Field 21 (`SwiftProtoTesting_Extensions_optional_nested_enum_extension` is optional NestedEnum):
// - Conflicting enum (`Google_Protobuf_Syntax`, where `.proto3` shares raw value `1` with `NestedEnum.foo`)
private let ext21SyntaxEnum = ExtensionSchema(
    schema: "\0\u{15}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0e}\u{0d}\0alt_ext21_syn",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .enum(Google_Protobuf_Syntax.enumSchema) }
)
// - Conflicting enum (`SwiftProtoTesting_ForeignEnum`)
private let ext21ForeignEnum = ExtensionSchema(
    schema: "\0\u{15}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0e}\u{0d}\0alt_ext21_for",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .enum(SwiftProtoTesting_ForeignEnum.enumSchema) }
)

// Field 31 (`SwiftProtoTesting_Extensions_repeated_int32_extension` is repeated int32):
// - Conflicting `optional string`
private let ext31String = ExtensionSchema(
    schema: "\0\u{1f}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0d}\0alt_ext31_str",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting `repeated string`
private let ext31RepeatedString = ExtensionSchema(
    schema: "\0\u{1f}\0\0\0\u{48}\0\0\0\0\0\0\0\u{09}\u{0e}\0alt_ext31_rstr",
    extendedMessageResolver: { ExtMessage.messageSchema }
)

// Field 48 (`SwiftProtoTesting_Extensions_repeated_nested_message_extension` is repeated NestedMessage):
// - Conflicting `optional string`
private let ext48String = ExtensionSchema(
    schema: "\0\u{30}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0d}\0alt_ext48_str",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
// - Conflicting `repeated TestAllTypes` (heap-backed submessage)
private let ext48RepeatedHeapMessage = ExtensionSchema(
    schema: "\0\u{30}\0\0\0\u{48}\0\0\0\0\0\u{01}\0\u{0b}\u{0e}\0alt_ext48_rall",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllTypes.messageSchema) }
)

// Field 51 (`SwiftProtoTesting_Extensions_repeated_nested_enum_extension` is repeated NestedEnum):
// - Conflicting `repeated ForeignEnum`
private let ext51RepeatedForeignEnum = ExtensionSchema(
    schema: "\0\u{33}\0\0\0\u{48}\0\0\0\0\0\u{01}\0\u{0e}\u{0e}\0alt_ext51_rfor",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .enum(SwiftProtoTesting_ForeignEnum.enumSchema) }
)
// - Conflicting `optional string`
private let ext51String = ExtensionSchema(
    schema: "\0\u{33}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0d}\0alt_ext51_str",
    extendedMessageResolver: { ExtMessage.messageSchema }
)

#if !REMOVE_LEGACY_EXTENSION_APIS
private let legacyExt1String = MessageExtension<OptionalExtensionField<ProtobufString>, ExtMessage>(
    schema: "\0\u{01}\0\0\0\u{40}\0\0\0\0\0\0\0\u{09}\u{0d}\0leg_ext1_str_",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
private let legacyExt1SInt32 = MessageExtension<OptionalExtensionField<ProtobufSInt32>, ExtMessage>(
    schema: "\0\u{01}\0\0\0\u{40}\0\0\0\0\0\0\0\u{11}\u{0d}\0leg_ext1_si32",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
private let legacyExt1RepeatedInt32 = MessageExtension<RepeatedExtensionField<ProtobufInt32>, ExtMessage>(
    schema: "\0\u{01}\0\0\0\u{48}\0\0\0\0\0\0\0\u{05}\u{0d}\0leg_ext1_ri32",
    extendedMessageResolver: { ExtMessage.messageSchema }
)
private let legacyExt18HeapMessage = MessageExtension<
    OptionalMessageExtensionField<SwiftProtoTesting_TestAllTypes>,
    ExtMessage
>(
    schema: "\0\u{12}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0b}\u{0d}\0leg_ext18_all",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllTypes.messageSchema) }
)
private let legacyExt21SyntaxEnum = MessageExtension<
    OptionalEnumExtensionField<Google_Protobuf_Syntax>,
    ExtMessage
>(
    schema: "\0\u{15}\0\0\0\u{40}\0\0\0\0\0\u{01}\0\u{0e}\u{0d}\0leg_ext21_syn",
    extendedMessageResolver: { ExtMessage.messageSchema },
    submessageOrEnumResolver: { .enum(Google_Protobuf_Syntax.enumSchema) }
)
#endif

@Suite struct Test_ExtensionSchemaCompatibility {
    @Test func schemaCompatibilityRules() {
        let int32Ext = SwiftProtoTesting_Extensions_optional_int32_extension
        let nestedMsgExt = SwiftProtoTesting_Extensions_optional_nested_message_extension
        let nestedEnumExt = SwiftProtoTesting_Extensions_optional_nested_enum_extension

        // Identity and structural equivalence.
        #expect(int32Ext.isCompatible(with: int32Ext))
        #expect(int32Ext.isCompatible(with: ext1DuplicateInt32))
        #expect(ext1DuplicateInt32.isCompatible(with: int32Ext))
        #expect(nestedMsgExt.isCompatible(with: ext18DuplicateNestedMessage))
        // Packed and unpacked repeated fields of the same scalar type share layout and compatibility.
        #expect(ext1RepeatedInt32.isCompatible(with: ext1PackedInt32))

        // Different field numbers are incompatible even with identical field types.
        #expect(!ext1String.isCompatible(with: ext18String))

        // Incompatible scalar types (including same Swift storage type with different wire type).
        #expect(!int32Ext.isCompatible(with: ext1String))
        #expect(!int32Ext.isCompatible(with: ext1SInt32))

        // Singular vs repeated of the same scalar type.
        #expect(!int32Ext.isCompatible(with: ext1RepeatedInt32))

        // Distinct submessage schemas and group vs message.
        #expect(!nestedMsgExt.isCompatible(with: ext18Duration))
        #expect(!nestedMsgExt.isCompatible(with: ext18HeapMessage))
        #expect(!ext18Duration.isCompatible(with: ext18HeapMessage))
        #expect(!nestedMsgExt.isCompatible(with: ext18Group))

        // Distinct enum schemas.
        #expect(!nestedEnumExt.isCompatible(with: ext21SyntaxEnum))
        #expect(!nestedEnumExt.isCompatible(with: ext21ForeignEnum))
        #expect(!ext21SyntaxEnum.isCompatible(with: ext21ForeignEnum))
    }

    @Test func conflictingScalarsInt32VsStringAndSInt32() {
        var msg = ExtMessage()
        msg.SwiftProtoTesting_optionalInt32Extension = 42

        // Reads and presence checks through incompatible schemas return defaults / false.
        let storage = msg._protobuf_extensionStorage()
        #expect(storage.hasValue(for: SwiftProtoTesting_Extensions_optional_int32_extension))
        #expect(storage.hasValue(for: ext1DuplicateInt32))
        #expect(storage.value(of: ext1DuplicateInt32, default: Int32(-1)) == 42)
        #expect(!storage.hasValue(for: ext1String))
        #expect(storage.value(of: ext1String, default: "fallback") == "fallback")
        #expect(!storage.hasValue(for: ext1SInt32))
        #expect(storage.value(of: ext1SInt32, default: Int32(-99)) == -99)

        // Clearing via incompatible schemas preserves the stored int32 extension without triggering CoW.
        let copy = msg
        let rareID = ObjectIdentifier(msg._protobuf_extensionStorage())
        msg._protobuf_clearExtensionValue(of: ext1String)
        msg._protobuf_clearExtensionValue(of: ext1SInt32)
        #expect(ObjectIdentifier(msg._protobuf_extensionStorage()) == rareID)
        #expect(msg.SwiftProtoTesting_optionalInt32Extension == 42)
        #expect(copy.SwiftProtoTesting_optionalInt32Extension == 42)

        // Even calling `clearValue(of:)` directly on unique storage preserves the conflicting extension.
        msg._protobuf_uniqueExtensionStorage().clearValue(of: ext1String)
        msg._protobuf_uniqueExtensionStorage().clearValue(of: ext1SInt32)
        #expect(msg.SwiftProtoTesting_optionalInt32Extension == 42)

        // Equality returns false across incompatible schemas at the same field number.
        var strMsg = ExtMessage()
        let longString = String(repeating: "conflicting-string-", count: 8)
        strMsg._protobuf_uniqueExtensionStorage().updateValue(of: ext1String, to: longString)
        #expect(msg != strMsg)
        #expect(strMsg != msg)

        var sintMsg = ExtMessage()
        sintMsg._protobuf_uniqueExtensionStorage().updateValue(of: ext1SInt32, to: Int32(42))
        #expect(msg != sintMsg)
        #expect(sintMsg != msg)

        // Structurally compatible distinct schemas compare equal and produce identical hashes.
        var dupMsg = ExtMessage()
        dupMsg._protobuf_uniqueExtensionStorage().updateValue(of: ext1DuplicateInt32, to: Int32(42))
        #expect(msg == dupMsg)
        #expect(msg.hashValue == dupMsg.hashValue)

        // Reading, clearing, and overwriting when a heap-backed String is stored in field 1.
        #expect(!strMsg.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(strMsg.SwiftProtoTesting_optionalInt32Extension == 0)
        strMsg.clearSwiftProtoTesting_optionalInt32Extension()
        #expect(strMsg._protobuf_extensionStorage().value(of: ext1String, default: "") == longString)

        // Overwriting replaces and cleanly deinitializes the old value without duplicate field numbers.
        strMsg.SwiftProtoTesting_optionalInt32Extension = 7
        #expect(strMsg._protobuf_extensionStorage().fieldNumbers == [1])
        #expect(strMsg.SwiftProtoTesting_optionalInt32Extension == 7)
        #expect(!strMsg._protobuf_extensionStorage().hasValue(for: ext1String))
    }

    @Test func conflictingSingularVsRepeatedAndModify() {
        // Field 1: optional int32 vs repeated int32.
        var msg = ExtMessage()
        msg.SwiftProtoTesting_optionalInt32Extension = 42

        #expect(!msg._protobuf_extensionStorage().hasValue(for: ext1RepeatedInt32))
        #expect(msg._protobuf_extensionStorage().value(of: ext1RepeatedInt32, default: [Int32]()) == [])

        // Setting an empty repeated array clears only compatible entries, leaving the singular int32 intact.
        msg._protobuf_uniqueExtensionStorage().updateValue(of: ext1RepeatedInt32, to: [Int32]())
        #expect(msg.SwiftProtoTesting_optionalInt32Extension == 42)

        // Equality between singular int32 and repeated int32 at field 1 is false.
        var repMsg = ExtMessage()
        repMsg._protobuf_uniqueExtensionStorage().updateValue(of: ext1RepeatedInt32, to: [Int32(42)])
        #expect(msg != repMsg)
        #expect(repMsg != msg)

        // Exercise `_modify` slot helpers on repeated extension over a conflicting singular entry.
        do {
            let storage = msg._protobuf_uniqueExtensionStorage()
            let slot = storage.lookupModifySlot(for: ext1RepeatedInt32)
            #expect(slot < 0)
            var values: [Int32] = storage.takeRepeated(at: slot)
            #expect(values.isEmpty)
            values.append(99)
            storage.finishModifyRepeated(values, of: ext1RepeatedInt32, slot: slot)
        }
        #expect(msg._protobuf_extensionStorage().fieldNumbers == [1])
        #expect(!msg.hasSwiftProtoTesting_optionalInt32Extension)
        #expect(msg._protobuf_extensionStorage().value(of: ext1RepeatedInt32, default: [Int32]()) == [99])

        // Field 31: conflicting optional string replaced via generated repeated `_modify` (`.append`),
        // with surrounding fields present to verify sorted order is preserved.
        var surrounded = ExtMessage()
        surrounded.SwiftProtoTesting_optionalInt32Extension = 1
        surrounded._protobuf_uniqueExtensionStorage().updateValue(
            of: ext31String,
            to: String(repeating: "overwrite-me-", count: 8)
        )
        surrounded.SwiftProtoTesting_repeatedStringExtension = ["tail"]
        #expect(surrounded._protobuf_extensionStorage().fieldNumbers == [1, 31, 44])
        #expect(
            !surrounded._protobuf_extensionStorage().hasValue(
                for: SwiftProtoTesting_Extensions_repeated_int32_extension
            )
        )
        #expect(surrounded.SwiftProtoTesting_repeatedInt32Extension.isEmpty)

        surrounded.SwiftProtoTesting_repeatedInt32Extension = []
        surrounded._protobuf_clearExtensionValue(of: SwiftProtoTesting_Extensions_repeated_int32_extension)
        #expect(surrounded._protobuf_extensionStorage().hasValue(for: ext31String))

        // Mutating operations on a conflicting repeated extension that leave the array empty preserve the stored entry.
        surrounded.SwiftProtoTesting_repeatedInt32Extension.removeAll()
        surrounded.SwiftProtoTesting_repeatedInt32Extension.append(contentsOf: [])
        #expect(surrounded._protobuf_extensionStorage().hasValue(for: ext31String))
        #expect(
            surrounded._protobuf_extensionStorage().value(of: ext31String, default: "")
                == String(repeating: "overwrite-me-", count: 8)
        )

        surrounded.SwiftProtoTesting_repeatedInt32Extension.append(123)
        #expect(surrounded._protobuf_extensionStorage().fieldNumbers == [1, 31, 44])
        #expect(surrounded.SwiftProtoTesting_repeatedInt32Extension == [123])
        #expect(!surrounded._protobuf_extensionStorage().hasValue(for: ext31String))
        #expect(surrounded.SwiftProtoTesting_optionalInt32Extension == 1)
        #expect(surrounded.SwiftProtoTesting_repeatedStringExtension == ["tail"])
    }

    @Test func conflictingSubmessagesInlineAndHeapBacked() {
        // Confirm we exercise both inline-backed (`NestedMessage`, `Duration`) and heap-backed (`TestAllTypes`).
        #expect(!NestedMessage.messageSchema.isHeapBacked)
        #expect(!Google_Protobuf_Duration.messageSchema.isHeapBacked)
        #expect(SwiftProtoTesting_TestAllTypes.messageSchema.isHeapBacked)

        var nestedHolder = ExtMessage()
        nestedHolder.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 11 }

        var durationHolder = ExtMessage()
        durationHolder._protobuf_uniqueExtensionStorage().updateValue(
            of: ext18Duration,
            to: Google_Protobuf_Duration.with {
                $0.seconds = 60
                $0.nanos = 500
            }
        )

        var heapHolder = ExtMessage()
        heapHolder._protobuf_uniqueExtensionStorage().updateValue(
            of: ext18HeapMessage,
            to: SwiftProtoTesting_TestAllTypes.with {
                $0.optionalInt32 = 77
                $0.optionalString = String(repeating: "heap-submessage-", count: 8)
                $0.repeatedInt32 = [1, 2, 3]
            }
        )

        // Reads through incompatible message schemas return defaults (both standard and weak-import getters).
        let nestedStorage = nestedHolder._protobuf_extensionStorage()
        #expect(!nestedStorage.hasValue(for: ext18Duration))
        #expect(!nestedStorage.hasValue(for: ext18HeapMessage))
        #expect(
            nestedStorage.value(of: ext18Duration, default: Google_Protobuf_Duration()) == Google_Protobuf_Duration()
        )
        #expect(
            (nestedStorage.messageValue(of: ext18Duration) as Google_Protobuf_Duration) == Google_Protobuf_Duration()
        )
        #expect(
            (nestedStorage.messageValue(of: ext18HeapMessage) as SwiftProtoTesting_TestAllTypes)
                == SwiftProtoTesting_TestAllTypes()
        )

        #expect(!heapHolder.hasSwiftProtoTesting_optionalNestedMessageExtension)
        #expect(heapHolder.SwiftProtoTesting_optionalNestedMessageExtension == NestedMessage())
        heapHolder.clearSwiftProtoTesting_optionalNestedMessageExtension()
        #expect(heapHolder._protobuf_extensionStorage().hasValue(for: ext18HeapMessage))

        // Equality returns false across distinct submessage types (no OOB comparison across different layouts).
        #expect(nestedHolder != durationHolder)
        #expect(durationHolder != nestedHolder)
        #expect(nestedHolder != heapHolder)
        #expect(heapHolder != nestedHolder)
        #expect(durationHolder != heapHolder)
        #expect(heapHolder != durationHolder)

        // Generated singular message `_modify` cleanly replaces a conflicting heap-backed submessage.
        var modifiedFromHeap = heapHolder
        modifiedFromHeap.SwiftProtoTesting_optionalNestedMessageExtension.bb = 55
        #expect(modifiedFromHeap._protobuf_extensionStorage().fieldNumbers == [18])
        #expect(modifiedFromHeap.SwiftProtoTesting_optionalNestedMessageExtension.bb == 55)
        #expect(!modifiedFromHeap._protobuf_extensionStorage().hasValue(for: ext18HeapMessage))
        #expect(heapHolder._protobuf_extensionStorage().hasValue(for: ext18HeapMessage))

        // `ensureWeakMessageModifySlot` cleanly replaces a conflicting heap-backed submessage in place.
        var weakModified = heapHolder
        do {
            let storage = weakModified._protobuf_uniqueExtensionStorage()
            let slot = storage.ensureWeakMessageModifySlot(
                for: SwiftProtoTesting_Extensions_optional_nested_message_extension
            )
            var sub: NestedMessage = storage.takeWeakMessage(at: slot)
            #expect(sub == NestedMessage())
            sub.bb = 88
            storage.finishModifyWeakMessage(sub, at: slot)
        }
        #expect(weakModified._protobuf_extensionStorage().fieldNumbers == [18])
        #expect(weakModified.SwiftProtoTesting_optionalNestedMessageExtension.bb == 88)
        #expect(!weakModified._protobuf_extensionStorage().hasValue(for: ext18HeapMessage))

        // Repeated distinct submessages at field 48.
        var repNested = ExtMessage()
        repNested.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 1 }]
        var repHeap = ExtMessage()
        repHeap._protobuf_uniqueExtensionStorage().updateValue(
            of: ext48RepeatedHeapMessage,
            to: [SwiftProtoTesting_TestAllTypes.with { $0.optionalString = String(repeating: "x", count: 64) }]
        )
        #expect(repNested != repHeap)
        #expect(repHeap != repNested)
        #expect(
            !repHeap._protobuf_extensionStorage().hasValue(
                for: SwiftProtoTesting_Extensions_repeated_nested_message_extension
            )
        )
        #expect(repHeap.SwiftProtoTesting_repeatedNestedMessageExtension.isEmpty)
        repHeap.SwiftProtoTesting_repeatedNestedMessageExtension = []
        repHeap._protobuf_clearExtensionValue(of: SwiftProtoTesting_Extensions_repeated_nested_message_extension)
        #expect(repHeap._protobuf_extensionStorage().hasValue(for: ext48RepeatedHeapMessage))

        repHeap.SwiftProtoTesting_repeatedNestedMessageExtension.append(.with { $0.bb = 9 })
        #expect(repHeap._protobuf_extensionStorage().fieldNumbers == [48])
        #expect(repHeap.SwiftProtoTesting_repeatedNestedMessageExtension.map(\.bb) == [9])
        #expect(!repHeap._protobuf_extensionStorage().hasValue(for: ext48RepeatedHeapMessage))
    }

    @Test func conflictingEnums() {
        // Field 21: `NestedEnum.foo` (raw 1) vs `Google_Protobuf_Syntax.proto3` (raw 1).
        var nestedEnumMsg = ExtMessage()
        nestedEnumMsg.SwiftProtoTesting_optionalNestedEnumExtension = .foo

        var syntaxEnumMsg = ExtMessage()
        syntaxEnumMsg._protobuf_uniqueExtensionStorage().updateValue(
            of: ext21SyntaxEnum,
            to: Google_Protobuf_Syntax.proto3
        )

        // Even with identical raw Int32 values (1 == 1), incompatible enum schemas do not match or compare equal.
        let nestedStorage = nestedEnumMsg._protobuf_extensionStorage()
        #expect(!nestedStorage.hasValue(for: ext21SyntaxEnum))
        #expect(nestedStorage.value(of: ext21SyntaxEnum, default: Google_Protobuf_Syntax.proto2) == .proto2)
        #expect(nestedStorage.enumValue(of: ext21SyntaxEnum, default: Google_Protobuf_Syntax.proto2) == .proto2)
        #expect(nestedEnumMsg != syntaxEnumMsg)
        #expect(syntaxEnumMsg != nestedEnumMsg)

        // Clearing via the other enum preserves the stored enum.
        syntaxEnumMsg.clearSwiftProtoTesting_optionalNestedEnumExtension()
        #expect(syntaxEnumMsg._protobuf_extensionStorage().hasValue(for: ext21SyntaxEnum))

        // Overwriting replaces cleanly.
        syntaxEnumMsg.SwiftProtoTesting_optionalNestedEnumExtension = .baz
        #expect(syntaxEnumMsg._protobuf_extensionStorage().fieldNumbers == [21])
        #expect(syntaxEnumMsg.SwiftProtoTesting_optionalNestedEnumExtension == .baz)
        #expect(!syntaxEnumMsg._protobuf_extensionStorage().hasValue(for: ext21SyntaxEnum))

        // Field 51: repeated NestedEnum vs repeated ForeignEnum.
        var repNestedEnum = ExtMessage()
        repNestedEnum.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]

        var repForeignEnum = ExtMessage()
        repForeignEnum._protobuf_uniqueExtensionStorage().updateValue(
            of: ext51RepeatedForeignEnum,
            to: [SwiftProtoTesting_ForeignEnum.foreignFoo, .foreignBar]
        )

        #expect(repNestedEnum != repForeignEnum)
        #expect(repForeignEnum != repNestedEnum)
        #expect(
            !repForeignEnum._protobuf_extensionStorage().hasValue(
                for: SwiftProtoTesting_Extensions_repeated_nested_enum_extension
            )
        )
        #expect(repForeignEnum.SwiftProtoTesting_repeatedNestedEnumExtension.isEmpty)
        repForeignEnum.SwiftProtoTesting_repeatedNestedEnumExtension = []
        repForeignEnum._protobuf_clearExtensionValue(of: SwiftProtoTesting_Extensions_repeated_nested_enum_extension)
        #expect(repForeignEnum._protobuf_extensionStorage().hasValue(for: ext51RepeatedForeignEnum))

        repForeignEnum.SwiftProtoTesting_repeatedNestedEnumExtension.append(.baz)
        #expect(repForeignEnum._protobuf_extensionStorage().fieldNumbers == [51])
        #expect(repForeignEnum.SwiftProtoTesting_repeatedNestedEnumExtension == [.baz])
        #expect(!repForeignEnum._protobuf_extensionStorage().hasValue(for: ext51RepeatedForeignEnum))
    }

    @Test func binaryDecodeMergeReplacesConflictingExtensions() throws {
        // 1. Repeated scalar (field 31): merge unpacked and packed repeated int32 over conflicting string / [string].
        var wireSource = ExtMessage()
        wireSource.SwiftProtoTesting_repeatedInt32Extension = [10, 20]
        let repScalarBytes: [UInt8] = try wireSource.serializedBytes()

        var scalarConflict = ExtMessage()
        scalarConflict._protobuf_uniqueExtensionStorage().updateValue(
            of: ext31String,
            to: String(repeating: "old-scalar-", count: 8)
        )
        try scalarConflict.merge(serializedBytes: repScalarBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(scalarConflict._protobuf_extensionStorage().fieldNumbers == [31])
        #expect(scalarConflict.SwiftProtoTesting_repeatedInt32Extension == [10, 20])
        #expect(!scalarConflict._protobuf_extensionStorage().hasValue(for: ext31String))

        var repStringConflict = ExtMessage()
        repStringConflict._protobuf_uniqueExtensionStorage().updateValue(
            of: ext31RepeatedString,
            to: ["a", "b"]
        )
        // Packed wire bytes for field 31 (tag (31 << 3) | 2 = 0xFA 0x01, len 2, values 30, 40).
        try repStringConflict.merge(
            serializedBytes: [0xFA, 0x01, 0x02, 0x1E, 0x28],
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(repStringConflict._protobuf_extensionStorage().fieldNumbers == [31])
        #expect(repStringConflict.SwiftProtoTesting_repeatedInt32Extension == [30, 40])
        #expect(!repStringConflict._protobuf_extensionStorage().hasValue(for: ext31RepeatedString))

        // 2. Repeated enum (field 51): merge repeated NestedEnum over conflicting repeated ForeignEnum and string.
        var enumSource = ExtMessage()
        enumSource.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar]
        let repEnumBytes: [UInt8] = try enumSource.serializedBytes()

        var enumConflict = ExtMessage()
        enumConflict._protobuf_uniqueExtensionStorage().updateValue(
            of: ext51RepeatedForeignEnum,
            to: [SwiftProtoTesting_ForeignEnum.foreignFoo]
        )
        try enumConflict.merge(serializedBytes: repEnumBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(enumConflict._protobuf_extensionStorage().fieldNumbers == [51])
        #expect(enumConflict.SwiftProtoTesting_repeatedNestedEnumExtension == [.foo, .bar])
        #expect(!enumConflict._protobuf_extensionStorage().hasValue(for: ext51RepeatedForeignEnum))

        var enumStringConflict = ExtMessage()
        enumStringConflict._protobuf_uniqueExtensionStorage().updateValue(of: ext51String, to: "not-an-enum")
        try enumStringConflict.merge(serializedBytes: repEnumBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(enumStringConflict._protobuf_extensionStorage().fieldNumbers == [51])
        #expect(enumStringConflict.SwiftProtoTesting_repeatedNestedEnumExtension == [.foo, .bar])

        // 3. Singular message (field 18): merge NestedMessage over conflicting heap-backed TestAllTypes and string.
        var singularMsgSource = ExtMessage()
        singularMsgSource.SwiftProtoTesting_optionalNestedMessageExtension = .with { $0.bb = 42 }
        let singularMsgBytes: [UInt8] = try singularMsgSource.serializedBytes()

        var msgConflict = ExtMessage()
        msgConflict._protobuf_uniqueExtensionStorage().updateValue(
            of: ext18HeapMessage,
            to: SwiftProtoTesting_TestAllTypes.with { $0.optionalString = String(repeating: "heap-", count: 8) }
        )
        try msgConflict.merge(serializedBytes: singularMsgBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(msgConflict._protobuf_extensionStorage().fieldNumbers == [18])
        #expect(msgConflict.SwiftProtoTesting_optionalNestedMessageExtension.bb == 42)
        #expect(!msgConflict._protobuf_extensionStorage().hasValue(for: ext18HeapMessage))

        // Failed singular message decode leaves the pre-existing conflicting entry intact.
        var failedMerge = ExtMessage()
        failedMerge._protobuf_uniqueExtensionStorage().updateValue(of: ext18String, to: "keep-me")
        // Field 18, length-delimited (tag (18 << 3) | 2 = 0x92 0x01), length 10, truncated payload.
        #expect(throws: (any Error).self) {
            try failedMerge.merge(
                serializedBytes: [0x92, 0x01, 0x0A, 0x08],
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
        }
        #expect(failedMerge._protobuf_extensionStorage().value(of: ext18String, default: "") == "keep-me")

        // Failed repeated message decode leaves the pre-existing conflicting entry intact.
        var failedRepMerge = ExtMessage()
        failedRepMerge._protobuf_uniqueExtensionStorage().updateValue(of: ext48String, to: "keep-rep")
        // Field 48, length-delimited (tag (48 << 3) | 2 = 0x82 0x03), length 10, truncated payload.
        #expect(throws: (any Error).self) {
            try failedRepMerge.merge(
                serializedBytes: [0x82, 0x03, 0x0A, 0x08],
                extensions: SwiftProtoTesting_Unittest_Extensions
            )
        }
        #expect(failedRepMerge._protobuf_extensionStorage().value(of: ext48String, default: "") == "keep-rep")

        // 4. Repeated message (field 48): merge repeated NestedMessage over conflicting string and repeated heap msg.
        var repMsgSource = ExtMessage()
        repMsgSource.SwiftProtoTesting_repeatedNestedMessageExtension = [.with { $0.bb = 7 }, .with { $0.bb = 8 }]
        let repMsgBytes: [UInt8] = try repMsgSource.serializedBytes()

        var repMsgConflict = ExtMessage()
        repMsgConflict._protobuf_uniqueExtensionStorage().updateValue(of: ext48String, to: "old-string")
        try repMsgConflict.merge(serializedBytes: repMsgBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(repMsgConflict._protobuf_extensionStorage().fieldNumbers == [48])
        #expect(repMsgConflict.SwiftProtoTesting_repeatedNestedMessageExtension.map(\.bb) == [7, 8])
        #expect(!repMsgConflict._protobuf_extensionStorage().hasValue(for: ext48String))

        var repHeapConflict = ExtMessage()
        repHeapConflict._protobuf_uniqueExtensionStorage().updateValue(
            of: ext48RepeatedHeapMessage,
            to: [SwiftProtoTesting_TestAllTypes.with { $0.optionalInt32 = 99 }]
        )
        try repHeapConflict.merge(serializedBytes: repMsgBytes, extensions: SwiftProtoTesting_Unittest_Extensions)
        #expect(repHeapConflict._protobuf_extensionStorage().fieldNumbers == [48])
        #expect(repHeapConflict.SwiftProtoTesting_repeatedNestedMessageExtension.map(\.bb) == [7, 8])
        #expect(!repHeapConflict._protobuf_extensionStorage().hasValue(for: ext48RepeatedHeapMessage))
    }

    #if !REMOVE_LEGACY_EXTENSION_APIS
    @Test func legacyMessageExtensionAPIsRespectSchemaCompatibility() {
        var msg = ExtMessage()
        msg.setExtensionValue(ext: SwiftProtoTesting_Extensions_optional_int32_extension, value: 42)

        #expect(!msg.hasExtensionValue(ext: legacyExt1String))
        #expect(msg.getExtensionValue(ext: legacyExt1String) == nil)
        #expect(!msg.hasExtensionValue(ext: legacyExt1SInt32))
        #expect(msg.getExtensionValue(ext: legacyExt1SInt32) == nil)
        #expect(!msg.hasExtensionValue(ext: legacyExt1RepeatedInt32))
        #expect(msg.getExtensionValue(ext: legacyExt1RepeatedInt32) == nil)

        // Clearing via conflicting legacy extensions leaves the stored int32 extension untouched.
        msg.clearExtensionValue(ext: legacyExt1String)
        msg.clearExtensionValue(ext: legacyExt1SInt32)
        msg.clearExtensionValue(ext: legacyExt1RepeatedInt32)
        #expect(msg.getExtensionValue(ext: SwiftProtoTesting_Extensions_optional_int32_extension) == 42)

        // Setting via conflicting legacy extension cleanly replaces it.
        msg.setExtensionValue(ext: legacyExt1String, value: "replaced")
        #expect(msg.getExtensionValue(ext: legacyExt1String) == "replaced")
        #expect(msg.getExtensionValue(ext: SwiftProtoTesting_Extensions_optional_int32_extension) == nil)
        #expect(!msg.hasExtensionValue(ext: SwiftProtoTesting_Extensions_optional_int32_extension))

        // Conflicting message and enum legacy extensions.
        msg.setExtensionValue(
            ext: SwiftProtoTesting_Extensions_optional_nested_message_extension,
            value: .with { $0.bb = 3 }
        )
        #expect(!msg.hasExtensionValue(ext: legacyExt18HeapMessage))
        #expect(msg.getExtensionValue(ext: legacyExt18HeapMessage) == nil)
        msg.clearExtensionValue(ext: legacyExt18HeapMessage)
        #expect(msg.getExtensionValue(ext: SwiftProtoTesting_Extensions_optional_nested_message_extension)?.bb == 3)

        msg.setExtensionValue(ext: SwiftProtoTesting_Extensions_optional_nested_enum_extension, value: .foo)
        #expect(!msg.hasExtensionValue(ext: legacyExt21SyntaxEnum))
        #expect(msg.getExtensionValue(ext: legacyExt21SyntaxEnum) == nil)
        msg.clearExtensionValue(ext: legacyExt21SyntaxEnum)
        #expect(msg.getExtensionValue(ext: SwiftProtoTesting_Extensions_optional_nested_enum_extension) == .foo)
    }
    #endif
}
