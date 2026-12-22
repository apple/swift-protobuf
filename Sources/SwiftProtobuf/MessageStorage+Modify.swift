// Sources/SwiftProtobuf/MessageStorage+Modify.swift - In-place `_modify` helpers
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Client-inlined prepare/finish helpers called by generated `_modify` accessors for repeated, map, and submessage
/// fields.
///
/// Generated `_modify` accessors call these plain non-coroutine helpers rather than delegating to a nested `_modify`
/// subscript on `MessageStorage`: Swift's SIL inliner does not inline nested `yield_once` coroutines, and spilling a
/// nested coroutine's 32-byte inline buffer plus resume pointer (40 bytes) exceeds Swift's 32-byte inline coroutine
/// frame and causes a heap allocation on every access.
///
/// Kept in a dedicated file containing only `@_alwaysEmitIntoClient @inline(__always)` functions so per-file static
/// archive builds never load unused weak-ODR definitions from `libSwiftProtobuf.a`.
///
// -----------------------------------------------------------------------------

extension MessageStorage {
    /// Ensures `storage` is uniquely referenced, prepares the slot for a repeated field, initializes an empty array if
    /// absent, and returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableRepeated<Element>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit,
        as type: [Element].Type = [Element].self
    ) -> UnsafeMutablePointer<[Element]> {
        let (raw, needsInit) = prepareMutableRepeatedSlot(&storage, atIndex: index, hasBit: hasBit)
        let pointer = raw.bindMemory(to: [Element].self, capacity: 1)
        if needsInit {
            pointer.initialize(to: [])
        }
        return pointer
    }

    /// Cleans up a repeated field slot after in-place mutation if the array was left empty.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishMutableRepeated<Element>(
        at pointer: UnsafeMutablePointer<[Element]>,
        hasBit: HasBit
    ) {
        if pointer.pointee.isEmpty {
            pointer.deinitialize(count: 1)
            clearEmptySlot(at: UnsafeMutableRawPointer(pointer), hasBit: hasBit, stride: MemoryLayout<[Element]>.stride)
        }
        withExtendedLifetime(self) {}
    }

    /// Cleans up a weakly-imported repeated message or enum field slot after in-place mutation if left empty.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishMutableWeakRepeated<Element>(
        at pointer: UnsafeMutablePointer<[Element]>,
        fieldNumber: Int,
        hasBit: HasBit
    ) {
        if pointer.pointee.isEmpty {
            clearWeakField(fieldNumber: fieldNumber, hasBit: hasBit)
        }
        withExtendedLifetime(self) {}
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a map field, initializes an empty dictionary if
    /// absent, and returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableMap<Key: Hashable, Value>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit,
        as type: [Key: Value].Type = [Key: Value].self
    ) -> UnsafeMutablePointer<[Key: Value]> {
        let (raw, needsInit) = prepareMutableMapSlot(&storage, atIndex: index, hasBit: hasBit)
        let pointer = raw.bindMemory(to: [Key: Value].self, capacity: 1)
        if needsInit {
            pointer.initialize(to: [:])
        }
        return pointer
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a weakly-imported map field with a non-native
    /// value type, and returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableWeakMap<Key: Hashable, Value>(
        _ storage: inout MessageStorage,
        fieldNumber: Int,
        hasBit: HasBit,
        as type: [Key: Value].Type = [Key: Value].self
    ) -> UnsafeMutablePointer<[Key: Value]> {
        prepareMutableWeakField(&storage, fieldNumber: fieldNumber, hasBit: hasBit)
            .bindMemory(to: [Key: Value].self, capacity: 1)
    }

    /// Cleans up a map field slot after in-place mutation if the dictionary was left empty.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishMutableMap<Key: Hashable, Value>(
        at pointer: UnsafeMutablePointer<[Key: Value]>,
        hasBit: HasBit
    ) {
        if pointer.pointee.isEmpty {
            pointer.deinitialize(count: 1)
            clearEmptySlot(
                at: UnsafeMutableRawPointer(pointer),
                hasBit: hasBit,
                stride: MemoryLayout<[Key: Value]>.stride
            )
        }
        withExtendedLifetime(self) {}
    }

    /// Cleans up a weakly-imported map field slot after in-place mutation if the dictionary was left empty.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishMutableWeakMap<Key: Hashable, Value>(
        at pointer: UnsafeMutablePointer<[Key: Value]>,
        fieldNumber: Int,
        hasBit: HasBit
    ) {
        if pointer.pointee.isEmpty {
            clearWeakField(fieldNumber: fieldNumber, hasBit: hasBit)
        }
        withExtendedLifetime(self) {}
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a singular submessage field, initializes a
    /// default message if absent, and returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableMessage<T: Message>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit,
        as type: T.Type = T.self
    ) -> UnsafeMutablePointer<T> {
        let (raw, needsInit) = prepareMutableMessageSlot(&storage, atIndex: index, hasBit: hasBit)
        let pointer = raw.bindMemory(to: T.self, capacity: 1)
        if needsInit {
            pointer.initialize(to: T())
        }
        return pointer
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a weakly-imported singular submessage field, and
    /// returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableWeakMessage<T>(
        _ storage: inout MessageStorage,
        fieldNumber: Int,
        hasBit: HasBit,
        as type: T.Type = T.self
    ) -> UnsafeMutablePointer<T> {
        prepareMutableWeakField(&storage, fieldNumber: fieldNumber, hasBit: hasBit)
            .bindMemory(to: T.self, capacity: 1)
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a oneof submessage field, initializes a default
    /// message if switching from another case or unset, and returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableOneofMessage<T: Message>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        oneofPresence: OneofPresence,
        as type: T.Type = T.self
    ) -> UnsafeMutablePointer<T> {
        let (raw, needsInit) = prepareMutableOneofMessageSlot(
            &storage,
            atIndex: index,
            oneofPresence: oneofPresence
        )
        let pointer = raw.bindMemory(to: T.self, capacity: 1)
        if needsInit {
            pointer.initialize(to: T())
        }
        return pointer
    }

    /// Ensures `storage` is uniquely referenced, prepares the slot for a weakly-imported oneof submessage field, and
    /// returns a typed pointer to the slot for in-place mutation.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableOneofWeakMessage<T>(
        _ storage: inout MessageStorage,
        fieldNumber: Int,
        oneofPresence: OneofPresence,
        as type: T.Type = T.self
    ) -> UnsafeMutablePointer<T> {
        prepareMutableOneofWeakMessageSlot(
            &storage,
            fieldNumber: fieldNumber,
            oneofPresence: oneofPresence
        ).bindMemory(to: T.self, capacity: 1)
    }
}
