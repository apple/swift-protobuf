// Sources/SwiftProtobuf/MessageStorage+ModifyHelpers.swift - Out-of-line helpers for `_modify`
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Out-of-line runtime helpers shared by `MessageStorage`'s in-place `_modify` entry points. Kept in a separate file
/// from `MessageStorage.swift` so that targets which never use `_modify` do not link them in per-file builds, and
/// separate from `MessageStorage+Modify.swift` so that the client-inlined wrappers are never pulled into the runtime
/// object archive.
///
// -----------------------------------------------------------------------------

extension MessageStorage {
    @inline(__always)
    private func prepareSlot(at offset: Int, hasBit: HasBit) -> (UnsafeMutableRawPointer, Bool) {
        let needsInit = !isPresent(hasBit: hasBit)
        if needsInit {
            _ = updatePresence(hasBit: hasBit, willBeSet: true)
        }
        return (rawPointer(at: offset), needsInit)
    }

    @usableFromInline @inline(never)
    static func prepareMutableRepeatedSlot(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit
    ) -> (UnsafeMutableRawPointer, Bool) {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        let offset = storage.withSchema { $0.byteOffset(ofRepeatedFieldAtIndex: index) }
        return storage.prepareSlot(at: offset, hasBit: hasBit)
    }

    @usableFromInline @inline(never)
    static func prepareMutableMapSlot(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit
    ) -> (UnsafeMutableRawPointer, Bool) {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        let offset = storage.withSchema { $0.byteOffset(ofMapFieldAtIndex: index) }
        return storage.prepareSlot(at: offset, hasBit: hasBit)
    }

    @usableFromInline @inline(never)
    static func prepareMutableMessageSlot(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit
    ) -> (UnsafeMutableRawPointer, Bool) {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        let offset = storage.withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        return storage.prepareSlot(at: offset, hasBit: hasBit)
    }

    @usableFromInline @inline(never)
    func clearEmptySlot(at pointer: UnsafeMutableRawPointer, hasBit: HasBit, stride: Int) {
        zeroOut(pointer: pointer, count: stride)
        _ = updatePresence(hasBit: hasBit, willBeSet: false)
    }

    @usableFromInline @inline(never)
    static func prepareMutableWeakField(
        _ storage: inout MessageStorage,
        fieldNumber: Int,
        hasBit: HasBit
    ) -> UnsafeMutableRawPointer {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        guard let field = storage.withSchema({ $0[fieldNumber: UInt32(fieldNumber)] }) else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        let offset = storage.withSchema { $0.byteOffset(of: field) }
        let pointer = storage.rawPointer(at: offset)
        if !storage.isPresent(hasBit: hasBit) {
            let submessageSchema = storage.messageSchema(for: field)
            switch field.fieldMode.cardinality {
            case .map:
                submessageSchema.invokeWitness(.mapInitialize(pointer: pointer))
            default:
                submessageSchema.invokeWitness(.slotMessageInitializeDefault(pointer: pointer))
            }
            _ = storage.updatePresence(hasBit: hasBit, willBeSet: true)
        }
        return pointer
    }

    @usableFromInline @inline(never)
    func clearWeakField(fieldNumber: Int, hasBit: HasBit) {
        withSchema { schema in
            guard let field = schema[fieldNumber: UInt32(fieldNumber)] else { return }
            let offset = schema.byteOffset(of: field)
            _ = updatePresence(hasBit: hasBit, willBeSet: false)
            MutableMessageStorageView.deinitializeRawField(field, at: rawPointer(at: offset), schema: schema)
            let stride: Int
            switch field.fieldMode.cardinality {
            case .array:
                stride = MemoryLayout<RepeatedFieldForLayout>.stride
            case .map:
                stride = MemoryLayout<MapFieldForLayout>.stride
            default:
                stride = MemoryLayout<SingularMessageFieldForLayout>.stride
            }
            zeroOut(at: offset, count: stride)
        }
    }

    @usableFromInline @inline(never)
    static func prepareMutableOneofMessageSlot(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        oneofPresence: OneofPresence
    ) -> (UnsafeMutableRawPointer, Bool) {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        let offset = storage.withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        let oldFieldNumber = storage.updatePopulatedOneofMember(oneofPresence)
        let needsInit = oldFieldNumber != oneofPresence.fieldNumber
        if needsInit && oldFieldNumber != 0 {
            storage.clearPreviousOneofMember(fieldNumber: oldFieldNumber)
        }
        return (storage.rawPointer(at: offset), needsInit)
    }

    @usableFromInline @inline(never)
    static func prepareMutableOneofWeakMessageSlot(
        _ storage: inout MessageStorage,
        fieldNumber: Int,
        oneofPresence: OneofPresence
    ) -> UnsafeMutableRawPointer {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
        guard let field = storage.withSchema({ $0[fieldNumber: UInt32(fieldNumber)] }) else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        let offset = storage.withSchema { $0.byteOffset(of: field) }
        let pointer = storage.rawPointer(at: offset)
        let oldFieldNumber = storage.updatePopulatedOneofMember(oneofPresence)
        if oldFieldNumber != oneofPresence.fieldNumber {
            if oldFieldNumber != 0 {
                storage.clearPreviousOneofMember(fieldNumber: oldFieldNumber)
            }
            storage.messageSchema(for: field).invokeWitness(.slotMessageInitializeDefault(pointer: pointer))
        }
        return pointer
    }
}
