// Sources/SwiftProtobuf/ExtensionStorage+Modify.swift - In-place `_modify` helpers for extensions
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
/// extensions.
///
/// Generated `_modify` accessors call these plain non-coroutine helpers rather than delegating to a nested `_modify`
/// subscript on `ExtensionStorage`, avoiding Swift's 40-byte nested coroutine frame heap allocation.
///
/// Kept in a dedicated file containing only `@_alwaysEmitIntoClient @inline(__always)` functions so per-file static
/// archive builds never pull unused weak-ODR definitions into binaries that don't use them.
///
// -----------------------------------------------------------------------------

extension ExtensionStorage {
    /// Moves an existing repeated extension value out of `slot` without altering its reference count, or returns `[]`
    /// when `slot < 0`.
    @_alwaysEmitIntoClient @inline(__always)
    public func takeRepeated<Element>(
        at slot: Int,
        as type: [Element].Type = [Element].self
    ) -> [Element] {
        guard slot >= 0 else { return [] }
        return entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: [Element].self).move()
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
                entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: [Element].self)
                    .initialize(to: value)
                removeEntry(at: slot)
            }
        } else if slot >= 0 {
            entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: [Element].self)
                .initialize(to: value)
        } else {
            insertEntry(
                Entry(fieldNumber: ext.field.fieldNumber, value: ExtensionValueStorage(schema: ext, value: value)),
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
        return entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: Value.self).move()
    }

    /// Stores a modified singular message extension value back into `slot`, inserting an entry if absent.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishModifyMessage<Value: Message>(
        _ value: Value,
        of ext: ExtensionSchema,
        slot: Int
    ) {
        if slot >= 0 {
            entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: Value.self)
                .initialize(to: value)
        } else {
            insertEntry(
                Entry(fieldNumber: ext.field.fieldNumber, value: ExtensionValueStorage(schema: ext, value: value)),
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
        entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: Value.self).move()
    }

    /// Stores a modified weakly-imported singular message extension value back into `slot`.
    @_alwaysEmitIntoClient @inline(__always)
    public func finishModifyWeakMessage<Value>(
        _ value: Value,
        at slot: Int
    ) {
        entries.unsafelyUnwrapped[slot].value.unsafeMutablePointerToValue(as: Value.self)
            .initialize(to: value)
    }
}
