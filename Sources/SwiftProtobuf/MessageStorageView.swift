// Sources/SwiftProtobuf/MessageStorageView.swift - Storage-agnostic scoped views
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Non-owning scoped views (`MessageStorageView` and `MutableMessageStorageView`) that decouple runtime operations from
/// message storage ownership so heap `MessageStorage`, inline storage shapes, and stack-allocated map entry buffers
/// share one unified runtime implementation.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A non-owning, read-only view into the in-memory storage of a message (16 bytes / 2 registers).
///
/// The optional `RareStorage?` slot is located at `base + Int(schema.rareOffset)` (`< 0` for heap `MessageStorage` and
/// `MapEntryWorkingSpace`, `>= 0` for fixed-size inline storage shapes), avoiding a third word in every view. A view
/// must never escape the scope in which it was created.
@_spi(ForGeneratedCodeOnly)
public struct MessageStorageView {
    /// The message schema, borrowed without ARC traffic for the duration of the view.
    let unmanagedSchema: Unmanaged<MessageSchema>

    /// Pointer to the start of the contiguous field storage buffer (matching `MessageSchema.byteOffset(of:)` for both
    /// heap/stack buffers and fixed-size inline storage shapes).
    let base: UnsafeRawPointer

    init(
        unmanagedSchema: Unmanaged<MessageSchema>,
        base: UnsafeRawPointer
    ) {
        self.unmanagedSchema = unmanagedSchema
        self.base = base
    }
}

/// A non-owning, mutable view into the uniquely owned in-memory storage of a message (16 bytes / 2 registers).
///
/// The optional `RareStorage?` slot is located at `base + Int(schema.rareOffset)` (`< 0` for heap `MessageStorage` and
/// `MapEntryWorkingSpace`, `>= 0` for fixed-size inline storage shapes). A view must never escape the scope in which it
/// was created.
@_spi(ForGeneratedCodeOnly)
public struct MutableMessageStorageView {
    /// The message schema, borrowed without ARC traffic for the duration of the view.
    let unmanagedSchema: Unmanaged<MessageSchema>

    /// Pointer to the start of the contiguous field storage buffer (matching `MessageSchema.byteOffset(of:)` for both
    /// heap/stack buffers and fixed-size inline storage shapes).
    let base: UnsafeMutableRawPointer

    /// `true` when non-trivial slots in `base` are Swift-managed stored properties (always initialized to `""` or
    /// `Data()` in fixed-size inline storage shapes). `false` for raw heap `MessageStorage` or stack map-entry buffers.
    @inline(__always)
    var slotsArePreinitialized: Bool {
        !unmanagedSchema._withUnsafeGuaranteedRef { $0.isHeapBacked }
    }

    init(
        unmanagedSchema: Unmanaged<MessageSchema>,
        base: UnsafeMutableRawPointer
    ) {
        self.unmanagedSchema = unmanagedSchema
        self.base = base
    }
}

// MARK: - MessageStorage bridge

extension MessageStorage {
    /// Constructs a read-only `MessageStorageView` over this heap storage without holding a closure frame open.
    ///
    /// Callers must guarantee `self` remains alive (for example via `defer { _fixLifetime(self) }` or an owning parent
    /// slot) for the entire lifetime of the returned view.
    @inline(__always)
    func makeStorageView() -> MessageStorageView {
        let (headerPtr, elementsPtr) = unsafePointers()
        assert(
            UnsafeRawPointer(elementsPtr) + Int(Self.rareOffsetFromElements)
                == UnsafeRawPointer(headerPtr.pointer(to: \.rareStorage)!)
        )
        return MessageStorageView(
            unmanagedSchema: headerPtr.pointee.unmanagedSchema,
            base: UnsafeRawPointer(elementsPtr)
        )
    }

    /// Constructs a `MutableMessageStorageView` over this already-uniquely-referenced heap storage without holding a
    /// closure frame open.
    ///
    /// Callers must guarantee `self` remains alive and uniquely referenced for the entire lifetime of the returned
    /// view.
    @inline(__always)
    func makeUniqueMutableStorageView() -> MutableMessageStorageView {
        let (headerPtr, elementsPtr) = unsafePointers()
        assert(
            UnsafeMutableRawPointer(elementsPtr) + Int(Self.rareOffsetFromElements)
                == UnsafeMutableRawPointer(headerPtr.pointer(to: \.rareStorage)!)
        )
        return MutableMessageStorageView(
            unmanagedSchema: headerPtr.pointee.unmanagedSchema,
            base: UnsafeMutableRawPointer(elementsPtr)
        )
    }

    /// Borrows a read-only `MessageStorageView` over this heap storage with zero ARC traffic.
    @_spi(ForGeneratedCodeOnly)
    public func withStorageView(
        _ body: (MessageStorageView) throws -> Void
    ) rethrows {
        defer { _fixLifetime(self) }
        try body(makeStorageView())
    }

    /// Invokes a read-only storage view visitor directly on this heap storage without witness indirection.
    func invokeStorageViewVisitor(
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.StorageViewVisitor
    ) {
        defer { _fixLifetime(self) }
        var view = makeStorageView()
        withUnsafePointer(to: &view) { visitor($0, context) }
    }

    /// Ensures `storage` is uniquely referenced and borrows a `MutableMessageStorageView` over it.
    @_spi(ForGeneratedCodeOnly)
    public static func withMutableStorageView(
        _ storage: inout MessageStorage,
        _ body: (inout MutableMessageStorageView) throws -> Void
    ) rethrows {
        ensureUnique(&storage)
        try storage.withUniqueMutableStorageView(body)
    }

    /// Borrows a `MutableMessageStorageView` over this already-uniquely-referenced heap storage.
    func withUniqueMutableStorageView(
        _ body: (inout MutableMessageStorageView) throws -> Void
    ) rethrows {
        defer { _fixLifetime(self) }
        var view = makeUniqueMutableStorageView()
        try body(&view)
    }

    /// Invokes a mutable storage view visitor directly on this already-uniquely-referenced heap storage without witness
    /// indirection.
    @discardableResult
    func invokeUniqueMutableStorageViewVisitor(
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) -> Bool {
        defer { _fixLifetime(self) }
        var view = makeUniqueMutableStorageView()
        return withUnsafeMutablePointer(to: &view) { visitor($0, context) }
    }
}

// MARK: - Read-only view core helpers

extension MessageStorageView {
    /// Invokes `body` with the message's schema borrowed without ARC traffic.
    @inline(__always)
    func withSchema<Result>(_ body: (MessageSchema) throws -> Result) rethrows -> Result {
        try unmanagedSchema._withUnsafeGuaranteedRef(body)
    }

    /// The schema of this message.
    @inline(__always)
    var schema: MessageSchema {
        unmanagedSchema.takeUnretainedValue()
    }

    /// Borrowed reference to the message's optional rare storage side-table (unknown fields and extensions).
    @inline(__always)
    var unmanagedRare: Unmanaged<RareStorage>? {
        let rareOffset = Int(withSchema { $0.rareOffset })
        return (base + rareOffset).load(as: UnsafeRawPointer?.self).map(Unmanaged<RareStorage>.fromOpaque)
    }

    /// The optional rare storage side-table (unknown fields and extensions).
    @inline(__always)
    var rareStorage: RareStorage? {
        unmanagedRare?.takeUnretainedValue()
    }

    /// Returns a read-only raw pointer to the storage backing `field`.
    func rawPointer(for field: MessageSchema.Field) -> UnsafeRawPointer {
        base + withSchema { $0.byteOffset(of: field) }
    }

    /// Returns a read-only `MessageStorageView` for an assumed-present singular submessage or group field stored at
    /// `pointer` (Bucket 3) without invoking any witness function.
    ///
    /// Checks for a heap-backed `MessageStorage` via a single metadata pointer comparison before falling back to
    /// `parentSchema.messageSchema(for:)` for boxed inline submessages, avoiding resolver calls and ARC traffic on
    /// heap-backed submessages. Callers must guarantee `self`'s backing storage stays alive for the lifetime of the
    /// returned view.
    @inline(__always)
    func singularSubmessageStorageView(
        forAssumedPresentField field: MessageSchema.Field,
        at pointer: UnsafeRawPointer,
        parentSchema: MessageSchema
    ) -> MessageStorageView {
        let rawObj = pointer.load(as: Unmanaged<AnyObject>.self)
        if rawObj._withUnsafeGuaranteedRef({ type(of: $0) == MessageStorage.self }) {
            return unsafeBitCast(rawObj, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                $0.makeStorageView()
            }
        }
        let submessageSchema = parentSchema.messageSchema(for: field)
        return MessageStorageView(
            unmanagedSchema: .passUnretained(submessageSchema),
            base: rawObj.toOpaque() + Int(submessageSchema.inlineBoxStorageOffset)
        )
    }

    /// Returns a read-only `MessageStorageView` for an assumed-present singular submessage or group field stored at
    /// `pointer` (Bucket 3) using a pre-resolved `submessageSchema`.
    @inline(__always)
    func singularSubmessageStorageView(
        forAssumedPresentFieldAt pointer: UnsafeRawPointer,
        schema submessageSchema: MessageSchema
    ) -> MessageStorageView {
        if submessageSchema.isHeapBacked {
            let storage = pointer.load(as: Unmanaged<MessageStorage>.self)
            return storage._withUnsafeGuaranteedRef { $0.makeStorageView() }
        }
        let boxPtr = pointer.load(as: UnsafeRawPointer.self)
        return MessageStorageView(
            unmanagedSchema: .passUnretained(submessageSchema),
            base: boxPtr + Int(submessageSchema.inlineBoxStorageOffset)
        )
    }

    /// Returns a read-only `MessageStorageView` for an assumed-present singular submessage or group field in Bucket 3.
    func singularSubmessageStorageView(forAssumedPresentField field: MessageSchema.Field) -> MessageStorageView {
        withSchema { schema in
            singularSubmessageStorageView(
                forAssumedPresentField: field,
                at: base + schema.byteOffset(of: field),
                parentSchema: schema
            )
        }
    }

    /// Returns whether the given has-bit is set.
    @inline(__always)
    func isPresent(hasBit: MessageStorage.HasBit) -> Bool {
        (base.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0
    }

    /// Returns the populated field number for the oneof at `oneofOffset`, or 0 if none is set.
    @inline(__always)
    func populatedOneofMember(at oneofOffset: Int) -> UInt32 {
        base.load(fromByteOffset: oneofOffset, as: UInt32.self)
    }

    /// Returns whether `field` is present in this message.
    func isPresent(_ field: MessageSchema.Field) -> Bool {
        withSchema { $0.isPresent(field, in: base) }
    }

    /// Returns the field number of the oneof member that is populated for `field`'s containing oneof.
    func populatedOneofMember(of field: MessageSchema.Field) -> UInt32 {
        switch withSchema({ $0.presence(of: field) }) {
        case .hasBit:
            preconditionFailure("field was not a member of a oneof")
        case .oneOfMember(let oneofOffset):
            return populatedOneofMember(at: oneofOffset)
        }
    }

    /// Returns a `BitwiseCopyable` value at `offset` in the buffer if `hasBit` is set, or `default`.
    @inline(__always)
    func value<T: BitwiseCopyable>(
        at offset: Int,
        default: T,
        hasBit: MessageStorage.HasBit
    ) -> T {
        guard isPresent(hasBit: hasBit) else { return `default` }
        return (base + offset).load(as: T.self)
    }

    /// Returns a `BitwiseCopyable` value at `offset` if the oneof member is active, or `default`.
    @inline(__always)
    func value<T: BitwiseCopyable>(
        at offset: Int,
        default: T,
        oneofPresence: MessageStorage.OneofPresence
    ) -> T {
        guard populatedOneofMember(at: oneofPresence.offset) == oneofPresence.fieldNumber else { return `default` }
        return (base + offset).load(as: T.self)
    }

    /// Returns a non-trivial value at `offset` in a contiguous buffer if `hasBit` is set, or `default`.
    @inline(__always)
    func nontrivialValue<T>(
        at offset: Int,
        default: T,
        hasBit: MessageStorage.HasBit
    ) -> T {
        guard isPresent(hasBit: hasBit) else { return `default` }
        return (base + offset).bindMemory(to: T.self, capacity: 1).pointee
    }

    /// Returns an enum value at `offset` if `hasBit` is set, or `default`.
    @inline(__always)
    func enumValue<T: Enum>(
        at offset: Int,
        default: T = T(),
        hasBit: MessageStorage.HasBit
    ) -> T {
        guard isPresent(hasBit: hasBit) else { return `default` }
        let rawValue = (base + offset).load(as: Int32.self)
        return T(rawValue: Int(rawValue)) ?? `default`
    }

    // MARK: Field-level getters (used for parsing, reflection, and WKT codecs)

    /// Returns the `BitwiseCopyable` value of `field`, assuming it is already known to be present, without rebinding
    /// the underlying trivial buffer memory.
    @inline(__always)
    func assumedPresentValue<Value: BitwiseCopyable>(
        for field: MessageSchema.Field,
        as type: Value.Type = Value.self
    ) -> Value {
        rawPointer(for: field).load(as: Value.self)
    }

    /// Returns the value of `field`, assuming it is already known to be present.
    @inline(__always)
    func assumedPresentValue<Value>(for field: MessageSchema.Field, as type: Value.Type = Value.self) -> Value {
        rawPointer(for: field).bindMemory(to: Value.self, capacity: 1).pointee
    }

    func value(of field: MessageSchema.Field, default: Bool = false) -> Bool {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: Bool.self)
    }

    func value(of field: MessageSchema.Field, default: Int32 = 0) -> Int32 {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: Int32.self)
    }

    func value(of field: MessageSchema.Field, default: UInt32 = 0) -> UInt32 {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: UInt32.self)
    }

    func value(of field: MessageSchema.Field, default: Int64 = 0) -> Int64 {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: Int64.self)
    }

    func value(of field: MessageSchema.Field, default: UInt64 = 0) -> UInt64 {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: UInt64.self)
    }

    func value(of field: MessageSchema.Field, default: Float = 0) -> Float {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: Float.self)
    }

    func value(of field: MessageSchema.Field, default: Double = 0) -> Double {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).load(as: Double.self)
    }

    func value(of field: MessageSchema.Field, default: String = "") -> String {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).bindMemory(to: String.self, capacity: 1).pointee
    }

    func value(of field: MessageSchema.Field, default: Data = Data()) -> Data {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).bindMemory(to: Data.self, capacity: 1).pointee
    }

    func value<T: Enum>(of field: MessageSchema.Field, default: T = .init()) -> T {
        guard isPresent(field) else { return `default` }
        let rawValue = rawPointer(for: field).load(as: Int32.self)
        return T(rawValue: Int(rawValue)) ?? `default`
    }

    func value<T>(of field: MessageSchema.Field, default: [T] = []) -> [T] {
        guard isPresent(field) else { return `default` }
        return rawPointer(for: field).bindMemory(to: [T].self, capacity: 1).pointee
    }

    // MARK: Initialization checks

    /// Indicates whether all required fields are present in this message (shallow).
    var isMessageInitializedShallow: Bool {
        let requiredCount = withSchema { $0.requiredCount }
        guard requiredCount > 0 else { return true }
        return isMessageInitializedShallow(requiredCount: requiredCount)
    }

    @inline(never)
    func isMessageInitializedShallow(requiredCount: Int) -> Bool {
        let hasBitsOffset = withSchema { $0.hasBitsOffset }
        let bytes = base + hasBitsOffset
        // The has-bits for required fields are ordered first in the has-bits subregion.
        let requiredByteCount = requiredCount / 8
        for i in 0..<requiredByteCount {
            if bytes.load(fromByteOffset: i, as: UInt8.self) != 0xff {
                return false
            }
        }
        let remainingBits = UInt8(requiredCount & 7)
        guard remainingBits != 0 else { return true }

        let remainingMask: UInt8 = (1 << remainingBits) - 1
        return bytes.load(fromByteOffset: requiredByteCount, as: UInt8.self) & remainingMask == remainingMask
    }

    /// Indicates whether all required fields are present in this message, recursively checking submessages.
    var isMessageInitializedRecursive: Bool {
        let (hasNoTransitiveRequiredFields, requiredCount, fieldIterator) = withSchema { schema in
            (
                schema.hasNoTransitiveRequiredFields,
                schema.requiredCount,
                schema.hasNoTransitiveRequiredFields ? nil : schema.makeFieldIterator()
            )
        }
        if hasNoTransitiveRequiredFields {
            return unmanagedRare?._withUnsafeGuaranteedRef { $0.allSubmessagesAreInitialized } ?? true
        }

        if requiredCount > 0 && !isMessageInitializedShallow(requiredCount: requiredCount) {
            return false
        }

        var iterator = fieldIterator!
        while let field = iterator.next() {
            switch field.rawFieldType {
            case .message, .group:
                guard isPresent(field) else { continue }

                switch field.fieldMode.cardinality {
                case .scalar:
                    guard isAssumedPresentSingularMessageFieldInitialized(field) else {
                        return false
                    }

                case .array:
                    guard areAssumedPresentRepeatedMessageFieldElementsInitialized(field) else {
                        return false
                    }

                case .map:
                    guard areAssumedPresentMapFieldValuesInitialized(field) else {
                        return false
                    }

                default:
                    preconditionFailure("Unreachable")
                }

            default:
                continue
            }
        }

        guard unmanagedRare?._withUnsafeGuaranteedRef({ $0.allSubmessagesAreInitialized }) ?? true else {
            return false
        }
        return true
    }
}

// MARK: - Mutable view core helpers

extension MutableMessageStorageView {
    /// Returns a read-only `MessageStorageView` aliasing this mutable view's current state.
    @inline(__always)
    var readOnly: MessageStorageView {
        MessageStorageView(
            unmanagedSchema: unmanagedSchema,
            base: UnsafeRawPointer(base)
        )
    }

    @inline(__always)
    func withSchema<Result>(_ body: (MessageSchema) throws -> Result) rethrows -> Result {
        try unmanagedSchema._withUnsafeGuaranteedRef(body)
    }

    @inline(__always)
    var schema: MessageSchema {
        unmanagedSchema.takeUnretainedValue()
    }

    /// Pointer to the owner's optional `RareStorage?` slot.
    @inline(__always)
    var rarePtr: UnsafeMutablePointer<RareStorage?> {
        let rareOffset = Int(withSchema { $0.rareOffset })
        return (base + rareOffset).assumingMemoryBound(to: RareStorage?.self)
    }

    @inline(__always)
    var rareStorage: RareStorage? {
        rarePtr.pointee
    }

    /// Returns the rare storage for this message, allocating or copying it if necessary so that it is uniquely
    /// referenced for mutation.
    func uniqueRareStorage() -> RareStorage {
        let ptr = rarePtr
        if !isKnownUniquelyReferenced(&ptr.pointee) {
            ptr.pointee = ptr.pointee?.copy() ?? RareStorage()
        }
        return ptr.pointee!
    }

    /// Returns a mutable raw pointer to the storage backing `field`.
    func rawPointer(for field: MessageSchema.Field) -> UnsafeMutableRawPointer {
        base + withSchema { $0.byteOffset(of: field) }
    }

    /// Returns whether the given has-bit is set.
    @inline(__always)
    func isPresent(hasBit: MessageStorage.HasBit) -> Bool {
        (base.load(fromByteOffset: hasBit.offset, as: UInt8.self) & hasBit.mask) != 0
    }

    /// Returns the populated field number for the oneof at `oneofOffset`, or 0 if none is set.
    @inline(__always)
    func populatedOneofMember(at oneofOffset: Int) -> UInt32 {
        base.load(fromByteOffset: oneofOffset, as: UInt32.self)
    }

    /// Returns whether `field` is present in this message.
    func isPresent(_ field: MessageSchema.Field) -> Bool {
        withSchema { $0.isPresent(field, in: UnsafeRawPointer(base)) }
    }

    /// Returns the populated field number for `field`'s containing oneof.
    func populatedOneofMember(of field: MessageSchema.Field) -> UInt32 {
        readOnly.populatedOneofMember(of: field)
    }

    /// Updates the given has-bit and returns whether it was previously set.
    @inline(__always)
    func updatePresence(hasBit: MessageStorage.HasBit, willBeSet: Bool) -> Bool {
        let currentByte = base.load(fromByteOffset: hasBit.offset, as: UInt8.self)
        let wasSet = (currentByte & hasBit.mask) != 0
        let updatedByte = willBeSet ? (currentByte | hasBit.mask) : (currentByte & ~hasBit.mask)
        base.storeBytes(of: updatedByte, toByteOffset: hasBit.offset, as: UInt8.self)
        return wasSet
    }

    /// Updates the oneof discriminator at `oneofPresence.offset` to `oneofPresence.fieldNumber` and returns the
    /// previously populated field number.
    @inline(__always)
    func updatePopulatedOneofMember(_ oneofPresence: MessageStorage.OneofPresence) -> UInt32 {
        let oldFieldNumber = base.load(fromByteOffset: oneofPresence.offset, as: UInt32.self)
        base.storeBytes(of: oneofPresence.fieldNumber, toByteOffset: oneofPresence.offset, as: UInt32.self)
        return oldFieldNumber
    }

    /// Zeros out `count` bytes starting at `pointer`.
    func zeroOut(pointer: UnsafeMutableRawPointer, count: Int) {
        pointer.withMemoryRebound(to: UInt8.self, capacity: count) { bytes in
            bytes.initialize(repeating: 0, count: count)
        }
    }

    /// Clears any currently populated member of the oneof at `oneofOffset`.
    func clearPopulatedOneofMember(at oneofOffset: Int) {
        let oldFieldNumber = updatePopulatedOneofMember((oneofOffset, 0))
        if oldFieldNumber != 0 {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber)
        }
    }

    /// Deinitializes and clears the previously populated oneof member with `oldFieldNumber`.
    func clearPreviousOneofMember(fieldNumber oldFieldNumber: UInt32) {
        let field = withSchema { $0[fieldNumber: oldFieldNumber]! }
        if slotsArePreinitialized {
            switch field.storageBucket {
            case .string:
                rawPointer(for: field).bindMemory(to: String.self, capacity: 1).pointee = ""
            case .bytes:
                rawPointer(for: field).bindMemory(to: Data.self, capacity: 1).pointee = Data()
            case .stable:
                zeroOut(pointer: base + field.offsetOrIndexValue, count: field.scalarStride)
            default:
                preconditionFailure("Unreachable")
            }
        } else {
            let (offset, firstNontrivial) = withSchema { ($0.byteOffset(of: field), $0.firstNontrivialOffset) }
            if offset >= firstNontrivial {
                deinitializeFieldForced(field)
            }
            zeroOut(pointer: base + offset, count: field.scalarStride)
        }
    }

    /// Deinitializes `field` if it is present.
    func deinitializeField(_ field: MessageSchema.Field) {
        guard isPresent(field) else { return }
        deinitializeFieldForced(field)
    }

    /// Deinitializes a raw (non-preinitialized) non-trivial field at `pointer`, shared by `MessageStorage` and
    /// `MutableMessageStorageView`.
    @usableFromInline @inline(never)
    static func deinitializeRawField(
        _ field: MessageSchema.Field,
        at pointer: UnsafeMutableRawPointer,
        schema: MessageSchema
    ) {
        switch field.fieldMode.cardinality {
        case .map:
            schema.messageSchema(for: field).invokeWitness(.mapDeinitialize(pointer: pointer))

        case .array:
            switch field.rawFieldType {
            case .bool: pointer.bindMemory(to: [Bool].self, capacity: 1).deinitialize(count: 1)
            case .bytes: pointer.bindMemory(to: [Data].self, capacity: 1).deinitialize(count: 1)
            case .double: pointer.bindMemory(to: [Double].self, capacity: 1).deinitialize(count: 1)
            case .enum:
                schema.enumSchema(for: field).invokeWitness(.arrayDeinitialize(pointer: pointer))
            case .group, .message:
                schema.messageSchema(for: field).invokeWitness(.arrayDeinitialize(pointer: pointer))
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
                UnsafeRawPointer(pointer).load(as: Unmanaged<AnyObject>.self).release()
            default:
                break
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Deinitializes `field` assuming it is present.
    ///
    /// When `slotsArePreinitialized` is `true`, resets inline `String`/`Data` fields to `""`/`Data()` rather than
    /// destroying Swift-managed storage.
    func deinitializeFieldForced(_ field: MessageSchema.Field) {
        withSchema { schema in
            let pointer = base + schema.byteOffset(of: field)
            if !schema.isHeapBacked {
                switch field.storageBucket {
                case .string:
                    pointer.bindMemory(to: String.self, capacity: 1).pointee = ""
                case .bytes:
                    pointer.bindMemory(to: Data.self, capacity: 1).pointee = Data()
                case .stable:
                    break
                default:
                    preconditionFailure("Unreachable")
                }
                return
            }
            Self.deinitializeRawField(field, at: pointer, schema: schema)
        }
    }

    /// Deinitializes all present non-trivial fields in a raw (non-preinitialized) buffer.
    func deinitializeAllNontrivialFields() {
        assert(!slotsArePreinitialized)
        withSchema { schema in
            guard schema.firstNontrivialOffset != schema.storageSize else { return }
            let rawBase = UnsafeRawPointer(base)
            var iterator = schema.makeFieldIterator()
            while let field = iterator.next() {
                guard field.storageBucket != .stable, schema.isPresent(field, in: rawBase) else { continue }
                Self.deinitializeRawField(field, at: base + schema.byteOffset(of: field), schema: schema)
            }
        }
    }

    /// Resets a preinitialized inline storage view to its empty initial state in place without freeing any enclosing
    /// `BoxedInlineStorage`.
    func resetPreinitializedInlineForReuse() {
        assert(slotsArePreinitialized)
        withSchema { schema in
            if schema.firstNontrivialOffset > 0 {
                zeroOut(pointer: base, count: schema.firstNontrivialOffset)
            }
            if schema.firstNontrivialOffset != schema.storageSize {
                var iterator = schema.makeFieldIterator()
                while let field = iterator.next() {
                    switch field.storageBucket {
                    case .string:
                        (base + schema.byteOffset(of: field)).bindMemory(to: String.self, capacity: 1).pointee = ""
                    case .bytes:
                        (base + schema.byteOffset(of: field)).bindMemory(to: Data.self, capacity: 1).pointee = Data()
                    default:
                        break
                    }
                }
            }
            let ptr = (base + Int(schema.rareOffset)).assumingMemoryBound(to: RareStorage?.self)
            if ptr.pointee != nil {
                ptr.pointee = nil
            }
        }
    }

    /// Resets a raw contiguous buffer view (such as a temporary map entry working space) to its empty zero-initialized
    /// state so it can be reused across loop iterations without reallocating.
    func resetForReuse() {
        assert(!slotsArePreinitialized)
        deinitializeAllNontrivialFields()
        let byteCount = withSchema { $0.storageSize }
        if byteCount > 0 {
            zeroOut(pointer: base, count: byteCount)
        }
        let ptr = rarePtr
        if ptr.pointee != nil {
            if isKnownUniquelyReferenced(&ptr.pointee),
                !ptr.pointee!.hasExtensions
            {
                ptr.pointee!.unknownFields.clearKeepingCapacity()
            } else {
                ptr.pointee = nil
            }
        }
    }

    // MARK: Field-level getters (forwarding to readOnly)

    func value(of field: MessageSchema.Field, default: Bool = false) -> Bool {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: Int32 = 0) -> Int32 {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: UInt32 = 0) -> UInt32 {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: Int64 = 0) -> Int64 {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: UInt64 = 0) -> UInt64 {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: Float = 0) -> Float {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: Double = 0) -> Double {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: String = "") -> String {
        readOnly.value(of: field, default: `default`)
    }
    func value(of field: MessageSchema.Field, default: Data = Data()) -> Data {
        readOnly.value(of: field, default: `default`)
    }
    func value<T: Enum>(of field: MessageSchema.Field, default: T = .init()) -> T {
        readOnly.value(of: field, default: `default`)
    }
    func value<T>(of field: MessageSchema.Field, default: [T] = []) -> [T] {
        readOnly.value(of: field, default: `default`)
    }

    var isMessageInitializedShallow: Bool { readOnly.isMessageInitializedShallow }
    var isMessageInitializedRecursive: Bool { readOnly.isMessageInitializedRecursive }

    // MARK: Low-level scalar/nontrivial mutators (also used by ProtobufMapParticipant)

    @inline(__always)
    func updateValue<T: BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        _ = updatePresence(hasBit: hasBit, willBeSet: willBeSet)
        if willBeSet {
            (base + offset).storeBytes(of: newValue, as: T.self)
        } else {
            zeroOut(pointer: base + offset, count: MemoryLayout<T>.stride)
        }
    }

    @inline(__always)
    func updateValue<T: BitwiseCopyable>(
        at offset: Int,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence
    ) {
        let oldFieldNumber = updatePopulatedOneofMember(oneofPresence)
        if oldFieldNumber != 0 && oldFieldNumber != oneofPresence.fieldNumber {
            clearPreviousOneofMember(fieldNumber: oldFieldNumber)
        }
        (base + offset).storeBytes(of: newValue, as: T.self)
    }

    @inline(__always)
    func updateEnumValue<T: Enum>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        updateValue(at: offset, to: Int32(truncatingIfNeeded: newValue.rawValue), willBeSet: willBeSet, hasBit: hasBit)
    }

    @inline(__always)
    func updateEnumValue<T: Enum>(
        at offset: Int,
        to newValue: T,
        oneofPresence: MessageStorage.OneofPresence
    ) {
        updateValue(at: offset, to: Int32(truncatingIfNeeded: newValue.rawValue), oneofPresence: oneofPresence)
    }

    /// Updates a non-trivial value at `offset` in a raw contiguous (non-preinitialized) buffer.
    func updateNontrivialValue<T>(
        at offset: Int,
        to newValue: T,
        willBeSet: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        assert(!slotsArePreinitialized)
        let wasSet = updatePresence(hasBit: hasBit, willBeSet: willBeSet)
        let pointer = (base + offset).bindMemory(to: T.self, capacity: 1)
        switch (wasSet, willBeSet) {
        case (true, true):
            pointer.pointee = newValue
        case (true, false):
            pointer.deinitialize(count: 1)
            zeroOut(pointer: base + offset, count: MemoryLayout<T>.stride)
        case (false, true):
            pointer.initialize(to: newValue)
        case (false, false):
            break
        }
    }

    // MARK: Field-level mutators

    func updateValue(of field: MessageSchema.Field, to newValue: Bool) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : newValue,
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: Int32) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: UInt32) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: Int64) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: UInt64) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: Float) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue.bitPattern != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    func updateValue(of field: MessageSchema.Field, to newValue: Double) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : (newValue.bitPattern != 0),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    @inline(never)
    func updateValue(of field: MessageSchema.Field, to newValue: String) {
        let (presence, hasPresence, preinit) = withSchema {
            ($0.presence(of: field), $0.fieldHasPresence(field), !$0.isHeapBacked)
        }
        let pointer = rawPointer(for: field).bindMemory(to: String.self, capacity: 1)
        if preinit {
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                let willBeSet = hasPresence ? true : !newValue.isEmpty
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: willBeSet)
                pointer.pointee = willBeSet ? newValue : ""
            case .oneOfMember(let oneofOffset):
                let oldFieldNumber = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                if oldFieldNumber != 0 && oldFieldNumber != field.fieldNumber {
                    clearPreviousOneofMember(fieldNumber: oldFieldNumber)
                }
                pointer.pointee = newValue
            }
        } else {
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                let willBeSet = hasPresence ? true : !newValue.isEmpty
                let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: willBeSet)
                switch (wasSet, willBeSet) {
                case (true, true):
                    pointer.pointee = newValue
                case (true, false):
                    pointer.deinitialize(count: 1)
                    zeroOut(pointer: UnsafeMutableRawPointer(pointer), count: MemoryLayout<String>.stride)
                case (false, true):
                    pointer.initialize(to: newValue)
                case (false, false):
                    break
                }
            case .oneOfMember(let oneofOffset):
                let oldFieldNumber = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                if oldFieldNumber == field.fieldNumber {
                    pointer.pointee = newValue
                } else {
                    if oldFieldNumber != 0 {
                        clearPreviousOneofMember(fieldNumber: oldFieldNumber)
                    }
                    pointer.initialize(to: newValue)
                }
            }
        }
    }

    @inline(never)
    func updateValue(of field: MessageSchema.Field, to newValue: Data) {
        let (presence, hasPresence, preinit) = withSchema {
            ($0.presence(of: field), $0.fieldHasPresence(field), !$0.isHeapBacked)
        }
        let pointer = rawPointer(for: field).bindMemory(to: Data.self, capacity: 1)
        if preinit {
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                let willBeSet = hasPresence ? true : !newValue.isEmpty
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: willBeSet)
                pointer.pointee = willBeSet ? newValue : Data()
            case .oneOfMember(let oneofOffset):
                let oldFieldNumber = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                if oldFieldNumber != 0 && oldFieldNumber != field.fieldNumber {
                    clearPreviousOneofMember(fieldNumber: oldFieldNumber)
                }
                pointer.pointee = newValue
            }
        } else {
            switch presence {
            case .hasBit(let hasByteOffset, let hasMask):
                let willBeSet = hasPresence ? true : !newValue.isEmpty
                let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: willBeSet)
                switch (wasSet, willBeSet) {
                case (true, true):
                    pointer.pointee = newValue
                case (true, false):
                    pointer.deinitialize(count: 1)
                    zeroOut(pointer: UnsafeMutableRawPointer(pointer), count: MemoryLayout<Data>.stride)
                case (false, true):
                    pointer.initialize(to: newValue)
                case (false, false):
                    break
                }
            case .oneOfMember(let oneofOffset):
                let oldFieldNumber = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                if oldFieldNumber == field.fieldNumber {
                    pointer.pointee = newValue
                } else {
                    if oldFieldNumber != 0 {
                        clearPreviousOneofMember(fieldNumber: oldFieldNumber)
                    }
                    pointer.initialize(to: newValue)
                }
            }
        }
    }

    func updateValue<T: Enum>(of field: MessageSchema.Field, to newValue: T) {
        let (offset, presence, hasPresence) = withSchema {
            ($0.byteOffset(of: field), $0.presence(of: field), $0.fieldHasPresence(field))
        }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            updateEnumValue(
                at: offset,
                to: newValue,
                willBeSet: hasPresence ? true : newValue != T(),
                hasBit: (hasByteOffset, hasMask)
            )
        case .oneOfMember(let oneofOffset):
            updateEnumValue(at: offset, to: newValue, oneofPresence: (oneofOffset, field.fieldNumber))
        }
    }

    /// Appends `value` to a repeated field (only supported on heap/stack storage).
    func appendValue<T>(_ value: T, to field: MessageSchema.Field) {
        assert(!slotsArePreinitialized)
        let pointer = rawPointer(for: field).bindMemory(to: [T].self, capacity: 1)
        if !isPresent(field) {
            pointer.initialize(to: [value])
            switch withSchema({ $0.presence(of: field) }) {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        } else {
            pointer.pointee.append(value)
        }
    }

    /// Clears a non-enum field, tracking presence and respecting `slotsArePreinitialized`.
    func clearValue<T>(of field: MessageSchema.Field, type: T.Type = T.self) {
        let presence = withSchema { $0.presence(of: field) }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            guard wasSet else { return }
            if slotsArePreinitialized {
                if field.storageBucket == .string {
                    rawPointer(for: field).bindMemory(to: String.self, capacity: 1).pointee = ""
                } else if field.storageBucket == .bytes {
                    rawPointer(for: field).bindMemory(to: Data.self, capacity: 1).pointee = Data()
                } else {
                    zeroOut(pointer: rawPointer(for: field), count: MemoryLayout<T>.stride)
                }
            } else {
                let raw = rawPointer(for: field)
                raw.bindMemory(to: T.self, capacity: 1).deinitialize(count: 1)
                zeroOut(pointer: raw, count: MemoryLayout<T>.stride)
            }
        case .oneOfMember(let oneofOffset):
            if populatedOneofMember(at: oneofOffset) == field.fieldNumber {
                clearPopulatedOneofMember(at: oneofOffset)
            }
        }
    }

    /// Clears a singular enum field (stored as a 4-byte `Int32` raw value).
    func clearValue<T: Enum>(of field: MessageSchema.Field, type: T.Type = T.self) {
        let presence = withSchema { $0.presence(of: field) }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            let wasSet = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: false)
            if wasSet {
                zeroOut(pointer: rawPointer(for: field), count: MemoryLayout<Int32>.stride)
            }
        case .oneOfMember(let oneofOffset):
            if populatedOneofMember(at: oneofOffset) == field.fieldNumber {
                clearPopulatedOneofMember(at: oneofOffset)
            }
        }
    }
}

extension MessageSchema {
    /// Allocates temporary mutable storage matching `self`'s layout (a `MessageStorage` for heap-backed schemas, or a
    /// stack-allocated inline message for inline-backed schemas) and invokes `body` with a `MutableMessageStorageView`.
    @inline(never)
    func withTemporaryMutableStorageView(
        _ body: (MutableMessageStorageView) throws -> Void
    ) throws {
        if isHeapBacked {
            let storage = MessageStorage.create(schema: self)
            defer { _fixLifetime(storage) }
            try body(storage.makeUniqueMutableStorageView())
            return
        }
        try withoutActuallyEscaping(body) { escapingBody in
            var ctx = (
                body: escapingBody,
                error: nil as (any Error)?
            )
            var dummy: UInt8 = 0
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                var req = MutableVisitRequest(
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { viewPtr, rawCtx in
                        let typed = rawCtx.assumingMemoryBound(
                            to: (
                                body: (MutableMessageStorageView) throws -> Void,
                                error: (any Error)?
                            ).self
                        )
                        do {
                            try typed.pointee.body(viewPtr.pointee)
                        } catch {
                            typed.pointee.error = error
                        }
                        // Return `false` so `.directMessageInitializeAndVisit` destroys the temporary
                        // stack message on exit without writing to `dummy`.
                        return false
                    }
                )
                withUnsafeMutablePointer(to: &dummy) { dummyPtr in
                    withUnsafeMutablePointer(to: &req) { reqPtr in
                        invokeWitness(
                            .directMessageInitializeAndVisit(
                                pointer: UnsafeMutableRawPointer(dummyPtr),
                                request: reqPtr
                            )
                        )
                    }
                }
            }
            if let error = ctx.error {
                throw error
            }
        }
    }
}
