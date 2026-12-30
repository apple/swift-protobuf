// Sources/SwiftProtobuf/RareStorage.swift - Storage for a message's unknown fields and extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Manages the lazily allocated side-table storage for a message's unknown fields and extension fields.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Lazily allocated side-table storage for a message's rarely populated state: unknown fields and extension values.
///
/// Keeping unknown fields and extensions behind a single optional reference on `MessageStorage` shrinks every message's
/// header without adding an extra pointer hop or wrapper allocation for extensions.
///
/// This class is not thread-safe; it contains mutable state and participates in nested copy-on-write managed by its
/// owning `MessageStorage`. Callers must obtain a uniquely referenced instance via `MutableMessageStorageView.uniqueRareStorage()`
/// before mutating it.
@_spi(ForGeneratedCodeOnly)
public final class RareStorage {
    /// A single stored extension value, along with its field number.
    ///
    /// The field number is stored alongside the value (rather than being read from its schema) so that lookups can
    /// compare field numbers without an extra indirection.
    @usableFromInline struct Entry: ~Copyable {
        let fieldNumber: UInt32
        @usableFromInline var value: ExtensionValueStorage

        @usableFromInline
        init(fieldNumber: UInt32, value: consuming ExtensionValueStorage) {
            self.fieldNumber = fieldNumber
            self.value = value
        }
    }

    /// The storage used for unknown fields.
    public var unknownFields: UnknownStorage

    /// The stored values of the extension fields, sorted in ascending order by field number.
    ///
    /// Messages rarely have more than a handful of extensions set, so a sorted buffer is smaller and faster than a
    /// dictionary for the operations we need: lookups use a binary search, setting fields in increasing field number
    /// order (the common case, e.g., while decoding) is an append, and serialization, equality, and hashing can iterate
    /// in order without sorting.
    ///
    /// The first `entryCount` elements of this buffer are initialized; the rest of its `entryCapacity` elements are
    /// uninitialized. It is `nil` until the first value is stored.
    ///
    /// Ideally this would be a `UniqueArray<Entry>`, which supports non-copyable elements, but that requires a newer
    /// runtime than the OS versions we still need to support.
    @usableFromInline var entries: UnsafeMutablePointer<Entry>?

    /// The number of initialized elements in `entries`.
    var entryCount: UInt32

    /// The number of elements that `entries` has room for.
    var entryCapacity: UInt32

    init() {
        self.unknownFields = UnknownStorage()
        self.entries = nil
        self.entryCount = 0
        self.entryCapacity = 0
    }

    deinit {
        if let entries {
            entries.deinitialize(count: Int(entryCount))
            entries.deallocate()
        }
    }

    /// A shared empty instance that is returned when reading the extensions of a message that has never allocated rare
    /// storage, so that reads do not need to allocate.
    ///
    /// This instance must never be mutated.
    nonisolated(unsafe) static let empty = RareStorage()

    /// Indicates whether any extension values are stored.
    var hasExtensions: Bool {
        entryCount != 0
    }

    /// Indicates whether neither unknown fields nor extension values are stored.
    var isEmpty: Bool {
        entryCount == 0 && unknownFields.data.isEmpty
    }

    /// Indicates whether an extension entry buffer has been allocated. Exposed for testing.
    package var hasAllocatedExtensionEntries: Bool {
        entries != nil
    }

    /// The field numbers of the stored extension values, in ascending order.
    ///
    /// TODO: This only has package visibility to allow tests to inspect which extensions are stored. When we have a
    /// true reflection API, use that instead and remove this.
    package var fieldNumbers: [UInt32] {
        (0..<Int(entryCount)).map { entries.unsafelyUnwrapped[$0].fieldNumber }
    }

    /// Returns the index of the entry with the given field number if present, or the index at which such an entry would
    /// be inserted to keep `entries` sorted.
    @usableFromInline
    func index(forFieldNumber fieldNumber: UInt32) -> (index: Int, found: Bool) {
        var low = 0
        var high = Int(entryCount)
        while low < high {
            let mid = low &+ (high &- low) >> 1
            let midFieldNumber = entries.unsafelyUnwrapped[mid].fieldNumber
            if midFieldNumber < fieldNumber {
                low = mid &+ 1
            } else if midFieldNumber > fieldNumber {
                high = mid
            } else {
                return (mid, true)
            }
        }
        return (low, false)
    }

    /// Calls the given closure with the stored value for the given extension and returns its result, or returns nil
    /// without calling it if no compatible value is stored for that extension.
    ///
    /// The value is only borrowed for the duration of the call; the storage must not be mutated until the closure
    /// returns.
    ///
    /// This is `@inlinable` because the public `@_alwaysEmitIntoClient` accessors below call it from generated code in
    /// other modules. Inlining it there lets the compiler specialize `Result` and inline the closure instead of making
    /// an unspecialized generic call with a closure context. The other helpers are only called from within this module,
    /// so they don't need it.
    @inlinable
    func withStoredValue<Result>(
        for ext: ExtensionSchema,
        _ body: (borrowing ExtensionValueStorage) throws -> Result
    ) rethrows -> Result? {
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        guard found, entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) else {
            return nil
        }
        return try body(entries.unsafelyUnwrapped[index].value)
    }

    /// Calls the given closure with mutable access to the stored value for the given field number and returns its
    /// result, or returns nil without calling it if no value is stored for that field number.
    func withMutableStoredValue<Result>(
        forFieldNumber fieldNumber: UInt32,
        _ body: (inout ExtensionValueStorage) throws -> Result
    ) rethrows -> Result? {
        assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
        let (index, found) = index(forFieldNumber: fieldNumber)
        guard found else { return nil }
        return try body(&entries.unsafelyUnwrapped[index].value)
    }

    /// Calls the given closure with mutable access to the stored value for the given extension and returns its result,
    /// or returns nil without calling it if no compatible value is stored for that extension.
    func withMutableStoredValue<Result>(
        for ext: ExtensionSchema,
        _ body: (inout ExtensionValueStorage) throws -> Result
    ) rethrows -> Result? {
        assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        guard found, entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) else {
            return nil
        }
        return try body(&entries.unsafelyUnwrapped[index].value)
    }

    /// Calls the given closure with mutable access to the stored value for the given extension and returns its result,
    /// first storing the value returned by `makeValue` if no compatible value is stored yet.
    func withMutableStoredValue<Result>(
        for ext: ExtensionSchema,
        insertingIfAbsent makeValue: () -> ExtensionValueStorage,
        body: (inout ExtensionValueStorage) throws -> Result
    ) rethrows -> Result {
        assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
        let fieldNumber = ext.cachedFieldNumber
        let (index, found) = index(forFieldNumber: fieldNumber)
        if !found {
            insertEntry(Entry(fieldNumber: fieldNumber, value: makeValue()), at: index)
        } else if !entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) {
            entries.unsafelyUnwrapped[index].value = makeValue()
        }
        return try body(&entries.unsafelyUnwrapped[index].value)
    }

    /// Calls the given closure with the field number and value of each stored extension, in ascending order by field
    /// number.
    ///
    /// The values are only borrowed for the duration of each call; the storage must not be mutated until the closure
    /// returns.
    func forEachStoredValue(_ body: (UInt32, borrowing ExtensionValueStorage) throws -> Void) rethrows {
        guard let entries else { return }
        for i in 0..<Int(entryCount) {
            try body(entries[i].fieldNumber, entries[i].value)
        }
    }

    /// Stores the given value, keeping `entries` sorted by field number.
    ///
    /// If a value is already stored for the same field number, it is replaced and deinitialized.
    @usableFromInline
    func setStoredValue(_ newValue: consuming ExtensionValueStorage) {
        let fieldNumber = newValue.schema.cachedFieldNumber
        let count = Int(entryCount)
        // Fast path: fields are most often set in increasing field number order.
        if count == 0 || entries.unsafelyUnwrapped[count &- 1].fieldNumber < fieldNumber {
            insertEntry(Entry(fieldNumber: fieldNumber, value: newValue), at: count)
            return
        }
        let (index, found) = index(forFieldNumber: fieldNumber)
        if found {
            assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
            // Assigning over the existing value deinitializes it.
            entries.unsafelyUnwrapped[index].value = newValue
        } else {
            insertEntry(Entry(fieldNumber: fieldNumber, value: newValue), at: index)
        }
    }

    /// Removes and deinitializes the stored value for the given extension, if a compatible value is present.
    @usableFromInline
    func removeStoredValue(for ext: ExtensionSchema) {
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        guard found, entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) else {
            return
        }
        removeEntry(at: index)
    }

    /// Removes and deinitializes the entry at `index`.
    @usableFromInline
    func removeEntry(at index: Int) {
        let base = entries.unsafelyUnwrapped
        let count = Int(entryCount)
        // Move the entry out and close the gap before the removed value is deinitialized, so that
        // the storage is in a consistent state while that happens.
        let removed = (base + index).move()
        let trailingCount = count &- index &- 1
        if trailingCount > 0 {
            (base + index).moveInitialize(from: base + index + 1, count: trailingCount)
        }
        entryCount &-= 1
        _ = consume removed
    }

    /// Stores the given entry at `index`, replacing the existing entry in place if one is already stored for the same
    /// field number or inserting a new entry otherwise.
    ///
    /// - Precondition: Either `entries[index].fieldNumber == entry.fieldNumber`, or inserting `entry` at `index` keeps
    ///   `entries` sorted by field number with no duplicates.
    @usableFromInline
    func insertOrReplaceEntry(_ entry: consuming Entry, at index: Int) {
        assert(index >= 0 && index <= Int(entryCount), "Extension entry index out of range")
        if index < Int(entryCount), entries.unsafelyUnwrapped[index].fieldNumber == entry.fieldNumber {
            assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
            entries.unsafelyUnwrapped[index] = entry
        } else {
            insertEntry(entry, at: index)
        }
    }

    /// Inserts the given entry at the given index, growing the buffer if needed.
    ///
    /// - Precondition: Inserting the entry at `index` must keep `entries` sorted by field number, and no entry may
    ///   already be stored for its field number.
    @usableFromInline
    func insertEntry(_ entry: consuming Entry, at index: Int) {
        assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
        let count = Int(entryCount)
        assert(index >= 0 && index <= count, "Extension entry index out of range")
        if entryCount == entryCapacity {
            let maxCapacity = Swift.min(UInt64(UInt32.max), UInt64(Int.max))
            precondition(UInt64(entryCount) < maxCapacity, "Extension storage capacity exceeded")
            let newCapacity =
                entryCapacity == 0
                ? 4
                : Int(Swift.min(UInt64(entryCapacity) &* 2, maxCapacity))
            reallocateEntries(capacity: newCapacity)
        }
        let base = entries.unsafelyUnwrapped
        let trailingCount = count &- index
        if trailingCount > 0 {
            (base + index + 1).moveInitialize(from: base + index, count: trailingCount)
        }
        (base + index).initialize(to: entry)
        entryCount &+= 1
    }

    /// Moves the stored entries into a newly allocated buffer with the given capacity.
    ///
    /// - Precondition: `capacity` must be at least `entryCount`.
    private func reallocateEntries(capacity: Int) {
        let count = Int(entryCount)
        precondition(
            capacity >= count && UInt32(exactly: capacity) != nil,
            "Extension storage capacity must not drop below its count"
        )
        let newEntries = UnsafeMutablePointer<Entry>.allocate(capacity: capacity)
        if let entries {
            newEntries.moveInitialize(from: entries, count: count)
            entries.deallocate()
        }
        entries = newEntries
        entryCapacity = UInt32(capacity)
    }

    @inline(never)
    func copy() -> RareStorage {
        let destination = RareStorage()
        destination.unknownFields = unknownFields
        guard entryCount > 0 else {
            return destination
        }
        destination.reallocateEntries(capacity: Int(entryCount))
        forEachStoredValue { fieldNumber, value in
            let ext = value.schema
            let field = ext.field
            let destinationValue: ExtensionValueStorage
            switch field.fieldMode.cardinality {
            case .map:
                preconditionFailure("Unreachable")

            case .array:
                switch field.rawFieldType {
                case .bool:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Bool].self))
                case .bytes:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Data].self))
                case .double:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Double].self))
                case .enum:
                    destinationValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                        value.withUnsafeStoragePointer { srcPtr in
                            ext.enumSchema.invokeWitness(
                                .arrayCopyInitialize(source: srcPtr, destination: destPtr)
                            )
                        }
                    }
                case .group, .message:
                    destinationValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                        value.withUnsafeStoragePointer { srcPtr in
                            ext.messageSchema.invokeWitness(
                                .arrayCopyInitialize(source: srcPtr, destination: destPtr)
                            )
                        }
                    }
                case .fixed32, .uint32:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [UInt32].self))
                case .fixed64, .uint64:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [UInt64].self))
                case .float:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Float].self))
                case .int32, .sfixed32, .sint32:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Int32].self))
                case .int64, .sfixed64, .sint64:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [Int64].self))
                case .string:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: [String].self))
                default:
                    preconditionFailure("Unreachable")
                }

            case .scalar:
                switch field.rawFieldType {
                case .bytes:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: Data.self))

                case .group, .message:
                    destinationValue = ExtensionValueStorage(initializingSchema: ext) { destPtr in
                        value.withUnsafeStoragePointer { srcPtr in
                            ext.messageSchema.invokeWitness(
                                .directMessageCopyInitialize(source: srcPtr, destination: destPtr)
                            )
                        }
                    }

                case .string:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: String.self))

                default:
                    // It is a POD, so it's safe to just bitwise-copy the value instead of going
                    // through the `copyField` helper.
                    destinationValue = ExtensionValueStorage(bitwiseCopyingTrivialValueOf: value)
                }

            default:
                preconditionFailure("Unreachable")
            }

            // We append to the destination buffer directly here instead of using `setStoredValue`
            // because the source values are already sorted and the new storage has enough capacity.
            (destination.entries.unsafelyUnwrapped + Int(destination.entryCount)).initialize(
                to: Entry(fieldNumber: fieldNumber, value: destinationValue)
            )
            destination.entryCount &+= 1
        }
        return destination
    }

    /// Indicates whether all message and group fields that are present are initialized.
    var allSubmessagesAreInitialized: Bool {
        for i in 0..<Int(entryCount) {
            let ext = entries.unsafelyUnwrapped[i].value.schema
            let field = ext.field
            if field.rawFieldType == .message || field.rawFieldType == .group {
                let submessageSchema = ext.messageSchema
                if submessageSchema.hasNoTransitiveRequiredFields
                    && submessageSchema.extensibilityMode == .nonextensible
                {
                    continue
                }
                switch field.fieldMode.cardinality {
                case .map:
                    preconditionFailure("Unreachable")

                case .array:
                    let count = entries.unsafelyUnwrapped[i].value.elementCountOfRepeatedMessageField
                    for j in 0..<count {
                        guard entries.unsafelyUnwrapped[i].value.isRepeatedMessageElementInitialized(at: j) else {
                            return false
                        }
                    }

                case .scalar:
                    guard entries.unsafelyUnwrapped[i].value.isSingularMessageFieldInitialized else {
                        return false
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            }
        }
        return true
    }
}

extension RareStorage {
    /// Returns the value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: BitwiseCopyable>(
        of ext: ExtensionSchema,
        default: @autoclosure () -> Value
    ) -> Value {
        withStoredValue(for: ext) { $0.value(as: Value.self) } ?? `default`()
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: Enum>(
        of ext: ExtensionSchema,
        default: @autoclosure () -> Value
    ) -> Value {
        guard let rawValue = withStoredValue(for: ext, { $0.value(as: Int32.self) }) else {
            return `default`()
        }
        return Value(rawValue: Int(rawValue))!
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: Enum & BitwiseCopyable>(
        of ext: ExtensionSchema,
        default: @autoclosure () -> Value
    ) -> Value {
        guard let rawValue = withStoredValue(for: ext, { $0.value(as: Int32.self) }) else {
            return `default`()
        }
        return Value(rawValue: Int(rawValue))!
    }

    /// Returns the value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value>(
        of ext: ExtensionSchema,
        default: @autoclosure () -> Value
    ) -> Value {
        withStoredValue(for: ext) { $0.value(as: Value.self) } ?? `default`()
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it is not set.
    ///
    /// This overload is used when weak imports are enabled; it initializes the enum using its witness table rather than
    /// calling `Value(rawValue:)` directly, avoiding strong references to weakly imported enum types.
    @_alwaysEmitIntoClient @inline(__always)
    public func enumValue<Value: Enum>(
        of ext: ExtensionSchema,
        default defaultValue: @autoclosure () -> Value
    ) -> Value {
        guard let rawValue = withStoredValue(for: ext, { $0.value(as: Int32.self) }) else {
            return defaultValue()
        }
        return withUnsafeTemporaryAllocation(of: Value.self, capacity: 1) { buffer in
            ext.enumSchema.invokeWitness(
                .enumInitialize(rawValue: rawValue, pointer: buffer.baseAddress!)
            )
            return buffer.baseAddress!.move()
        }
    }

    /// Returns the submessage value of the given message extension, or the default value if it is not set.
    ///
    /// This overload is used when weak imports are enabled; it initializes the default submessage using its extension
    /// schema rather than calling `Value()` directly, avoiding strong references to weakly imported message types.
    @_alwaysEmitIntoClient @inline(__always)
    public func messageValue<Value: Message>(of ext: ExtensionSchema) -> Value {
        if let value = withStoredValue(for: ext, { $0.value(as: Value.self) }) {
            return value
        }
        return withUnsafeTemporaryAllocation(of: Value.self, capacity: 1) { buffer in
            ext.messageSchema.invokeWitness(
                .directMessageInitializeDefault(pointer: buffer.baseAddress!)
            )
            return buffer.baseAddress!.move()
        }
    }

    /// Returns a value indicating whether the given message extension is set.
    @_alwaysEmitIntoClient @inline(__always)
    public func hasValue(for ext: ExtensionSchema) -> Bool {
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        return found && entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext)
    }

    /// Updates the value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateValue<Value: BitwiseCopyable>(of ext: ExtensionSchema, to newValue: Value) {
        setStoredValue(ExtensionValueStorage(schema: ext, value: newValue))
    }

    /// Updates the protobuf enum value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateValue<Value: Enum>(of ext: ExtensionSchema, to newValue: Value) {
        setStoredValue(
            ExtensionValueStorage(
                schema: ext,
                value: Int32(truncatingIfNeeded: newValue.rawValue)
            )
        )
    }

    /// Updates the protobuf enum value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateValue<Value: Enum & BitwiseCopyable>(of ext: ExtensionSchema, to newValue: Value) {
        setStoredValue(
            ExtensionValueStorage(
                schema: ext,
                value: Int32(truncatingIfNeeded: newValue.rawValue)
            )
        )
    }

    /// Updates the protobuf enum value of the given message extension.
    ///
    /// This function is used when weak imports are enabled; it extracts the raw value using its witness table rather
    /// than calling `newValue.rawValue` directly, avoiding strong references to weakly imported enum types.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateEnumValue<Value: Enum>(of ext: ExtensionSchema, to newValue: Value) {
        var rawValue: Int32 = 0
        withUnsafePointer(to: newValue) { pointer in
            withUnsafeMutablePointer(to: &rawValue) { result in
                ext.enumSchema.invokeWitness(
                    .enumGetRawValue(pointer: pointer, result: result)
                )
            }
        }
        setStoredValue(ExtensionValueStorage(schema: ext, value: rawValue))
    }

    /// Updates the array value of the given repeated message extension, or clears it if the new array is empty.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateValue<Element>(of ext: ExtensionSchema, to newValue: [Element]) {
        if newValue.isEmpty {
            clearValue(of: ext)
        } else {
            setStoredValue(ExtensionValueStorage(schema: ext, value: newValue))
        }
    }

    /// Updates the value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func updateValue<Value>(of ext: ExtensionSchema, to newValue: Value) {
        setStoredValue(ExtensionValueStorage(schema: ext, value: newValue))
    }

    @usableFromInline @inline(never)
    func insertDefaultMessageEntry(for ext: ExtensionSchema, at index: Int) {
        let value = ExtensionValueStorage(initializingSchema: ext) { pointer in
            ext.messageSchema.invokeWitness(.directMessageInitializeDefault(pointer: pointer))
        }
        insertEntry(Entry(fieldNumber: ext.cachedFieldNumber, value: value), at: index)
    }

    /// Clears the value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func clearValue(of ext: ExtensionSchema) {
        removeStoredValue(for: ext)
    }

    /// Appends the given value to the array-typed value of the message extension, creating a new array if it is not
    /// already present.
    func appendValue<Value>(_ value: Value, to ext: ExtensionSchema) {
        withMutableStoredValue(
            for: ext,
            insertingIfAbsent: { ExtensionValueStorage(schema: ext, value: [Value]()) },
            body: { stored in
                stored.withUnsafeMutablePointerToValue(as: [Value].self) { $0.pointee.append(value) }
            }
        )
    }
}

extension RareStorage {
    @inline(never)
    func isEqual(to other: RareStorage) -> Bool {
        // Identical storages mean they must be equal.
        if self === other {
            return true
        }
        if (!unknownFields.data.isEmpty || !other.unknownFields.data.isEmpty)
            && unknownFields.data != other.unknownFields.data
        {
            return false
        }
        // If the number of extension values differs, we know they're unequal.
        guard self.entryCount == other.entryCount else {
            return false
        }

        // Both buffers are sorted by field number, so equal storages have the same field numbers
        // at the same positions and we can compare them pairwise.
        for i in 0..<Int(entryCount) {
            let lhs = self.entries.unsafelyUnwrapped + i
            let rhs = other.entries.unsafelyUnwrapped + i
            guard lhs.pointee.fieldNumber == rhs.pointee.fieldNumber,
                RareStorage.isExtensionValue(lhs.pointee.value, equalTo: rhs.pointee.value)
            else {
                return false
            }
        }
        return true
    }

    /// Returns a value indicating whether two values for the same extension field are equal.
    private static func isExtensionValue(
        _ lhs: borrowing ExtensionValueStorage,
        equalTo rhs: borrowing ExtensionValueStorage
    ) -> Bool {
        let ext = lhs.schema
        guard ext.isCompatible(with: rhs.schema) else {
            return false
        }
        let field = ext.field
        switch field.fieldMode.cardinality {
        case .map:
            preconditionFailure("Unreachable")

        case .array:
            switch field.rawFieldType {
            case .bool: return isExtensionValue(lhs, equalTo: rhs, type: [Bool].self)
            case .bytes: return isExtensionValue(lhs, equalTo: rhs, type: [Data].self)
            case .double: return isExtensionValue(lhs, equalTo: rhs, type: [Double].self)
            case .enum:
                let lhsCount = lhs.elementCountOfRepeatedEnumField
                guard lhsCount == rhs.elementCountOfRepeatedEnumField else {
                    return false
                }
                for i in 0..<lhsCount {
                    guard lhs.rawValue(atRepeatedEnumFieldIndex: i) == rhs.rawValue(atRepeatedEnumFieldIndex: i)
                    else {
                        return false
                    }
                }
                return true
            case .group, .message:
                let lhsCount = lhs.elementCountOfRepeatedMessageField
                guard lhsCount == rhs.elementCountOfRepeatedMessageField else {
                    return false
                }
                for i in 0..<lhsCount {
                    guard ExtensionValueStorage.areRepeatedMessageElementsEqual(lhs, rhs, at: i) else {
                        return false
                    }
                }
                return true
            case .fixed32, .uint32: return isExtensionValue(lhs, equalTo: rhs, type: [UInt32].self)
            case .fixed64, .uint64: return isExtensionValue(lhs, equalTo: rhs, type: [UInt64].self)
            case .float: return isExtensionValue(lhs, equalTo: rhs, type: [Float].self)
            case .int32, .sfixed32, .sint32: return isExtensionValue(lhs, equalTo: rhs, type: [Int32].self)
            case .int64, .sfixed64, .sint64: return isExtensionValue(lhs, equalTo: rhs, type: [Int64].self)
            case .string: return isExtensionValue(lhs, equalTo: rhs, type: [String].self)
            default: preconditionFailure("Unreachable")
            }

        case .scalar:
            switch field.rawFieldType {
            case .bool: return isExtensionValue(lhs, equalTo: rhs, type: Bool.self)
            case .bytes: return isExtensionValue(lhs, equalTo: rhs, type: Data.self)
            case .double: return isExtensionValue(lhs, equalTo: rhs, type: Double.self)
            case .enum:
                // Singular enum fields are stored as their raw value.
                return isExtensionValue(lhs, equalTo: rhs, type: Int32.self)
            case .group, .message:
                return ExtensionValueStorage.areSingularMessagesEqual(lhs, rhs)
            case .fixed32, .uint32: return isExtensionValue(lhs, equalTo: rhs, type: UInt32.self)
            case .fixed64, .uint64: return isExtensionValue(lhs, equalTo: rhs, type: UInt64.self)
            case .float: return isExtensionValue(lhs, equalTo: rhs, type: Float.self)
            case .int32, .sfixed32, .sint32: return isExtensionValue(lhs, equalTo: rhs, type: Int32.self)
            case .int64, .sfixed64, .sint64: return isExtensionValue(lhs, equalTo: rhs, type: Int64.self)
            case .string: return isExtensionValue(lhs, equalTo: rhs, type: String.self)
            default: preconditionFailure("Unreachable")
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    @inline(__always)
    private static func isExtensionValue<T: BitwiseCopyable & Equatable>(
        _ lhs: borrowing ExtensionValueStorage,
        equalTo rhs: borrowing ExtensionValueStorage,
        type: T.Type
    ) -> Bool {
        lhs.value(as: T.self) == rhs.value(as: T.self)
    }

    @inline(never)
    private static func isExtensionValue<T: Equatable>(
        _ lhs: borrowing ExtensionValueStorage,
        equalTo rhs: borrowing ExtensionValueStorage,
        type: T.Type
    ) -> Bool {
        lhs.value(as: T.self) == rhs.value(as: T.self)
    }
}

extension RareStorage {
    @inline(never)
    private static func hashExtensionValue<T: Hashable>(
        _ value: borrowing ExtensionValueStorage,
        type: T.Type,
        into hasher: inout Hasher
    ) {
        hasher.combine(value.value(as: T.self))
    }

    @inline(never)
    func hash(into hasher: inout Hasher) {
        if !unknownFields.data.isEmpty {
            hasher.combine(unknownFields.data)
        }
        // `entries` is sorted by field number, so equal storages always hash their entries in the
        // same order and we can combine them directly into the hasher.
        forEachStoredValue { fieldNumber, value in
            hasher.combine(fieldNumber)
            let ext = value.schema
            let field = ext.field
            switch field.fieldMode.cardinality {
            case .map:
                preconditionFailure("Unreachable")

            case .array:
                switch field.rawFieldType {
                case .bool: Self.hashExtensionValue(value, type: [Bool].self, into: &hasher)
                case .bytes: Self.hashExtensionValue(value, type: [Data].self, into: &hasher)
                case .double: Self.hashExtensionValue(value, type: [Double].self, into: &hasher)
                case .enum:
                    let count = value.elementCountOfRepeatedEnumField
                    hasher.combine(count)
                    for i in 0..<count {
                        hasher.combine(value.rawValue(atRepeatedEnumFieldIndex: i))
                    }
                case .group, .message:
                    let count = value.elementCountOfRepeatedMessageField
                    hasher.combine(count)
                    for i in 0..<count {
                        value.hashRepeatedMessageElement(at: i, into: &hasher)
                    }
                case .fixed32, .uint32: Self.hashExtensionValue(value, type: [UInt32].self, into: &hasher)
                case .fixed64, .uint64: Self.hashExtensionValue(value, type: [UInt64].self, into: &hasher)
                case .float: Self.hashExtensionValue(value, type: [Float].self, into: &hasher)
                case .int32, .sfixed32, .sint32: Self.hashExtensionValue(value, type: [Int32].self, into: &hasher)
                case .int64, .sfixed64, .sint64: Self.hashExtensionValue(value, type: [Int64].self, into: &hasher)
                case .string: Self.hashExtensionValue(value, type: [String].self, into: &hasher)
                default: preconditionFailure("Unreachable")
                }

            case .scalar:
                switch field.rawFieldType {
                case .bool: hasher.combine(value.value(as: Bool.self))
                case .bytes: Self.hashExtensionValue(value, type: Data.self, into: &hasher)
                case .double: hasher.combine(value.value(as: Double.self))
                case .enum:
                    // Singular enum fields are stored as their raw value.
                    hasher.combine(value.value(as: Int32.self))
                case .group, .message:
                    value.hashSingularMessage(into: &hasher)
                case .fixed32, .uint32: hasher.combine(value.value(as: UInt32.self))
                case .fixed64, .uint64: hasher.combine(value.value(as: UInt64.self))
                case .float: hasher.combine(value.value(as: Float.self))
                case .int32, .sfixed32, .sint32: hasher.combine(value.value(as: Int32.self))
                case .int64, .sfixed64, .sint64: hasher.combine(value.value(as: Int64.self))
                case .string: Self.hashExtensionValue(value, type: String.self, into: &hasher)
                default: preconditionFailure("Unreachable")
                }

            default:
                preconditionFailure("Unreachable")
            }
        }
    }
}
