// Sources/SwiftProtobuf/PresentFieldValue.swift - Binary size and encoding of a field value
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Computes the binary-encoded size of the value of a single present field and
/// serializes it, for both regular fields and extension fields.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A reference to the in-memory value of a single present, non-map field.
///
/// Regular fields (stored in a `MessageStorage` buffer) and extension fields (stored in an
/// `ExtensionValueStorage`) use the same in-memory representation for their values, so the binary
/// size computation and encoding of a single field is implemented once here and shared by both.
/// The two kinds of storage only differ in where the value lives and how the schema of a
/// submessage or enum field is resolved.
///
/// The pointer is only valid until the storage that owns the value is mutated or destroyed, so a
/// `PresentFieldValue` must not escape the scope in which it was created.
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

    /// Returns the value of the field, assuming it is a trivial type (a POD type or the `Int32` raw
    /// value of a singular enum field).
    @inline(__always)
    func trivialValue<Value: BitwiseCopyable>(as type: Value.Type = Value.self) -> Value {
        pointer.load(as: Value.self)
    }

    /// Returns the value of the field, assuming it is a non-trivial type (a string, bytes, or
    /// repeated field of a non-message, non-enum type).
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
    /// Calls the given closure with a reference to the value of this extension field and returns
    /// its result.
    ///
    /// Trivial singular values (POD types and enum raw values) are stored inline in `storage`
    /// instead of in heap storage, so for those the closure is given a pointer to a copy of the
    /// inline bits. All other values are referenced in place.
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

// MARK: - Binary size

extension PresentFieldValue {
    /// Returns the size in bytes required to serialize this field (its tag(s) and value).
    func serializedByteSize() -> Int {
        // TODO: Unify our field number APIs around `UInt32` to avoid casting.
        let fieldNumber = Int(field.fieldNumber)
        switch field.fieldMode.cardinality {
        case .array:
            let isPacked = field.fieldMode.isPacked
            switch field.rawFieldType {
            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                let values = value(as: [Data].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            case .enum:
                return serializedByteSize(ofRepeatedEnumFieldWithNumber: fieldNumber, isPacked: isPacked)

            case .group:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                // Each element has a start tag and an end tag.
                let tagsSize = 2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                var totalSize = 0
                forEachSubmessageStorage {
                    totalSize += tagsSize + $0.serializedBytesSize()
                }
                return totalSize

            case .message:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                var totalSize = 0
                forEachSubmessageStorage {
                    let messageSize = $0.serializedBytesSize()
                    totalSize +=
                        messageSize
                        // Include the size of the length-delimited tag.
                        + tagSize
                        // Include the varint-encoded length.
                        + Varint.encodedSize(of: UInt64(messageSize))
                }
                return totalSize

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                let values = value(as: [String].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.utf8.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            default:
                let rawFieldType = field.rawFieldType
                let wireFormat = field.wireFormat
                return Self.withNumericArrayBytes(of: rawFieldType, at: pointer) { bytes in
                    Self.serializedByteSize(
                        ofNumericElements: bytes,
                        rawFieldType: rawFieldType,
                        wireFormat: wireFormat,
                        fieldNumber: fieldNumber,
                        isPacked: isPacked
                    )
                }
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                let count = value(as: Data.self).count
                return FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    + Varint.encodedSize(of: Int64(count)) + count

            case .group:
                let messageSize = submessageStorage.serializedBytesSize()
                return messageSize
                    // Include the size of the start tag and end tag.
                    + 2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)

            case .message:
                let messageSize = submessageStorage.serializedBytesSize()
                return messageSize
                    // Include the size of the length-delimited tag.
                    + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    // Include the varint-encoded length.
                    + Varint.encodedSize(of: UInt64(messageSize))

            case .string:
                let count = value(as: String.self).utf8.count
                return FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    + Varint.encodedSize(of: Int64(count)) + count

            default:
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                switch field.wireFormat {
                case .fixed32:
                    return tagSize + 4
                case .fixed64:
                    return tagSize + 8
                default:
                    return tagSize + Varint.encodedSize(of: Self.varintWireValue(of: field.rawFieldType, at: pointer))
                }
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Returns the serialized byte size of a repeated numeric (non-enum) field, given the raw bytes
    /// of its elements.
    ///
    /// Types whose size depends only on the number of elements (`bool`, which is always encoded as
    /// a single byte, and the 32- and 64-bit fixed types) share a single non-generic computation
    /// based on the element size, and the varint types share a single loop over the element bytes.
    @inline(never)
    private static func serializedByteSize(
        ofNumericElements bytes: UnsafeRawBufferPointer,
        rawFieldType: RawFieldType,
        wireFormat: WireFormat,
        fieldNumber: Int,
        isPacked: Bool
    ) -> Int {
        let elementSize: Int
        switch wireFormat {
        case .fixed32:
            elementSize = 4
        case .fixed64:
            elementSize = 8
        case _ where rawFieldType == .bool:
            elementSize = 1
        default:
            let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
            let width = varintElementWidth(of: rawFieldType)
            var dataSize = 0
            var elementOffset = 0
            while elementOffset < bytes.count {
                dataSize += Varint.encodedSize(
                    of: varintWireValue(of: rawFieldType, at: bytes.baseAddress! + elementOffset)
                )
                elementOffset += width
            }
            return isPacked
                ? tagSize + Varint.encodedSize(of: Int64(dataSize)) + dataSize
                : (tagSize * (bytes.count / width)) + dataSize
        }
        return fixedWidthRepeatedFieldSize(
            fieldNumber: fieldNumber,
            count: bytes.count / elementSize,
            elementSize: elementSize,
            isPacked: isPacked
        )
    }

    /// Returns the size of a repeated field whose elements all have the same encoded size (i.e.,
    /// elements where we do not need the values themselves to determine the size).
    ///
    /// - Parameters:
    ///   - fieldNumber: The field number.
    ///   - count: The number of elements in the field.
    ///   - elementSize: The encoded size of each element: 1 for `bool`, 4 for `fixed32`,
    ///     `sfixed32`, and `float`, or 8 for `fixed64`, `sfixed64`, and `double`.
    ///   - isPacked: Whether the field uses packed encoding.
    private static func fixedWidthRepeatedFieldSize(
        fieldNumber: Int,
        count: Int,
        elementSize: Int,
        isPacked: Bool
    ) -> Int {
        let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
        if isPacked {
            let dataSize = count * elementSize
            return tagSize + Varint.encodedSize(of: Int64(dataSize)) + dataSize
        }
        return (tagSize + elementSize) * count
    }

    /// Calls the given function with the raw bytes of the elements of the repeated numeric
    /// (non-enum) field whose array is stored at the given pointer, and returns its result.
    ///
    /// The array is accessed using its actual element type; only the element bytes are passed on,
    /// which lets the size and encoding loops be shared among types that use the same
    /// representation. This is deliberately not generic over the result so that it is emitted
    /// only once.
    @inline(never)
    private static func withNumericArrayBytes(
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
    private static func varintElementWidth(of rawFieldType: RawFieldType) -> Int {
        switch rawFieldType {
        case .bool: return 1
        case .int32, .sint32, .uint32, .enum: return 4
        default: return 8
        }
    }

    /// Returns the unsigned 64-bit value that is written to the wire as a varint for the value of
    /// the given varint-encoded numeric type stored at the given pointer.
    ///
    /// Every varint-encoded type (`bool`, `enum`, `int32`, `sint32`, `uint32`, `int64`, `sint64`,
    /// and `uint64`) goes through this function, so the size computation and the encoder share a
    /// single `UInt64` varint core.
    private static func varintWireValue(of rawFieldType: RawFieldType, at pointer: UnsafeRawPointer) -> UInt64 {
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

    /// Returns the serialized byte size of the repeated enum field.
    ///
    /// This function takes the field number as a separate argument even though it can be computed
    /// from the field to avoid the (minor but non-zero) cost of decoding it again from the schema,
    /// since that has already been done by the caller.
    private func serializedByteSize(ofRepeatedEnumFieldWithNumber fieldNumber: Int, isPacked: Bool) -> Int {
        var totalEnumsSize = 0
        var count = 0
        forEachEnumRawValue {
            totalEnumsSize += Varint.encodedSize(of: $0)
            count += 1
        }
        if isPacked {
            // Packed: we need to add a single (length-delimited) tag and a varint for the length.
            return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                + Varint.encodedSize(of: UInt64(totalEnumsSize))
        }
        // Unpacked: there will be a separate tag for each value.
        return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber) * count
    }
}

// MARK: - Binary encoding

extension PresentFieldValue {
    /// Serializes this field (its tag(s) and value) into the given binary encoder.
    func serializeBytes(into encoder: inout BinaryEncoder, options: BinaryEncodingOptions) throws {
        let fieldNumber = Int(field.fieldNumber)
        switch field.fieldMode.cardinality {
        case .array:
            let isPacked = field.fieldMode.isPacked
            switch field.rawFieldType {
            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                for value in value(as: [Data].self) {
                    encoder.serializeBytesField(value, for: fieldNumber)
                }

            case .enum:
                serializeRepeatedEnumField(for: fieldNumber, into: &encoder, isPacked: isPacked)

            case .group:
                precondition(!isPacked, "a packed group field should not be reachable")
                try forEachSubmessageStorage { groupStorage in
                    encoder.startField(fieldNumber: fieldNumber, wireFormat: .startGroup)
                    try groupStorage.serializeBytes(into: &encoder, options: options)
                    encoder.startField(fieldNumber: fieldNumber, wireFormat: .endGroup)
                }

            case .message:
                precondition(!isPacked, "a packed message field should not be reachable")
                try forEachSubmessageStorage { subMessageStorage in
                    encoder.putFieldVarInt(
                        fieldNumber: fieldNumber,
                        wireFormat: .lengthDelimited,
                        value: subMessageStorage.serializedBytesSize()
                    )
                    try subMessageStorage.serializeBytes(into: &encoder, options: options)
                }

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                for value in value(as: [String].self) {
                    encoder.serializeStringField(value, for: fieldNumber)
                }

            default:
                let rawFieldType = field.rawFieldType
                let wireFormat = field.wireFormat
                _ = Self.withNumericArrayBytes(of: rawFieldType, at: pointer) { bytes in
                    Self.serializeNumericElements(
                        bytes,
                        of: rawFieldType,
                        wireFormat: wireFormat,
                        fieldNumber: fieldNumber,
                        isPacked: isPacked,
                        into: &encoder
                    )
                    return 0
                }
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                encoder.serializeBytesField(value(as: Data.self), for: fieldNumber)

            case .group:
                encoder.startField(fieldNumber: fieldNumber, wireFormat: .startGroup)
                try submessageStorage.serializeBytes(into: &encoder, options: options)
                encoder.startField(fieldNumber: fieldNumber, wireFormat: .endGroup)

            case .message:
                let subMessageStorage = submessageStorage
                encoder.putFieldVarInt(
                    fieldNumber: fieldNumber,
                    wireFormat: .lengthDelimited,
                    value: subMessageStorage.serializedBytesSize()
                )
                try subMessageStorage.serializeBytes(into: &encoder, options: options)

            case .string:
                encoder.serializeStringField(value(as: String.self), for: fieldNumber)

            default:
                // Types that are identical on the wire share a single path: `fixed32`, `sfixed32`,
                // and `float` are written as 32 raw bits, `fixed64`, `sfixed64`, and `double` as 64
                // raw bits, and every varint type (including `enum`) through a single `UInt64`
                // varint.
                switch field.wireFormat {
                case .fixed32:
                    encoder.serializeFixed32Field(trivialValue(as: UInt32.self), for: fieldNumber)
                case .fixed64:
                    encoder.serializeFixed64Field(trivialValue(as: UInt64.self), for: fieldNumber)
                default:
                    encoder.serializeUInt64Field(
                        Self.varintWireValue(of: field.rawFieldType, at: pointer),
                        for: fieldNumber
                    )
                }
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Serializes the raw bytes of the elements of a repeated numeric (non-enum) field into the
    /// given encoder.
    ///
    /// This is kept out of line and shared by all numeric types so that `serializeBytes` does not
    /// duplicate the tag, length, and loop boilerplate for each of them.
    @inline(never)
    private static func serializeNumericElements(
        _ bytes: UnsafeRawBufferPointer,
        of rawFieldType: RawFieldType,
        wireFormat: WireFormat,
        fieldNumber: Int,
        isPacked: Bool,
        into encoder: inout BinaryEncoder
    ) {
        switch wireFormat {
        case .fixed32:
            serializeFixedWidthElements(
                bytes,
                fieldNumber: fieldNumber,
                elementSize: 4,
                isPacked: isPacked,
                into: &encoder
            )
        case .fixed64:
            serializeFixedWidthElements(
                bytes,
                fieldNumber: fieldNumber,
                elementSize: 8,
                isPacked: isPacked,
                into: &encoder
            )
        default:
            serializeVarintElements(
                bytes,
                of: rawFieldType,
                fieldNumber: fieldNumber,
                isPacked: isPacked,
                into: &encoder
            )
        }
    }

    /// Serializes the given raw bytes of an array of 32-bit (`fixed32`, `sfixed32`, or `float`)
    /// or 64-bit (`fixed64`, `sfixed64`, or `double`) values as a packed or unpacked field.
    private static func serializeFixedWidthElements(
        _ bytes: UnsafeRawBufferPointer,
        fieldNumber: Int,
        elementSize: Int,
        isPacked: Bool,
        into encoder: inout BinaryEncoder
    ) {
        if isPacked {
            encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: bytes.count)
        }
        let tag = FieldTag(fieldNumber: fieldNumber, wireFormat: elementSize == 4 ? .fixed32 : .fixed64)
        var elementOffset = 0
        while elementOffset < bytes.count {
            if !isPacked {
                encoder.startField(tag: tag)
            }
            if elementSize == 4 {
                encoder.putFixedUInt32(value: bytes.load(fromByteOffset: elementOffset, as: UInt32.self))
            } else {
                encoder.putFixedUInt64(value: bytes.load(fromByteOffset: elementOffset, as: UInt64.self))
            }
            elementOffset += elementSize
        }
    }

    /// Serializes the given raw bytes of an array of values of the given varint-encoded type as a
    /// packed or unpacked field.
    private static func serializeVarintElements(
        _ bytes: UnsafeRawBufferPointer,
        of rawFieldType: RawFieldType,
        fieldNumber: Int,
        isPacked: Bool,
        into encoder: inout BinaryEncoder
    ) {
        let width = varintElementWidth(of: rawFieldType)
        if isPacked {
            // First, iterate over the values to compute the packed length.
            var length = 0
            var elementOffset = 0
            while elementOffset < bytes.count {
                length += Varint.encodedSize(
                    of: varintWireValue(of: rawFieldType, at: bytes.baseAddress! + elementOffset)
                )
                elementOffset += width
            }
            encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: length)

            // Then, iterate over them again to encode the actual varints.
            elementOffset = 0
            while elementOffset < bytes.count {
                encoder.putVarInt(value: varintWireValue(of: rawFieldType, at: bytes.baseAddress! + elementOffset))
                elementOffset += width
            }
        } else {
            var elementOffset = 0
            while elementOffset < bytes.count {
                encoder.serializeUInt64Field(
                    varintWireValue(of: rawFieldType, at: bytes.baseAddress! + elementOffset),
                    for: fieldNumber
                )
                elementOffset += width
            }
        }
    }

    /// Serializes the field tag and values for a repeated (packed or unpacked) `enum` field.
    private func serializeRepeatedEnumField(for fieldNumber: Int, into encoder: inout BinaryEncoder, isPacked: Bool) {
        if isPacked {
            // First, iterate over the values to compute the packed length.
            var length = 0
            forEachEnumRawValue { value in
                length += Varint.encodedSize(of: value)
            }

            encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: length)

            // Then, iterate over them again to encode the actual varints.
            forEachEnumRawValue { value in
                encoder.putVarInt(value: Int64(value))
            }
        } else {
            // Iterate over the raw values and encode each as its own tag and varint.
            forEachEnumRawValue { value in
                encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: Int64(value))
            }
        }
    }
}
