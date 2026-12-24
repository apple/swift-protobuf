// Sources/SwiftProtobuf/MessageStorageView+JSONEncoding.swift - JSON format encoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// JSON format encoding support for `MessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorageView {
    private struct JSONEncodeContext {
        var encoder: UnsafeMutablePointer<JSONEncoder>
        var options: JSONEncodingOptions
        var error: (any Error)? = nil
    }
    /// A recursion helper that serializes the fields in the storage into the given JSON encoder.
    ///
    /// - Parameters:
    ///   - encoder: The JSON encoder into which the message should be serialized.
    ///   - options: The options to use when encoding the message.
    ///   - shouldInlineFields: If true, the fields of the receiver will be inlined into an already existing JSON object
    ///     instead of starting a new object. This is used when serializing messaged tested inside a
    ///     `google.protobuf.Any`.
    func serializeJSON(
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions,
        shouldInlineFields: Bool = false
    ) throws {
        let wkt = withSchema { CustomJSONWKTClassification(messageSchema: $0) }
        switch wkt {
        case .any:
            try emitAsAny(into: &encoder, options: options)

        case .boolValue:
            encoder.putNonQuotedBoolValue(
                value: value(of: withSchema { KnownField.boolValueValue(in: $0) })
            )

        case .bytesValue:
            encoder.putBytesValue(
                value: value(of: withSchema { KnownField.bytesValueValue(in: $0) })
            )

        case .doubleValue:
            encoder.putDoubleValue(
                value: value(of: withSchema { KnownField.doubleValueValue(in: $0) })
            )

        case .duration:
            try emitAsDuration(into: &encoder)

        case .fieldMask:
            try emitAsFieldMask(into: &encoder)

        case .floatValue:
            encoder.putFloatValue(
                value: value(of: withSchema { KnownField.floatValueValue(in: $0) })
            )

        case .int32Value:
            encoder.putNonQuotedInt32(
                value: value(of: withSchema { KnownField.int32ValueValue(in: $0) })
            )

        case .int64Value:
            let valueField = withSchema { KnownField.int64ValueValue(in: $0) }
            if options.alwaysPrintInt64sAsNumbers {
                encoder.putNonQuotedInt64(value: value(of: valueField))
            } else {
                encoder.putQuotedInt64(value: value(of: valueField))
            }

        case .listValue:
            try emitAsListValue(into: &encoder, options: options)

        case .nullValue:
            // `NullValue` is an enum, so we should never see it here.
            preconditionFailure("Unreachable")

        case .stringValue:
            encoder.putStringValue(
                value: value(of: withSchema { KnownField.stringValueValue(in: $0) })
            )

        case .struct:
            try emitAsStruct(into: &encoder, options: options)

        case .timestamp:
            try emitAsTimestamp(into: &encoder)

        case .uint32Value:
            encoder.putNonQuotedUInt32(
                value: value(of: withSchema { KnownField.uint32ValueValue(in: $0) })
            )

        case .uint64Value:
            let valueField = withSchema { KnownField.uint64ValueValue(in: $0) }
            if options.alwaysPrintInt64sAsNumbers {
                encoder.putNonQuotedUInt64(value: value(of: valueField))
            } else {
                encoder.putQuotedUInt64(value: value(of: valueField))
            }

        case .value:
            try emitAsValue(into: &encoder, options: options)

        case .notWellKnown:
            // This is the common case. When inlining fields inside an enclosing `Any`,
            // no extra `{ ... }` object is emitted, so decrement `recursionBudget`
            // directly to account for the packed message itself.
            if shouldInlineFields {
                encoder.recursionBudget -= 1
            } else {
                encoder.startObject()
            }
            defer {
                if shouldInlineFields {
                    encoder.recursionBudget += 1
                } else {
                    encoder.endObject()
                }
            }
            var fieldIterator = withSchema { $0.makeFieldIterator() }
            var firstPresentField: MessageSchema.Field? = nil
            while let candidate = fieldIterator.next() {
                if isPresent(candidate) {
                    firstPresentField = candidate
                    break
                }
            }
            if let firstPresentField {
                try withSchema { schema in
                    try schema.withReflectionTable { reflectionTable in
                        try serializeField(
                            firstPresentField,
                            reflectionTable: reflectionTable,
                            into: &encoder,
                            options: options
                        )
                        while let field = fieldIterator.next() {
                            guard isPresent(field) else { continue }
                            try serializeField(
                                field,
                                reflectionTable: reflectionTable,
                                into: &encoder,
                                options: options
                            )
                        }
                    }
                }
            }
            if let unmanagedRare {
                try unmanagedRare._withUnsafeGuaranteedRef { rare in
                    try rare.serializeJSON(into: &encoder, options: options)
                }
            }
        }
    }

    /// Serializes a single field in the storage into the given JSON encoder.
    private func serializeField(
        _ field: MessageSchema.Field,
        reflectionTable: borrowing ReflectionTable,
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        let fieldNumber = field.fieldNumber
        let fieldType = field.rawFieldType

        try emitKey(forFieldNumber: fieldNumber, reflectionTable: reflectionTable, into: &encoder, options: options)

        switch field.fieldMode.cardinality {
        case .map:
            encoder.startObject()

            var firstItem = true
            try forEachMapEntry(
                in: field,
                useDeterministicOrdering: options.useDeterministicOrdering
            ) { mapEntryView in
                if !firstItem {
                    encoder.comma()
                }
                let (keyField, valueField) = mapEntryView.withSchema {
                    (KnownField.mapEntryKey(in: $0), KnownField.mapEntryValue(in: $0))
                }
                try mapEntryView.emitAsMapKey(keyField, to: &encoder)
                encoder.append(text: ":")
                try mapEntryView.emitSingularValue(
                    of: valueField,
                    to: &encoder,
                    options: options
                )
                firstItem = false
                return .continue
            }

            encoder.endObject()

        case .array:
            encoder.startArray()

            func emitRepeatedField<Value>(_ emitValue: (Value) -> Void) {
                let values = assumedPresentValue(for: field, as: [Value].self)
                var firstItem = true
                for value in values {
                    if !firstItem {
                        encoder.comma()
                    }
                    emitValue(value)
                    firstItem = false
                }
            }

            switch fieldType {
            case .bool:
                emitRepeatedField { encoder.putNonQuotedBoolValue(value: $0) }

            case .bytes:
                emitRepeatedField { (value: Data) in encoder.putBytesValue(value: value) }

            case .double:
                emitRepeatedField { encoder.putDoubleValue(value: $0) }

            case .enum:
                let resolvedEnumSchema = enumSchema(for: field)
                var firstItem = true
                if options.alwaysPrintEnumsAsInts {
                    forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                        if !firstItem {
                            encoder.comma()
                        }
                        encoder.putEnumValue(
                            rawValue: rawValue,
                            enumSchema: resolvedEnumSchema,
                            alwaysPrintEnumsAsInts: true
                        )
                        firstItem = false
                        return .continue
                    }
                } else {
                    resolvedEnumSchema.withReflectionTable { enumTable in
                        forEachRawValue(inAssumedPresentRepeatedEnumField: field) { rawValue in
                            if !firstItem {
                                encoder.comma()
                            }
                            encoder.putEnumValue(
                                rawValue: rawValue,
                                enumSchema: resolvedEnumSchema,
                                reflectionTable: enumTable
                            )
                            firstItem = false
                            return .continue
                        }
                    }
                }

            case .fixed32, .uint32:
                emitRepeatedField { (value: UInt32) in encoder.putNonQuotedUInt32(value: value) }

            case .fixed64, .uint64:
                emitRepeatedField { (value: UInt64) in
                    options.alwaysPrintInt64sAsNumbers
                        ? encoder.putNonQuotedUInt64(value: value)
                        : encoder.putQuotedUInt64(value: value)
                }

            case .float:
                emitRepeatedField { encoder.putFloatValue(value: $0) }

            case .group, .message:
                let count = elementCount(forAssumedPresentRepeatedMessageField: field)
                try withUnsafeMutablePointer(to: &encoder) { encoderPtr in
                    var ctx = JSONEncodeContext(encoder: encoderPtr, options: options)
                    try withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                        for i in 0..<count {
                            if i > 0 {
                                encoderPtr.pointee.comma()
                            }
                            visitAssumedPresentRepeatedMessageElement(
                                at: i,
                                in: field,
                                context: UnsafeMutableRawPointer(ctxPtr),
                                visitor: { view, rawCtx in
                                    let c = rawCtx.assumingMemoryBound(to: JSONEncodeContext.self)
                                    do {
                                        try view.pointee.serializeJSON(
                                            into: &c.pointee.encoder.pointee,
                                            options: c.pointee.options
                                        )
                                    } catch {
                                        c.pointee.error = error
                                    }
                                }
                            )
                            if let error = ctxPtr.pointee.error { throw error }
                        }
                    }
                }

            case .int32, .sfixed32, .sint32:
                emitRepeatedField { (value: Int32) in encoder.putNonQuotedInt32(value: value) }

            case .int64, .sfixed64, .sint64:
                emitRepeatedField { (value: Int64) in
                    options.alwaysPrintInt64sAsNumbers
                        ? encoder.putNonQuotedInt64(value: value)
                        : encoder.putQuotedInt64(value: value)
                }

            case .string:
                emitRepeatedField { encoder.putStringValue(value: $0) }

            default: preconditionFailure("Unreachable")
            }

            encoder.endArray()

        case .scalar:
            try emitSingularValue(of: field, to: &encoder, options: options)

        default: preconditionFailure("Unreachable")
        }
    }

    /// Emits the JSON key (and subsequent colon) for the field with the given number, throwing an error if the field's
    /// name isn't found.
    private func emitKey(
        forFieldNumber fieldNumber: UInt32,
        reflectionTable: borrowing ReflectionTable,
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        let name: UTF8Name?
        if options.preserveProtoFieldNames {
            name = reflectionTable.protoName(forFieldNumber: fieldNumber)
        } else {
            name = reflectionTable.jsonName(forFieldNumber: fieldNumber)
        }
        if let name {
            encoder.startField(name: name)
        } else {
            throw JSONEncodingError.missingFieldNames
        }
    }

    /// Emits the JSON value for the field with the given number.
    private func emitSingularValue(
        of field: MessageSchema.Field,
        to encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        let fieldType = field.rawFieldType

        switch fieldType {
        case .bool:
            encoder.putNonQuotedBoolValue(value: assumedPresentValue(for: field))

        case .bytes:
            encoder.putBytesValue(value: assumedPresentValue(for: field) as Data)

        case .double:
            encoder.putDoubleValue(value: assumedPresentValue(for: field))

        case .enum:
            let resolvedEnumSchema = enumSchema(for: field)
            encoder.putEnumValue(
                rawValue: assumedPresentValue(for: field, as: Int32.self),
                enumSchema: resolvedEnumSchema,
                alwaysPrintEnumsAsInts: options.alwaysPrintEnumsAsInts
            )

        case .fixed32, .uint32:
            encoder.putNonQuotedUInt32(value: assumedPresentValue(for: field))

        case .fixed64, .uint64:
            let value: UInt64 = assumedPresentValue(for: field)
            options.alwaysPrintInt64sAsNumbers
                ? encoder.putNonQuotedUInt64(value: value)
                : encoder.putQuotedUInt64(value: value)

        case .float:
            encoder.putFloatValue(value: assumedPresentValue(for: field))

        case .group, .message:
            try singularSubmessageStorageView(forAssumedPresentField: field)
                .serializeJSON(into: &encoder, options: options)

        case .int32, .sfixed32, .sint32:
            encoder.putNonQuotedInt32(value: assumedPresentValue(for: field))

        case .int64, .sfixed64, .sint64:
            let value: Int64 = assumedPresentValue(for: field)
            options.alwaysPrintInt64sAsNumbers
                ? encoder.putNonQuotedInt64(value: value)
                : encoder.putQuotedInt64(value: value)

        case .string:
            encoder.putStringValue(value: assumedPresentValue(for: field))

        default: preconditionFailure("Unreachable")
        }
    }

    /// Emits the JSON value for the field with the given number, treating it as needed for a valid map key (i.e.,
    /// always double-quoted).
    private func emitAsMapKey(_ field: MessageSchema.Field, to encoder: inout JSONEncoder) throws {
        switch field.rawFieldType {
        case .bool:
            encoder.putQuotedBoolValue(value: assumedPresentValue(for: field))

        case .fixed32, .uint32:
            encoder.putQuotedUInt32(value: assumedPresentValue(for: field))

        case .fixed64, .uint64:
            encoder.putQuotedUInt64(value: assumedPresentValue(for: field))

        case .int32, .sfixed32, .sint32:
            encoder.putQuotedInt32(value: assumedPresentValue(for: field))

        case .int64, .sfixed64, .sint64:
            encoder.putQuotedInt64(value: assumedPresentValue(for: field))

        case .string:
            encoder.putStringValue(value: assumedPresentValue(for: field))

        default: preconditionFailure("Unreachable")
        }
    }

    /// Emits the JSON representation of the receiver as a well-known-type `Any` to the encoder.
    ///
    /// For `Any`s that wrap a well-known type, this will represent it using that value's custom JSON representation as
    /// the value of the `value` field (for example, a `Duration` is stored like `"value": "0s"`). For all other
    /// messages, the fields of that message are _inlined_ into the same JSON object that holds the `Any`'s type URL.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Any`.
    private func emitAsAny(
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        encoder.startObject()
        defer { encoder.endObject() }

        let (typeURLField, valueField) = withSchema {
            (KnownField.anyTypeURL(in: $0), KnownField.anyValue(in: $0))
        }

        let isValuePresent = isPresent(valueField)

        // Follow the C++ protostream_objectsource.cc's
        // `ProtoStreamObjectSource::RenderAny()` special casing of an empty value.
        if !isPresent(typeURLField) && !isValuePresent {
            return
        }

        let typeURL = value(of: typeURLField) as String
        guard !typeURL.isEmpty else {
            throw SwiftProtobufError.JSONEncoding.emptyAnyTypeURL()
        }
        guard isTypeURLValid(typeURL) else {
            throw SwiftProtobufError.JSONEncoding.invalidAnyTypeURL(type_url: typeURL)
        }
        encoder.startField(name: "@type")
        encoder.putStringValue(value: typeURL)

        guard let messageSchema = Google_Protobuf_Any.messageSchema(forTypeURL: typeURL) else {
            // If the value field is not present, then there's nothing to transcode, so an
            // unregistered type URL is fine.
            guard isValuePresent else { return }
            // If the message type is not registered, the binary `value` payload cannot be
            // transcoded to JSON. Match `main`'s `JSONEncodingError.anyTranscodeFailure` behavior
            // for now; we may want to consider a dedicated error (similar to
            // `SwiftProtobufError.JSONDecoding.unknownAnyTypeURL`) in the future.
            throw JSONEncodingError.anyTranscodeFailure
        }
        let classification = CustomJSONWKTClassification(messageSchema: messageSchema)

        guard isValuePresent else {
            // An empty `value` is a default-valued message. Regular messages have no fields to
            // inline, and an empty `google.protobuf.Value` has no JSON representation, so both
            // omit `"value"`. Every other well-known type with a custom JSON representation
            // still emits its default (e.g. `0`, `"0s"`, `{}`), matching C++ and upb.
            if classification == .notWellKnown || classification == .value {
                return
            }
            guard encoder.recursionBudget > 0 else {
                throw JSONEncodingError.anyTranscodeFailure
            }
            encoder.startField(name: "value")
            if messageSchema.isHeapBacked {
                try messageSchema.defaultStorage.withStorageView { defaultView in
                    try defaultView.serializeJSON(
                        into: &encoder,
                        options: options,
                        shouldInlineFields: false
                    )
                }
            } else {
                try messageSchema.withTemporaryMutableStorageView { defaultView in
                    try defaultView.readOnly.serializeJSON(
                        into: &encoder,
                        options: options,
                        shouldInlineFields: false
                    )
                }
            }
            return
        }

        let isWKT = classification != .notWellKnown
        if isWKT {
            encoder.startField(name: "value")
        }
        guard encoder.recursionBudget > 0 else {
            throw JSONEncodingError.anyTranscodeFailure
        }
        let bytes = assumedPresentValue(for: valueField) as Data
        try bytes.withUnsafeBytes { buffer in
            try messageSchema.withTemporaryMutableStorageView { mutableView in
                var decodingOptions = BinaryDecodingOptions()
                decodingOptions.allowPartial = true
                decodingOptions.messageDepthLimit = encoder.recursionBudget
                do {
                    try mutableView.merge(
                        byReadingFrom: buffer,
                        extensions: options.extensions,
                        options: decodingOptions,
                        target: .newInstance
                    )
                } catch is BinaryDecodingError {
                    throw JSONEncodingError.anyTranscodeFailure
                }
                try mutableView.readOnly.serializeJSON(into: &encoder, options: options, shouldInlineFields: !isWKT)
            }
        }
    }

    /// Emits a double-quoted string to the encoder that is the JSON representation of the receiver as a well-known-type
    /// `Duration`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Duration`.
    private func emitAsDuration(into encoder: inout JSONEncoder) throws {
        let (secondsField, nanosField) = withSchema {
            (KnownField.durationSeconds(in: $0), KnownField.durationNanos(in: $0))
        }
        let seconds = value(of: secondsField) as Int64
        let nanos = value(of: nanosField) as Int32
        guard let formatted = formatDuration(seconds: seconds, nanos: nanos) else {
            throw JSONEncodingError.durationRange
        }
        encoder.putStringValue(value: formatted)
    }

    /// Emits a double-quoted string to the encoder that is the JSON representation of the receiver as a well-known-type
    /// `FieldMask`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.FieldMask`.
    private func emitAsFieldMask(into encoder: inout JSONEncoder) throws {
        let pathsField = withSchema { KnownField.fieldMaskPaths(in: $0) }
        let paths = value(of: pathsField, default: []) as [String]
        var jsonPaths = [String]()
        jsonPaths.reserveCapacity(paths.count)
        for path in paths {
            if let jsonPath = jsonName(forProtoFieldMaskPath: path) {
                jsonPaths.append(jsonPath)
            } else {
                throw JSONEncodingError.fieldMaskConversion
            }
        }
        encoder.putStringValue(value: jsonPaths.joined(separator: ","))
    }

    /// Emits a JSON array to the encoder that is the JSON representation of the receiver as a well-known-type
    /// `ListValue`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.ListValue`.
    private func emitAsListValue(
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        encoder.startArray()
        encoder.recursionBudget -= 1
        defer { encoder.recursionBudget += 1 }

        let valuesField = withSchema { KnownField.listValueValues(in: $0) }
        if isPresent(valuesField) {
            let count = elementCount(forAssumedPresentRepeatedMessageField: valuesField)
            try withUnsafeMutablePointer(to: &encoder) { encoderPtr in
                var ctx = JSONEncodeContext(encoder: encoderPtr, options: options)
                try withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                    for i in 0..<count {
                        if i > 0 {
                            encoderPtr.pointee.comma()
                        }
                        visitAssumedPresentRepeatedMessageElement(
                            at: i,
                            in: valuesField,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: { view, rawCtx in
                                let c = rawCtx.assumingMemoryBound(to: JSONEncodeContext.self)
                                do {
                                    try view.pointee.serializeJSON(
                                        into: &c.pointee.encoder.pointee,
                                        options: c.pointee.options
                                    )
                                } catch {
                                    c.pointee.error = error
                                }
                            }
                        )
                        if let error = ctxPtr.pointee.error { throw error }
                    }
                }
            }
        }

        encoder.endArray()
    }

    /// Emits a JSON object to the encoder that is the JSON representation of the receiver as a well-known-type
    /// `Struct`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Struct`.
    private func emitAsStruct(
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        encoder.startObject()

        let fieldsField = withSchema { KnownField.structFields(in: $0) }
        if isPresent(fieldsField) {
            var firstItem = true
            try forEachMapEntry(
                in: fieldsField,
                useDeterministicOrdering: options.useDeterministicOrdering
            ) { mapEntryView in
                if !firstItem {
                    encoder.comma()
                }
                let (keyField, valueField) = mapEntryView.withSchema {
                    (KnownField.mapEntryKey(in: $0), KnownField.mapEntryValue(in: $0))
                }
                try mapEntryView.emitAsMapKey(keyField, to: &encoder)
                encoder.append(text: ":")
                try mapEntryView.emitSingularValue(
                    of: valueField,
                    to: &encoder,
                    options: options
                )
                firstItem = false
                return .continue
            }
        }

        encoder.endObject()
    }

    /// Emits a double-quoted string to the encoder that is the JSON representation of the receiver as a well-known-type
    /// `Timestamp`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Timestamp`.
    private func emitAsTimestamp(into encoder: inout JSONEncoder) throws {
        let (secondsField, nanosField) = withSchema {
            (KnownField.timestampSeconds(in: $0), KnownField.timestampNanos(in: $0))
        }
        let seconds = value(of: secondsField) as Int64
        let nanos = value(of: nanosField) as Int32
        guard let formatted = formatTimestamp(seconds: seconds, nanos: nanos) else {
            throw JSONEncodingError.timestampRange
        }
        encoder.putStringValue(value: formatted)
    }

    /// Emits a JSON value to the encoder that is the JSON representation of the receiver as a well-known-type `Value`.
    ///
    /// - Precondition: The receiver must be the storage for `google.protobuf.Value`.
    private func emitAsValue(
        into encoder: inout JSONEncoder,
        options: JSONEncodingOptions
    ) throws {
        // It doesn't matter which field number we pass in here, as long as it's valid and a member
        // of the one-of we're interested in.
        let populatedFieldNumber = populatedOneofMember(
            of: withSchema { KnownField.valueNullValue(in: $0) }
        )
        guard populatedFieldNumber != 0,
            let field = withSchema({ $0[fieldNumber: populatedFieldNumber] })
        else {
            throw JSONEncodingError.missingValue
        }
        switch populatedFieldNumber {
        case KnownField.valueNullValue.number:
            encoder.putNullValue()

        case KnownField.valueNumberValue.number:
            let numberValue = value(of: field) as Double
            guard numberValue.isFinite else {
                throw JSONEncodingError.valueNumberNotFinite
            }
            encoder.putDoubleValue(value: numberValue)

        case KnownField.valueStringValue.number:
            encoder.putStringValue(value: value(of: field))

        case KnownField.valueBoolValue.number:
            encoder.putNonQuotedBoolValue(value: value(of: field))

        case KnownField.valueStructValue.number, KnownField.valueListValue.number:
            try singularSubmessageStorageView(forAssumedPresentField: field)
                .serializeJSON(into: &encoder, options: options)

        default:
            throw JSONEncodingError.missingValue
        }
    }
}

/// Returns the JSON form of the field mask path with the given proto name, or nil if it was not possible to convert it
/// to a JSON form.
private func jsonName(forProtoFieldMaskPath name: String) -> String? {
    guard !name.isEmpty, isPrintableASCII(name) else { return nil }
    var jsonPath = String()
    var chars = name.makeIterator()
    while let c = chars.next() {
        switch c {
        case "_":
            if let toupper = chars.next() {
                switch toupper {
                case "a"..."z":
                    jsonPath.append(String(toupper).uppercased())
                default:
                    return nil
                }
            } else {
                return nil
            }
        case "A"..."Z":
            return nil
        case "a"..."z", "0"..."9", ".":
            jsonPath.append(c)
        default:
            return nil
        }
    }
    return jsonPath
}
