// Sources/SwiftProtobuf/RareStorage+Modify.swift - In-place `_modify` helpers for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Client-inlined take/finish helpers called by generated `_modify` accessors for repeated and singular submessage
/// extensions (and their `ExtensionValueStorage` move helpers).
///
/// Generated `_modify` accessors call these plain non-coroutine helpers rather than delegating to a nested `_modify`
/// subscript on `RareStorage`, avoiding Swift's 40-byte nested coroutine frame heap allocation.
///
/// Kept in a dedicated file containing only `@_alwaysEmitIntoClient @inline(__always)` functions so per-file static
/// archive builds never pull unused weak-ODR definitions into binaries that don't use them.
///
// -----------------------------------------------------------------------------

extension ExtensionValueStorage {
    /// Moves the stored value out of storage without altering its reference count, leaving the value slot logically
    /// uninitialized (while preserving any fallback heap allocation).
    ///
    /// The caller must store a valid value of type `Value` back via `putValue(_:)` before this `ExtensionValueStorage`
    /// is read again or destroyed.
    @_alwaysEmitIntoClient @inline(__always)
    mutating func takeValue<Value>(as type: Value.Type) -> Value {
        if Self.isStoredInline(Value.self) {
            return withUnsafeMutableBytes(of: &storage) { bytes in
                let rebound = bytes.bindMemory(to: Value.self)
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                return rebound.baseAddress!.move()
            }
        } else {
            return Self.unpackHeapPointer(from: storage).bindMemory(to: Value.self, capacity: 1).move()
        }
    }

    /// Stores `value` into a logically uninitialized value slot.
    @_alwaysEmitIntoClient @inline(__always)
    mutating func putValue<Value>(_ value: Value) {
        if Self.isStoredInline(Value.self) {
            withUnsafeMutableBytes(of: &storage) { bytes in
                let rebound = bytes.bindMemory(to: Value.self)
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                rebound.baseAddress!.initialize(to: value)
            }
        } else {
            Self.unpackHeapPointer(from: storage).bindMemory(to: Value.self, capacity: 1).initialize(to: value)
        }
    }
}

extension RareStorage {
    /// Moves an existing repeated extension value out of `slot` without altering its reference count, or returns `[]`
    /// when `slot < 0`.
    @_alwaysEmitIntoClient @inline(__always)
    public func takeRepeated<Element>(
        at slot: Int,
        as type: [Element].Type = [Element].self
    ) -> [Element] {
        guard slot >= 0 else { return [] }
        return entries.unsafelyUnwrapped[slot].value.takeValue(as: [Element].self)
    }

    /// Stores a modified repeated extension value back into `slot`, inserting an entry if absent and non-empty or
    /// removing the entry if emptied.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishModifyRepeated<Element>(
        _ value: [Element],
        of ext: ExtensionSchema,
        slot: Int
    ) {
        if value.isEmpty {
            if slot >= 0 {
                entries.unsafelyUnwrapped[slot].value.putValue(value)
                removeEntry(at: slot)
            }
        } else if slot >= 0 {
            entries.unsafelyUnwrapped[slot].value.putValue(value)
        } else {
            insertOrReplaceEntry(
                Entry(fieldNumber: ext.cachedFieldNumber, value: ExtensionValueStorage(schema: ext, value: value)),
                at: ~slot
            )
        }
    }

    /// Moves an existing singular message extension value out of `slot` without altering its reference count, or
    /// returns `Value()` when `slot < 0`.
    @_alwaysEmitIntoClient @inline(__always)
    public func takeMessage<Value: Message>(
        at slot: Int,
        as type: Value.Type = Value.self
    ) -> Value {
        guard slot >= 0 else { return Value() }
        return entries.unsafelyUnwrapped[slot].value.takeValue(as: Value.self)
    }

    /// Stores a modified singular message extension value back into `slot`, inserting an entry if absent.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishModifyMessage<Value: Message>(
        _ value: Value,
        of ext: ExtensionSchema,
        slot: Int
    ) {
        if slot >= 0 {
            entries.unsafelyUnwrapped[slot].value.putValue(value)
        } else {
            insertOrReplaceEntry(
                Entry(fieldNumber: ext.cachedFieldNumber, value: ExtensionValueStorage(schema: ext, value: value)),
                at: ~slot
            )
        }
    }

    /// Moves a weakly-imported singular message extension value out of `slot` without altering its reference count.
    @_alwaysEmitIntoClient @inline(__always)
    public func takeWeakMessage<Value>(
        at slot: Int,
        as type: Value.Type = Value.self
    ) -> Value {
        entries.unsafelyUnwrapped[slot].value.takeValue(as: Value.self)
    }

    /// Stores a modified weakly-imported singular message extension value back into `slot`.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishModifyWeakMessage<Value>(
        _ value: Value,
        at slot: Int
    ) {
        entries.unsafelyUnwrapped[slot].value.putValue(value)
    }
}
