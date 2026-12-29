// Sources/SwiftProtobuf/MessageStorageView+TextEncoding.swift - Text format encoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Text format encoding support for `MessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorageView {
    private struct TextEncodeContext {
        var encoder: UnsafeMutablePointer<TextFormatEncoder>
        var options: TextFormatEncodingOptions
    }
    /// Encodes the fields in the receiver into the given text format encoder..
    func serializeText(into encoder: inout TextFormatEncoder, options: TextFormatEncodingOptions) {
        if withSchema({ $0.isGoogleProtobufAny }) {
            emitAsAny(into: &encoder, options: options)
        } else {
            var fieldIterator = withSchema { $0.makeFieldIterator() }
            var firstPresentField: MessageSchema.Field? = nil
            while let candidate = fieldIterator.next() {
                if isPresent(candidate) {
                    firstPresentField = candidate
                    break
                }
            }
            if let firstPresentField {
                withSchema { schema in
                    schema.withReflectionTable { reflectionTable in
                        serializeField(
                            firstPresentField,
                            reflectionTable: reflectionTable,
                            into: &encoder,
                            options: options
                        )
                        while let field = fieldIterator.next() {
                            guard isPresent(field) else { continue }
                            serializeField(
                                field,
                                reflectionTable: reflectionTable,
                                into: &encoder,
                                options: options
                            )
                        }
                    }
                }
            }
        }

        // Unlike C++, we follow upb's behavior which does not interleave extension fields with
        // normal fields in numeric order. Instead, we emit all normal fields first in numeric
        // order, then all extension fields in numeric order, and finally any unknown fields.
        if let unmanagedRare {
            unmanagedRare._withUnsafeGuaranteedRef { rare in
                rare.serializeText(into: &encoder, options: options)
                if options.printUnknownFields {
                    emitUnknownFields(bytes: rare.unknownFields.data, into: &encoder)
                }
            }
        }
    }

    /// Emits the text format representation of the receiver as a well-known-type `Any` to the encoder.
    ///
    /// If the message type is in the global registry, this function parses it and emits the verbose form of `Any` text
    /// encoding, which renders the type URL like an extension field (in square brackets) and then prints the value as a
    /// fully expanded message. If the type is not registered, emit it in standard form.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Any`.
    private func emitAsAny(
        into encoder: inout TextFormatEncoder,
        options: TextFormatEncodingOptions
    ) {
        let (typeURLField, valueField) = withSchema { schema in
            (KnownField.anyTypeURL(in: schema), KnownField.anyValue(in: schema))
        }

        // If we can unpack it and the URL prefix is valid for the verbose
        // `[type_url]` syntax, emit the verbose form.
        let typeURL = value(of: typeURLField) as String
        if encoder.recursionBudget > 0,
            canUseVerboseTextForm(typeURL: typeURL),
            let messageSchema = Google_Protobuf_Any.messageSchema(forTypeURL: typeURL)
        {
            let bytes: Data = value(of: valueField)
            do {
                try messageSchema.withTemporaryMutableStorageView { mutableView in
                    try bytes.withUnsafeBytes { buffer in
                        // We still want the expanded verbose output even if the submessage is partial.
                        var decodingOptions = BinaryDecodingOptions()
                        decodingOptions.allowPartial = true
                        decodingOptions.messageDepthLimit = encoder.recursionBudget
                        try mutableView.merge(
                            byReadingFrom: buffer,
                            extensions: options.extensions,
                            options: decodingOptions,
                            target: .newInstance
                        )
                    }
                    encoder.emitExtensionFieldName(name: typeURL)
                    encoder.startMessageField()
                    mutableView.readOnly.serializeText(into: &encoder, options: options)
                    encoder.endMessageField()
                }
                return
            } catch {
                // Fall back to emitting the standard form below.
            }
        }

        // Otherwise, emit the fields in their standard form (binary serialized string).
        let hasTypeURL = isPresent(typeURLField)
        let hasValue = isPresent(valueField)
        if hasTypeURL || hasValue {
            withSchema { schema in
                schema.withReflectionTable { reflectionTable in
                    if hasTypeURL {
                        serializeField(
                            typeURLField,
                            reflectionTable: reflectionTable,
                            into: &encoder,
                            options: options
                        )
                    }
                    if hasValue {
                        let bytes = assumedPresentValue(for: valueField) as Data
                        emitName(
                            reflectionTable.textName(forFieldNumber: valueField.fieldNumber),
                            fallbackFieldNumber: valueField.fieldNumber,
                            into: &encoder
                        )
                        encoder.startRegularField()
                        encoder.putBytesValue(value: bytes)
                        encoder.endRegularField()
                    }
                }
            }
        }
    }

    private func canUseVerboseTextForm(typeURL: String) -> Bool {
        let utf8 = typeURL.utf8
        guard let lastSlash = utf8.lastIndex(of: UInt8(ascii: "/")),
            lastSlash > utf8.startIndex,
            lastSlash < utf8.index(before: utf8.endIndex),
            utf8[utf8.startIndex] != UInt8(ascii: "/")
        else {
            return false
        }
        var bytes = utf8[..<lastSlash].makeIterator()
        while let c = bytes.next() {
            if c == UInt8(ascii: "%") {
                guard let hex1 = bytes.next(),
                    let hex2 = bytes.next(),
                    Tokenizer.isHexDigit(hex1),
                    Tokenizer.isHexDigit(hex2)
                else {
                    return false
                }
            } else if !Tokenizer.isURLCharacter(c) {
                return false
            }
        }
        return true
    }

    /// Serializes a single field in the storage into the given text format encoder.
    private func serializeField(
        _ field: MessageSchema.Field,
        reflectionTable: borrowing ReflectionTable,
        into encoder: inout TextFormatEncoder,
        options: TextFormatEncodingOptions
    ) {
        let fieldNumber = field.fieldNumber
        let fieldType = field.rawFieldType
        let fieldName = reflectionTable.textName(forFieldNumber: fieldNumber)

        switch field.fieldMode.cardinality {
        case .map:
            let keyName = ReflectionTable.mapEntry.textName(forFieldNumber: KnownField.mapEntryKey.number)
            let valueName = ReflectionTable.mapEntry.textName(forFieldNumber: KnownField.mapEntryValue.number)
            forEachMapEntry(
                in: field,
                useDeterministicOrdering: options.useDeterministicOrdering
            ) { entryView in
                let (keyField, valueField) = entryView.withSchema {
                    (KnownField.mapEntryKey(in: $0), KnownField.mapEntryValue(in: $0))
                }
                emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoder)
                encoder.startMessageField()
                entryView.serializeScalarField(
                    keyField,
                    fieldName: keyName,
                    into: &encoder,
                    options: options
                )
                entryView.serializeScalarField(
                    valueField,
                    fieldName: valueName,
                    into: &encoder,
                    options: options
                )
                encoder.endMessageField()
                return .continue
            }

        case .array:
            let isPacked = field.fieldMode.isPacked

            func emitRepeatedField<Value>(_ emitValue: (Value) -> Void) {
                let values = assumedPresentValue(for: field, as: [Value].self)
                if isPacked {
                    // Use the shorthand representation, "fieldName: [...]".
                    emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoder)
                    encoder.startRegularField()
                    encoder.startArray()
                    var firstItem = true
                    for value in values {
                        if !firstItem {
                            encoder.arraySeparator()
                        }
                        emitValue(value)
                        firstItem = false
                    }
                    encoder.endArray()
                    encoder.endRegularField()
                } else {
                    // Each element is a fully serialized "name: value" pair.
                    for value in values {
                        emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoder)
                        encoder.startRegularField()
                        emitValue(value)
                        encoder.endRegularField()
                    }
                }
            }

            switch fieldType {
            case .bool:
                emitRepeatedField { encoder.putBoolValue(value: $0) }

            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                emitRepeatedField { encoder.putBytesValue(value: $0) }

            case .double:
                emitRepeatedField { encoder.putDoubleValue(value: $0) }

            case .enum:
                emitRepeatedEnumField(field, fieldName: fieldName, into: &encoder)

            case .fixed32, .uint32:
                emitRepeatedField { (value: UInt32) in encoder.putUInt64(value: UInt64(value)) }

            case .fixed64, .uint64:
                emitRepeatedField { (value: UInt64) in encoder.putUInt64(value: value) }

            case .float:
                emitRepeatedField { encoder.putFloatValue(value: $0) }

            case .group, .message:
                precondition(!isPacked, "a packed group/message field should not be reachable")
                let count = elementCount(forAssumedPresentRepeatedMessageField: field)
                withUnsafeMutablePointer(to: &encoder) { encoderPtr in
                    var ctx = TextEncodeContext(encoder: encoderPtr, options: options)
                    withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                        for i in 0..<count {
                            emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoderPtr.pointee)
                            encoderPtr.pointee.startMessageField()
                            visitAssumedPresentRepeatedMessageElement(
                                at: i,
                                in: field,
                                context: UnsafeMutableRawPointer(ctxPtr),
                                visitor: { view, rawCtx in
                                    let c = rawCtx.assumingMemoryBound(to: TextEncodeContext.self)
                                    view.pointee.serializeText(
                                        into: &c.pointee.encoder.pointee,
                                        options: c.pointee.options
                                    )
                                }
                            )
                            encoderPtr.pointee.endMessageField()
                        }
                    }
                }

            case .int32, .sfixed32, .sint32:
                emitRepeatedField { (value: Int32) in encoder.putInt64(value: Int64(value)) }

            case .int64, .sfixed64, .sint64:
                emitRepeatedField { (value: Int64) in encoder.putInt64(value: value) }

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                emitRepeatedField { encoder.putStringValue(value: $0) }

            default: preconditionFailure("Unreachable")
            }

        case .scalar:
            serializeScalarField(field, fieldName: fieldName, into: &encoder, options: options)

        default: preconditionFailure("Unreachable")
        }
    }

    /// Serializes a single scalar field with a pre-resolved name into the text format encoder.
    private func serializeScalarField(
        _ field: MessageSchema.Field,
        fieldName: UTF8Name?,
        into encoder: inout TextFormatEncoder,
        options: TextFormatEncodingOptions
    ) {
        let fieldType = field.rawFieldType

        emitName(fieldName, fallbackFieldNumber: field.fieldNumber, into: &encoder)

        // Handle groups/messages separately since they have different delimiters than regular
        // fields.
        switch fieldType {
        case .group, .message:
            encoder.startMessageField()
            singularSubmessageStorageView(forAssumedPresentField: field)
                .serializeText(into: &encoder, options: options)
            encoder.endMessageField()
            return

        default:
            // Continue below.
            break
        }

        encoder.startRegularField()

        switch fieldType {
        case .bool:
            encoder.putBoolValue(value: assumedPresentValue(for: field))

        case .bytes:
            encoder.putBytesValue(value: assumedPresentValue(for: field))

        case .double:
            encoder.putDoubleValue(value: assumedPresentValue(for: field))

        case .enum:
            let resolvedEnumSchema = enumSchema(for: field)
            encoder.putEnumValue(rawValue: assumedPresentValue(for: field), enumSchema: resolvedEnumSchema)

        case .fixed32, .uint32:
            encoder.putUInt64(value: UInt64(assumedPresentValue(for: field) as UInt32))

        case .fixed64, .uint64:
            encoder.putUInt64(value: assumedPresentValue(for: field))

        case .float:
            encoder.putFloatValue(value: assumedPresentValue(for: field))

        case .int32, .sfixed32, .sint32:
            encoder.putInt64(value: Int64(assumedPresentValue(for: field) as Int32))

        case .int64, .sfixed64, .sint64:
            encoder.putInt64(value: assumedPresentValue(for: field))

        case .string:
            encoder.putStringValue(value: assumedPresentValue(for: field))

        default: preconditionFailure("Unreachable")
        }

        encoder.endRegularField()
    }

    /// Emits the pre-resolved field name to the encoder, falling back to the field number if nil.
    private func emitName(
        _ name: UTF8Name?,
        fallbackFieldNumber fieldNumber: UInt32,
        into encoder: inout TextFormatEncoder
    ) {
        if let name {
            encoder.emitFieldName(name: name)
        } else {
            encoder.emitFieldNumber(number: Int(fieldNumber))
        }
    }

    /// Emits the name and values of a repeated enum field, using compact representation if the field is packed.
    private func emitRepeatedEnumField(
        _ field: MessageSchema.Field,
        fieldName: UTF8Name?,
        into encoder: inout TextFormatEncoder
    ) {
        let fieldNumber = field.fieldNumber
        let resolvedEnumSchema = enumSchema(for: field)
        resolvedEnumSchema.withReflectionTable { enumTable in
            if field.fieldMode.isPacked {
                // Use the shorthand representation, "fieldName: [...]".
                emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoder)
                encoder.startRegularField()
                encoder.startArray()
                var firstItem = true

                forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                    if !firstItem {
                        encoder.arraySeparator()
                    }
                    encoder.putEnumValue(rawValue: rawValue, reflectionTable: enumTable)
                    firstItem = false
                    return .continue
                }

                encoder.endArray()
                encoder.endRegularField()
            } else {
                // Each element is a fully serialized "name: value" pair.
                forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                    emitName(fieldName, fallbackFieldNumber: fieldNumber, into: &encoder)
                    encoder.startRegularField()
                    encoder.putEnumValue(rawValue: rawValue, reflectionTable: enumTable)
                    encoder.endRegularField()
                    return .continue
                }
            }
        }
    }

    /// Emits the unknown fields represented by the given binary blob into the given text format encoder.
    private func emitUnknownFields(bytes: Data, into encoder: inout TextFormatEncoder) {
        bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) -> Void in
            if body.count > 0 {
                var reader = WireFormatReader(buffer: body, recursionBudget: 10)
                emitUnknownFields(reader: &reader, into: &encoder)
            }
        }
    }

    /// Helper for printing out unknown fields by decoding them from the given wire format reader (which wraps the
    /// original unknown fields binary blob).
    ///
    /// The implementation tries to be "helpful" and if a length delimited field appears to be a submessage, it prints
    /// it as such. However, that opens the door to someone sending a message with an unknown field that is a stack
    /// bomb; i.e., it causes this code to recurse, exhausting the stack and thus opening up an attack vector. To keep
    /// this "help" but avoid the attack, a limit is placed on how many times it will recurse before just treating the
    /// length delimited fields as bytes and not trying to decode them.
    private func emitUnknownFields(reader: inout WireFormatReader, into encoder: inout TextFormatEncoder) {
        // This stack serves to avoid recursion for groups within groups within groups, avoiding
        // the stack attack that the message detection hits. No limit is placed on this because
        // there is no stack risk with recursion, and because if a limit was hit, there is no other
        // way to encode the group (the message field can just print as length-delimited; groups
        // don't have an option like that).
        var groupFieldNumberStack: [Int] = []

        while reader.hasAvailableData {
            guard let tag = try? reader.nextTagWithoutGroupCheck() else {
                // Stop processing unknown fields if we encounter malformed data.
                return
            }
            switch tag.wireFormat {
            case .varint:
                encoder.emitFieldNumber(number: tag.fieldNumber)
                encoder.startRegularField()
                let value = try! reader.nextVarint()
                encoder.putUInt64(value: value)
                encoder.endRegularField()

            case .fixed64:
                encoder.emitFieldNumber(number: tag.fieldNumber)
                encoder.startRegularField()
                let value = try! reader.nextLittleEndianUInt64()
                encoder.putUInt64Hex(value: value, digits: 16)
                encoder.endRegularField()

            case .lengthDelimited:
                encoder.emitFieldNumber(number: tag.fieldNumber)
                let slice = try! reader.nextLengthDelimitedSlice()
                var encodeAsBytes = true
                if slice.count > 0 && reader.recursionBudget > 0 {
                    do {
                        // Walk all the fields to test if it looks like a message.
                        var testReader = WireFormatReader(buffer: slice, recursionBudget: reader.recursionBudget)
                        while testReader.hasAvailableData {
                            let innerTag = try testReader.nextTag()
                            _ = try testReader.sliceBySkippingField(tag: innerTag)
                        }

                        // If there was no error, output the fields as a message body.
                        encodeAsBytes = false
                        var subReader = WireFormatReader(buffer: slice, recursionBudget: reader.recursionBudget - 1)
                        encoder.startMessageField()
                        emitUnknownFields(reader: &subReader, into: &encoder)
                        encoder.endMessageField()
                    } catch {
                        // Fall back to encoding the fields as a binary blob.
                        encodeAsBytes = true
                    }
                }
                if encodeAsBytes {
                    encoder.startRegularField()
                    let bytes = Data(bytes: slice.baseAddress!, count: slice.count)
                    encoder.putBytesValue(value: bytes)
                    encoder.endRegularField()
                }

            case .startGroup:
                encoder.emitFieldNumber(number: tag.fieldNumber)
                encoder.startMessageField()
                groupFieldNumberStack.append(tag.fieldNumber)

            case .endGroup:
                let groupFieldNumber = groupFieldNumberStack.popLast()
                // Unknown data is scanned and verified by the binary parser, so this can never
                // fail.
                assert(tag.fieldNumber == groupFieldNumber)
                encoder.endMessageField()

            case .fixed32:
                encoder.emitFieldNumber(number: tag.fieldNumber)
                encoder.startRegularField()
                let value = try! reader.nextLittleEndianUInt32()
                encoder.putUInt64Hex(value: UInt64(value), digits: 8)
                encoder.endRegularField()
            }
        }

        // Unknown data is scanned and verified by the binary parser, so this can never fail.
        assert(groupFieldNumberStack.isEmpty)
    }
}
