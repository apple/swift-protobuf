// Sources/SwiftProtobuf/ExtensionField.swift - Legacy extension field APIs
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Strongly-typed extension field APIs, preserved for source compatibility.
///
/// These live in their own file, separate from `ExtensionSchema`, so that when linking statically,
/// their protocol conformance records are only loaded into binaries that use extensions.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

#if !REMOVE_LEGACY_EXTENSION_APIS
/// Type-erased protocol for extension field descriptors, preserved for source compatibility.
@preconcurrency
public protocol AnyMessageExtension: Sendable {
    /// The protobuf field number of the extension field.
    var fieldNumber: Int { get }

    /// The protobuf field name of the extension field.
    var fieldName: String { get }
}

extension ExtensionSchema: AnyMessageExtension {}

/// Legacy alias for `Message`, preserved for source compatibility.
public typealias ExtensibleMessage = Message

/// Protocol describing a protobuf scalar field type for legacy extension declarations.
@preconcurrency
public protocol FieldType: Sendable {
    /// The Swift type used to store data for this field.
    associatedtype BaseType: Hashable, Sendable

    /// The default value for this field type before it has been set.
    static var proto3DefaultValue: BaseType { get }

    @_spi(ForGeneratedCodeOnly)
    static func _protobuf_getSingular(from storage: ExtensionStorage, ext: ExtensionSchema) -> BaseType?
    @_spi(ForGeneratedCodeOnly)
    static func _protobuf_setSingular(in storage: ExtensionStorage, ext: ExtensionSchema, value: BaseType)
}

extension FieldType where BaseType: BitwiseCopyable {
    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_getSingular(from storage: ExtensionStorage, ext: ExtensionSchema) -> BaseType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: BaseType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_setSingular(in storage: ExtensionStorage, ext: ExtensionSchema, value: BaseType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Float traits
public struct ProtobufFloat: FieldType {
    public typealias BaseType = Float
    public static var proto3DefaultValue: Float { 0.0 }
}

/// Double traits
public struct ProtobufDouble: FieldType {
    public typealias BaseType = Double
    public static var proto3DefaultValue: Double { 0.0 }
}

/// Int32 traits
public struct ProtobufInt32: FieldType {
    public typealias BaseType = Int32
    public static var proto3DefaultValue: Int32 { 0 }
}

/// Int64 traits
public struct ProtobufInt64: FieldType {
    public typealias BaseType = Int64
    public static var proto3DefaultValue: Int64 { 0 }
}

/// UInt32 traits
public struct ProtobufUInt32: FieldType {
    public typealias BaseType = UInt32
    public static var proto3DefaultValue: UInt32 { 0 }
}

/// UInt64 traits
public struct ProtobufUInt64: FieldType {
    public typealias BaseType = UInt64
    public static var proto3DefaultValue: UInt64 { 0 }
}

/// SInt32 traits
public struct ProtobufSInt32: FieldType {
    public typealias BaseType = Int32
    public static var proto3DefaultValue: Int32 { 0 }
}

/// SInt64 traits
public struct ProtobufSInt64: FieldType {
    public typealias BaseType = Int64
    public static var proto3DefaultValue: Int64 { 0 }
}

/// Fixed32 traits
public struct ProtobufFixed32: FieldType {
    public typealias BaseType = UInt32
    public static var proto3DefaultValue: UInt32 { 0 }
}

/// Fixed64 traits
public struct ProtobufFixed64: FieldType {
    public typealias BaseType = UInt64
    public static var proto3DefaultValue: UInt64 { 0 }
}

/// SFixed32 traits
public struct ProtobufSFixed32: FieldType {
    public typealias BaseType = Int32
    public static var proto3DefaultValue: Int32 { 0 }
}

/// SFixed64 traits
public struct ProtobufSFixed64: FieldType {
    public typealias BaseType = Int64
    public static var proto3DefaultValue: Int64 { 0 }
}

/// Bool traits
public struct ProtobufBool: FieldType {
    public typealias BaseType = Bool
    public static var proto3DefaultValue: Bool { false }
}

/// String traits
public struct ProtobufString: FieldType {
    public typealias BaseType = String
    public static var proto3DefaultValue: String { String() }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_getSingular(from storage: ExtensionStorage, ext: ExtensionSchema) -> String? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: String.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_setSingular(in storage: ExtensionStorage, ext: ExtensionSchema, value: String) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Bytes traits
public struct ProtobufBytes: FieldType {
    public typealias BaseType = Data
    public static var proto3DefaultValue: Data { Data() }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_getSingular(from storage: ExtensionStorage, ext: ExtensionSchema) -> Data? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: Data.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_setSingular(in storage: ExtensionStorage, ext: ExtensionSchema, value: Data) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Type-erased extension field protocol, preserved for source compatibility.
@preconcurrency
public protocol AnyExtensionField: Sendable, CustomDebugStringConvertible {
    func hash(into hasher: inout Hasher)
    var protobufExtension: any AnyMessageExtension { get }
    func isEqual(other: any AnyExtensionField) -> Bool
    var isInitialized: Bool { get }
}

extension AnyExtensionField {
    public var isInitialized: Bool { true }
}

/// Strongly-typed extension field protocol, preserved for source compatibility.
@preconcurrency
public protocol ExtensionField: AnyExtensionField, Hashable {
    associatedtype ValueType
    var value: ValueType { get set }
    init(protobufExtension: any AnyMessageExtension, value: ValueType)

    @_spi(ForGeneratedCodeOnly)
    static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType?
    @_spi(ForGeneratedCodeOnly)
    static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType)
}

/// Singular scalar extension field.
public struct OptionalExtensionField<T: FieldType>: ExtensionField {
    public typealias BaseType = T.BaseType
    public typealias ValueType = BaseType
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: OptionalExtensionField, rhs: OptionalExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return String(reflecting: value)
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! OptionalExtensionField<T>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        T._protobuf_getSingular(from: storage, ext: ext)
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        T._protobuf_setSingular(in: storage, ext: ext, value: value)
    }
}

/// Repeated unpacked scalar extension field.
public struct RepeatedExtensionField<T: FieldType>: ExtensionField {
    public typealias BaseType = T.BaseType
    public typealias ValueType = [BaseType]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: RepeatedExtensionField, rhs: RepeatedExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { String(reflecting: $0) }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! RepeatedExtensionField<T>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Repeated packed scalar extension field.
public struct PackedExtensionField<T: FieldType>: ExtensionField {
    public typealias BaseType = T.BaseType
    public typealias ValueType = [BaseType]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: PackedExtensionField, rhs: PackedExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { String(reflecting: $0) }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! PackedExtensionField<T>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Singular enum extension field.
public struct OptionalEnumExtensionField<E: Enum>: ExtensionField where E.RawValue == Int {
    public typealias BaseType = E
    public typealias ValueType = E
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: OptionalEnumExtensionField, rhs: OptionalEnumExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return String(reflecting: value)
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! OptionalEnumExtensionField<E>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        guard
            let rawValue = storage.withStoredValue(forFieldNumber: ext.field.fieldNumber, { $0.value(as: Int32.self) })
        else {
            return nil
        }
        return E(rawValue: Int(rawValue))
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Repeated unpacked enum extension field.
public struct RepeatedEnumExtensionField<E: Enum>: ExtensionField where E.RawValue == Int {
    public typealias BaseType = E
    public typealias ValueType = [E]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: RepeatedEnumExtensionField, rhs: RepeatedEnumExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { String(reflecting: $0) }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! RepeatedEnumExtensionField<E>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Repeated packed enum extension field.
public struct PackedEnumExtensionField<E: Enum>: ExtensionField where E.RawValue == Int {
    public typealias BaseType = E
    public typealias ValueType = [E]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: PackedEnumExtensionField, rhs: PackedEnumExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { String(reflecting: $0) }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! PackedEnumExtensionField<E>
        return self == o
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Singular message extension field.
public struct OptionalMessageExtensionField<M: Message & Equatable>: ExtensionField {
    public typealias BaseType = M
    public typealias ValueType = BaseType
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: OptionalMessageExtensionField, rhs: OptionalMessageExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return String(reflecting: value)
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        value.hash(into: &hasher)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! OptionalMessageExtensionField<M>
        return self == o
    }

    public var isInitialized: Bool {
        value.isInitialized
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Repeated message extension field.
public struct RepeatedMessageExtensionField<M: Message & Equatable>: ExtensionField {
    public typealias BaseType = M
    public typealias ValueType = [BaseType]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: RepeatedMessageExtensionField, rhs: RepeatedMessageExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { String(reflecting: $0) }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        for e in value {
            e.hash(into: &hasher)
        }
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! RepeatedMessageExtensionField<M>
        return self == o
    }

    public var isInitialized: Bool {
        value.allSatisfy(\.isInitialized)
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Singular group extension field.
public struct OptionalGroupExtensionField<G: Message & Hashable>: ExtensionField {
    public typealias BaseType = G
    public typealias ValueType = G
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: OptionalGroupExtensionField, rhs: OptionalGroupExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: G) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return value.debugDescription
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! OptionalGroupExtensionField<G>
        return self == o
    }

    public var isInitialized: Bool {
        value.isInitialized
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Repeated group extension field.
public struct RepeatedGroupExtensionField<G: Message & Hashable>: ExtensionField {
    public typealias BaseType = G
    public typealias ValueType = [BaseType]
    public var value: ValueType
    public var protobufExtension: any AnyMessageExtension

    public static func == (lhs: RepeatedGroupExtensionField, rhs: RepeatedGroupExtensionField) -> Bool {
        lhs.value == rhs.value
    }

    public init(protobufExtension: any AnyMessageExtension, value: ValueType) {
        self.protobufExtension = protobufExtension
        self.value = value
    }

    public var debugDescription: String {
        #if hasFeature(Embedded)
        return ""
        #elseif DEBUG
        return "[" + value.map { $0.debugDescription }.joined(separator: ",") + "]"
        #else
        return String(reflecting: type(of: self))
        #endif
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(value)
    }

    public func isEqual(other: any AnyExtensionField) -> Bool {
        let o = other as! RepeatedGroupExtensionField<G>
        return self == o
    }

    public var isInitialized: Bool {
        value.allSatisfy(\.isInitialized)
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_get(from storage: ExtensionStorage, ext: ExtensionSchema) -> ValueType? {
        storage.withStoredValue(forFieldNumber: ext.field.fieldNumber) { $0.value(as: ValueType.self) }
    }

    @_spi(ForGeneratedCodeOnly)
    public static func _protobuf_set(in storage: ExtensionStorage, ext: ExtensionSchema, value: ValueType) {
        storage.updateValue(of: ext, to: value)
    }
}

/// Strongly-typed extension field descriptor that relates a particular extension field to a
/// particular extended message type, preserved for source compatibility.
public final class MessageExtension<FieldType: ExtensionField, MessageType: Message>:
    ExtensionSchema, @unchecked Sendable
{
    /// The message type that this extension extends.
    public var messageType: any Message.Type {
        MessageType.self
    }
}

extension Message {
    /// Returns the value of the given strongly-typed extension field on this message, or `nil` if
    /// the extension is not set.
    public func getExtensionValue<F: ExtensionField>(ext: MessageExtension<F, Self>) -> F.ValueType? {
        F._protobuf_get(from: _protobuf_extensionStorage(), ext: ext)
    }

    /// Sets the value of the given strongly-typed extension field on this message.
    public mutating func setExtensionValue<F: ExtensionField>(ext: MessageExtension<F, Self>, value: F.ValueType) {
        F._protobuf_set(in: _protobuf_uniqueExtensionStorage(), ext: ext, value: value)
    }

    /// Returns true if the given strongly-typed extension field is set on this message.
    public func hasExtensionValue<F: ExtensionField>(ext: MessageExtension<F, Self>) -> Bool {
        _protobuf_extensionStorage().hasValue(for: ext)
    }

    /// Clears the value of the given strongly-typed extension field on this message.
    public mutating func clearExtensionValue<F: ExtensionField>(ext: MessageExtension<F, Self>) {
        _protobuf_uniqueExtensionStorage().clearValue(of: ext)
    }
}

extension SimpleExtensionMap {
    /// Adds an extension into the receiver.
    public mutating func insert(_ newValue: any AnyMessageExtension) {
        if let schema = newValue as? ExtensionSchema {
            insert(schema)
        }
    }

    /// Adds a sequence of extensions into the receiver.
    public mutating func insert(contentsOf: [any AnyMessageExtension]) {
        for ext in contentsOf {
            insert(ext)
        }
    }
}
#endif  // !REMOVE_LEGACY_EXTENSION_APIS
