// Sources/SwiftProtobuf/MessageStorage+BinaryEncoding.swift - Binary encoding for messages
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `MessageStorage.`
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorage {
    /// Serializes the message represented by this storage into binary format and returns the
    /// corresponding bytes.
    func serializedBytes<Bytes: SwiftProtobufContiguousBytes>(
        options: BinaryEncodingOptions
    ) throws -> Bytes {

        // Note that this assumes `options` will not change the required size.
        let requiredSize = serializedBytesSize()

        // Messages have a 2GB limit in encoded size, the upstread C++ code
        // (message_lite, etc.) does this enforcement also.
        // https://protobuf.dev/programming-guides/encoding/#cheat-sheet
        //
        // Testing here enables the limit without adding extra conditionals to all
        // the places that encode message fields (or strings/bytes fields), keeping
        // the overhead of the check to a minimum.
        guard requiredSize < 0x7fff_ffff else {
            // Adding a new error is a breaking change.
            throw BinaryEncodingError.missingRequiredFields
        }

        var data = Bytes(repeating: 0, count: requiredSize)
        try data.withUnsafeMutableBytes { (body: UnsafeMutableRawBufferPointer) in
            var encoder = BinaryEncoder(forWritingInto: body)
            try serializeBytes(into: &encoder, options: options)
            // Currently not exposing this from the api because it really would be
            // an internal error in the library and should never happen.
            assert(encoder.remainder.count == 0)
        }
        return data
    }

    /// A recursion helper that serializes the message represented by this storage into the given
    /// binary encoder.
    func serializeBytes(into encoder: inout BinaryEncoder, options: BinaryEncodingOptions) throws {
        if !options.allowPartial && !isMessageInitializedShallow {
            throw BinaryEncodingError.missingRequiredFields
        }

        var mapEntryWorkingSpace = MapEntryWorkingSpace(ownerSchema: schema)
        for field in schema.fields {
            guard isPresent(field) else { continue }
            try serializeField(field, into: &encoder, mapEntryWorkingSpace: &mapEntryWorkingSpace, options: options)
        }
        encoder.appendUnknown(data: unknownFields.data)
        try extensionStorage?.serializeBytes(into: &encoder, options: options)
    }

    /// Serializes a single field in the storage into the given binary encoder.
    private func serializeField(
        _ field: MessageSchema.Field,
        into encoder: inout BinaryEncoder,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace,
        options: BinaryEncodingOptions
    ) throws {
        let fieldNumber = Int(field.fieldNumber)
        let offset = schema.byteOffset(of: field)
        switch field.fieldMode.cardinality {
        case .map:
            guard let workingSpace = mapEntryWorkingSpace.storage(for: field.submessageIndex) else {
                return
            }
            try forEachMapEntry(
                in: field,
                useDeterministicOrdering: options.useDeterministicOrdering,
                workingSpace: workingSpace
            ) {
                encoder.putFieldVarInt(
                    fieldNumber: fieldNumber,
                    wireFormat: .lengthDelimited,
                    value: $0.serializedBytesSize()
                )
                try $0.serializeBytes(into: &encoder, options: options)
                return .continue
            }

        case .array:
            let isPacked = field.fieldMode.isPacked
            switch field.rawFieldType {
            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                for value in assumedPresentValue(at: offset, as: [Data].self) {
                    encoder.serializeBytesField(value, for: fieldNumber)
                }

            case .enum:
                try serializeRepeatedEnumField(for: fieldNumber, field: field, into: &encoder, isPacked: isPacked)

            case .group:
                precondition(!isPacked, "a packed group field should not be reachable")
                try forEachMessage(inAssumedPresentRepeatedMessageField: field) { groupStorage in
                    encoder.startField(fieldNumber: fieldNumber, wireFormat: .startGroup)
                    try groupStorage.serializeBytes(into: &encoder, options: options)
                    encoder.startField(fieldNumber: fieldNumber, wireFormat: .endGroup)
                    return .continue
                }

            case .message:
                precondition(!isPacked, "a packed message field should not be reachable")
                try forEachMessage(inAssumedPresentRepeatedMessageField: field) { subMessageStorage in
                    encoder.putFieldVarInt(
                        fieldNumber: fieldNumber,
                        wireFormat: .lengthDelimited,
                        value: subMessageStorage.serializedBytesSize()
                    )
                    try subMessageStorage.serializeBytes(into: &encoder, options: options)
                    return .continue
                }

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                for value in assumedPresentValue(at: offset, as: [String].self) {
                    encoder.serializeStringField(value, for: fieldNumber)
                }

            default:
                serializeRepeatedNumericField(
                    field,
                    fieldNumber: fieldNumber,
                    at: offset,
                    isPacked: isPacked,
                    into: &encoder
                )
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                encoder.serializeBytesField(assumedPresentValue(at: offset), for: fieldNumber)

            case .group:
                encoder.startField(fieldNumber: fieldNumber, wireFormat: .startGroup)
                try messageStorage(forAssumedPresentSingularMessageField: field)
                    .serializeBytes(into: &encoder, options: options)
                encoder.startField(fieldNumber: fieldNumber, wireFormat: .endGroup)

            case .message:
                let subMessageStorage = messageStorage(forAssumedPresentSingularMessageField: field)
                encoder.putFieldVarInt(
                    fieldNumber: fieldNumber,
                    wireFormat: .lengthDelimited,
                    value: subMessageStorage.serializedBytesSize()
                )
                try subMessageStorage.serializeBytes(into: &encoder, options: options)

            case .string:
                encoder.serializeStringField(assumedPresentValue(at: offset), for: fieldNumber)

            default:
                serializeSingularNumericField(field, fieldNumber: fieldNumber, at: offset, into: &encoder)
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Serializes the value of a singular numeric field (including `enum`) into the given encoder.
    ///
    /// Types that are identical on the wire share a single path: `fixed32`, `sfixed32`, and `float`
    /// are written as 32 raw bits, `fixed64`, `sfixed64`, and `double` as 64 raw bits, and every
    /// varint type through a single `UInt64` varint.
    private func serializeSingularNumericField(
        _ field: MessageSchema.Field,
        fieldNumber: Int,
        at offset: Int,
        into encoder: inout BinaryEncoder
    ) {
        let pointer = UnsafeRawPointer(rawPointer(at: offset))
        switch field.wireFormat {
        case .fixed32:
            encoder.serializeFixed32Field(pointer.load(as: UInt32.self), for: fieldNumber)
        case .fixed64:
            encoder.serializeFixed64Field(pointer.load(as: UInt64.self), for: fieldNumber)
        default:
            encoder.serializeUInt64Field(Self.varintWireValue(of: field.rawFieldType, at: pointer), for: fieldNumber)
        }
    }

    /// Serializes the values of a repeated numeric (non-enum) field into the given encoder.
    private func serializeRepeatedNumericField(
        _ field: MessageSchema.Field,
        fieldNumber: Int,
        at offset: Int,
        isPacked: Bool,
        into encoder: inout BinaryEncoder
    ) {
        let rawFieldType = field.rawFieldType
        let wireFormat = field.wireFormat
        _ = withAssumedPresentNumericArrayBytes(of: rawFieldType, at: offset) { bytes in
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

    /// Serializes the raw bytes of the elements of a repeated numeric (non-enum) field into the
    /// given encoder.
    ///
    /// This is kept out of line and shared by all numeric types so that `serializeField` does not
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
    private func serializeRepeatedEnumField(
        for fieldNumber: Int,
        field: MessageSchema.Field,
        into encoder: inout BinaryEncoder,
        isPacked: Bool
    ) throws {
        if isPacked {
            // First, iterate over the values to compute the packed length.
            var length = 0
            forEachRawValue(inAssumedPresentRepeatedEnumField: field) { value in
                length += Varint.encodedSize(of: value)
                return .continue
            }

            encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: length)

            // Then, iterate over them again to encode the actual varints.
            forEachRawValue(inAssumedPresentRepeatedEnumField: field) { value in
                encoder.putVarInt(value: Int64(value))
                return .continue
            }
        } else {
            // Iterate over the raw values and encode each as its own tag and varint.
            forEachRawValue(inAssumedPresentRepeatedEnumField: field) { value in
                encoder.putFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: Int64(value))
                return .continue
            }
        }
    }
}
