// Sources/SwiftProtobuf/InlineStorage.swift - Fixed-size inline storage for small messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Fixed-size `@frozen` inline storage shapes (`InlineStorage_T0`, `T8`, `T16`, `T24`, `T8_S1`, `T8_D1`) and
/// `BoxedInlineStorage` for small messages so they live directly inside their message struct with zero heap
/// allocations.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

// MARK: - Inline storage protocols

/// Internal protocol adopted by the fixed-size inline storage shapes so `BoxedInlineStorage`, `InlineMessageWitnesses`,
/// and `ProtobufMapInlineMessageField` can operate generically over all shapes without per-message generic
/// specialization.
@_spi(ForGeneratedCodeOnly)
public protocol _InlineMessageStorage: Sendable {
    var rare: RareStorage? { get set }

    init()

    /// Shared immutable empty box for this storage shape, used when a parent message slot is default-initialized
    /// without allocating.
    static var defaultEmptyBox: BoxedInlineStorage<Self> { get }

    /// Byte offset of `rare` within this storage shape.
    static var rareOffset: Int16 { get }
}

extension _InlineMessageStorage {
    /// Byte offset of the `Self` element inside `BoxedInlineStorage<Self>` from the object pointer.
    static var boxStorageOffset: Int16 {
        let box = defaultEmptyBox
        defer { _fixLifetime(box) }
        let base = Int(bitPattern: Unmanaged.passUnretained(box).toOpaque())
        let elem = Int(bitPattern: UnsafeRawPointer(box.unsafeStoragePointer()))
        return Int16(elem - base)
    }
}

// MARK: - BoxedInlineStorage (1-pointer CoW ManagedBuffer box for Bucket 3 slots)

/// Reference-counted copy-on-write box holding an inline storage value inside a parent message's 1-pointer Bucket 3
/// slot (or a map entry working space).
///
/// Backed by `ManagedBuffer<Void, Storage>` so reads and writes access the in-place element buffer directly without
/// `swift_beginAccess` exclusivity checks or value-copy ARC traffic, and parameterized on the storage shape
/// (`InlineStorage_*`) rather than the concrete message type so the runtime instantiates at most one specialization per
/// shape regardless of schema count.
@_spi(ForGeneratedCodeOnly)
public final class BoxedInlineStorage<Storage: _InlineMessageStorage>: ManagedBuffer<Void, Storage> {
    @usableFromInline
    static func create(_ initial: Storage = Storage()) -> BoxedInlineStorage<Storage> {
        let buffer = create(minimumCapacity: 1) { _ in () }
        let box = unsafeDowncast(buffer, to: BoxedInlineStorage<Storage>.self)
        box.withUnsafeMutablePointerToElements { $0.initialize(to: initial) }
        return box
    }

    @usableFromInline
    static func create<T>(from value: T) -> BoxedInlineStorage<Storage> {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        let buffer = create(minimumCapacity: 1) { _ in () }
        let box = unsafeDowncast(buffer, to: BoxedInlineStorage<Storage>.self)
        box.withUnsafeMutablePointerToElements { elemPtr in
            let raw = UnsafeMutableRawPointer(elemPtr)
            raw.bindMemory(to: T.self, capacity: 1).initialize(to: value)
            _ = raw.bindMemory(to: Storage.self, capacity: 1)
        }
        return box
    }

    deinit {
        _ = withUnsafeMutablePointerToElements { $0.deinitialize(count: 1) }
    }

    /// A shared immutable empty box for this storage shape. Must never be mutated; callers ensure uniqueness via
    /// `isKnownUniquelyReferenced` before mutating the element buffer.
    @usableFromInline
    static var defaultEmpty: BoxedInlineStorage<Storage> {
        Storage.defaultEmptyBox
    }

    @usableFromInline @inline(never)
    func copy() -> BoxedInlineStorage<Storage> {
        withUnsafeMutablePointerToElements { BoxedInlineStorage.create($0.pointee) }
    }

    /// Returns a direct pointer to the in-place `Storage` element inside this buffer.
    ///
    /// Callers must guarantee `self` remains alive for the lifetime of the returned pointer.
    @usableFromInline @inline(__always)
    func unsafeStoragePointer() -> UnsafeMutablePointer<Storage> {
        withUnsafeMutablePointerToElements { $0 }
    }
}

// MARK: - Shared trivial-prefix inline storage helpers

/// Shared implementation of trivial scalar, enum, presence, and oneof accessors for inline storage shapes that carry a
/// `BitwiseCopyable` trivial prefix buffer (`UInt64`, `(UInt64, UInt64)`, or `(UInt64, UInt64, UInt64)`).
@_spi(ForGeneratedCodeOnly)
public protocol _TrivialInlineMessageStorage: _InlineMessageStorage {
    associatedtype TrivialBytes: BitwiseCopyable

    var trivial: TrivialBytes { get set }
    var rare: RareStorage? { get set }

    mutating func clearPreviousOneofMember(fieldNumber oldFieldNumber: UInt32, schema: MessageSchema)
}

extension _TrivialInlineMessageStorage {
    /// Returns whether the has-bit at `hasBit` is set.
    @_alwaysEmitIntoClient @inline(__always)
    public func isPresent(hasBit: MessageStorage.HasBit) -> Bool {
        withUnsafeBytes(of: trivial) { bytes in
            (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0
        }
    }

    /// Updates the has-bit at `hasBit` and returns whether it was previously set.
    @_alwaysEmitIntoClient @inline(__always)
    @discardableResult
    mutating func updatePresence(hasBit: MessageStorage.HasBit, willBeSet: Bool) -> Bool {
        withUnsafeMutableBytes(of: &trivial) { bytes in
            let current = bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self)
            let wasSet = (current & hasBit.mask) != 0
            bytes.storeBytes(
                of: (current & ~hasBit.mask) | (willBeSet ? hasBit.mask : 0),
                toByteOffset: hasBit.offset,
                as: UInt8.self
            )
            return wasSet
        }
    }

    /// Zeros `count` bytes starting at `offset` in `trivial`.
    @_alwaysEmitIntoClient @inline(__always)
    mutating func zeroTrivial(at offset: Int, count: Int) {
        withUnsafeMutableBytes(of: &trivial) { bytes in
            (bytes.baseAddress! + offset).withMemoryRebound(to: UInt8.self, capacity: count) {
                $0.initialize(repeating: 0, count: count)
            }
        }
    }

    /// Returns the populated field number for the oneof at `oneofOffset`, or 0 if unset.
    @_alwaysEmitIntoClient @inline(__always)
    public func populatedOneofMember(at oneofOffset: Int) -> UInt32 {
        withUnsafeBytes(of: trivial) { bytes in
            bytes.load(fromByteOffset: oneofOffset, as: UInt32.self)
        }
    }

    /// Updates the oneof discriminator and returns the previously populated field number.
    @_alwaysEmitIntoClient @inline(__always)
    mutating func updatePopulatedOneofMember(_ oneofPresence: MessageStorage.OneofPresence) -> UInt32 {
        withUnsafeMutableBytes(of: &trivial) { bytes in
            let old = bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self)
            bytes.storeBytes(of: oneofPresence.fieldNumber, toByteOffset: oneofPresence.offset, as: UInt32.self)
            return old
        }
    }

    /// Default implementation for trivial-only inline shapes: zeros the previous oneof member's bytes in `trivial`.
    @inline(never)
    public mutating func clearPreviousOneofMember(fieldNumber oldFieldNumber: UInt32, schema: MessageSchema) {
        let field = schema[fieldNumber: oldFieldNumber]!
        let offset = schema.byteOffset(of: field)
        zeroTrivial(at: offset, count: field.scalarStride)
    }

    /// Clears the populated member of the oneof at `oneofOffset`.
    @_alwaysEmitIntoClient @inline(__always)
    public mutating func clearPopulatedOneofMember(at oneofOffset: Int, schema: MessageSchema) {
        let oldFieldNumber = updatePopulatedOneofMember((offset: oneofOffset, fieldNumber: 0))
        if oldFieldNumber != 0 {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber, schema: schema)
        }
    }

    // MARK: Has-bit scalar getters

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: Bool = false, hasBit: MessageStorage.HasBit) -> Bool {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Bool.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: Int32 = 0, hasBit: MessageStorage.HasBit) -> Int32 {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Int32.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: UInt32 = 0, hasBit: MessageStorage.HasBit) -> UInt32 {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: UInt32.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: Int64 = 0, hasBit: MessageStorage.HasBit) -> Int64 {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Int64.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: UInt64 = 0, hasBit: MessageStorage.HasBit) -> UInt64 {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: UInt64.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: Float = 0, hasBit: MessageStorage.HasBit) -> Float {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Float.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(at offset: Int, default defaultValue: Double = 0, hasBit: MessageStorage.HasBit) -> Double {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Double.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value<T: Enum>(at offset: Int, default defaultValue: T, hasBit: MessageStorage.HasBit) -> T {
        withUnsafeBytes(of: trivial) { bytes in
            guard (bytes.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else {
                return defaultValue
            }
            return T(rawValue: Int(bytes.load(fromByteOffset: offset, as: Int32.self)))!
        }
    }

    /// Weak-import enum getter for inline storage.
    @_alwaysEmitIntoClient @inline(__always)
    public func enumValue<T: Enum>(
        at offset: Int,
        fieldNumber: Int,
        schema: MessageSchema,
        default defaultValue: T,
        hasBit: MessageStorage.HasBit
    ) -> T {
        guard isPresent(hasBit: hasBit) else { return defaultValue }
        let rawValue = withUnsafeBytes(of: trivial) { $0.load(fromByteOffset: offset, as: Int32.self) }
        return withUnsafeTemporaryAllocation(of: T.self, capacity: 1) { buffer in
            Self.initializeWeakEnum(
                rawValue: rawValue,
                fieldNumber: fieldNumber,
                schema: schema,
                into: buffer.baseAddress!
            )
            return buffer.baseAddress!.move()
        }
    }

    // MARK: Has-bit scalar setters and clearers

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        _ = updatePresence(hasBit: hasBit, willBeSet: willBeSet)
        if willBeSet {
            withUnsafeMutableBytes(of: &trivial) { bytes in
                bytes.storeBytes(of: newValue, toByteOffset: offset, as: T.self)
            }
        } else {
            zeroTrivial(at: offset, count: MemoryLayout<T>.stride)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: Enum>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        updateValue(
            at: offset,
            to: Int32(truncatingIfNeeded: newValue.rawValue),
            willBeSet: willBeSet,
            hasBit: hasBit
        )
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: Enum & BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        updateValue(
            at: offset,
            to: Int32(truncatingIfNeeded: newValue.rawValue),
            willBeSet: willBeSet,
            hasBit: hasBit
        )
    }

    /// Weak-import enum setter for inline storage.
    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateEnumValue<T: Enum>(
        at offset: Int,
        fieldNumber: Int,
        schema: MessageSchema,
        to newValue: T,
        hasPresence: Bool = true,
        hasBit: MessageStorage.HasBit
    ) {
        let rawValue = withUnsafePointer(to: newValue) { pointer in
            Self.extractWeakEnumRawValue(fieldNumber: fieldNumber, schema: schema, from: pointer)
        }
        let willBeSet = hasPresence ? true : rawValue != 0
        updateValue(at: offset, to: rawValue, willBeSet: willBeSet, hasBit: hasBit)
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func clearValue<T: BitwiseCopyable>(
        at offset: Int,
        type: T.Type,
        hasBit: MessageStorage.HasBit
    ) {
        if updatePresence(hasBit: hasBit, willBeSet: false) {
            zeroTrivial(at: offset, count: MemoryLayout<T>.stride)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func clearEnumValue(at offset: Int, hasBit: MessageStorage.HasBit) {
        if updatePresence(hasBit: hasBit, willBeSet: false) {
            zeroTrivial(at: offset, count: MemoryLayout<Int32>.stride)
        }
    }

    // MARK: Oneof scalar getters and setters

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: Bool = false,
        oneofPresence: MessageStorage.OneofPresence
    ) -> Bool {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Bool.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: Int32 = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> Int32 {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Int32.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: UInt32 = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> UInt32 {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: UInt32.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: Int64 = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> Int64 {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Int64.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: UInt64 = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> UInt64 {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: UInt64.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: Float = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> Float {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Float.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        at offset: Int,
        default defaultValue: Double = 0,
        oneofPresence: MessageStorage.OneofPresence
    ) -> Double {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return bytes.load(fromByteOffset: offset, as: Double.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value<T: Enum>(
        at offset: Int,
        default defaultValue: T,
        oneofPresence: MessageStorage.OneofPresence
    ) -> T {
        withUnsafeBytes(of: trivial) { bytes in
            guard bytes.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return defaultValue
            }
            return T(rawValue: Int(bytes.load(fromByteOffset: offset, as: Int32.self)))!
        }
    }

    /// Weak-import oneof enum getter for inline storage.
    @_alwaysEmitIntoClient @inline(__always)
    public func enumValue<T: Enum>(
        at offset: Int,
        fieldNumber: Int,
        schema: MessageSchema,
        default defaultValue: T,
        oneofPresence: MessageStorage.OneofPresence
    ) -> T {
        guard populatedOneofMember(at: oneofPresence.offset) == oneofPresence.fieldNumber else {
            return defaultValue
        }
        let rawValue = withUnsafeBytes(of: trivial) { $0.load(fromByteOffset: offset, as: Int32.self) }
        return withUnsafeTemporaryAllocation(of: T.self, capacity: 1) { buffer in
            Self.initializeWeakEnum(
                rawValue: rawValue,
                fieldNumber: fieldNumber,
                schema: schema,
                into: buffer.baseAddress!
            )
            return buffer.baseAddress!.move()
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence,
        schema: MessageSchema
    ) {
        let oldFieldNumber = updatePopulatedOneofMember(oneofPresence)
        if oldFieldNumber != 0 && oldFieldNumber != oneofPresence.fieldNumber {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber, schema: schema)
        }
        withUnsafeMutableBytes(of: &trivial) { bytes in
            bytes.storeBytes(of: newValue, toByteOffset: offset, as: T.self)
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: Enum>(
        at offset: Int,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence,
        schema: MessageSchema
    ) {
        updateValue(
            at: offset,
            to: Int32(truncatingIfNeeded: newValue.rawValue),
            oneofPresence: oneofPresence,
            schema: schema
        )
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue<T: Enum & BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence,
        schema: MessageSchema
    ) {
        updateValue(
            at: offset,
            to: Int32(truncatingIfNeeded: newValue.rawValue),
            oneofPresence: oneofPresence,
            schema: schema
        )
    }

    /// Weak-import oneof enum setter for inline storage.
    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateEnumValue<T: Enum>(
        at offset: Int,
        fieldNumber: Int,
        schema: MessageSchema,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence
    ) {
        let rawValue = withUnsafePointer(to: newValue) { pointer in
            Self.extractWeakEnumRawValue(fieldNumber: fieldNumber, schema: schema, from: pointer)
        }
        updateValue(at: offset, to: rawValue, oneofPresence: oneofPresence, schema: schema)
    }

    // MARK: Weak-import enum helpers

    @usableFromInline @inline(never)
    static func initializeWeakEnum(
        rawValue: Int32,
        fieldNumber: Int,
        schema: MessageSchema,
        into pointer: UnsafeMutableRawPointer
    ) {
        guard let field = schema[fieldNumber: UInt32(fieldNumber)] else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        schema.enumSchema(for: field).invokeWitness(.enumInitialize(rawValue: rawValue, pointer: pointer))
    }

    @usableFromInline @inline(never)
    static func extractWeakEnumRawValue(
        fieldNumber: Int,
        schema: MessageSchema,
        from valuePointer: UnsafeRawPointer
    ) -> Int32 {
        guard let field = schema[fieldNumber: UInt32(fieldNumber)] else {
            preconditionFailure("Missing schema for field \(fieldNumber)")
        }
        var rawValue: Int32 = 0
        withUnsafeMutablePointer(to: &rawValue) { result in
            schema.enumSchema(for: field).invokeWitness(.enumGetRawValue(pointer: valuePointer, result: result))
        }
        return rawValue
    }
}

// MARK: - The seven concrete @frozen inline storage shapes

/// Inline storage for zero-field messages (8 bytes on 64-bit, 4 bytes on wasm32).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T0: _InlineMessageStorage, @unchecked Sendable {
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T0>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}
}

/// Inline storage for trivial-only messages with `stableSize <= 8` (16 bytes on 64-bit).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T8: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: UInt64 = 0
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T8>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}
}

/// Inline storage for trivial-only messages with `stableSize <= 16` (24 bytes on 64-bit).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T16: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: (UInt64, UInt64) = (0, 0)
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T16>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}
}

/// Inline storage for trivial-only messages with `stableSize <= 24` (32 bytes on 64-bit).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T24: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: (UInt64, UInt64, UInt64) = (0, 0, 0)
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T24>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}
}

/// Inline storage for trivial-only messages with `stableSize <= 40` (48 bytes on 64-bit).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T40: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: (UInt64, UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0, 0)
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T40>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}
}

/// Inline storage for messages with `stableSize <= 8` and one `String` field (32 bytes on 64-bit, 24 bytes on wasm32).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T8_S1: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: UInt64 = 0
    public var s0: String = ""
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T8_S1>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}

    @inline(never)
    public mutating func clearPreviousOneofMember(fieldNumber oldFieldNumber: UInt32, schema: MessageSchema) {
        let field = schema[fieldNumber: oldFieldNumber]!
        if field.storageBucket == .string {
            s0 = ""
        } else {
            zeroTrivial(at: schema.byteOffset(of: field), count: field.scalarStride)
        }
    }

    // MARK: Inline String accessors

    @_alwaysEmitIntoClient @inline(__always)
    public func value(atIndex index: Int, default defaultValue: String = "", hasBit: MessageStorage.HasBit) -> String {
        assert(index == 0)
        return isPresent(hasBit: hasBit) ? s0 : defaultValue
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue(
        atIndex index: Int,
        to newValue: String,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        assert(index == 0)
        _ = updatePresence(hasBit: hasBit, willBeSet: willBeSet)
        s0 = willBeSet ? newValue : ""
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func clearValue(atIndex index: Int, type: String.Type, hasBit: MessageStorage.HasBit) {
        assert(index == 0)
        if updatePresence(hasBit: hasBit, willBeSet: false) {
            s0 = ""
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        atIndex index: Int,
        default defaultValue: String = "",
        oneofPresence: MessageStorage.OneofPresence
    ) -> String {
        assert(index == 0)
        return populatedOneofMember(at: oneofPresence.offset) == oneofPresence.fieldNumber ? s0 : defaultValue
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue(
        atIndex index: Int,
        to newValue: String,
        oneofPresence: MessageStorage.OneofPresence,
        schema: MessageSchema
    ) {
        assert(index == 0)
        let oldFieldNumber = updatePopulatedOneofMember(oneofPresence)
        if oldFieldNumber != 0 && oldFieldNumber != oneofPresence.fieldNumber {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber, schema: schema)
        }
        s0 = newValue
    }
}

/// Inline storage for messages with `stableSize <= 8` and one `Data` field (32 bytes on Darwin 64-bit, 40 bytes on
/// Linux 64-bit, 24 bytes on wasm32).
@_spi(ForGeneratedCodeOnly)
@frozen
public struct InlineStorage_T8_D1: _TrivialInlineMessageStorage, @unchecked Sendable {
    public var trivial: UInt64 = 0
    public var d0: Data = Data()
    public var rare: RareStorage? = nil

    nonisolated(unsafe) public static let defaultEmptyBox = BoxedInlineStorage<InlineStorage_T8_D1>.create()

    public static var rareOffset: Int16 { Int16(MemoryLayout<Self>.offset(of: \.rare)!) }

    @_alwaysEmitIntoClient @inline(__always)
    public init() {}

    @inline(never)
    public mutating func clearPreviousOneofMember(fieldNumber oldFieldNumber: UInt32, schema: MessageSchema) {
        let field = schema[fieldNumber: oldFieldNumber]!
        if field.storageBucket == .bytes {
            d0 = Data()
        } else {
            zeroTrivial(at: schema.byteOffset(of: field), count: field.scalarStride)
        }
    }

    // MARK: Inline Data accessors

    @_alwaysEmitIntoClient @inline(__always)
    public func value(atIndex index: Int, default defaultValue: Data = Data(), hasBit: MessageStorage.HasBit) -> Data {
        assert(index == 0)
        return isPresent(hasBit: hasBit) ? d0 : defaultValue
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue(
        atIndex index: Int,
        to newValue: Data,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        assert(index == 0)
        _ = updatePresence(hasBit: hasBit, willBeSet: willBeSet)
        d0 = willBeSet ? newValue : Data()
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func clearValue(atIndex index: Int, type: Data.Type, hasBit: MessageStorage.HasBit) {
        assert(index == 0)
        if updatePresence(hasBit: hasBit, willBeSet: false) {
            d0 = Data()
        }
    }

    @_alwaysEmitIntoClient @inline(__always)
    public func value(
        atIndex index: Int,
        default defaultValue: Data = Data(),
        oneofPresence: MessageStorage.OneofPresence
    ) -> Data {
        assert(index == 0)
        return populatedOneofMember(at: oneofPresence.offset) == oneofPresence.fieldNumber ? d0 : defaultValue
    }

    @_alwaysEmitIntoClient @inline(__always)
    public mutating func updateValue(
        atIndex index: Int,
        to newValue: Data,
        oneofPresence: MessageStorage.OneofPresence,
        schema: MessageSchema
    ) {
        assert(index == 0)
        let oldFieldNumber = updatePopulatedOneofMember(oneofPresence)
        if oldFieldNumber != 0 && oldFieldNumber != oneofPresence.fieldNumber {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber, schema: schema)
        }
        d0 = newValue
    }
}

// MARK: - Inline message runtime witnesses & map support

/// Runtime witness dispatch for inline-stored generated messages.
///
/// 1-pointer slot operations (Bucket 3 in parent `MessageStorage` and `MapEntryWorkingSpace`) store a
/// `BoxedInlineStorage<T._ProtobufStorage>`, while direct-value operations (`ExtensionValueStorage`, weak-import oneof
/// equality) and `[T]` arrays store `T` unboxed.
///
/// Lives in `InlineStorage.swift` so binaries that do not link any inline-stored message dead-strip all inline runtime
/// code completely.
extension _InlineMessageStorage {
    /// Performs the 1-pointer slot and direct-value witness operations that depend only on the `Storage` shape and
    /// `schema` (not the concrete `GeneratedMessage` type `T`), avoiding per-message generic code duplication.
    @inline(never)
    static func performSlotOrDirectWitness(_ operation: MessageWitnessOperation, schema: MessageSchema) {
        typealias Box = BoxedInlineStorage<Self>

        switch operation {
        case .slotMessageInitializeAndVisit(let pointer, let request):
            let box = Box.create()
            let succeeded = box.withUnsafeMutablePointerToElements { elemPtr in
                let base = UnsafeMutableRawPointer(elemPtr)
                var view = MutableMessageStorageView(
                    unmanagedSchema: .passUnretained(schema),
                    base: base
                )
                return withUnsafeMutablePointer(to: &view) { request.pointee.visitor($0, request.pointee.context) }
            }
            request.pointee.succeeded = succeeded
            if succeeded {
                pointer.bindMemory(to: Box.self, capacity: 1).initialize(to: box)
            }

        case .slotMessageInitializeDefault(let pointer):
            pointer.bindMemory(to: Box.self, capacity: 1).initialize(to: Box.defaultEmpty)

        case .slotMessageWithMutableStorageView(let pointer, let context, let visitor):
            let slot = pointer.bindMemory(to: Box.self, capacity: 1)
            if !isKnownUniquelyReferenced(&slot.pointee) {
                slot.pointee = slot.pointee.copy()
            }
            let boxPtr = UnsafeRawPointer(slot).load(as: Unmanaged<Box>.self)
            boxPtr._withUnsafeGuaranteedRef { box in
                box.withUnsafeMutablePointerToElements { elemPtr in
                    let base = UnsafeMutableRawPointer(elemPtr)
                    var view = MutableMessageStorageView(
                        unmanagedSchema: .passUnretained(schema),
                        base: base
                    )
                    _ = withUnsafeMutablePointer(to: &view) { visitor($0, context) }
                }
            }

        case .directMessageInitializeAndVisit(let pointer, let request):
            var storage = Self()
            let succeeded = withUnsafeMutablePointer(to: &storage) { storagePtr in
                var view = MutableMessageStorageView(
                    unmanagedSchema: .passUnretained(schema),
                    base: UnsafeMutableRawPointer(storagePtr)
                )
                return withUnsafeMutablePointer(to: &view) { request.pointee.visitor($0, request.pointee.context) }
            }
            request.pointee.succeeded = succeeded
            if succeeded {
                pointer.bindMemory(to: Self.self, capacity: 1).initialize(to: storage)
            }

        case .directMessageInitializeDefault(let pointer):
            pointer.bindMemory(to: Self.self, capacity: 1).initialize(to: Self())

        case .directMessageDeinitialize(let pointer):
            pointer.bindMemory(to: Self.self, capacity: 1).deinitialize(count: 1)

        case .directMessageCopyInitialize(let source, let destination):
            destination.bindMemory(to: Self.self, capacity: 1).initialize(
                to: source.bindMemory(to: Self.self, capacity: 1).pointee
            )

        case .directMessageWithMutableStorageView(let pointer, let context, let visitor):
            let storagePtr = pointer.bindMemory(to: Self.self, capacity: 1)
            var view = MutableMessageStorageView(
                unmanagedSchema: .passUnretained(schema),
                base: UnsafeMutableRawPointer(storagePtr)
            )
            _ = withUnsafeMutablePointer(to: &view) { visitor($0, context) }

        default:
            preconditionFailure("Unreachable")
        }
    }
}

@_spi(ForGeneratedCodeOnly)
public enum InlineMessageWitnesses<T: GeneratedMessage, Storage: _InlineMessageStorage> {
    public static func perform(_ operation: MessageWitnessOperation) {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        switch operation {
        case .directMessageGetLayout(let result):
            // Handled before `default:` so calling `.directMessageGetLayout` from `T.messageSchema`'s
            // `static let` initializer never re-enters `T.messageSchema`.
            result.pointee = DirectMessageLayout(
                size: MemoryLayout<Storage>.size,
                alignment: MemoryLayout<Storage>.alignment,
                rareOffset: Storage.rareOffset,
                inlineBoxStorageOffset: Storage.boxStorageOffset
            )

        case .arrayInitialize(let pointer):
            pointer.bindMemory(to: [T].self, capacity: 1).initialize(to: [])

        case .arrayDeinitialize(let pointer):
            pointer.bindMemory(to: [T].self, capacity: 1).deinitialize(count: 1)

        case .arrayCopyInitialize(let source, let destination):
            destination.bindMemory(to: [T].self, capacity: 1).initialize(
                to: source.bindMemory(to: [T].self, capacity: 1).pointee
            )

        case .arrayGetCount(let pointer, let result):
            result.pointee = pointer.bindMemory(to: [T].self, capacity: 1).pointee.count

        case .arrayElementWithStorageView(let pointer, let request):
            let req = request.pointee
            pointer.bindMemory(to: [T].self, capacity: 1).pointee[req.index].withStorageView { view in
                withUnsafePointer(to: view) { req.visitor($0, req.context) }
            }

        case .arrayAppendAndVisit(let pointer, let context, let visitor):
            let arrayPointer = pointer.bindMemory(to: [T].self, capacity: 1)
            let index = arrayPointer.pointee.count
            arrayPointer.pointee.append(T())
            _ = arrayPointer.pointee[index].withMutableStorageView { view in
                withUnsafeMutablePointer(to: &view) { visitor($0, context) }
            }

        case .arrayElementGetHeapStorage(_, _, let result),
            .arrayAppendUniqueHeapStorage(_, let result):
            result.pointee = nil

        default:
            Storage.performSlotOrDirectWitness(operation, schema: T.messageSchema)
        }
    }
}

/// The proxy type for inline-stored submessage map values.
///
/// The map dictionary itself stores `M` contiguously inline (`[Key: M]`), while the 1-pointer value slot inside a
/// temporary map entry working space holds a `BoxedInlineStorage<Storage>`.
@_spi(ForGeneratedCodeOnly)
public struct ProtobufMapInlineMessageField<
    M: GeneratedMessage,
    Storage: _InlineMessageStorage
>: ProtobufMapParticipant {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> M {
        guard storage.isPresent(hasBit: hasBit) else {
            return M()
        }
        assert(
            MemoryLayout<M>.size == MemoryLayout<Storage>.size
                && MemoryLayout<M>.alignment == MemoryLayout<Storage>.alignment
        )
        let box = (storage.base + offset).load(as: Unmanaged<BoxedInlineStorage<Storage>>.self)
        return box._withUnsafeGuaranteedRef { boxRef in
            boxRef.withUnsafeMutablePointerToElements { elemPtr in
                elemPtr.withMemoryRebound(to: M.self, capacity: 1) { $0.pointee }
            }
        }
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: M,
        hasBit: MessageStorage.HasBit
    ) {
        assert(!storage.slotsArePreinitialized)
        assert(
            MemoryLayout<M>.size == MemoryLayout<Storage>.size
                && MemoryLayout<M>.alignment == MemoryLayout<Storage>.alignment
        )
        let wasSet = storage.updatePresence(hasBit: hasBit, willBeSet: true)
        let slot = (storage.base + offset).bindMemory(
            to: BoxedInlineStorage<Storage>.self,
            capacity: 1
        )
        if wasSet {
            if isKnownUniquelyReferenced(&slot.pointee) {
                slot.pointee.withUnsafeMutablePointerToElements { elemPtr in
                    elemPtr.withMemoryRebound(to: M.self, capacity: 1) { $0.pointee = newValue }
                }
            } else {
                slot.pointee = BoxedInlineStorage<Storage>.create(from: newValue)
            }
        } else {
            slot.initialize(to: BoxedInlineStorage<Storage>.create(from: newValue))
        }
    }
}

extension MessageSchema {
    /// Creates a new message schema for the message-like storage used to encode and decode map entries where the value
    /// type is an inline-stored message.
    @_spi(ForGeneratedCodeOnly)
    public convenience init<K: ProtobufMapKey, M: GeneratedMessage, Storage: _InlineMessageStorage>(
        schema: StaticString,
        forMapEntryWithKeyType keyType: K.Type,
        valueType: ProtobufMapInlineMessageField<M, Storage>.Type
    ) {
        self.init(
            schema: schema,
            reflection: .uncompressed(ReflectionTable.mapEntryStorage),
            invokeWitness: MapEntryWitnesses<K, ProtobufMapInlineMessageField<M, Storage>>.perform,
            submessageOrEnumResolver: { token in
                guard token.index == 1 else {
                    preconditionFailure("This should have been unreachable; this is a generator bug")
                }
                return .message(M.messageSchema)
            }
        )
    }
}

extension GeneratedMessage {
    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_inlineMapWitness<Storage: _InlineMessageStorage>(
        for keyKind: ProtobufMapKeyKind,
        storage: Storage.Type
    ) -> MessageSchema.InvokeWitnessFunction {
        switch keyKind {
        case .bool:
            return MapEntryWitnesses<ProtobufMapBoolField, ProtobufMapInlineMessageField<Self, Storage>>.perform
        case .int32:
            return MapEntryWitnesses<ProtobufMapInt32Field, ProtobufMapInlineMessageField<Self, Storage>>.perform
        case .int64:
            return MapEntryWitnesses<ProtobufMapInt64Field, ProtobufMapInlineMessageField<Self, Storage>>.perform
        case .uint32:
            return MapEntryWitnesses<ProtobufMapUInt32Field, ProtobufMapInlineMessageField<Self, Storage>>.perform
        case .uint64:
            return MapEntryWitnesses<ProtobufMapUInt64Field, ProtobufMapInlineMessageField<Self, Storage>>.perform
        case .string:
            return MapEntryWitnesses<ProtobufMapStringField, ProtobufMapInlineMessageField<Self, Storage>>.perform
        }
    }
}

// MARK: - MessageStorage accessors for boxed inline submessages in Bucket 3

extension MessageStorage {
    /// Returns the inline-stored submessage value at `index` in the message bucket, or a default instance if absent.
    @_alwaysEmitIntoClient @inline(__always)
    public func boxedInlineMessageValue<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        atIndex index: Int,
        hasBit: HasBit,
        storage storageType: Storage.Type
    ) -> T {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        let offset = withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        return withUnsafeMutablePointerToElements { elements in
            let base = UnsafeRawPointer(elements)
            guard (base.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0 else { return T() }
            let box = (base + offset).load(as: Unmanaged<BoxedInlineStorage<Storage>>.self)
            return box._withUnsafeGuaranteedRef { boxRef in
                boxRef.withUnsafeMutablePointerToElements { elemPtr in
                    elemPtr.withMemoryRebound(to: T.self, capacity: 1) { $0.pointee }
                }
            }
        }
    }

    /// Updates the inline-stored submessage at `index` in the message bucket, reusing an existing uniquely referenced
    /// box in place when possible.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateBoxedInlineMessageValue<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        atIndex index: Int,
        to newValue: T,
        hasBit: HasBit,
        storage storageType: Storage.Type
    ) {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        let offset = withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        let wasSet = updatePresence(hasBit: hasBit, willBeSet: true)
        withUnsafeMutablePointerToElements { elements in
            let slot = (UnsafeMutableRawPointer(elements) + offset).bindMemory(
                to: BoxedInlineStorage<Storage>.self,
                capacity: 1
            )
            if wasSet {
                if isKnownUniquelyReferenced(&slot.pointee) {
                    slot.pointee.withUnsafeMutablePointerToElements { elemPtr in
                        elemPtr.withMemoryRebound(to: T.self, capacity: 1) { $0.pointee = newValue }
                    }
                } else {
                    slot.pointee = BoxedInlineStorage<Storage>.create(from: newValue)
                }
            } else {
                slot.initialize(to: BoxedInlineStorage<Storage>.create(from: newValue))
            }
        }
    }

    /// Clears the inline-stored submessage at `index` in the message bucket.
    @_alwaysEmitIntoClient @inline(__always)
    public func clearBoxedInlineMessageValue<T: GeneratedMessage>(
        atIndex index: Int,
        type: T.Type,
        hasBit: HasBit
    ) {
        guard updatePresence(hasBit: hasBit, willBeSet: false) else { return }
        let offset = withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        withUnsafeMutablePointerToElements { elements in
            let ptr = UnsafeMutableRawPointer(elements) + offset
            UnsafeRawPointer(ptr).load(as: Unmanaged<AnyObject>.self).release()
            zeroOut(pointer: ptr, count: MemoryLayout<SingularMessageFieldForLayout>.stride)
        }
    }

    /// Prepares a uniquely owned `BoxedInlineStorage` slot for zero-allocation in-place `_modify` of a regular inline
    /// submessage field, returning a typed pointer directly into the box's element buffer.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableBoxedInlineMessage<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        hasBit: HasBit,
        as type: T.Type = T.self,
        storage storageType: Storage.Type
    ) -> UnsafeMutablePointer<T> {
        let (raw, needsInit) = prepareMutableMessageSlot(&storage, atIndex: index, hasBit: hasBit)
        let slot = raw.bindMemory(to: BoxedInlineStorage<Storage>.self, capacity: 1)
        if needsInit {
            slot.initialize(to: BoxedInlineStorage<Storage>.create())
        } else if !isKnownUniquelyReferenced(&slot.pointee) {
            slot.pointee = slot.pointee.copy()
        }
        let boxPtr = UnsafeRawPointer(slot).load(as: Unmanaged<BoxedInlineStorage<Storage>>.self)
        let elemPtr = boxPtr._withUnsafeGuaranteedRef { $0.unsafeStoragePointer() }
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        return UnsafeMutableRawPointer(elemPtr).bindMemory(to: T.self, capacity: 1)
    }

    /// Restores the memory binding of the box element buffer back to `Storage` at the end of `_modify`.
    @_alwaysEmitIntoClient @inline(__always)
    public static func finishMutableBoxedInlineMessage<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        _ pointer: UnsafeMutablePointer<T>,
        storage storageType: Storage.Type
    ) {
        _ = UnsafeMutableRawPointer(pointer).bindMemory(to: Storage.self, capacity: 1)
    }

    /// Returns the inline-stored oneof submessage value at `index` in the message bucket, or a default instance if this
    /// oneof member is not currently populated.
    @_alwaysEmitIntoClient @inline(__always)
    public func boxedInlineMessageValue<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        atIndex index: Int,
        oneofPresence: OneofPresence,
        storage storageType: Storage.Type
    ) -> T {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        let offset = withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        return withUnsafeMutablePointerToElements { elements in
            let base = UnsafeRawPointer(elements)
            guard base.load(fromByteOffset: oneofPresence.offset, as: UInt32.self) == oneofPresence.fieldNumber else {
                return T()
            }
            let box = (base + offset).load(as: Unmanaged<BoxedInlineStorage<Storage>>.self)
            return box._withUnsafeGuaranteedRef { boxRef in
                boxRef.withUnsafeMutablePointerToElements { elemPtr in
                    elemPtr.withMemoryRebound(to: T.self, capacity: 1) { $0.pointee }
                }
            }
        }
    }

    /// Updates the inline-stored oneof submessage at `index` in the message bucket.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateBoxedInlineMessageValue<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        atIndex index: Int,
        to newValue: T,
        oneofPresence: OneofPresence,
        storage storageType: Storage.Type
    ) {
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        let offset = withSchema { $0.byteOffset(ofMessageFieldAtIndex: index) }
        let oldFieldNumber = updatePopulatedOneofMember(oneofPresence)
        let sameCase = (oldFieldNumber == oneofPresence.fieldNumber)
        if !sameCase && oldFieldNumber != 0 {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber)
        }
        withUnsafeMutablePointerToElements { elements in
            let slot = (UnsafeMutableRawPointer(elements) + offset).bindMemory(
                to: BoxedInlineStorage<Storage>.self,
                capacity: 1
            )
            if sameCase {
                if isKnownUniquelyReferenced(&slot.pointee) {
                    slot.pointee.withUnsafeMutablePointerToElements { elemPtr in
                        elemPtr.withMemoryRebound(to: T.self, capacity: 1) { $0.pointee = newValue }
                    }
                } else {
                    slot.pointee = BoxedInlineStorage<Storage>.create(from: newValue)
                }
            } else {
                slot.initialize(to: BoxedInlineStorage<Storage>.create(from: newValue))
            }
        }
    }

    /// Prepares a uniquely owned `BoxedInlineStorage` slot for zero-allocation in-place `_modify` of a oneof inline
    /// submessage field, returning a typed pointer directly into the box's element buffer.
    @_alwaysEmitIntoClient @inline(__always)
    public static func prepareMutableOneofBoxedInlineMessage<T: GeneratedMessage, Storage: _InlineMessageStorage>(
        _ storage: inout MessageStorage,
        atIndex index: Int,
        oneofPresence: OneofPresence,
        as type: T.Type = T.self,
        storage storageType: Storage.Type
    ) -> UnsafeMutablePointer<T> {
        let (raw, needsInit) = prepareMutableOneofMessageSlot(
            &storage,
            atIndex: index,
            oneofPresence: oneofPresence
        )
        let slot = raw.bindMemory(to: BoxedInlineStorage<Storage>.self, capacity: 1)
        if needsInit {
            slot.initialize(to: BoxedInlineStorage<Storage>.create())
        } else if !isKnownUniquelyReferenced(&slot.pointee) {
            slot.pointee = slot.pointee.copy()
        }
        let boxPtr = UnsafeRawPointer(slot).load(as: Unmanaged<BoxedInlineStorage<Storage>>.self)
        let elemPtr = boxPtr._withUnsafeGuaranteedRef { $0.unsafeStoragePointer() }
        assert(
            MemoryLayout<T>.size == MemoryLayout<Storage>.size
                && MemoryLayout<T>.alignment == MemoryLayout<Storage>.alignment
        )
        return UnsafeMutableRawPointer(elemPtr).bindMemory(to: T.self, capacity: 1)
    }
}
