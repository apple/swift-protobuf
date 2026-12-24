// Sources/SwiftProtobuf/RareStorage+JSONDecoding.swift - JSON format decoding for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// JSON format decoding support for `RareStorage`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension RareStorage {
    /// Decodes the next value from the reader, which has already been determined to be for the extension field with the
    /// given schema.
    ///
    /// - Parameters:
    ///   - schema: The ``ExtensionSchema`` of the extension field being decoded.
    ///   - reader: The ``JSONReader`` from which the value should be read.
    func decodeNextExtension(_ schema: ExtensionSchema, from reader: inout JSONReader) throws {
        let field = schema.field
        let fieldType = field.rawFieldType

        switch field.fieldMode.cardinality {
        case .map:
            preconditionFailure("Unreachable")

        case .array:
            try reader.consumeArray { reader in
                switch fieldType {
                case .bool:
                    appendValue(try reader.consumeBool(), to: schema)

                case .bytes:
                    appendValue(try reader.consumeBytes(), to: schema)

                case .double:
                    appendValue(try reader.consumeDouble(), to: schema)

                case .enum:
                    guard let value = try reader.consumeEnumValue(schema: schema.enumSchema) else {
                        break
                    }
                    appendEnumValue(withRawValue: value, toRepeatedEnumField: schema)

                case .fixed32, .uint32:
                    let n = try reader.consumeUnsignedInteger(upperBound: UInt64(UInt32.max))
                    appendValue(UInt32(truncatingIfNeeded: n), to: schema)

                case .fixed64, .uint64:
                    appendValue(try reader.consumeUnsignedInteger(upperBound: UInt64.max), to: schema)

                case .float:
                    appendValue(try reader.consumeFloat(), to: schema)

                case .group, .message:
                    try scanRepeatedMessageField(schema, from: &reader)

                case .int32, .sfixed32, .sint32:
                    let n = try reader.consumeSignedInteger(upperBound: Int64(Int32.max))
                    appendValue(Int32(truncatingIfNeeded: n), to: schema)

                case .int64, .sfixed64, .sint64:
                    appendValue(try reader.consumeSignedInteger(upperBound: Int64.max), to: schema)

                case .string:
                    appendValue(try reader.consumeString(), to: schema)

                default:
                    preconditionFailure("Unreachable")
                }
            }
            break

        case .scalar:
            try scanSingularValue(of: schema, from: &reader)

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Scans an extension value from the JSON reader.
    ///
    /// - Parameters:
    ///   - schema: The ``ExtensionSchema`` of the extension being scanned.
    ///   - reader: The ``JSONReader`` from which to scan the value.
    private func scanSingularValue(of schema: ExtensionSchema, from reader: inout JSONReader) throws {
        let field = schema.field
        if try reader.consumeNullIfPresent() {
            try scanNull(of: schema, from: &reader)
            return
        }

        switch field.rawFieldType {
        case .bool:
            updateValue(of: schema, to: try reader.consumeBool())

        case .bytes:
            updateValue(of: schema, to: try reader.consumeBytes())

        case .double:
            updateValue(of: schema, to: try reader.consumeDouble())

        case .enum:
            guard let value = try reader.consumeEnumValue(schema: schema.enumSchema) else {
                break
            }
            updateValue(of: schema, to: value)

        case .fixed32, .uint32:
            let n = try reader.consumeUnsignedInteger(upperBound: UInt64(UInt32.max))
            updateValue(of: schema, to: UInt32(truncatingIfNeeded: n))

        case .fixed64, .uint64:
            updateValue(of: schema, to: try reader.consumeUnsignedInteger(upperBound: UInt64.max))

        case .float:
            updateValue(of: schema, to: try reader.consumeFloat())

        case .group, .message:
            try scanSingularMessageField(schema, from: &reader)

        case .int32, .sfixed32, .sint32:
            let n = try reader.consumeSignedInteger(upperBound: Int64(Int32.max))
            updateValue(of: schema, to: Int32(truncatingIfNeeded: n))

        case .int64, .sfixed64, .sint64:
            updateValue(of: schema, to: try reader.consumeSignedInteger(upperBound: Int64.max))

        case .string:
            updateValue(of: schema, to: try reader.consumeString())

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Handles a JSON `null` for a singular extension field.
    ///
    /// For most fields, `null` clears the extension. The exceptions are `google.protobuf.NullValue` and
    /// `google.protobuf.Value`, where `null` is a real value and must be stored, just as for regular fields.
    ///
    /// - Parameters:
    ///   - schema: The ``ExtensionSchema`` of the extension being scanned.
    ///   - reader: The ``JSONReader`` from which the `null` was scanned.
    private func scanNull(of schema: ExtensionSchema, from reader: inout JSONReader) throws {
        let classification: CustomJSONWKTClassification
        switch schema.field.rawFieldType {
        case .enum:
            classification = CustomJSONWKTClassification(enumSchema: schema.enumSchema)
        case .group, .message:
            classification = CustomJSONWKTClassification(messageSchema: schema.messageSchema)
        default:
            classification = .notWellKnown
        }

        switch classification {
        case .nullValue:
            updateValue(of: schema, to: Int32(0))

        case .value:
            // Even for JSON `null`, a `google.protobuf.Value` extension materializes a submessage
            // with `nullValue` set, so count it toward the recursion budget just like
            // `parseAsValue(from:)`.
            try reader.decrementRecursionBudget()
            defer { reader.incrementRecursionBudget() }

            var dummy: UInt8 = 0
            withUnsafeMutablePointer(to: &dummy) { dummyPtr in
                visitMutableSingularMessageField(
                    schema,
                    context: UnsafeMutableRawPointer(dummyPtr),
                    visitor: { submessageView, _ in
                        let nullValueField = KnownField.valueNullValue(in: submessageView.pointee.schema)
                        guard
                            case .oneOfMember(let oneofOffset) = submessageView.pointee.schema.presence(
                                of: nullValueField
                            )
                        else {
                            preconditionFailure("expected nullValue to be a oneof member; this is a generator bug")
                        }
                        submessageView.pointee.updateValue(
                            at: submessageView.pointee.schema.byteOffset(of: nullValueField),
                            to: Int32(0),
                            oneofPresence: (oneofOffset, 1)
                        )
                        return true
                    }
                )
            }

        default:
            clearValue(of: schema)
        }
    }

    private struct JSONDecodeContext {
        var reader: UnsafeMutablePointer<JSONReader>
        var error: (any Error)? = nil
    }

    /// Scans the next message from the JSON reader into the storage of the given field.
    ///
    /// - Parameters:
    ///   - ext: The ``ExtensionSchema`` of the extension field being scanned.
    ///   - reader: The ``JSONReader`` from which to scan the value.
    private func scanSingularMessageField(_ ext: ExtensionSchema, from reader: inout JSONReader) throws {
        try withUnsafeMutablePointer(to: &reader) { readerPtr in
            var ctx = JSONDecodeContext(reader: readerPtr)
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                visitMutableSingularMessageField(
                    ext,
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { submessageView, rawCtx in
                        let c = rawCtx.assumingMemoryBound(to: JSONDecodeContext.self)
                        do {
                            try c.pointee.reader.pointee.withReaderForNextObject(
                                expectedSchema: submessageView.pointee.schema
                            ) { subReader in
                                try submessageView.pointee.merge(byParsingJSONFrom: &subReader)
                            }
                            return true
                        } catch {
                            c.pointee.error = error
                            return false
                        }
                    }
                )
            }
            if let error = ctx.error { throw error }
        }
    }

    /// Scans the next message from the JSON reader and appends it to the repeated message field.
    ///
    /// - Parameters:
    ///   - ext: The ``ExtensionSchema`` of the extension field being scanned.
    ///   - reader: The ``JSONReader`` from which to scan the value.
    private func scanRepeatedMessageField(_ ext: ExtensionSchema, from reader: inout JSONReader) throws {
        // See `MutableMessageStorageView.scanRepeatedMessageField` for why `null` elements are rejected here.
        if reader.at(.identifier),
            !CustomJSONWKTClassification(messageSchema: ext.messageSchema).hasNonEmptyNullRepresentation,
            try reader.consumeNullIfPresent()
        {
            throw reader.parsingError(reason: "null is not allowed here")
        }
        try withUnsafeMutablePointer(to: &reader) { readerPtr in
            var ctx = JSONDecodeContext(reader: readerPtr)
            withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                visitNewlyAppendedRepeatedMessageElement(
                    in: ext,
                    context: UnsafeMutableRawPointer(ctxPtr),
                    visitor: { submessageView, rawCtx in
                        let c = rawCtx.assumingMemoryBound(to: JSONDecodeContext.self)
                        do {
                            try c.pointee.reader.pointee.withReaderForNextObject(
                                expectedSchema: submessageView.pointee.schema
                            ) { subReader in
                                try submessageView.pointee.merge(byParsingJSONFrom: &subReader)
                            }
                            return true
                        } catch {
                            c.pointee.error = error
                            return false
                        }
                    }
                )
            }
            if let error = ctx.error { throw error }
        }
    }
}
