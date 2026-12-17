// Sources/SwiftProtobuf/PresentFieldValue+BinaryEncoding.swift - Binary encoding of a field value
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `PresentFieldValue`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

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

    /// Serializes the raw bytes of the elements of a repeated numeric (non-enum) field into the given encoder.
    ///
    /// This is kept out of line and shared by all numeric types so that `serializeBytes` does not duplicate the tag,
    /// length, and loop boilerplate for each of them.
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

    /// Serializes the given raw bytes of an array of 32-bit (`fixed32`, `sfixed32`, or `float`) or 64-bit (`fixed64`,
    /// `sfixed64`, or `double`) values as a packed or unpacked field.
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

    /// Serializes the given raw bytes of an array of values of the given varint-encoded type as a packed or unpacked
    /// field.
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
