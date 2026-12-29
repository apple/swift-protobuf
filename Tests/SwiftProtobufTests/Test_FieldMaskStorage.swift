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

    @Test func fieldMaskOnInlineRootAndSharedParentWithBoxedInlineSubmessage() throws {
        // 1. FieldMask merge & trim directly on an inline-stored root message (`Google_Protobuf_Timestamp`).
        var tsDst = Google_Protobuf_Timestamp.with {
            $0.seconds = 100
            $0.nanos = 456
        }
        let tsSrc = Google_Protobuf_Timestamp.with {
            $0.seconds = 999
            $0.nanos = 789
        }
        try tsDst.merge(from: tsSrc, fieldMask: .init(protoPaths: ["seconds"]))
        #expect(tsDst.seconds == 999)
        #expect(tsDst.nanos == 456)

        let tsSnapshot = tsDst
        let tsChanged = tsDst.trim(keeping: .init(protoPaths: ["seconds"]))
        #expect(tsChanged)
        #expect(tsDst.seconds == 999)
        #expect(tsDst.nanos == 0)
        #expect(tsSnapshot.nanos == 456)
        let tsSecondTrim = tsDst.trim(keeping: .init(protoPaths: ["seconds"]))
        #expect(!tsSecondTrim)

        // 2. CoW isolation when trimming and merging a shared heap-backed parent (`Google_Protobuf_FileOptions`)
        // containing a boxed inline submessage (`features: Google_Protobuf_FeatureSet`, `InlineStorage_T40`).
        var parent = Google_Protobuf_FileOptions.with {
            $0.javaPackage = "com.example"
            $0.features = .with {
                $0.fieldPresence = .explicit
                $0.enumType = .closed
            }
        }
        let parentSnapshot = parent
        let parentStorageBefore = storageID(parent)

        let parentChanged = parent.trim(keeping: .init(protoPaths: ["features.field_presence"]))
        #expect(parentChanged)
        #expect(storageID(parent) != parentStorageBefore)
        #expect(!parent.hasJavaPackage)
        #expect(parent.features.fieldPresence == .explicit)
        #expect(!parent.features.hasEnumType)
        // Snapshot and its boxed inline submessage must remain untouched.
        #expect(parentSnapshot.javaPackage == "com.example")
        #expect(parentSnapshot.features.fieldPresence == .explicit)
        #expect(parentSnapshot.features.enumType == .closed)

        // Merging a subfield into a shared parent with a boxed inline submessage also isolates the snapshot.
        let mergeSnapshot = parent
        let mergeSrc = Google_Protobuf_FileOptions.with {
            $0.features = .with {
                $0.enumType = .open
            }
        }
        try parent.merge(from: mergeSrc, fieldMask: .init(protoPaths: ["features.enum_type"]))
        #expect(parent.features.fieldPresence == .explicit)
        #expect(parent.features.enumType == .open)
        #expect(!mergeSnapshot.features.hasEnumType)
    }

    @Test func fieldMaskMergeDeepRecursiveHeapExtensionsIteratively() throws {
        // Build a 250-level chain of recursive heap-backed message extensions (`singular_message_ext`)
        // inside `singular_message` so `merge(from:fieldMask:)` exercises `mergeAllPresentExtensions`'s
        // iterative worklist without unbounded stack recursion.
        let depth = 250
        func buildHeapChain(leafInt32: Int32?, leafInt64: Int64?, offset: Int) -> SwiftProtoTesting_Fuzz_Message {
            var node = SwiftProtoTesting_Fuzz_Message()
            if let leafInt32 { node.singularInt32 = leafInt32 }
            if let leafInt64 { node.singularInt64 = leafInt64 }
            for level in (0..<depth).reversed() {
                var parent = SwiftProtoTesting_Fuzz_Message()
                if leafInt32 != nil {
                    parent.singularInt32 = Int32(level + offset)
                } else {
                    parent.singularInt64 = Int64(level + offset)
                }
                parent.SwiftProtoTesting_Fuzz_singularMessageExt = node
                node = parent
            }
            return node
        }
        func teardownHeapChain(_ root: inout SwiftProtoTesting_Fuzz_Message) {
            for _ in 0..<depth {
                let next = root.SwiftProtoTesting_Fuzz_singularMessageExt
                root.clearSwiftProtoTesting_Fuzz_singularMessageExt()
                root = next
            }
        }

        var src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = buildHeapChain(leafInt32: 777, leafInt64: nil, offset: 0)
        }
        var dst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = buildHeapChain(leafInt32: nil, leafInt64: 888, offset: 1000)
        }
        // Tear down iteratively so debug-mode recursive deinit does not overflow 512 KB Darwin worker stacks.
        defer {
            var s = src.singularMessage
            src.clearSingularMessage()
            teardownHeapChain(&s)
            var d = dst.singularMessage
            dst.clearSingularMessage()
            teardownHeapChain(&d)
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: ["singular_message"]))

        var cursor = dst.singularMessage
        for level in 0..<depth {
            #expect(cursor.singularInt32 == Int32(level))
            #expect(cursor.singularInt64 == Int64(level + 1000))
            cursor = cursor.SwiftProtoTesting_Fuzz_singularMessageExt
        }
        #expect(cursor.singularInt32 == 777)
        #expect(cursor.singularInt64 == 888)
    }

    @Test func fieldMaskMergeDeepRecursiveInlineExtensionsIteratively() throws {
        // Build a 250-level chain of recursive inline-backed (`InlineStorage_T0`) extensible messages
        // (`SwiftProtoTesting_TestAllExtensions`) attached to `Fuzz_Message.singularMessage` to verify
        // `PendingFieldMaskMerge.rare` merges deep inline extension graphs in O(1) native stack depth.
        let rootInlineExt = SwiftProtobuf.ExtensionSchema(
            schema: "\0\u{7e}\u{7}\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{1c}\0test.fuzz_root_inline_ext_m1",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllExtensions.messageSchema) }
        )
        let nestedInlineExt = SwiftProtobuf.ExtensionSchema(
            schema: "\0\u{7f}\u{7}\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{1c}\0test.inline_recursive_ext_m2",
            extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllExtensions.messageSchema) }
        )

        let depth = 250
        func buildInlineChain(leafInt32: Int32?, leafInt64: Int64?, offset: Int) -> SwiftProtoTesting_TestAllExtensions
        {
            var node = SwiftProtoTesting_TestAllExtensions()
            if let leafInt32 { node.SwiftProtoTesting_optionalInt32Extension = leafInt32 }
            if let leafInt64 { node.SwiftProtoTesting_optionalInt64Extension = leafInt64 }
            for level in (0..<depth).reversed() {
                var parent = SwiftProtoTesting_TestAllExtensions()
                if leafInt32 != nil {
                    parent.SwiftProtoTesting_optionalInt32Extension = Int32(level + offset)
                } else {
                    parent.SwiftProtoTesting_optionalInt64Extension = Int64(level + offset)
                }
                parent._protobuf_uniqueExtensionStorage().updateValue(of: nestedInlineExt, to: node)
                node = parent
            }
            return node
        }
        func teardownInlineChain(_ root: inout SwiftProtoTesting_TestAllExtensions) {
            for _ in 0..<depth {
                let next: SwiftProtoTesting_TestAllExtensions = root._protobuf_extensionStorage().value(
                    of: nestedInlineExt,
                    default: SwiftProtoTesting_TestAllExtensions()
                )
                root._protobuf_uniqueExtensionStorage().clearValue(of: nestedInlineExt)
                root = next
            }
        }

        var src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: rootInlineExt,
                to: buildInlineChain(leafInt32: 777, leafInt64: nil, offset: 0)
            )
        }
        var dst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: rootInlineExt,
                to: buildInlineChain(leafInt32: nil, leafInt64: 888, offset: 1000)
            )
        }
        // Tear down iteratively so debug-mode recursive deinit does not overflow 512 KB Darwin worker stacks.
        defer {
            var s: SwiftProtoTesting_TestAllExtensions = src.singularMessage._protobuf_extensionStorage().value(
                of: rootInlineExt,
                default: SwiftProtoTesting_TestAllExtensions()
            )
            src.singularMessage._protobuf_uniqueExtensionStorage().clearValue(of: rootInlineExt)
            teardownInlineChain(&s)
            var d: SwiftProtoTesting_TestAllExtensions = dst.singularMessage._protobuf_extensionStorage().value(
                of: rootInlineExt,
                default: SwiftProtoTesting_TestAllExtensions()
            )
            dst.singularMessage._protobuf_uniqueExtensionStorage().clearValue(of: rootInlineExt)
            teardownInlineChain(&d)
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: ["singular_message"]))

        var cursor: SwiftProtoTesting_TestAllExtensions = dst.singularMessage._protobuf_extensionStorage().value(
            of: rootInlineExt,
            default: SwiftProtoTesting_TestAllExtensions()
        )
        for level in 0..<depth {
            #expect(cursor.SwiftProtoTesting_optionalInt32Extension == Int32(level))
            #expect(cursor.SwiftProtoTesting_optionalInt64Extension == Int64(level + 1000))
            cursor = cursor._protobuf_extensionStorage().value(
                of: nestedInlineExt,
                default: SwiftProtoTesting_TestAllExtensions()
            )
        }
        #expect(cursor.SwiftProtoTesting_optionalInt32Extension == 777)
        #expect(cursor.SwiftProtoTesting_optionalInt64Extension == 888)

        // Verify merging a source that carries BOTH extensions and unknown fields preserves both
        // (regression test ensuring `uniqueRareStorage()` is not CoW-detached after enqueuing `.rare`).
        var bothSrcInline = SwiftProtoTesting_TestAllExtensions()
        bothSrcInline.SwiftProtoTesting_optionalInt32Extension = 42
        bothSrcInline.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x09]))
        let bothSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext = 99
            $0.singularMessage.unknownFields.append(protobufData: Data([0x98, 0x06, 0x05]))
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(of: rootInlineExt, to: bothSrcInline)
        }
        var bothDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage.SwiftProtoTesting_Fuzz_singularInt64Ext = 11
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: rootInlineExt,
                to: SwiftProtoTesting_TestAllExtensions()
            )
        }
        try bothDst.merge(from: bothSrc, fieldMask: .init(protoPaths: ["singular_message"]))
        #expect(bothDst.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext == 99)
        #expect(bothDst.singularMessage.SwiftProtoTesting_Fuzz_singularInt64Ext == 11)
        #expect(bothDst.singularMessage.unknownFields.data == Data([0x98, 0x06, 0x05]))
        let mergedInline: SwiftProtoTesting_TestAllExtensions = bothDst.singularMessage._protobuf_extensionStorage()
            .value(
                of: rootInlineExt,
                default: SwiftProtoTesting_TestAllExtensions()
            )
        #expect(mergedInline.SwiftProtoTesting_optionalInt32Extension == 42)
        #expect(mergedInline.unknownFields.data == Data([0xF8, 0x07, 0x09]))
    }

    @Test func fieldMaskMergeRepeatedInlineMessageExtensions() throws {
        let repeatedForeignInlineExt = SwiftProtobuf.ExtensionSchema(
            schema: "\0\u{7c}\u{7}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{b}\u{1c}\0test.fuzz_repeated_foreign_m",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_ForeignMessage.messageSchema) }
        )
        let repeatedExtensibleInlineExt = SwiftProtobuf.ExtensionSchema(
            schema: "\0\u{7d}\u{7}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{b}\u{1c}\0test.fuzz_repeated_ext_m_ext",
            extendedMessageResolver: { SwiftProtoTesting_Fuzz_Message.messageSchema },
            submessageOrEnumResolver: { .message(SwiftProtoTesting_TestAllExtensions.messageSchema) }
        )
        #expect(!SwiftProtoTesting_ForeignMessage.messageSchema.isHeapBacked)
        #expect(!SwiftProtoTesting_TestAllExtensions.messageSchema.isHeapBacked)

        var dstExtElem = SwiftProtoTesting_TestAllExtensions()
        dstExtElem.SwiftProtoTesting_optionalInt32Extension = 1
        var srcExtElem1 = SwiftProtoTesting_TestAllExtensions()
        srcExtElem1.SwiftProtoTesting_optionalInt32Extension = 2
        srcExtElem1.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x09]))
        var srcExtElem2 = SwiftProtoTesting_TestAllExtensions()
        srcExtElem2.SwiftProtoTesting_optionalInt64Extension = 3

        var dst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: repeatedForeignInlineExt,
                to: [
                    SwiftProtoTesting_ForeignMessage.with {
                        $0.c = 10
                        $0.d = 20
                    }
                ]
            )
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: repeatedExtensibleInlineExt,
                to: [dstExtElem]
            )
        }
        let dstSnapshot = dst
        let src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: repeatedForeignInlineExt,
                to: [
                    SwiftProtoTesting_ForeignMessage.with { $0.c = 30 },
                    SwiftProtoTesting_ForeignMessage.with {
                        $0.c = 40
                        $0.d = 50
                    },
                ]
            )
            $0.singularMessage._protobuf_uniqueExtensionStorage().updateValue(
                of: repeatedExtensibleInlineExt,
                to: [srcExtElem1, srcExtElem2]
            )
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: ["singular_message"]))

        let mergedForeign: [SwiftProtoTesting_ForeignMessage] = dst.singularMessage._protobuf_extensionStorage().value(
            of: repeatedForeignInlineExt,
            default: []
        )
        #expect(mergedForeign.map(\.c) == [10, 30, 40])
        #expect(mergedForeign.map(\.d) == [20, 0, 50])

        let mergedExtensible: [SwiftProtoTesting_TestAllExtensions] = dst.singularMessage._protobuf_extensionStorage()
            .value(of: repeatedExtensibleInlineExt, default: [])
        #expect(mergedExtensible.count == 3)
        #expect(mergedExtensible[0].SwiftProtoTesting_optionalInt32Extension == 1)
        #expect(mergedExtensible[1].SwiftProtoTesting_optionalInt32Extension == 2)
        #expect(mergedExtensible[1].unknownFields.data == Data([0xF8, 0x07, 0x09]))
        #expect(mergedExtensible[2].SwiftProtoTesting_optionalInt64Extension == 3)

        // CoW isolation: snapshot keeps only the original single element.
        let snapshotForeign: [SwiftProtoTesting_ForeignMessage] = dstSnapshot.singularMessage
            ._protobuf_extensionStorage()
            .value(of: repeatedForeignInlineExt, default: [])
        #expect(snapshotForeign.map(\.c) == [10])
    }
}

#endif
