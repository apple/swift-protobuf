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
/// extension fields for binary size calculation and binary encoding.
///
// -----------------------------------------------------------------------------

/// A reference to the in-memory value of a single present, non-map field.
///
/// Regular fields (stored in a `MessageStorage` buffer) and extension fields (stored in an `ExtensionValueStorage`) use
/// the same in-memory representation for their values, so the binary size computation and encoding of a single field is
/// implemented once here and shared by both. The two kinds of storage only differ in where the value lives and how the
/// schema of a submessage or enum field is resolved.
///
/// The pointer is only valid until the storage that owns the value is mutated or destroyed, so a `PresentFieldValue`
/// must not escape the scope in which it was created.
struct PresentFieldValue {
    /// Where the schema of a submessage or enum field is resolved from.
    enum SubschemaSource {
        /// The field is a regular field of a message with the given schema.
        case containingMessage(MessageSchema)

        /// The field is the given extension field.
        case extensionField(ExtensionSchema)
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
        case .containingMessage(let schema): return schema.messageSchema(for: field)
        case .extensionField(let ext): return ext.messageSchema
        }
    }

    /// The schema of the enum value(s) held by this value.
    ///
    /// - Precondition: The field must be an enum field.
    var enumSchema: EnumSchema {
        switch subschemaSource {
        case .containingMessage(let schema): return schema.enumSchema(for: field)
        case .extensionField(let ext): return ext.enumSchema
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

    /// The storage of the submessage held by this value.
    ///
    /// - Precondition: The field must be a singular message or group field.
    var submessageStorage: MessageStorage {
        var submessageStorage: Unmanaged<MessageStorage>? = nil
        withUnsafeMutablePointer(to: &submessageStorage) {
            messageSchema.invokeWitness(.messageGetStorage(pointer: pointer, result: $0))
        }
        return submessageStorage!.takeUnretainedValue()
    }

    /// Calls the given closure with the storage of each submessage held by this value, in order.
    ///
    /// - Precondition: The field must be a repeated message or group field.
    func forEachSubmessageStorage(_ body: (MessageStorage) throws -> Void) rethrows {
        let submessageSchema = messageSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for index in 0..<count {
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) {
                submessageSchema.invokeWitness(.arrayGetElementStorage(pointer: pointer, index: index, result: $0))
            }
            try body(submessageStorage!.takeUnretainedValue())
        }
    }

    /// Calls the given closure with each enum raw value held by this value, in order.
    ///
    /// - Precondition: The field must be a repeated enum field.
    func forEachEnumRawValue(_ body: (Int32) throws -> Void) rethrows {
        let resolvedEnumSchema = enumSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for index in 0..<count {
            var rawValue: Int32 = 0
            withUnsafeMutablePointer(to: &rawValue) {
                resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: index, result: $0))
            }
            try body(rawValue)
        }
    }

    /// Calls the given function with the raw bytes of the elements of the repeated numeric (non-enum) field whose array
    /// is stored at the given pointer, and returns its result.
    ///
    /// The array is accessed using its actual element type; only the element bytes are passed on, which lets the size
    /// and encoding loops be shared among types that use the same representation. This is deliberately not generic over
    /// the result so that it is emitted only once.
    @inline(never)
    static func withNumericArrayBytes(
        of rawFieldType: RawFieldType,
        at pointer: UnsafeRawPointer,
        _ body: (UnsafeRawBufferPointer) -> Int
    ) -> Int {
        switch rawFieldType {
        case .bool:
            return pointer.assumingMemoryBound(to: [Bool].self).pointee.withUnsafeBytes(body)
        case .int32, .sint32, .sfixed32:
            return pointer.assumingMemoryBound(to: [Int32].self).pointee.withUnsafeBytes(body)
        case .uint32, .fixed32:
            return pointer.assumingMemoryBound(to: [UInt32].self).pointee.withUnsafeBytes(body)
        case .float:
            return pointer.assumingMemoryBound(to: [Float].self).pointee.withUnsafeBytes(body)
        case .int64, .sint64, .sfixed64:
            return pointer.assumingMemoryBound(to: [Int64].self).pointee.withUnsafeBytes(body)
        case .uint64, .fixed64:
            return pointer.assumingMemoryBound(to: [UInt64].self).pointee.withUnsafeBytes(body)
        default:
            assert(rawFieldType == .double)
            return pointer.assumingMemoryBound(to: [Double].self).pointee.withUnsafeBytes(body)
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
    /// through this function, so the size computation and the encoder share a single `UInt64` varint core.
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

extension MessageStorage {
    /// Returns a reference to the value of the given regular field.
    ///
    /// - Precondition: The field must be present and must not be a map field.
    @inline(__always)
    func presentValue(of field: MessageSchema.Field) -> PresentFieldValue {
        PresentFieldValue(
            field: field,
            pointer: UnsafeRawPointer(rawPointer(at: schema.byteOffset(of: field))),
            subschemaSource: .containingMessage(schema)
        )
    }
}

extension ExtensionValueStorage {
    /// Calls the given closure with a reference to the value of this extension field and returns its result.
    ///
    /// Trivial singular values (POD types and enum raw values) are stored inline in `storage` instead of in heap
    /// storage, so for those the closure is given a pointer to a copy of the inline bits. All other values are
    /// referenced in place.
    func withPresentValue<Result>(_ body: (PresentFieldValue) throws -> Result) rethrows -> Result {
        let ext = schema
        let field = ext.field
        if field.fieldMode.cardinality == .scalar {
            switch field.rawFieldType {
            case .bytes, .group, .message, .string:
                break
            default:
                var inlineValue = storage
                return try withUnsafeBytes(of: &inlineValue) { inlineBytes in
                    try body(
                        PresentFieldValue(
                            field: field,
                            pointer: inlineBytes.baseAddress!,
                            subschemaSource: .extensionField(ext)
                        )
                    )
                }
            }
        }
        return try body(
            PresentFieldValue(field: field, pointer: unsafeRawPointer, subschemaSource: .extensionField(ext))
        )
    }
}
