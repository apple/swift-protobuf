// Tests/SwiftProtobufTests/Test_FieldMaskStorage.swift - Storage-level FieldMask tests
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Storage-level tests for FieldMask operations covering lazy copy-on-write uniqueness in `trim(keeping:)` and
/// schema-compatibility guards during extension merging.
///
// -----------------------------------------------------------------------------

#if FieldMaskUtilities

import Foundation
@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf
import Testing

private func storageID(_ message: some Message) -> UnsafeRawPointer? {
    message._protobuf_heapStorage(accessToken: MessageStorageToken()).map {
        UnsafeRawPointer($0.toOpaque())
    }
}

/// Minimal self-contained `GeneratedMessage` with a single `int32 K = 1` field, avoiding any dependency on
/// `generated_swift_names_*.pb.swift` (which sanitizer CI strips before testing).
private struct KelvinMessage: @unchecked Sendable, GeneratedMessage {
    private static let _protobuf_messageSchemaString: StaticString = """
        \0\u{5}\0\0\u{1}\0\0\0\0\0\0\0\0\u{2}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\
        \u{1}\0\0\0\0\0\0\0\0\0\0\0\u{5}\u{1}\0K
        """
    private static let _protobuf_reflectionData: StaticString =
        "$\0\0\0\0?'L)\u{7}&p\u{1d}-`\u{15}Wp\u{1f}>3\rN%6c'\0\0"

    static let messageSchema = SwiftProtobuf.MessageSchema(
        schema: _protobuf_messageSchemaString,
        reflection: _protobuf_reflectionData,
        invokeWitness: SwiftProtobuf.MessageWitnesses<Self>.perform
    )

    var k: Int32 {
        get { _storage.value(at: 0, hasBit: (4, 1)) }
        set { _uniqueStorage().updateValue(at: 0, to: newValue, willBeSet: newValue != 0, hasBit: (4, 1)) }
    }

    init() { self._storage = Self.messageSchema.defaultStorage }

    private var _storage: SwiftProtobuf.MessageStorage
    private mutating func _uniqueStorage() -> SwiftProtobuf.MessageStorage {
        if !isKnownUniquelyReferenced(&_storage) { _storage = _storage.copy() }
        return _storage
    }
    func _protobuf_heapStorage(accessToken: SwiftProtobuf.MessageStorageToken) -> Swift.Unmanaged<Swift.AnyObject>? {
        Swift.Unmanaged<Swift.AnyObject>.passUnretained(_storage)
    }
    mutating func _protobuf_ensureUniqueHeapStorage(
        accessToken: SwiftProtobuf.MessageStorageToken
    ) -> Swift.Unmanaged<Swift.AnyObject>? {
        SwiftProtobuf.MessageStorage.ensureUnique(&_storage)
        return Swift.Unmanaged<Swift.AnyObject>.passUnretained(_storage)
    }
}

@Suite struct Test_FieldMaskStorage {
    @Test func trimAvoidsSpuriousCoWCopies() {
        // 1. Uniquely referenced message: trimming modifies in place at both root
        // and nested depths without cloning root or nested submessage storage.
        var unique = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 1
            $0.singularMessage = .with {
                $0.singularInt32 = 2
                $0.singularInt64 = 3
            }
            $0.singularGroup = .with {
                $0.groupField = 4
            }
        }
        let uniqueRootBefore = storageID(unique)
        let uniqueNestedBefore = storageID(unique.singularMessage)
        #expect(storageID(unique.singularGroup) == nil)

        let uniqueChanged = unique.trim(
            keeping: .init(protoPaths: ["singular_message.singular_int32", "singulargroup"])
        )
        #expect(uniqueChanged)
        #expect(!unique.hasSingularInt32)
        #expect(unique.singularMessage.singularInt32 == 2)
        #expect(!unique.singularMessage.hasSingularInt64)
        #expect(unique.singularGroup.groupField == 4)
        #expect(storageID(unique) == uniqueRootBefore)
        #expect(storageID(unique.singularMessage) == uniqueNestedBefore)
        #expect(storageID(unique.singularGroup) == nil)

        // 2. Shared message where trim makes no changes: returns false with zero CoW copies.
        var sharedNoOp = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 10
            }
        }
        let snapshotNoOp = sharedNoOp
        let noOpRootBefore = storageID(sharedNoOp)
        let noOpSubBefore = storageID(sharedNoOp.singularMessage)

        let noOpChanged = sharedNoOp.trim(
            keeping: .init(protoPaths: ["singular_message.singular_int32"])
        )
        #expect(!noOpChanged)
        #expect(storageID(sharedNoOp) == noOpRootBefore)
        #expect(storageID(sharedNoOp.singularMessage) == noOpSubBefore)
        #expect(snapshotNoOp.singularMessage.singularInt32 == 10)

        // 3. Shared message where trim modifies one nested subtree while another
        // present nested subtree needs no changes: only the modified path clones,
        // leaving the untouched sibling subtree shared and the snapshot isolated.
        var sharedPartial = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 10
                $0.singularInt64 = 20
            }
            $0.oneofMessage = .with {
                $0.singularInt32 = 30
            }
            $0.singularGroup = .with {
                $0.groupField = 40
            }
        }
        let snapshotPartial = sharedPartial
        let partialRootBefore = storageID(sharedPartial)
        let partialMsgBefore = storageID(sharedPartial.singularMessage)
        let partialOneofBefore = storageID(sharedPartial.oneofMessage)

        let partialChanged = sharedPartial.trim(
            keeping: .init(protoPaths: [
                "singular_message.singular_int32", "oneof_message.singular_int32", "singulargroup.group_field",
            ])
        )
        #expect(partialChanged)
        #expect(storageID(sharedPartial) != partialRootBefore)
        #expect(storageID(sharedPartial.singularMessage) != partialMsgBefore)
        #expect(storageID(sharedPartial.oneofMessage) == partialOneofBefore)
        #expect(sharedPartial.singularMessage.singularInt32 == 10)
        #expect(!sharedPartial.singularMessage.hasSingularInt64)
        #expect(sharedPartial.oneofMessage.singularInt32 == 30)
        #expect(sharedPartial.singularGroup.groupField == 40)
        #expect(snapshotPartial.singularMessage.singularInt64 == 20)

        // 4. DAG-shared submessage referenced by two fields on a uniquely-owned root
        // (plus dual-mutated sibling branches on a shared root) must isolate both
        // mutations and roll back `uniqueDepth` cleanly across sibling subtrees.
        let sharedBranch = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 101
            $0.singularInt64 = 202
        }
        var dagRoot = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = sharedBranch
            $0.oneofMessage = sharedBranch
        }
        let dagRootBefore = storageID(dagRoot)
        let dagChanged = dagRoot.trim(
            keeping: .init(protoPaths: ["singular_message.singular_int32", "oneof_message.singular_int64"])
        )
        #expect(dagChanged)
        #expect(storageID(dagRoot) == dagRootBefore)
        #expect(dagRoot.singularMessage.singularInt32 == 101)
        #expect(!dagRoot.singularMessage.hasSingularInt64)
        #expect(!dagRoot.oneofMessage.hasSingularInt32)
        #expect(dagRoot.oneofMessage.singularInt64 == 202)
        #expect(sharedBranch.singularInt32 == 101)
        #expect(sharedBranch.singularInt64 == 202)

        var dualShared = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 1
                $0.singularInt64 = 2
            }
            $0.oneofMessage = .with {
                $0.singularInt32 = 3
                $0.singularInt64 = 4
            }
        }
        let dualSnapshot = dualShared
        let dualChanged = dualShared.trim(
            keeping: .init(protoPaths: ["singular_message.singular_int32", "oneof_message.singular_int64"])
        )
        #expect(dualChanged)
        #expect(dualShared.singularMessage.singularInt32 == 1)
        #expect(!dualShared.singularMessage.hasSingularInt64)
        #expect(!dualShared.oneofMessage.hasSingularInt32)
        #expect(dualShared.oneofMessage.singularInt64 == 4)
        #expect(dualSnapshot.singularMessage.singularInt64 == 2)
        #expect(dualSnapshot.oneofMessage.singularInt32 == 3)
    }

    @Test func mergeHandlesConflictingExtensionSchemasSafely() throws {
        // Conflicting `ExtensionSchema` definitions at the same field numbers as
        // `singular_int32_ext` (1001) and `singular_message_ext` (1019) on
        // `SwiftProtoTesting_Fuzz_Message` (using `ExtensionSchema` directly so
        // this test compiles both with and without `-DREMOVE_LEGACY_EXTENSION_APIS`).
        let conflictSingularMsg1001 = SwiftProtobuf.ExtensionSchema(
            schema: "\0i\u{7}\0\0\u{40}\0\0\0\0\0\u{1}\0\u{b}*\0swift_proto_testing.fuzz.conflict_msg_1001",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_Fuzz_Message.messageSchema) }
        )
        let conflictRepeatedInt1001 = SwiftProtobuf.ExtensionSchema(
            schema: "\0i\u{7}\0\0\u{48}\0\0\0\0\0\0\0\u{5}*\0swift_proto_testing.fuzz.conflict_rep_1001",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema }
        )
        let conflictRepeatedEnum1001 = SwiftProtobuf.ExtensionSchema(
            schema: "\0i\u{7}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{e}*\0swift_proto_testing.fuzz.conflict_ren_1001",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .enum(SwiftProtoTesting_Fuzz_AnEnum.enumSchema) }
        )
        let conflictRepeatedMsg1001 = SwiftProtobuf.ExtensionSchema(
            schema: "\0i\u{7}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{b}*\0swift_proto_testing.fuzz.conflict_rmg_1001",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_Fuzz_Message.messageSchema) }
        )
        let conflictDifferentMsg1019 = SwiftProtobuf.ExtensionSchema(
            schema: "\0{\u{7}\0\0\u{40}\0\0\0\0\0\u{1}\0\u{b}*\0swift_proto_testing.fuzz.conflict_msg_1019",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllTypes.messageSchema) }
        )

        let mask = Google_Protobuf_FieldMask(protoPaths: ["singular_message"])

        // 1. POD Int32 in dest vs singular message in source at field 1001.
        var dst1 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext = 42
        }
        let src1 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: conflictSingularMsg1001,
                to: SwiftProtoTesting_Fuzz_Message.with { $0.singularInt32 = 99 }
            )
        }
        try dst1.merge(from: src1, fieldMask: mask)
        let merged1: SwiftProtoTesting_Fuzz_Message = dst1.singularMessage._protobuf_extensionStorage().value(
            of: conflictSingularMsg1001,
            default: SwiftProtoTesting_Fuzz_Message()
        )
        #expect(merged1.singularInt32 == 99)

        // 2. POD Int32 in dest vs repeated [Int32] in source at field 1001.
        var dst2 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext = 42
        }
        let src2 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: conflictRepeatedInt1001,
                to: [10, 20] as [Int32]
            )
        }
        try dst2.merge(from: src2, fieldMask: mask)
        let merged2: [Int32] = dst2.singularMessage._protobuf_extensionStorage().value(
            of: conflictRepeatedInt1001,
            default: []
        )
        #expect(merged2 == [10, 20])

        // 3. POD Int32 in dest vs repeated message in source at field 1001.
        var dst3 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext = 42
        }
        let src3 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: conflictRepeatedMsg1001,
                to: [SwiftProtoTesting_Fuzz_Message.with { $0.singularInt64 = 77 }]
            )
        }
        try dst3.merge(from: src3, fieldMask: mask)
        let merged3: [SwiftProtoTesting_Fuzz_Message] = dst3.singularMessage._protobuf_extensionStorage().value(
            of: conflictRepeatedMsg1001,
            default: []
        )
        #expect(merged3.map(\.singularInt64) == [77])

        // 4. Singular message of one schema (`Fuzz_Message`) in dest vs different
        // message schema (`TestAllTypes`) in source at field 1019.
        var dst4 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                $0.singularInt32 = 123
            }
        }
        let src4 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: conflictDifferentMsg1019,
                to: SwiftProtoTesting_TestAllTypes.with { $0.optionalString = "replaced" }
            )
        }
        try dst4.merge(from: src4, fieldMask: mask)
        let merged4: SwiftProtoTesting_TestAllTypes = dst4.singularMessage._protobuf_extensionStorage().value(
            of: conflictDifferentMsg1019,
            default: SwiftProtoTesting_TestAllTypes()
        )
        #expect(merged4.optionalString == "replaced")

        // 5. POD Int32 in dest vs repeated enum in source at field 1001.
        var dst5 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext = 42
        }
        let src5 = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: conflictRepeatedEnum1001,
                to: [SwiftProtoTesting_Fuzz_AnEnum.one, SwiftProtoTesting_Fuzz_AnEnum.two]
            )
        }
        try dst5.merge(from: src5, fieldMask: mask)
        let merged5: [SwiftProtoTesting_Fuzz_AnEnum] = dst5.singularMessage._protobuf_extensionStorage().value(
            of: conflictRepeatedEnum1001,
            default: []
        )
        #expect(merged5 == [.one, .two])
    }

    @Test func kelvinSignDoesNotMatchASCIIK() throws {
        // U+212A (KELVIN SIGN) is canonically equivalent to ASCII "K" in Swift String,
        // but protobuf field names match exact UTF-8 bytes.
        #expect(KelvinMessage.isPathValid("K"))
        #expect(!KelvinMessage.isPathValid("\u{212A}"))
        #expect(Google_Protobuf_FieldMask(protoPaths: ["K"]).isValid(for: KelvinMessage.self))
        #expect(!Google_Protobuf_FieldMask(protoPaths: ["\u{212A}"]).isValid(for: KelvinMessage.self))

        let kelvinSrc = KelvinMessage.with { $0.k = 42 }
        var kelvinDst = KelvinMessage.with { $0.k = 7 }
        try kelvinDst.merge(from: kelvinSrc, fieldMask: .init(protoPaths: ["\u{212A}"]))
        #expect(kelvinDst.k == 7)
        try kelvinDst.merge(from: kelvinSrc, fieldMask: .init(protoPaths: ["\u{212A}.bad", "K"]))
        #expect(kelvinDst.k == 42)
        let kelvinTrimmed = kelvinDst.trim(keeping: .init(protoPaths: ["\u{212A}"]))
        #expect(!kelvinTrimmed)
        #expect(kelvinDst.k == 42)
    }
}

#endif
