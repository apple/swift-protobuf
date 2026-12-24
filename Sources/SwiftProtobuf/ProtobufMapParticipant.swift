// Sources/SwiftProtobuf/ProtobufMapParticipant.swift - Map<> support
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Generic types to proxy between proto map<> fields.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Defines the common operations for a proxy type that participates in a protobuf map (as either a key or a value).
@_spi(ForGeneratedCodeOnly) public protocol ProtobufMapParticipant: Sendable {
    /// The actual Swift type of the field as it is represented in memory.
    associatedtype Base: Hashable

    /// Returns the value of the field based on the given offset and presence information.
    static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Base

    /// Updates the value of the field based on the given offset and presence information.
    static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Base,
        hasBit: MessageStorage.HasBit
    )
}

/// An enumeration of the valid key types for protobuf maps.
@_spi(ForGeneratedCodeOnly)
public enum ProtobufMapKeyKind: UInt8, Sendable {
    case bool = 1
    case int32 = 2
    case int64 = 3
    case uint32 = 4
    case uint64 = 5
    case string = 6
}

/// Defines additional operations for proxy types that represent Swift types that can be used as the key of a protobuf
/// map.
@_spi(ForGeneratedCodeOnly) public protocol ProtobufMapKey: ProtobufMapParticipant where Base: Hashable {
    /// Returns whether `lhs` is less than `rhs`.
    ///
    /// This is used to implement deterministically ordered encoding for map fields.
    static func keyLessThan(lhs: Base, rhs: Base) -> Bool
}

extension ProtobufMapKey where Base: Comparable {
    public static func keyLessThan(lhs: Base, rhs: Base) -> Bool {
        lhs < rhs
    }
}

/// The proxy type for `bool` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapBoolField: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Bool {
        storage.value(at: offset, default: false, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Bool,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }

    public static func keyLessThan(lhs: Base, rhs: Base) -> Bool {
        if !lhs {
            return rhs
        }
        return false
    }
}

/// The proxy type for `bytes` map values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapDataField: ProtobufMapParticipant {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Data {
        storage.nontrivialValue(at: offset, default: Data(), hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Data,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateNontrivialValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `double` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapDoubleField: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Double {
        storage.value(at: offset, default: 0.0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Double,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `enum` map values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapEnumField<E: Enum>: ProtobufMapParticipant {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> E {
        storage.enumValue(at: offset, default: E(), hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: E,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateEnumValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `float` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapFloatField: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Float {
        storage.value(at: offset, default: 0.0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Float,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `int32`, `sfixed32`, and `sint32` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapInt32Field: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Int32 {
        storage.value(at: offset, default: 0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Int32,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `int64`, `sfixed64` and `sint64` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapInt64Field: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> Int64 {
        storage.value(at: offset, default: 0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: Int64,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for submessage map values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapMessageField<M: GeneratedMessage>: ProtobufMapParticipant {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> M {
        guard storage.isPresent(hasBit: hasBit) else {
            #if !arch(wasm32) && !hasFeature(Embedded)
            if M.self == SwiftProtobuf_ImplicitWeakMessage.self {
                let valueSchema = storage.withSchema {
                    $0.submessageSchema(for: Int(KnownField.mapEntryValue.number))
                }
                return SwiftProtobuf_ImplicitWeakMessage(defaultStorageFor: valueSchema) as! M
            }
            #endif
            return M()
        }
        return (storage.base + offset).bindMemory(to: M.self, capacity: 1).pointee
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: M,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateNontrivialValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `string` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapStringField: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> String {
        storage.nontrivialValue(at: offset, default: "", hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: String,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateNontrivialValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `fixed32` and `uint32` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapUInt32Field: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> UInt32 {
        storage.value(at: offset, default: 0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: UInt32,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}

/// The proxy type for `fixed64` and `uint64` map keys and values.
@_spi(ForGeneratedCodeOnly) public struct ProtobufMapUInt64Field: ProtobufMapKey {
    public static func value(at offset: Int, in storage: MessageStorageView, hasBit: MessageStorage.HasBit) -> UInt64 {
        storage.value(at: offset, default: 0, hasBit: hasBit)
    }

    public static func updateValue(
        at offset: Int,
        in storage: inout MutableMessageStorageView,
        to newValue: UInt64,
        hasBit: MessageStorage.HasBit
    ) {
        storage.updateValue(at: offset, to: newValue, willBeSet: true, hasBit: hasBit)
    }
}
