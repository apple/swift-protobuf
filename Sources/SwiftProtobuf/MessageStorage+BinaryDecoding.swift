// Sources/SwiftProtobuf/MessageStorage+BinaryDecoding.swift - Binary decoding for messages
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary decoding support for `MessageStorage.`
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorage {
    /// Errors that are thrown and caught internally during binary decoding.
    enum InternalBinaryDecodingError: Error {
        /// The value decoded for an enum used as a map value was unknown.
        case unknownEnumValueInMapValue
    }

    /// The target state to use when decoding a message from binary format.
    enum DecodingTarget {
        /// Decode into a new message instance.
        case newInstance
        /// Merge into an existing message instance.
        case existingInstance
    }

    /// Decodes field values from the given binary-encoded buffer into this storage class.
    ///
    /// - Parameters:
    ///   - buffer: The binary-encoded message data to decode.
    ///   - extensions: The extension map to use.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    ///   - target: The ``DecodingTarget`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    func merge(
        byReadingFrom buffer: UnsafeRawBufferPointer,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        target: DecodingTarget
    ) throws {
        switch target {
        case .newInstance:
            var isShallowInitCheckPassed = true
            try merge(
                byReadingFrom: buffer,
                extensions: extensions,
                options: options,
                isInitializedShallow: &isShallowInitCheckPassed
            )
            if !options.allowPartial && !isShallowInitCheckPassed {
                // Fallback: A shallow check failure might be a false positive if a submessage was
                // parsed as incomplete initially but completed by a subsequent payload block in the
                // stream. We must run a full deep `isInitialized` check to verify actual completeness.
                guard isMessageInitializedRecursive else {
                    throw BinaryDecodingError.missingRequiredFields
                }
            }
        case .existingInstance:
            // Optimization: Since we are merging into an existing message structure, we must
            // always perform a final deep recursive `isInitialized` check at the end (because
            // required fields in pre-existing submessages not present in the binary payload
            // won't be visited during decoding). Therefore, we bypass all parsing-time shallow
            // validation checks by setting `allowPartial = true` during the merge execution.
            var subOptions = options
            subOptions.allowPartial = true
            var ignored = true
            try merge(
                byReadingFrom: buffer,
                extensions: extensions,
                options: subOptions,
                isInitializedShallow: &ignored
            )
            if !options.allowPartial && !isMessageInitializedRecursive {
                throw BinaryDecodingError.missingRequiredFields
            }
        }
    }

    /// Decodes field values from the given binary-encoded buffer into this storage class.
    ///
    /// - Parameters:
    ///   - buffer: The binary-encoded message data to decode.
    ///   - extensions: The extension map to use.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    ///   - isInitializedShallow: An `inout` boolean used to track if required fields are
    ///     shallowly present across the entire message tree parsed so far. It is passed as `inout`
    ///     because deep recursion and multi-pass partial updates (e.g. out-of-order fields)
    ///     require accumulative status tracking across nested submessages and extensions. The
    ///     caller is assumed to have initialized it to true before the first call, and it will
    ///     be set to false if any message fails the initialization check while decoding.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    func merge(
        byReadingFrom buffer: UnsafeRawBufferPointer,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        isInitializedShallow: inout Bool
    ) throws {
        var reader = WireFormatReader(buffer: buffer, recursionBudget: options.messageDepthLimit)
        try merge(
            byReadingFrom: &reader,
            extensions: extensions,
            options: options,
            isInitializedShallow: &isInitializedShallow
        )
    }

    /// Decodes field values from the given wire format reader into this storage class.
    ///
    /// - Parameters:
    ///   - reader: The wire format reader from which to decode fields.
    ///   - extensions: The extension map to use.
    ///   - options: The decoding options.
    ///   - isInitializedShallow: An `inout` boolean used to track if required fields are
    ///     shallowly present across the entire message tree parsed so far. It is passed as `inout`
    ///     because deep recursion and multi-pass partial updates (e.g. out-of-order fields)
    ///     require accumulative status tracking across nested submessages and extensions. The
    ///     caller is assumed to have initialized it to true before the first call, and it will
    ///     be set to false if any message fails the initialization check while decoding.
    func merge(
        byReadingFrom reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        isInitializedShallow: inout Bool
    ) throws {
        var mapEntryWorkingSpace = MapEntryWorkingSpace(ownerSchema: schema)
        while reader.hasAvailableData {
            let tag = try reader.nextTag()
            let consumed = try decodeNextField(
                from: &reader,
                tag: tag,
                extensions: extensions,
                options: options,
                mapEntryWorkingSpace: &mapEntryWorkingSpace,
                isInitializedShallow: &isInitializedShallow
            )
            if !consumed {
                try decodeUnknownField(from: &reader, tag: tag, discard: options.discardUnknownFields)
            }
        }
        if reader.isTrackingGroup {
            // If `nextTag` saw the expected end-group tag, it would have cleared out the reader's
            // group tracking state. If that didn't happen, then we ran out of data too early.
            throw BinaryDecodingError.truncated
        }
        // If partial decoding is not allowed, and we have any missing required fields, the message
        // is not initialized.
        isInitializedShallow = isInitializedShallow && (options.allowPartial || isMessageInitializedShallow)
    }

    /// Decodes the next field from the binary reader, assuming that its tag has already been read.
    ///
    /// - Parameters:
    ///   - reader: The reader from which to read the next field's data.
    ///   - tag: The tag that was just read from the reader.
    ///   - extensions: The extension map to use.
    ///   - options: The decoding options.
    ///   - mapEntryWorkingSpace: Temporary storage used for map entries.
    ///   - isInitializedShallow: An `inout` boolean used to track if required fields are
    ///     shallowly present across the entire message tree parsed so far. It is passed as `inout`
    ///     because deep recursion and multi-pass partial updates (e.g. out-of-order fields)
    ///     require accumulative status tracking across nested submessages and extensions (any
    ///     missing required field in a nested submessage will set this to false, bubbling all the
    ///     way up to the top-level caller), whereas the return value represents exclusively
    ///     whether the field was successfully consumed by the parser. The caller is assumed to
    ///     have initialized it to true before the first call, and it will be set to false if any
    ///     message fails the initialization check while decoding.
    /// - Returns: True if the field was consumed, or false to indicate that it should be stored in
    ///   unknown fields (for example, because the field did not exist or the data on the wire did
    ///   not match the expected wire format)).
    private func decodeNextField(
        from reader: inout WireFormatReader,
        tag: FieldTag,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace,
        isInitializedShallow: inout Bool
    ) throws -> Bool {
        guard tag.wireFormat != .endGroup else {
            // Just consume it; `nextTag` has already validated that it matches the last started
            // group.
            return true
        }

        // If this is a message set, look for a group with field number 1 (item). If we find a
        // non-group item, return false so the caller treats it as an unknown field.
        if schema.extensibilityMode == .messageSet && tag.fieldNumber == KnownField.messageSetItem.number {
            if tag.wireFormat == .startGroup {
                return try decodeMessageSetItem(
                    from: &reader,
                    extensions: extensions,
                    options: options,
                    isInitializedShallow: &isInitializedShallow
                )
            }
            return false
        }

        guard let field = schema[fieldNumber: UInt32(tag.fieldNumber)] else {
            // Try to decode as an extension if the field doesn't exist in the message itself.
            // We also do this if we're parsing a message set; in that case, some other serializer
            // may have not known about the message set wire format and coded it as a regular
            // extension, and we need to support that.
            if schema.extensibilityMode == .extensible || schema.extensibilityMode == .messageSet,
                let extensionSchema = extensions?[fieldNumber: UInt32(tag.fieldNumber), in: schema],
                try allocatedExtensionStorage().decodeNextExtension(
                    extensionSchema,
                    from: &reader,
                    tag: tag,
                    extensions: extensions,
                    options: options,
                    unknownFields: &unknownFields,
                    isInitializedShallow: &isInitializedShallow
                )
            {
                // The extension consumed the field so we're done.
                return true
            }

            // No field or extension consumed it (it either didn't exist or it was a wire format
            // mismatch), so return false so the caller can put it into unknown fields.
            return false
        }

        switch field.fieldMode.cardinality {
        case .map:
            guard tag.wireFormat == .lengthDelimited else { return false }
            let slice = try reader.nextLengthDelimitedSlice()
            var success: Bool
            do {
                if let workingSpace = mapEntryWorkingSpace.storage(for: field.submessageIndex) {
                    var subReader = WireFormatReader(buffer: slice, recursionBudget: reader.recursionBudget)
                    try workingSpace.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        isInitializedShallow: &isInitializedShallow
                    )
                    if !options.allowPartial && isInitializedShallow {
                        // If the entry omitted its value, nothing was decoded into it and so the
                        // shallow check above never saw it. If the value type has required fields,
                        // the default value that gets inserted is not initialized, so force the
                        // deep check at the end of decoding.
                        let valueField = KnownField.mapEntryValue(in: workingSpace.schema)
                        if !workingSpace.isPresent(valueField)
                            && (valueField.rawFieldType == .message || valueField.rawFieldType == .group)
                            && workingSpace.messageSchema(for: valueField).requiredCount > 0
                        {
                            isInitializedShallow = false
                        }
                    }
                    insertMapEntry(in: field, from: workingSpace)
                    success = true
                } else {
                    success = false
                }
            } catch InternalBinaryDecodingError.unknownEnumValueInMapValue {
                success = false
            }
            if !success && !options.discardUnknownFields {
                // Re-parse the entire map entry as unknown fields.
                let fieldTag = FieldTag(fieldNumber: tag.fieldNumber, wireFormat: .lengthDelimited)
                let bodySize = slice.count
                let tagAndSizeSize = fieldTag.encodedSize + Varint.encodedSize(of: Int64(bodySize))
                var tagAndSizeData = Data(count: tagAndSizeSize)
                tagAndSizeData.withUnsafeMutableBytes { body in
                    var encoder = BinaryEncoder(forWritingInto: body)
                    encoder.startField(tag: fieldTag)
                    encoder.putVarInt(value: UInt64(bodySize))
                    unknownFields.append(protobufBytes: UnsafeRawBufferPointer(body))
                }
                unknownFields.append(protobufBytes: slice)
            }

        case .array:
            switch field.rawFieldType {
            case .bool:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    try $0.nextVarint() != 0
                }

            case .bytes:
                guard tag.wireFormat == .lengthDelimited else { return false }
                try reader.nextLengthDelimitedSlice().withMemoryRebound(to: UInt8.self) { buffer in
                    appendValue(Data(buffer: buffer), to: field)
                }

            case .double:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed64) {
                    Double(bitPattern: try $0.nextLittleEndianUInt64())
                }

            case .enum:
                switch tag.wireFormat {
                case .varint:
                    try updateEnumValue(
                        of: field,
                        from: &reader,
                        fieldNumber: tag.fieldNumber,
                        isRepeated: true,
                        discardUnknownFields: options.discardUnknownFields
                    )
                case .lengthDelimited:
                    try appendPackedEnumValues(
                        from: &reader,
                        to: field,
                        fieldNumber: tag.fieldNumber,
                        discardUnknownFields: options.discardUnknownFields
                    )
                default:
                    return false
                }

            case .fixed32:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed32) {
                    try $0.nextLittleEndianUInt32()
                }

            case .fixed64:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed64) {
                    try $0.nextLittleEndianUInt64()
                }

            case .float:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed32) {
                    Float(bitPattern: try $0.nextLittleEndianUInt32())
                }

            case .group:
                guard tag.wireFormat == .startGroup else { return false }
                let submessageStorage = messageStorage(forNewlyAppendedElementOfRepeatedMessageField: field)
                try reader.withReaderForNextGroup(withFieldNumber: UInt32(tag.fieldNumber)) { subReader in
                    try submessageStorage.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        isInitializedShallow: &isInitializedShallow
                    )
                }

            case .int32:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    // If the number on the wire is larger than fits into an `Int32`, this is not an
                    // error; we truncate it.
                    Int32(truncatingIfNeeded: try $0.nextVarint())
                }

            case .int64:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    Int64(truncatingIfNeeded: try $0.nextVarint())
                }

            case .message:
                guard tag.wireFormat == .lengthDelimited else { return false }
                let submessageStorage = messageStorage(forNewlyAppendedElementOfRepeatedMessageField: field)
                try reader.withReaderForNextLengthDelimitedSlice { subReader in
                    try submessageStorage.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        isInitializedShallow: &isInitializedShallow
                    )
                }

            case .sfixed32:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed32) {
                    Int32(bitPattern: try $0.nextLittleEndianUInt32())
                }

            case .sfixed64:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .fixed64) {
                    Int64(bitPattern: try $0.nextLittleEndianUInt64())
                }

            case .sint32:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    // If the number on the wire is larger than fits into an `Int32`, this is not an
                    // error; we truncate it.
                    Int32(zigZagDecoded: UInt32(truncatingIfNeeded: try $0.nextVarint()))
                }

            case .sint64:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    Int64(zigZagDecoded: try $0.nextVarint())
                }

            case .string:
                guard tag.wireFormat == .lengthDelimited else { return false }
                let buffer = try reader.nextLengthDelimitedSlice()
                guard let string = utf8ToString(bytes: buffer.baseAddress!, count: buffer.count) else {
                    throw BinaryDecodingError.invalidUTF8
                }
                appendValue(string, to: field)

            case .uint32:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    // If the number on the wire is larger than fits into a `UInt32`, this is not an
                    // error; we truncate it.
                    UInt32(truncatingIfNeeded: try $0.nextVarint())
                }

            case .uint64:
                return try appendMaybePackedValues(from: &reader, to: field, tag: tag, unpackedWireFormat: .varint) {
                    try $0.nextVarint()
                }

            default:
                preconditionFailure("Unreachable")
            }

        case .scalar:
            switch field.rawFieldType {
            case .bool:
                guard tag.wireFormat == .varint else { return false }
                updateValue(of: field, to: try reader.nextVarint() != 0)

            case .bytes:
                guard tag.wireFormat == .lengthDelimited else { return false }
                try reader.nextLengthDelimitedSlice().withMemoryRebound(to: UInt8.self) { buffer in
                    updateValue(of: field, to: Data(buffer: buffer))
                }

            case .double:
                guard tag.wireFormat == .fixed64 else { return false }
                updateValue(of: field, to: Double(bitPattern: try reader.nextLittleEndianUInt64()))

            case .enum:
                guard tag.wireFormat == .varint else { return false }
                try updateEnumValue(
                    of: field,
                    from: &reader,
                    fieldNumber: tag.fieldNumber,
                    isRepeated: false,
                    discardUnknownFields: options.discardUnknownFields
                )

            case .fixed32:
                guard tag.wireFormat == .fixed32 else { return false }
                updateValue(of: field, to: try reader.nextLittleEndianUInt32())

            case .fixed64:
                guard tag.wireFormat == .fixed64 else { return false }
                updateValue(of: field, to: try reader.nextLittleEndianUInt64())

            case .float:
                guard tag.wireFormat == .fixed32 else { return false }
                updateValue(of: field, to: Float(bitPattern: try reader.nextLittleEndianUInt32()))

            case .group:
                guard tag.wireFormat == .startGroup else { return false }
                let submessageStorage = uniqueMessageStorage(forSingularMessageField: field)
                try reader.withReaderForNextGroup(withFieldNumber: UInt32(tag.fieldNumber)) { subReader in
                    try submessageStorage.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        isInitializedShallow: &isInitializedShallow
                    )
                }

            case .int32:
                guard tag.wireFormat == .varint else { return false }
                // If the number on the wire is larger than fits into an `Int32`, this is not an
                // error; we truncate it.
                updateValue(of: field, to: Int32(truncatingIfNeeded: try reader.nextVarint()))

            case .int64:
                guard tag.wireFormat == .varint else { return false }
                updateValue(of: field, to: Int64(bitPattern: try reader.nextVarint()))

            case .message:
                guard tag.wireFormat == .lengthDelimited else { return false }
                let submessageStorage = uniqueMessageStorage(forSingularMessageField: field)
                try reader.withReaderForNextLengthDelimitedSlice { subReader in
                    try submessageStorage.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        isInitializedShallow: &isInitializedShallow
                    )
                }

            case .sfixed32:
                guard tag.wireFormat == .fixed32 else { return false }
                updateValue(of: field, to: Int32(bitPattern: try reader.nextLittleEndianUInt32()))

            case .sfixed64:
                guard tag.wireFormat == .fixed64 else { return false }
                updateValue(of: field, to: Int64(bitPattern: try reader.nextLittleEndianUInt64()))

            case .sint32:
                guard tag.wireFormat == .varint else { return false }
                // If the number on the wire is larger than fits into an `Int32`, this is not an
                // error; we truncate it.
                updateValue(of: field, to: Int32(zigZagDecoded: UInt32(truncatingIfNeeded: try reader.nextVarint())))

            case .sint64:
                guard tag.wireFormat == .varint else { return false }
                updateValue(of: field, to: Int64(zigZagDecoded: try reader.nextVarint()))

            case .string:
                guard tag.wireFormat == .lengthDelimited else { return false }
                let buffer = try reader.nextLengthDelimitedSlice()
                guard let string = utf8ToString(bytes: buffer.baseAddress!, count: buffer.count) else {
                    throw BinaryDecodingError.invalidUTF8
                }
                updateValue(of: field, to: string)

            case .uint32:
                guard tag.wireFormat == .varint else { return false }
                // If the number on the wire is larger than fits into a `UInt32`, this is not an
                // error; we truncate it.
                updateValue(of: field, to: UInt32(truncatingIfNeeded: try reader.nextVarint()))

            case .uint64:
                guard tag.wireFormat == .varint else { return false }
                updateValue(of: field, to: try reader.nextVarint())

            default:
                preconditionFailure("Unreachable")
            }

        default:
            preconditionFailure("Unreachable")
        }
        return true
    }

    /// Appends either a single unpacked value or multiple packed values to the array value of the
    /// given field, depending on the wire format of the corresponding tag.
    ///
    /// - Parameters:
    ///   - reader: The reader from which the values to append should be read.
    ///   - field: The field being decoded.
    ///   - tag: The tag that was read from the wire.
    ///   - unpackedWireFormat: The wire format that should be expected for values of this type if
    ///     they are unpacked.
    ///   - decodeElement: A function that takes a `WireFormatReader` covering the slice of packed
    ///     elements and reads and returns a single element from it.
    /// - Returns: True if the value was consumed properly, or false if the wire format was not
    ///   what was expected.
    private func appendMaybePackedValues<T: BitwiseCopyable>(
        from reader: inout WireFormatReader,
        to field: MessageSchema.Field,
        tag: FieldTag,
        unpackedWireFormat: WireFormat,
        decodeElement: (inout WireFormatReader) throws -> T
    ) throws -> Bool {
        assert(
            field.rawFieldType != .bytes && field.rawFieldType != .group && field.rawFieldType != .message
                && field.rawFieldType != .string,
            "Internal error: length-delimited singular values should not reach here"
        )

        switch tag.wireFormat {
        case unpackedWireFormat:
            appendValue(try decodeElement(&reader), to: field)
            return true
        case .lengthDelimited:
            try appendPackedValues(from: &reader, to: field, hasVarints: unpackedWireFormat == .varint) {
                try decodeElement(&$0)
            }
            return true
        default:
            return false
        }
    }

    /// Updates the value of the given field by reading the next varint from the reader and treating
    /// it as the raw value of that enum field.
    ///
    /// This method handles both the singular case (by setting the field) and the repeated unpacked
    /// case (by appending to it).
    private func updateEnumValue(
        of field: MessageSchema.Field,
        from reader: inout WireFormatReader,
        fieldNumber: Int,
        isRepeated: Bool,
        discardUnknownFields: Bool
    ) throws {
        // Read a single raw value from the wire.
        let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: try reader.nextVarint()))
        let enumSchema = enumSchema(for: field)
        guard enumSchema.isValidValue(rawValue) else {
            if self.schema.extensibilityMode == .mapEntry {
                // Map entries are always parsed in the context of some other message, so this
                // error will be caught upstream and handled, not leaked to the user.
                throw InternalBinaryDecodingError.unknownEnumValueInMapValue
            }
            guard !discardUnknownFields else { return }

            // Serialize the invalid values into a binary blob that will be passed as a single
            // varint field into unknown fields.
            //
            // Note that because we've already read the value, we have to put it into unknown fields
            // ourselves. The `decodeUnknownField` flow assumes that we've only read the tag and
            // are positioned at the beginning of the value.
            let fieldTag = FieldTag(fieldNumber: fieldNumber, wireFormat: .varint)
            let fieldSize = fieldTag.encodedSize + Varint.encodedSize(of: Int64(rawValue))
            var field = Data(count: fieldSize)
            field.withUnsafeMutableBytes { body in
                var encoder = BinaryEncoder(forWritingInto: body)
                encoder.startField(tag: fieldTag)
                encoder.putVarInt(value: Int64(rawValue))
                unknownFields.append(protobufBytes: UnsafeRawBufferPointer(body))
            }
            return
        }

        if isRepeated {
            appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: field)
        } else {
            updateValue(of: field, to: rawValue)
        }
    }

    /// Appends either a single enum value or multiple packed values to the array value of the
    /// given field, depending on the wire format of the corresponding tag.
    ///
    /// - Parameters:
    ///   - reader: The reader from which the values to append should be read.
    ///   - field: The field being decoded.
    ///   - tag: The tag that was read from the wire.
    private func appendPackedEnumValues(
        from reader: inout WireFormatReader,
        to field: MessageSchema.Field,
        fieldNumber: Int,
        discardUnknownFields: Bool
    ) throws {
        assert(field.rawFieldType == .enum, "Internal error: should only be called for enum fields")

        let elementsBuffer = try reader.nextLengthDelimitedSlice()
        guard elementsBuffer.baseAddress != nil, elementsBuffer.count > 0 else {
            return
        }

        // If we see any invalid values during decode them, save them here so we can write them
        // into unknown fields at the end.
        var invalidValues: [Int32] = []

        let resolvedEnumSchema = enumSchema(for: field)

        // Recursion budget is irrelevant here because we're only reading enums.
        var elementsReader = WireFormatReader(buffer: elementsBuffer, recursionBudget: 0)
        while elementsReader.hasAvailableData {
            let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: try elementsReader.nextVarint()))
            if resolvedEnumSchema.isValidValue(rawValue) {
                appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: field)
            } else {
                invalidValues.append(rawValue)
            }
        }

        // If there were no invalid values, or if we're discarding them, there's nothing more to do.
        guard !invalidValues.isEmpty && !discardUnknownFields else { return }

        // Serialize all of the invalid values into a binary blob that will be passed as a
        // single length-delimited field into unknown fields.
        //
        // Note that because we've already read the values, we have to put them into unknown fields
        // ourselves. The `decodeUnknownField` flow assumes that we've only read the tag and
        // are positioned at the beginning of the value.
        let fieldTag = FieldTag(fieldNumber: fieldNumber, wireFormat: .lengthDelimited)
        let bodySize = invalidValues.reduce(0) { $0 + Varint.encodedSize(of: Int64($1)) }
        let fieldSize = fieldTag.encodedSize + Varint.encodedSize(of: Int64(bodySize)) + bodySize
        var field = Data(count: fieldSize)
        field.withUnsafeMutableBytes { body in
            var encoder = BinaryEncoder(forWritingInto: body)
            encoder.startField(tag: fieldTag)
            encoder.putVarInt(value: Int64(bodySize))
            for value in invalidValues {
                encoder.putVarInt(value: Int64(value))
            }
            unknownFields.append(protobufBytes: UnsafeRawBufferPointer(body))
        }
    }

    /// Reads the next length-delimited slice from the reader and calls the given function to
    /// decode and append the elements, having already initialized the array (if not present and the
    /// slice is non-empty) and reserved capacity for the expected number of new elements.
    ///
    /// - Parameters:
    ///   - reader: The reader from which the next length-delimited slice of values should be read.
    ///   - field: The field being decoded.
    ///   - hasVarints: If true, determine the number of new elements by counting the varints in the
    ///     slice; otherwise, compute them based on the element's fixed size.
    ///   - decodeElement: A function that takes a `WireFormatReader` covering the slice of packed
    ///     elements and reads and returns a single element from it.
    private func appendPackedValues<T: BitwiseCopyable>(
        from reader: inout WireFormatReader,
        to field: MessageSchema.Field,
        hasVarints: Bool,
        decodeElement: (inout WireFormatReader) throws -> T
    ) throws {
        // An empty packed slice contributes no elements, so it must not mark the field as present.
        let elementsBuffer = try reader.nextLengthDelimitedSlice()
        guard let elementsPointer = elementsBuffer.baseAddress, elementsBuffer.count > 0 else {
            return
        }

        // If the field isn't already present, we need to initialize a new array first.
        let pointer = typedPointer(for: field, as: [T].self)
        if !isPresent(field) {
            pointer.initialize(to: [])
            switch field.presence {
            case .hasBit(let hasByteOffset, let hasMask):
                _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
            case .oneOfMember(let oneofOffset):
                _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
            }
        }

        // For the first chunk, reserve exactly enough capacity for the values in the buffer. In the
        // varint case, it's still likely cheaper to do a quick pre-scan than to potentially
        // reallocate multiple times. We don't reserve for later chunks because
        // `reserveCapacity(_:)` does not grow geometrically, so a field split across many chunks
        // would reallocate and copy on every chunk; letting `append(_:)` handle the growth keeps
        // decoding linear.
        if pointer.pointee.isEmpty {
            let count =
                hasVarints
                ? Varint.countVarintsInBuffer(start: elementsPointer, count: elementsBuffer.count)
                : elementsBuffer.count / MemoryLayout<T>.size
            pointer.pointee.reserveCapacity(count)
        }

        // Recursion budget is irrelevant here because we should never recurse into groups or
        // messages here; they're not supported as packed fields.
        var elementsReader = WireFormatReader(buffer: elementsBuffer, recursionBudget: 0)
        while elementsReader.hasAvailableData {
            pointer.pointee.append(try decodeElement(&elementsReader))
        }
    }

    /// Decodes the next field in the reader as an unknown field.
    ///
    /// - Parameters:
    ///   - reader: The `WireFormatReader` from which to read the next field.
    ///   - tag: The tag representing the current field that was just read from the reader.
    ///   - discard: If true, the field's data should be skipped. Otherwise, it will be stored in
    ///     the unknown fields storage.
    /// - Throws: `BinaryDecodingError` if an error occurred while reading from the buffer.
    private func decodeUnknownField(from reader: inout WireFormatReader, tag: FieldTag, discard: Bool) throws {
        let slice = try reader.sliceBySkippingField(tag: tag)
        if !discard {
            unknownFields.append(protobufBytes: slice)
        }
    }

    /// Decodes a message set item from the reader.
    ///
    /// Message set items are encoded as a group with tag 1, containing:
    /// - Tag 2 (varint): type_id (field number of the extension)
    /// - Tag 3 (length-delimited): message (the extension value)
    private func decodeMessageSetItem(
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        isInitializedShallow: inout Bool
    ) throws -> Bool {
        // This is loosely based on the C++:
        //   ExtensionSet::ParseMessageSetItem()
        //   WireFormat::ParseAndMergeMessageSetItem()
        // And more implementation seem to draw from:
        //   upb_Decoder_DecodeMessageSetItem()

        var extensionSchema: ExtensionSchema?
        var messageBytes: UnsafeRawBufferPointer?
        // `withReaderForNextGroup` always advances the reader to wherever the closure stopped, so
        // run it on a copy and only commit the new position once the whole group was consumed.
        // When returning false, `reader` must still point at the start of the group so the caller
        // can skip all of it.
        var groupReader = reader
        let success = try groupReader.withReaderForNextGroup(
            withFieldNumber: KnownField.messageSetItem.number
        ) { subReader in
            while subReader.hasAvailableData {
                let subTag = try subReader.nextTag()
                guard subTag.wireFormat != .endGroup else {
                    break
                }

                switch UInt32(subTag.fieldNumber) {
                case KnownField.messageSetTypeID.number:
                    guard subTag.wireFormat == .varint else {
                        return false
                    }
                    let typeID = UInt32(truncatingIfNeeded: try subReader.nextVarint())
                    if extensionSchema != nil {
                        // Only keep the first type ID we see.
                        break
                    }
                    extensionSchema = extensions?[fieldNumber: typeID, in: schema]
                    if extensionSchema == nil {
                        return false
                    }

                case KnownField.messageSetMessage.number:
                    guard subTag.wireFormat == .lengthDelimited else {
                        return false
                    }
                    let value = try subReader.nextLengthDelimitedSlice()
                    if messageBytes == nil {
                        // Only keep the first message we see.
                        messageBytes = value
                    }

                default:
                    try decodeUnknownField(from: &subReader, tag: subTag, discard: true)
                }
            }
            if subReader.isTrackingGroup {
                throw BinaryDecodingError.truncated
            }
            return true
        }
        guard success else {
            // If this was not a well-formed group or the type ID did not correspond to
            // a known extension, return false so that the caller can put the entire
            // group into unknown fields.
            return false
        }
        reader = groupReader

        guard let extensionSchema, let messageBytes else {
            // If we didn't get both a type ID and a message, silently drop it.
            // (This is not considered a failure.)
            return true
        }

        // The extension payload is a message nested inside this one, so it costs one unit of the
        // recursion budget just like a regular message field or extension would. (The group that
        // wraps the item is not counted as a separate message.)
        guard reader.recursionBudget > 1 else {
            throw BinaryDecodingError.messageDepthLimit
        }
        let submessageStorage = allocatedExtensionStorage().uniqueMessageStorage(
            forSingularMessageField: extensionSchema
        )
        var subReader = WireFormatReader(buffer: messageBytes, recursionBudget: reader.recursionBudget &- 1)
        try submessageStorage.merge(
            byReadingFrom: &subReader,
            extensions: extensions,
            options: options,
            isInitializedShallow: &isInitializedShallow
        )
        return true
    }
}
