// Sources/SwiftProtobuf/ExtensionStorage.swift - Storage for a message's extension fields
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Manages the storage of and access to all extension fields in a message.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The storage for all of the extension fields in a message.
///
/// This class is not thread-safe; it contains mutable state. It is the responsibility of the
/// CoW message that owns it to ensure that a deep copy is made before any mutating operation.
@_spi(ForGeneratedCodeOnly)
public final class ExtensionStorage {
    /// The stored values of the extension fields, sorted in ascending order by field number.
    ///
    /// Messages rarely have more than a handful of extensions set, so a sorted array is smaller and
    /// faster than a dictionary for the operations we need: lookups use a binary search, setting
    /// fields in increasing field number order (the common case, e.g., while decoding) is an
    /// append, and serialization, equality, and hashing can iterate in order without sorting.
    ///
    /// TODO: This only has package visibility to allow MessageSet tests to access the values.
    /// When we have a true reflection API, use that instead and make this internal again.
    @usableFromInline package var values: [(fieldNumber: UInt32, value: ExtensionValueStorage)]

    init() {
        self.values = []
    }

    deinit {
        for (_, value) in values {
            value.release()
        }
    }

    /// A shared empty instance that is returned when reading the extensions of a message that has
    /// never had any set, so that reads do not need to allocate.
    ///
    /// This instance must never be mutated.
    nonisolated(unsafe) static let empty = ExtensionStorage()

    /// Returns the index of the entry with the given field number if present, or the index at which
    /// such an entry would be inserted to keep `values` sorted.
    @usableFromInline
    func index(forFieldNumber fieldNumber: UInt32) -> (index: Int, found: Bool) {
        var low = 0
        var high = values.count
        while low < high {
            let mid = low &+ (high &- low) >> 1
            let midFieldNumber = values[mid].fieldNumber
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

    /// Returns the stored value for the given field number, or nil if it is not present.
    @usableFromInline
    func storedValue(forFieldNumber fieldNumber: UInt32) -> ExtensionValueStorage? {
        let (index, found) = index(forFieldNumber: fieldNumber)
        return found ? values[index].value : nil
    }

    /// Stores the given value, keeping `values` sorted by field number.
    ///
    /// If a value is already stored for the same field number, it is replaced and released.
    @usableFromInline
    func setStoredValue(_ newValue: ExtensionValueStorage) {
        assert(self !== ExtensionStorage.empty, "The shared empty extension storage must not be mutated")
        let fieldNumber = newValue.schema.field.fieldNumber
        // Fast path: fields are most often set in increasing field number order.
        guard let last = values.last, fieldNumber <= last.fieldNumber else {
            values.append((fieldNumber, newValue))
            return
        }
        let (index, found) = index(forFieldNumber: fieldNumber)
        if found {
            let oldValue = values[index].value
            values[index].value = newValue
            oldValue.release()
        } else {
            values.insert((fieldNumber, newValue), at: index)
        }
    }

    /// Removes and returns the stored value for the given field number, or returns nil if it is not
    /// present.
    ///
    /// The caller is responsible for releasing the returned value.
    @usableFromInline
    func removeStoredValue(forFieldNumber fieldNumber: UInt32) -> ExtensionValueStorage? {
        let (index, found) = index(forFieldNumber: fieldNumber)
        guard found else { return nil }
        return values.remove(at: index).value
    }

    @inline(never)
    func copy() -> ExtensionStorage {
        let destination = ExtensionStorage()
        destination.values.reserveCapacity(values.count)
        for (fieldNumber, value) in values {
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
                    destinationValue = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                    ext.enumSchema.invokeWitness(
                        .arrayCopyInitialize(
                            source: value.unsafeRawPointer,
                            destination: destinationValue.unsafeMutableRawPointer
                        )
                    )
                case .group, .message:
                    destinationValue = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                    ext.messageSchema.invokeWitness(
                        .arrayCopyInitialize(
                            source: value.unsafeRawPointer,
                            destination: destinationValue.unsafeMutableRawPointer
                        )
                    )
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
                    destinationValue = ExtensionValueStorage(uninitializedMessageExtensionField: ext)
                    ext.messageSchema.invokeWitness(
                        .messageCopyInitialize(
                            source: value.unsafeRawPointer,
                            destination: destinationValue.unsafeMutableRawPointer
                        )
                    )

                case .string:
                    destinationValue = ExtensionValueStorage(schema: ext, value: value.value(as: String.self))

                default:
                    // It is a POD, so it's safe to just bitwise-copy the value instead of going
                    // through the `copyField` helper.
                    destinationValue = value
                }

            default:
                preconditionFailure("Unreachable")
            }

            // We append to the destination array directly here instead of using `setStoredValue`
            // because the source values are already sorted and the new storage is empty.
            destination.values.append((fieldNumber, destinationValue))
        }
        return destination
    }

    /// Indicates whether all message and group fields that are present are initialized.
    var allSubmessagesAreInitialized: Bool {
        for (_, value) in values {
            let ext = value.schema
            let field = ext.field
            if field.rawFieldType == .message || field.rawFieldType == .group {
                switch field.fieldMode.cardinality {
                case .map:
                    preconditionFailure("Unreachable")

                case .array:
                    var areAllInitialized = true
                    forEachMessage(inAssumedPresentRepeatedMessageField: ext) {
                        guard $0.isMessageInitializedRecursive else {
                            areAllInitialized = false
                            return .stop
                        }
                        return .continue
                    }
                    guard areAllInitialized else {
                        return false
                    }

                case .scalar:
                    let storage = messageStorage(forAssumedPresentSingularMessageField: ext)
                    guard storage.isMessageInitializedRecursive else {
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

extension ExtensionStorage {
    /// Returns the value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: BitwiseCopyable>(of ext: ExtensionSchema, default: Value) -> Value {
        storedValue(forFieldNumber: ext.field.fieldNumber)?.value(as: Value.self) ?? `default`
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it
    /// is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: Enum>(of ext: ExtensionSchema, default: Value) -> Value {
        guard let stored = storedValue(forFieldNumber: ext.field.fieldNumber) else {
            return `default`
        }
        return Value(rawValue: Int(stored.value(as: Int32.self)))!
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it
    /// is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value: Enum & BitwiseCopyable>(of ext: ExtensionSchema, default: Value) -> Value {
        guard let stored = storedValue(forFieldNumber: ext.field.fieldNumber) else {
            return `default`
        }
        return Value(rawValue: Int(stored.value(as: Int32.self)))!
    }

    /// Returns the value of the given message extension, or the default value if it is not set.
    @_alwaysEmitIntoClient @inline(__always)
    public func value<Value>(of ext: ExtensionSchema, default: Value) -> Value {
        storedValue(forFieldNumber: ext.field.fieldNumber)?.value(as: Value.self) ?? `default`
    }

    /// Returns the protobuf enum value of the given message extension, or the default value if it
    /// is not set.
    ///
    /// This overload is used when weak imports are enabled; it initializes the enum using its
    /// witness table rather than calling `Value(rawValue:)` directly, avoiding strong references to
    /// weakly imported enum types.
    @_alwaysEmitIntoClient @inline(__always)
    public func enumValue<Value: Enum>(of ext: ExtensionSchema, default defaultValue: Value) -> Value {
        guard let stored = storedValue(forFieldNumber: ext.field.fieldNumber) else {
            return defaultValue
        }
        let rawValue = stored.value(as: Int32.self)
        return withUnsafeTemporaryAllocation(of: Value.self, capacity: 1) { buffer in
            ext.enumSchema.invokeWitness(
                .enumInitialize(rawValue: rawValue, pointer: buffer.baseAddress!)
            )
            return buffer.baseAddress!.move()
        }
    }

    /// Returns the submessage value of the given message extension, or the default value if it is
    /// not set.
    ///
    /// This overload is used when weak imports are enabled; it initializes the default submessage
    /// using its extension schema rather than calling `Value()` directly, avoiding strong references to
    /// weakly imported message types.
    @_alwaysEmitIntoClient @inline(__always)
    public func messageValue<Value: Message>(of ext: ExtensionSchema) -> Value {
        if let stored = storedValue(forFieldNumber: ext.field.fieldNumber) {
            return stored.value(as: Value.self)
        }
        return withUnsafeTemporaryAllocation(of: Value.self, capacity: 1) { buffer in
            let submessageSchema = ext.messageSchema
            var messageStorage: Unmanaged<MessageStorage>?
            withUnsafeMutablePointer(to: &messageStorage) { storagePtr in
                submessageSchema.invokeWitness(
                    .messageInitialize(
                        pointer: buffer.baseAddress!,
                        result: storagePtr
                    )
                )
            }
            return buffer.baseAddress!.move()
        }
    }

    /// Returns a value indicating whether the given message extension is set.
    @_alwaysEmitIntoClient @inline(__always)
    public func hasValue(for ext: ExtensionSchema) -> Bool {
        storedValue(forFieldNumber: ext.field.fieldNumber) != nil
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
    /// This function is used when weak imports are enabled; it extracts the raw value using its
    /// witness table rather than calling `newValue.rawValue` directly, avoiding strong references to
    /// weakly imported enum types.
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

    /// Updates the array value of the given repeated message extension, or clears it if the new
    /// array is empty.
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

    /// Clears the value of the given message extension.
    @_alwaysEmitIntoClient @inline(__always)
    public func clearValue(of ext: ExtensionSchema) {
        removeStoredValue(forFieldNumber: ext.field.fieldNumber)?.release()
    }

    /// Appends the given value to the array-typed value of the message extension, creating a new
    /// array if it is not already present.
    func appendValue<Value>(_ value: Value, to ext: ExtensionSchema) {
        if let existingValue = storedValue(forFieldNumber: ext.field.fieldNumber) {
            existingValue.unsafeMutablePointerToValue(as: [Value].self).pointee.append(value)
        } else {
            updateValue(of: ext, to: [value])
        }
    }

    /// Returns the `ExtensionValueStorage` for the given extension, assuming that it is already
    /// known to be present.
    @_alwaysEmitIntoClient @inline(__always)
    private func assumedPresentStorage(of ext: ExtensionSchema) -> ExtensionValueStorage {
        storedValue(forFieldNumber: ext.field.fieldNumber)!
    }
}

extension ExtensionStorage {
    @inline(never)
    func isEqual(to other: ExtensionStorage) -> Bool {
        // Identical storages mean they must be equal.
        if self === other {
            return true
        }
        // If the number of extension values differs, we know they're unequal.
        guard self.values.count == other.values.count else {
            return false
        }

        // Both arrays are sorted by field number, so equal storages have the same field numbers
        // at the same positions and we can compare them pairwise.
        for (lhs, rhs) in zip(values, other.values) {
            guard lhs.fieldNumber == rhs.fieldNumber,
                ExtensionStorage.isExtensionValue(lhs.value, equalTo: rhs.value)
            else {
                return false
            }
        }
        return true
    }

    /// Returns a value indicating whether two values for the same extension field are equal.
    private static func isExtensionValue(
        _ lhs: ExtensionValueStorage,
        equalTo rhs: ExtensionValueStorage
    ) -> Bool {
        let ext = lhs.schema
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
                    let lhsStorage = lhs.messageStorage(atRepeatedMessageFieldIndex: i)
                    let rhsStorage = rhs.messageStorage(atRepeatedMessageFieldIndex: i)
                    guard lhsStorage.isEqual(to: rhsStorage) else {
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
                return lhs.messageStorageOfSingularMessageField.isEqual(to: rhs.messageStorageOfSingularMessageField)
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

    @_alwaysEmitIntoClient @inline(__always)
    private static func isExtensionValue<T: BitwiseCopyable & Equatable>(
        _ lhs: ExtensionValueStorage,
        equalTo rhs: ExtensionValueStorage,
        type: T.Type
    ) -> Bool {
        lhs.value(as: T.self) == rhs.value(as: T.self)
    }

    @_alwaysEmitIntoClient @inline(__always)
    private static func isExtensionValue<T: Equatable>(
        _ lhs: ExtensionValueStorage,
        equalTo rhs: ExtensionValueStorage,
        type: T.Type
    ) -> Bool {
        lhs.value(as: T.self) == rhs.value(as: T.self)
    }
}

extension ExtensionStorage {
    @inline(never)
    func hash(into hasher: inout Hasher) {
        // `values` is sorted by field number, so equal storages always hash their entries in the
        // same order and we can combine them directly into the hasher.
        for (fieldNumber, value) in values {
            hasher.combine(fieldNumber)
            let ext = value.schema
            let field = ext.field
            switch field.fieldMode.cardinality {
            case .map:
                preconditionFailure("Unreachable")

            case .array:
                switch field.rawFieldType {
                case .bool: hasher.combine(value.value(as: [Bool].self))
                case .bytes: hasher.combine(value.value(as: [Data].self))
                case .double: hasher.combine(value.value(as: [Double].self))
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
                        value.messageStorage(atRepeatedMessageFieldIndex: i).hash(into: &hasher)
                    }
                case .fixed32, .uint32: hasher.combine(value.value(as: [UInt32].self))
                case .fixed64, .uint64: hasher.combine(value.value(as: [UInt64].self))
                case .float: hasher.combine(value.value(as: [Float].self))
                case .int32, .sfixed32, .sint32: hasher.combine(value.value(as: [Int32].self))
                case .int64, .sfixed64, .sint64: hasher.combine(value.value(as: [Int64].self))
                case .string: hasher.combine(value.value(as: [String].self))
                default: preconditionFailure("Unreachable")
                }

            case .scalar:
                switch field.rawFieldType {
                case .bool: hasher.combine(value.value(as: Bool.self))
                case .bytes: hasher.combine(value.value(as: Data.self))
                case .double: hasher.combine(value.value(as: Double.self))
                case .enum:
                    // Singular enum fields are stored as their raw value.
                    hasher.combine(value.value(as: Int32.self))
                case .group, .message:
                    value.messageStorageOfSingularMessageField.hash(into: &hasher)
                case .fixed32, .uint32: hasher.combine(value.value(as: UInt32.self))
                case .fixed64, .uint64: hasher.combine(value.value(as: UInt64.self))
                case .float: hasher.combine(value.value(as: Float.self))
                case .int32, .sfixed32, .sint32: hasher.combine(value.value(as: Int32.self))
                case .int64, .sfixed64, .sint64: hasher.combine(value.value(as: Int64.self))
                case .string: hasher.combine(value.value(as: String.self))
                default: preconditionFailure("Unreachable")
                }

            default:
                preconditionFailure("Unreachable")
            }
        }
    }
}
