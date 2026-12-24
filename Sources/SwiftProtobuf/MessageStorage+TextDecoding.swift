// Sources/SwiftProtobuf/MessageStorage+TextDecoding.swift - Text format decoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Text format decoding support for `MessageStorage.`
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorage {
    /// Decodes values from the given text format reader into the receiver.
    func merge(byParsingTextFormatFrom reader: inout TextFormatReader) throws {
        assert(!isDefaultStorage, "The shared default message storage must not be mutated")
        let isAny = withSchema { $0.isGoogleProtobufAny }
        var mapEntryWorkingSpace = withSchema { MapEntryWorkingSpace(ownerSchema: $0) }
        var seenSingularFields = FieldBitSet()
        while true {
            if isAny && reader.at(.leftBracket) {
                let typeURL = try reader.consumeAnyTypeURLOrExtensionName()
                try parseAsExpandedAny(
                    from: &reader,
                    typeURL: typeURL,
                    seenSingularFields: &seenSingularFields
                )
            } else if let fieldOrExtension = try reader.consumeFieldOrExtensionIfPresent() {
                switch fieldOrExtension {
                case .field(let field):
                    if field.fieldMode.cardinality == .scalar {
                        let fieldIndex = withSchema { $0.fieldIndex(of: field) }
                        guard seenSingularFields.insert(fieldIndex: fieldIndex) else {
                            throw SwiftProtobufError.TextFormatDecoding.duplicateSingularField()
                        }
                    }
                    if case .oneOfMember(let oneOfOffset) = withSchema({ $0.presence(of: field) }),
                        populatedOneofMember(at: oneOfOffset) != 0
                    {
                        throw reader.parsingError(reason: "Conflicting oneof values")
                    }
                    try decodeNextFieldValue(
                        from: &reader,
                        field: field,
                        mapEntryWorkingSpace: &mapEntryWorkingSpace
                    )
                case .extension(let ext):
                    if ext.field.fieldMode.cardinality == .scalar {
                        guard seenSingularFields.insert(extensionFieldNumber: ext.cachedFieldNumber) else {
                            throw SwiftProtobufError.TextFormatDecoding.duplicateSingularField()
                        }
                    }
                    try uniqueRareStorage().decodeNextExtension(ext, from: &reader)
                case .unknown:
                    try reader.skipField(wasNameAlreadyConsumed: true)
                }
            } else {
                break
            }
            try reader.consumeFieldSeparatorIfPresent()
        }
    }

    private func decodeNextFieldValue(
        from reader: inout TextFormatReader,
        field: MessageSchema.Field,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace
    ) throws {
        let fieldType = field.rawFieldType

        // A colon after the field name is required unless it's a group/message field.
        switch fieldType {
        case .group, .message:
            try reader.consumeIfPresent(.colon)
        default:
            try reader.consume(.colon)
        }

        switch field.fieldMode.cardinality {
        case .map:
            try reader.consumePossibleArray { reader in
                guard let workingSpace = mapEntryWorkingSpace.storage(for: field.submessageIndex) else {
                    throw reader.parsingError(
                        reason: "Could not resolve schema for map entry field \(field.fieldNumber)"
                    )
                }
                try reader.withReaderForNextObject(expectedSchema: workingSpace.schema) { subReader in
                    try workingSpace.merge(byParsingTextFormatFrom: &subReader)
                }
                insertMapEntry(in: field, from: workingSpace)
            }

        case .array:
            try reader.consumePossibleArray { reader in
                switch fieldType {
                case .bool:
                    appendValue(try reader.consumeBool(), to: field)

                case .bytes:
                    appendValue(try reader.consumeBytes(), to: field)

                case .double:
                    appendValue(try reader.consumeDouble(), to: field)

                case .enum:
                    let resolvedEnumSchema = enumSchema(for: field)
                    appendEnumValue(
                        withRawValue: try reader.consumeEnumValue(schema: resolvedEnumSchema),
                        toRepeatedEnumField: field
                    )

                case .fixed32, .uint32:
                    let n = try reader.consumeUnsignedInteger(upperBound: UInt64(UInt32.max))
                    appendValue(UInt32(truncatingIfNeeded: n), to: field)

                case .fixed64, .uint64:
                    appendValue(try reader.consumeUnsignedInteger(upperBound: UInt64.max), to: field)

                case .float:
                    appendValue(try Float(reader.consumeDouble()), to: field)

                case .group, .message:
                    let submessageStorage = messageStorage(forNewlyAppendedElementOfRepeatedMessageField: field)
                    try reader.withReaderForNextObject(expectedSchema: submessageStorage.schema) { subReader in
                        try submessageStorage.merge(byParsingTextFormatFrom: &subReader)
                    }

                case .int32, .sfixed32, .sint32:
                    let n = try reader.consumeSignedInteger(upperBound: Int64(Int32.max))
                    appendValue(Int32(truncatingIfNeeded: n), to: field)

                case .int64, .sfixed64, .sint64:
                    appendValue(try reader.consumeSignedInteger(upperBound: Int64.max), to: field)

                case .string:
                    appendValue(try reader.consumeString(), to: field)

                default:
                    preconditionFailure("Unreachable")
                }
            }

        case .scalar:
            switch fieldType {
            case .bool:
                updateValue(of: field, to: try reader.consumeBool())

            case .bytes:
                updateValue(of: field, to: try reader.consumeBytes())

            case .double:
                updateValue(of: field, to: try reader.consumeDouble())

            case .enum:
                let resolvedEnumSchema = enumSchema(for: field)
                updateValue(of: field, to: try reader.consumeEnumValue(schema: resolvedEnumSchema))

            case .fixed32, .uint32:
                let n = try reader.consumeUnsignedInteger(upperBound: UInt64(UInt32.max))
                updateValue(of: field, to: UInt32(truncatingIfNeeded: n))

            case .fixed64, .uint64:
                updateValue(of: field, to: try reader.consumeUnsignedInteger(upperBound: UInt64.max))

            case .float:
                updateValue(of: field, to: Float(try reader.consumeDouble()))

            case .group, .message:
                let submessageStorage = uniqueMessageStorage(forSingularMessageField: field)
                try reader.withReaderForNextObject(expectedSchema: submessageStorage.schema) { subReader in
                    try submessageStorage.merge(byParsingTextFormatFrom: &subReader)
                }

            case .int32, .sfixed32, .sint32:
                let n = try reader.consumeSignedInteger(upperBound: Int64(Int32.max))
                updateValue(of: field, to: Int32(truncatingIfNeeded: n))

            case .int64, .sfixed64, .sint64:
                updateValue(of: field, to: try reader.consumeSignedInteger(upperBound: Int64.max))

            case .string:
                updateValue(of: field, to: try reader.consumeString())

            default:
                preconditionFailure("Unreachable")
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Parses the next object from the input and interprets it as the expanded form of the well-known type `Any`
    /// containing a message with the given type URL.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Any`.
    private func parseAsExpandedAny(
        from reader: inout TextFormatReader,
        typeURL: String,
        seenSingularFields: inout FieldBitSet
    ) throws {
        let (typeURLField, valueField, typeURLIndex, valueIndex) = withSchema { schema in
            let t = KnownField.anyTypeURL(in: schema)
            let v = KnownField.anyValue(in: schema)
            return (t, v, schema.fieldIndex(of: t), schema.fieldIndex(of: v))
        }
        guard seenSingularFields.insert(fieldIndex: typeURLIndex),
            seenSingularFields.insert(fieldIndex: valueIndex)
        else {
            throw SwiftProtobufError.TextFormatDecoding.duplicateSingularField()
        }
        guard isTypeURLValid(typeURL) else {
            throw SwiftProtobufError.TextFormatDecoding.invalidAnyTypeURL(type_url: typeURL)
        }
        guard let messageSchema = Google_Protobuf_Any.messageSchema(forTypeURL: typeURL) else {
            throw SwiftProtobufError.TextFormatDecoding.unknownAnyTypeURL(type_url: typeURL)
        }

        // A colon after the type URL is optional, just like for message fields.
        try reader.consumeIfPresent(.colon)

        let messageStorage = MessageStorage.create(schema: messageSchema)

        try reader.withReaderForNextObject(expectedSchema: messageSchema) { subReader in
            try messageStorage.merge(byParsingTextFormatFrom: &subReader)
        }

        updateValue(of: typeURLField, to: typeURL)
        var options = BinaryEncodingOptions()
        options.allowPartial = true
        updateValue(
            of: valueField,
            to: try messageStorage.serializedBytes(options: options)
        )
    }
}
