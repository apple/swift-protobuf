// Sources/SwiftProtobuf/ExtensionValueStorage.swift - Storage for a single extension field
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// The storage for a single extension field in a message.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The storage for a single extension field in a message.
///
/// This can be thought of as a miniature version of `MessageStorage`, but which only holds the value for a single
/// field. Just as `MessageStorage` is self-describing (it contains its own `MessageSchema`), each extension value is
/// self-describing (it contains its own `ExtensionSchema`).
///
/// Values whose size and alignment fit inside the 24-byte `InlineStorage` buffer (which covers scalars, enum `Int32`
/// raw values, `String`, `Data`, `Array`, and `Message` on both 32-bit and 64-bit platforms today) are stored directly
/// inline with zero per-value heap allocations. If any type (such as a non-ABI-stable stdlib or Foundation type on
/// Linux) ever exceeds `InlineStorage`, `ExtensionValueStorage` transparently allocates a heap box and stores its
/// pointer in the first word of `storage`.
///
/// These values are non-copyable because each one uniquely owns its stored value (and any fallback heap allocation),
/// which is deinitialized when the value is destroyed.
@usableFromInline package struct ExtensionValueStorage: ~Copyable {
    @usableFromInline typealias InlineStorage = (UInt64, UInt64, UInt64)

    /// The message extension that this field represents.
    @usableFromInline let schema: ExtensionSchema

    /// Inline 24-byte storage for the extension value, or an `UnsafeMutableRawPointer` to a heap-allocated box in its
    /// leading bytes when `Value` does not fit in `InlineStorage`.
    ///
    /// At rest, this storage is always bound to `InlineStorage`. Any typed inline access temporarily binds the raw
    /// bytes to the concrete value type and rebinds them back to `InlineStorage` before returning.
    @usableFromInline var storage: InlineStorage

    /// Returns whether values of type `Value` fit inside `InlineStorage`.
    @_alwaysEmitIntoClient @inline(__always)
    static func isStoredInline<Value>(_: Value.Type) -> Bool {
        MemoryLayout<Value>.size <= MemoryLayout<InlineStorage>.size
            && MemoryLayout<Value>.alignment <= MemoryLayout<InlineStorage>.alignment
    }

    /// Returns the byte layout `(size, alignment)` of values described by `schema`, used only on the cold
    /// heap-allocation path of `init(initializingSchema:with:)`.
    @usableFromInline @inline(never)
    static func valueLayout(for schema: ExtensionSchema) -> (size: Int, alignment: Int) {
        let field = schema.field
        if field.fieldMode.cardinality == .array {
            // Every `Array<Element>` instantiation shares the same struct layout as `[Int]`.
            return (MemoryLayout<[Int]>.size, MemoryLayout<[Int]>.alignment)
        }
        switch field.rawFieldType {
        case .bytes:
            return (MemoryLayout<Data>.size, MemoryLayout<Data>.alignment)
        case .string:
            return (MemoryLayout<String>.size, MemoryLayout<String>.alignment)
        case .group, .message:
            let msgSchema = schema.messageSchema
            return (msgSchema.messageSize, msgSchema.messageAlignment)
        default:
            // All remaining scalar types (`Bool`, 32-bit/64-bit numbers, enum raw values) are at
            // most 8 bytes and always fit in `InlineStorage`.
            preconditionFailure("Scalar extension types always fit in InlineStorage")
        }
    }

    /// Returns whether values described by `schema` are stored inline in `storage`.
    @usableFromInline
    static func isValueStoredInline(for schema: ExtensionSchema) -> Bool {
        let field = schema.field
        if field.fieldMode.cardinality == .array {
            return isStoredInline([Int].self)
        }
        switch field.rawFieldType {
        case .bytes: return isStoredInline(Data.self)
        case .string: return isStoredInline(String.self)
        case .group, .message:
            let msgSchema = schema.messageSchema
            return msgSchema.messageSize <= MemoryLayout<InlineStorage>.size
                && msgSchema.messageAlignment <= MemoryLayout<InlineStorage>.alignment
        default: return true
        }
    }

    /// Packs a heap-box pointer into the leading bytes of `InlineStorage`.
    @_alwaysEmitIntoClient @inline(__always)
    private static func packHeapPointer(_ pointer: UnsafeMutableRawPointer) -> InlineStorage {
        var storage: InlineStorage = (0, 0, 0)
        withUnsafeMutableBytes(of: &storage) { bytes in
            bytes.storeBytes(of: pointer, as: UnsafeMutableRawPointer.self)
        }
        return storage
    }

    /// Reads the heap-box pointer stored in the leading bytes of `storage`.
    @_alwaysEmitIntoClient @inline(__always)
    static func unpackHeapPointer(from storage: InlineStorage) -> UnsafeMutableRawPointer {
        withUnsafeBytes(of: storage) { bytes in
            bytes.load(as: UnsafeMutableRawPointer.self)
        }
    }

    /// Creates a new extension storage value for the given `BitwiseCopyable` value.
    @_alwaysEmitIntoClient @inline(__always)
    init<Value: BitwiseCopyable>(schema: ExtensionSchema, value: Value) {
        self.schema = schema
        if Self.isStoredInline(Value.self) {
            var storage: InlineStorage = (0, 0, 0)
            withUnsafeMutableBytes(of: &storage) { storageBuffer in
                storageBuffer.storeBytes(of: value, as: Value.self)
            }
            self.storage = storage
        } else {
            let pointer = UnsafeMutablePointer<Value>.allocate(capacity: 1)
            pointer.initialize(to: value)
            self.storage = Self.packHeapPointer(UnsafeMutableRawPointer(pointer))
        }
    }

    /// Creates a new extension storage value for the given non-POD value (`String`, `Data`, `Message`, or repeated
    /// array).
    @_alwaysEmitIntoClient @inline(__always)
    init<Value>(schema: ExtensionSchema, value: Value) {
        self.schema = schema
        if Self.isStoredInline(Value.self) {
            var storage: InlineStorage = (0, 0, 0)
            withUnsafeMutableBytes(of: &storage) { bytes in
                let rebound = bytes.bindMemory(to: Value.self)
                rebound.baseAddress!.initialize(to: value)
                _ = bytes.bindMemory(to: InlineStorage.self)
            }
            self.storage = storage
        } else {
            let pointer = UnsafeMutablePointer<Value>.allocate(capacity: 1)
            pointer.initialize(to: value)
            self.storage = Self.packHeapPointer(UnsafeMutableRawPointer(pointer))
        }
    }

    /// Creates a new extension storage value by invoking `initializer` with a mutable raw pointer to the uninitialized
    /// storage for `schema`.
    ///
    /// The closure must initialize the pointed-to storage with a valid value matching `schema` (for example via a
    /// message or enum witness) before returning normally, because `deinit` will deinitialize that storage when this
    /// value is destroyed. If `initializer` throws, it must leave the pointed-to storage uninitialized; any fallback
    /// heap allocation is freed and `deinit` is not called.
    @usableFromInline
    init(
        initializingSchema schema: ExtensionSchema,
        with initializer: (UnsafeMutableRawPointer) throws -> Void
    ) rethrows {
        let storage: InlineStorage
        if Self.isValueStoredInline(for: schema) {
            var inlineStorage: InlineStorage = (0, 0, 0)
            try withUnsafeMutableBytes(of: &inlineStorage) { bytes in
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                try initializer(bytes.baseAddress!)
            }
            storage = inlineStorage
        } else {
            let layout = Self.valueLayout(for: schema)
            let pointer = UnsafeMutableRawPointer.allocate(
                byteCount: layout.size,
                alignment: layout.alignment
            )
            do {
                try initializer(pointer)
            } catch {
                pointer.deallocate()
                throw error
            }
            storage = Self.packHeapPointer(pointer)
        }
        self.schema = schema
        self.storage = storage
    }

    /// Creates a new extension storage value that is a bitwise copy of the given trivial (POD or singular enum) value.
    ///
    /// - Precondition: `other` must hold a trivial value stored inline that requires no deinitialization.
    init(bitwiseCopyingTrivialValueOf other: borrowing ExtensionValueStorage) {
        assert(Self.isValueStoredInline(for: other.schema))
        self.schema = other.schema
        self.storage = other.storage
    }

    /// Deinitializes the stored value and frees any fallback heap allocation.
    deinit {
        let ext = schema
        if Self.isValueStoredInline(for: ext) {
            var raw = storage
            withUnsafeMutableBytes(of: &raw) { bytes in
                Self.deinitializeValue(at: bytes.baseAddress!, ext: ext)
                _ = bytes.bindMemory(to: InlineStorage.self)
            }
        } else {
            let pointer = Self.unpackHeapPointer(from: storage)
            Self.deinitializeValue(at: pointer, ext: ext)
            pointer.deallocate()
        }
    }

    /// Deinitializes the value stored at `pointer` according to `ext`'s field type.
    @inline(never)
    private static func deinitializeValue(at pointer: UnsafeMutableRawPointer, ext: ExtensionSchema) {
        let field = ext.field
        switch field.fieldMode.cardinality {
        case .map:
            preconditionFailure("Unreachable")

        case .array:
            switch field.rawFieldType {
            case .bool: pointer.bindMemory(to: [Bool].self, capacity: 1).deinitialize(count: 1)
            case .bytes: pointer.bindMemory(to: [Data].self, capacity: 1).deinitialize(count: 1)
            case .double: pointer.bindMemory(to: [Double].self, capacity: 1).deinitialize(count: 1)
            case .enum:
                ext.enumSchema.invokeWitness(.arrayDeinitialize(pointer: pointer))
            case .group, .message:
                ext.messageSchema.invokeWitness(.arrayDeinitialize(pointer: pointer))
            case .fixed32, .uint32: pointer.bindMemory(to: [UInt32].self, capacity: 1).deinitialize(count: 1)
            case .fixed64, .uint64: pointer.bindMemory(to: [UInt64].self, capacity: 1).deinitialize(count: 1)
            case .float: pointer.bindMemory(to: [Float].self, capacity: 1).deinitialize(count: 1)
            case .int32, .sfixed32, .sint32: pointer.bindMemory(to: [Int32].self, capacity: 1).deinitialize(count: 1)
            case .int64, .sfixed64, .sint64: pointer.bindMemory(to: [Int64].self, capacity: 1).deinitialize(count: 1)
            case .string: pointer.bindMemory(to: [String].self, capacity: 1).deinitialize(count: 1)
            default: preconditionFailure("Unreachable")
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes: pointer.bindMemory(to: Data.self, capacity: 1).deinitialize(count: 1)
            case .string: pointer.bindMemory(to: String.self, capacity: 1).deinitialize(count: 1)
            case .group, .message:
                ext.messageSchema.invokeWitness(.directMessageDeinitialize(pointer: pointer))
            default:
                // Ignore trivial fields; no deinitialization is necessary.
                break
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Returns the value of the extension field, assuming it is a POD type.
    @_alwaysEmitIntoClient @inline(__always)
    func value<Value: BitwiseCopyable>(as type: Value.Type) -> Value {
        if Self.isStoredInline(Value.self) {
            return withUnsafeBytes(of: storage) { storageBuffer in
                storageBuffer.load(as: Value.self)
            }
        } else {
            return Self.unpackHeapPointer(from: storage).load(as: Value.self)
        }
    }

    /// Returns a copy of the value of the extension field, assuming it is a non-POD type.
    @_alwaysEmitIntoClient @inline(__always)
    func value<Value>(as type: Value.Type) -> Value {
        if Self.isStoredInline(Value.self) {
            var raw = storage
            return withUnsafeMutableBytes(of: &raw) { bytes in
                let rebound = bytes.bindMemory(to: Value.self)
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                return rebound.baseAddress!.pointee
            }
        } else {
            return Self.unpackHeapPointer(from: storage).bindMemory(to: Value.self, capacity: 1).pointee
        }
    }

    /// Calls `body` with a read-only raw pointer to the stored value bytes.
    ///
    /// The pointer is only valid for the duration of `body` and must not escape.
    @usableFromInline
    borrowing func withUnsafeStoragePointer<Result>(
        _ body: (UnsafeRawPointer) throws -> Result
    ) rethrows -> Result {
        if Self.isValueStoredInline(for: schema) {
            var raw = storage
            return try withUnsafeMutableBytes(of: &raw) { bytes in
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                return try body(UnsafeRawPointer(bytes.baseAddress!))
            }
        } else {
            return try body(UnsafeRawPointer(Self.unpackHeapPointer(from: storage)))
        }
    }

    /// Calls `body` with a mutable raw pointer to the stored value bytes, rebinding inline storage back to
    /// `InlineStorage` before returning.
    ///
    /// The pointer is only valid for the duration of `body` and must not escape.
    @usableFromInline
    mutating func withUnsafeMutableStoragePointer<Result>(
        _ body: (UnsafeMutableRawPointer) throws -> Result
    ) rethrows -> Result {
        if Self.isValueStoredInline(for: schema) {
            return try withUnsafeMutableBytes(of: &storage) { bytes in
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                return try body(bytes.baseAddress!)
            }
        } else {
            return try body(Self.unpackHeapPointer(from: storage))
        }
    }

    /// Calls `body` with a mutable typed pointer to the stored value, rebinding inline storage back to `InlineStorage`
    /// before returning.
    ///
    /// The pointer is only valid for the duration of `body` and must not escape.
    @_alwaysEmitIntoClient @inline(__always)
    mutating func withUnsafeMutablePointerToValue<Value, Result>(
        as type: Value.Type,
        _ body: (UnsafeMutablePointer<Value>) throws -> Result
    ) rethrows -> Result {
        if Self.isStoredInline(Value.self) {
            return try withUnsafeMutableBytes(of: &storage) { bytes in
                let rebound = bytes.bindMemory(to: Value.self)
                defer { _ = bytes.bindMemory(to: InlineStorage.self) }
                return try body(rebound.baseAddress!)
            }
        } else {
            return try body(Self.unpackHeapPointer(from: storage).bindMemory(to: Value.self, capacity: 1))
        }
    }
}
