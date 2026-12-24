// Sources/SwiftProtobuf/PresentFieldValue.swift - Reference to a present non-map field value
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Represents an in-memory reference to the value of a single present field, shared by both regular fields and
/// extension fields for binary encoding.
///
// -----------------------------------------------------------------------------

/// A reference to the in-memory value of a single present, non-map field.
///
/// Regular fields (stored in a `MessageStorage` buffer) and extension fields (stored in an `ExtensionValueStorage`) use
/// the same in-memory representation for their values, so the binary encoding of a single field is implemented once
/// here and shared by both. The two kinds of storage only differ in where the value lives and how the schema of a
/// submessage or enum field is resolved.
///
/// The pointer is only valid until the storage that owns the value is mutated or destroyed, so a `PresentFieldValue`
/// must not escape the scope in which it was created.
struct PresentFieldValue {
    /// Where the schema of a submessage or enum field is resolved from.
    enum SubschemaSource {
        /// The field is a regular field of a message with the given schema.
        case containingMessage(Unmanaged<MessageSchema>)

        /// The field is the given extension field.
        case extensionField(Unmanaged<ExtensionSchema>)
    }

    /// The field whose value is referenced.
    let field: MessageSchema.Field

    /// A pointer to the value of the field.
    let pointer: UnsafeRawPointer

    /// Where the schema of a submessage or enum field is resolved from.
    let subschemaSource: SubschemaSource

    /// The schema of the submessage(s) held by this value.
    ///
    /// - Precondition: The field must be a message or group field.
    var messageSchema: MessageSchema {
        switch subschemaSource {
        case .containingMessage(let unmanagedSchema):
            return unmanagedSchema._withUnsafeGuaranteedRef { $0.messageSchema(for: field) }
        case .extensionField(let unmanagedExt):
            return unmanagedExt._withUnsafeGuaranteedRef { $0.messageSchema }
        }
    }

    /// The schema of the enum value(s) held by this value.
    ///
    /// - Precondition: The field must be an enum field.
    var enumSchema: EnumSchema {
        switch subschemaSource {
        case .containingMessage(let unmanagedSchema):
            return unmanagedSchema._withUnsafeGuaranteedRef { $0.enumSchema(for: field) }
        case .extensionField(let unmanagedExt):
            return unmanagedExt._withUnsafeGuaranteedRef { $0.enumSchema }
        }
    }

    /// Returns the value of the field, assuming it is a trivial type (a POD type or the `Int32` raw value of a singular
    /// enum field).
    @inline(__always)
    func trivialValue<Value: BitwiseCopyable>(as type: Value.Type = Value.self) -> Value {
        pointer.load(as: Value.self)
    }

    /// Returns the value of the field, assuming it is a non-trivial type (a string, bytes, or repeated field of a
    /// non-message, non-enum type).
    @inline(__always)
    func value<Value>(as type: Value.Type = Value.self) -> Value {
        pointer.bindMemory(to: Value.self, capacity: 1).pointee
    }

    /// Returns a read-only `MessageStorageView` of the singular submessage held by this value without witness dispatch.
    ///
    /// - Precondition: The field must be a singular message or group field.
    func singularSubmessageStorageView() -> MessageStorageView {
        switch subschemaSource {
        case .containingMessage(let unmanagedSchema):
            let rawObj = pointer.load(as: Unmanaged<AnyObject>.self)
            if rawObj._withUnsafeGuaranteedRef({ type(of: $0) == MessageStorage.self }) {
                return unsafeBitCast(rawObj, to: Unmanaged<MessageStorage>.self)._withUnsafeGuaranteedRef {
                    $0.makeStorageView()
                }
            }
            let submessageSchema = unmanagedSchema._withUnsafeGuaranteedRef { $0.messageSchema(for: field) }
            return MessageStorageView(
                unmanagedSchema: .passUnretained(submessageSchema),
                base: rawObj.toOpaque() + Int(submessageSchema.inlineBoxStorageOffset)
            )
        case .extensionField(let unmanagedExt):
            let submessageSchema = unmanagedExt._withUnsafeGuaranteedRef { $0.messageSchema }
            if submessageSchema.isHeapBacked {
                let storage = pointer.load(as: Unmanaged<MessageStorage>.self)
                return storage._withUnsafeGuaranteedRef { $0.makeStorageView() }
            }
            return MessageStorageView(
                unmanagedSchema: .passUnretained(submessageSchema),
                base: pointer
            )
        }
    }

    /// Calls the given function with the raw bytes of the elements of the repeated numeric (non-enum) field whose array
    /// is stored at the given pointer, and returns its result.
    ///
    /// The array is accessed using its actual element type; only the element bytes are passed on, which lets the
    /// encoding loops be shared among types that use the same representation. This is deliberately not generic over the
    /// result so that it is emitted only once.
    @inline(never)
    static func withNumericArrayBytes(
        of rawFieldType: RawFieldType,
        at pointer: UnsafeRawPointer,
        _ body: (UnsafeRawBufferPointer) throws -> Int
    ) rethrows -> Int {
        switch rawFieldType {
        case .bool:
            return try pointer.bindMemory(to: [Bool].self, capacity: 1).pointee.withUnsafeBytes(body)
        case .int32, .sint32, .sfixed32:
            return try pointer.bindMemory(to: [Int32].self, capacity: 1).pointee.withUnsafeBytes(body)
        case .uint32, .fixed32:
            return try pointer.bindMemory(to: [UInt32].self, capacity: 1).pointee.withUnsafeBytes(body)
        case .float:
            return try pointer.bindMemory(to: [Float].self, capacity: 1).pointee.withUnsafeBytes(body)
        case .int64, .sint64, .sfixed64:
            return try pointer.bindMemory(to: [Int64].self, capacity: 1).pointee.withUnsafeBytes(body)
        case .uint64, .fixed64:
            return try pointer.bindMemory(to: [UInt64].self, capacity: 1).pointee.withUnsafeBytes(body)
        default:
            assert(rawFieldType == .double)
            return try pointer.bindMemory(to: [Double].self, capacity: 1).pointee.withUnsafeBytes(body)
        }
    }

    /// Returns the in-memory size of a single value of the given varint-encoded numeric type.
    static func varintElementWidth(of rawFieldType: RawFieldType) -> Int {
        switch rawFieldType {
        case .bool: return 1
        case .int32, .sint32, .uint32, .enum: return 4
        default: return 8
        }
    }

    /// Returns the unsigned 64-bit value that is written to the wire as a varint for the value of the given
    /// varint-encoded numeric type stored at the given pointer.
    ///
    /// Every varint-encoded type (`bool`, `enum`, `int32`, `sint32`, `uint32`, `int64`, `sint64`, and `uint64`) goes
    /// through this function, so the encoder shares a single `UInt64` varint core.
    static func varintWireValue(of rawFieldType: RawFieldType, at pointer: UnsafeRawPointer) -> UInt64 {
        switch rawFieldType {
        case .bool:
            return pointer.load(as: Bool.self) ? 1 : 0
        case .int32, .enum:
            // Negative values must be sign-extended to 64 bits.
            return UInt64(bitPattern: Int64(pointer.load(as: Int32.self)))
        case .uint32:
            return UInt64(pointer.load(as: UInt32.self))
        case .sint32:
            return UInt64(UInt32(zigZagEncoded: pointer.load(as: Int32.self)))
        case .sint64:
            return UInt64(zigZagEncoded: pointer.load(as: Int64.self))
        default:
            assert(rawFieldType == .int64 || rawFieldType == .uint64)
            return pointer.load(as: UInt64.self)
        }
    }
}

extension MessageStorageView {
    /// Calls the given closure with a reference to the value of the given regular field and returns its result.
    ///
    /// - Precondition: The field must be present and must not be a map field.
    @inline(__always)
    func withPresentValue<Result>(
        of field: MessageSchema.Field,
        _ body: (PresentFieldValue) throws -> Result
    ) rethrows -> Result {
        try body(
            PresentFieldValue(
                field: field,
                pointer: rawPointer(for: field),
                subschemaSource: .containingMessage(unmanagedSchema)
            )
        )
    }
}

extension ExtensionValueStorage {
    /// Calls the given closure with a reference to the value of this extension field and returns its result.
    func withPresentValue<Result>(_ body: (PresentFieldValue) throws -> Result) rethrows -> Result {
        let ext = schema
        let field = ext.field
        return try withUnsafeStoragePointer { pointer in
            try body(
                PresentFieldValue(
                    field: field,
                    pointer: pointer,
                    subschemaSource: .extensionField(.passUnretained(ext))
                )
            )
        }
    }
}
