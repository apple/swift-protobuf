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
                for value in pointer.bindMemory(to: [Data].self, capacity: 1).pointee.reversed() {
                    try encoder.serializeBytesField(value, for: fieldNumber)
                }

            case .enum:
                try serializeRepeatedEnumField(for: fieldNumber, into: &encoder, isPacked: isPacked)

            case .group:
                precondition(!isPacked, "a packed group field should not be reachable")
                try serializeRepeatedSubmessagesReversed(
                    fieldNumber: fieldNumber,
                    isGroup: true,
                    into: &encoder,
                    options: options
                )

            case .message:
                precondition(!isPacked, "a packed message field should not be reachable")
                try serializeRepeatedSubmessagesReversed(
                    fieldNumber: fieldNumber,
                    isGroup: false,
                    into: &encoder,
                    options: options
                )

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                for value in pointer.bindMemory(to: [String].self, capacity: 1).pointee.reversed() {
                    try encoder.serializeStringField(value, for: fieldNumber)
                }

            default:
                let rawFieldType = field.rawFieldType
                let wireFormat = field.wireFormat
                _ = try Self.withNumericArrayBytes(of: rawFieldType, at: pointer) { bytes in
                    try Self.serializeNumericElements(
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
                try encoder.serializeBytesField(
                    pointer.bindMemory(to: Data.self, capacity: 1).pointee,
                    for: fieldNumber
                )

            case .group:
                try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                try singularSubmessageStorageView().serializeBytes(into: &encoder, options: options)
                try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)

            case .message:
                let mark = encoder.usedCount
                try singularSubmessageStorageView().serializeBytes(into: &encoder, options: options)
                try encoder.prependFieldVarInt(
                    fieldNumber: fieldNumber,
                    wireFormat: .lengthDelimited,
                    value: UInt64(encoder.usedCount - mark)
                )

            case .string:
                try encoder.serializeStringField(
                    pointer.bindMemory(to: String.self, capacity: 1).pointee,
                    for: fieldNumber
                )

            default:
                // Types that are identical on the wire share a single path: `fixed32`, `sfixed32`,
                // and `float` are written as 32 raw bits, `fixed64`, `sfixed64`, and `double` as 64
                // raw bits, and every varint type (including `enum`) through a single `UInt64`
                // varint.
                switch field.wireFormat {
                case .fixed32:
                    try encoder.serializeFixed32Field(trivialValue(as: UInt32.self), for: fieldNumber)
                case .fixed64:
                    try encoder.serializeFixed64Field(trivialValue(as: UInt64.self), for: fieldNumber)
                default:
                    try encoder.serializeUInt64Field(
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
    ) throws {
        switch wireFormat {
        case .fixed32:
            try serializeFixedWidthElements(
                bytes,
                fieldNumber: fieldNumber,
                elementSize: 4,
                isPacked: isPacked,
                into: &encoder
            )
        case .fixed64:
            try serializeFixedWidthElements(
                bytes,
                fieldNumber: fieldNumber,
                elementSize: 8,
                isPacked: isPacked,
                into: &encoder
            )
        default:
            try serializeVarintElements(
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
    ) throws {
        guard bytes.count > 0 else { return }
        if isPacked {
            #if _endian(little)
            try encoder.prependRawBytes(bytes)
            #else
            var elementOffset = bytes.count
            while elementOffset > 0 {
                elementOffset -= elementSize
                if elementSize == 4 {
                    try encoder.prependFixedUInt32(value: bytes.load(fromByteOffset: elementOffset, as: UInt32.self))
                } else {
                    try encoder.prependFixedUInt64(value: bytes.load(fromByteOffset: elementOffset, as: UInt64.self))
                }
            }
            #endif
            try encoder.prependFieldVarInt(
                fieldNumber: fieldNumber,
                wireFormat: .lengthDelimited,
                value: UInt64(bytes.count)
            )
        } else {
            var elementOffset = bytes.count
            while elementOffset > 0 {
                elementOffset -= elementSize
                if elementSize == 4 {
                    try encoder.serializeFixed32Field(
                        bytes.load(fromByteOffset: elementOffset, as: UInt32.self),
                        for: fieldNumber
                    )
                } else {
                    try encoder.serializeFixed64Field(
                        bytes.load(fromByteOffset: elementOffset, as: UInt64.self),
                        for: fieldNumber
                    )
                }
            }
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
    ) throws {
        guard bytes.count > 0, let baseAddress = bytes.baseAddress else { return }
        let width = varintElementWidth(of: rawFieldType)
        if isPacked {
            let mark = encoder.usedCount
            var elementOffset = bytes.count
            while elementOffset > 0 {
                elementOffset -= width
                try encoder.prependVarInt(
                    value: varintWireValue(of: rawFieldType, at: baseAddress + elementOffset)
                )
            }
            try encoder.prependFieldVarInt(
                fieldNumber: fieldNumber,
                wireFormat: .lengthDelimited,
                value: UInt64(encoder.usedCount - mark)
            )
        } else {
            var elementOffset = bytes.count
            while elementOffset > 0 {
                elementOffset -= width
                try encoder.serializeUInt64Field(
                    varintWireValue(of: rawFieldType, at: baseAddress + elementOffset),
                    for: fieldNumber
                )
            }
        }
    }

    /// Serializes the field tag and values for a repeated (packed or unpacked) `enum` field.
    private func serializeRepeatedEnumField(
        for fieldNumber: Int,
        into encoder: inout BinaryEncoder,
        isPacked: Bool
    ) throws {
        if isPacked {
            let mark = encoder.usedCount
            try forEachEnumRawValueReversed { value in
                try encoder.prependVarInt(value: Int64(value))
            }
            let length = encoder.usedCount - mark
            if length > 0 {
                try encoder.prependFieldVarInt(
                    fieldNumber: fieldNumber,
                    wireFormat: .lengthDelimited,
                    value: UInt64(length)
                )
            }
        } else {
            // Iterate over the raw values in reverse and encode each as its own tag and varint.
            try forEachEnumRawValueReversed { value in
                try encoder.prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: Int64(value))
            }
        }
    }

    /// Serializes each submessage in a repeated message or group field in reverse order.
    private func serializeRepeatedSubmessagesReversed(
        fieldNumber: Int,
        isGroup: Bool,
        into encoder: inout BinaryEncoder,
        options: BinaryEncodingOptions
    ) throws {
        let submessageSchema = messageSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        if submessageSchema.isHeapBacked {
            for index in (0..<count).reversed() {
                var submessageStorage: Unmanaged<MessageStorage>?
                withUnsafeMutablePointer(to: &submessageStorage) {
                    submessageSchema.invokeWitness(
                        .arrayElementGetHeapStorage(pointer: pointer, index: index, result: $0)
                    )
                }
                if let submessageStorage {
                    if isGroup {
                        try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                        try submessageStorage._withUnsafeGuaranteedRef {
                            try $0.makeStorageView().serializeBytes(into: &encoder, options: options)
                        }
                        try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)
                    } else {
                        let mark = encoder.usedCount
                        try submessageStorage._withUnsafeGuaranteedRef {
                            try $0.makeStorageView().serializeBytes(into: &encoder, options: options)
                        }
                        try encoder.prependFieldVarInt(
                            fieldNumber: fieldNumber,
                            wireFormat: .lengthDelimited,
                            value: UInt64(encoder.usedCount - mark)
                        )
                    }
                } else {
                    try serializeRepeatedSubmessageElementViaVisitor(
                        at: index,
                        submessageSchema: submessageSchema,
                        fieldNumber: fieldNumber,
                        isGroup: isGroup,
                        into: &encoder,
                        options: options
                    )
                }
            }
            return
        }
        try serializeRepeatedInlineSubmessagesReversed(
            submessageSchema: submessageSchema,
            count: count,
            fieldNumber: fieldNumber,
            isGroup: isGroup,
            into: &encoder,
            options: options
        )
    }

    @inline(never)
    private func serializeRepeatedSubmessageElementViaVisitor(
        at index: Int,
        submessageSchema: MessageSchema,
        fieldNumber: Int,
        isGroup: Bool,
        into encoder: inout BinaryEncoder,
        options: BinaryEncodingOptions
    ) throws {
        try withUnsafeMutablePointer(to: &encoder) { encoderPtr in
            var ctx = RepeatedBinaryEncodeContext(encoderPtr: encoderPtr, options: options, error: nil)
            try withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                let visitor: MessageWitnessOperation.StorageViewVisitor = { view, rawCtx in
                    let ctx = rawCtx.assumingMemoryBound(to: RepeatedBinaryEncodeContext.self)
                    do {
                        try view.pointee.serializeBytes(
                            into: &ctx.pointee.encoderPtr.pointee,
                            options: ctx.pointee.options
                        )
                    } catch {
                        ctx.pointee.error = error
                    }
                }
                if isGroup {
                    try encoderPtr.pointee.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                    var req = ArrayElementVisitRequest(
                        index: index,
                        context: UnsafeMutableRawPointer(ctxPtr),
                        visitor: visitor
                    )
                    withUnsafePointer(to: &req) { reqPtr in
                        submessageSchema.invokeWitness(
                            .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                        )
                    }
                    if let error = ctxPtr.pointee.error { throw error }
                    try encoderPtr.pointee.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)
                } else {
                    let mark = encoderPtr.pointee.usedCount
                    var req = ArrayElementVisitRequest(
                        index: index,
                        context: UnsafeMutableRawPointer(ctxPtr),
                        visitor: visitor
                    )
                    withUnsafePointer(to: &req) { reqPtr in
                        submessageSchema.invokeWitness(
                            .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                        )
                    }
                    if let error = ctxPtr.pointee.error { throw error }
                    try encoderPtr.pointee.prependFieldVarInt(
                        fieldNumber: fieldNumber,
                        wireFormat: .lengthDelimited,
                        value: UInt64(encoderPtr.pointee.usedCount - mark)
                    )
                }
            }
        }
    }

    private struct RepeatedBinaryEncodeContext {
        var encoderPtr: UnsafeMutablePointer<BinaryEncoder>
        var options: BinaryEncodingOptions
        var error: (any Error)?
    }

    @inline(never)
    private func serializeRepeatedInlineSubmessagesReversed(
        submessageSchema: MessageSchema,
        count: Int,
        fieldNumber: Int,
        isGroup: Bool,
        into encoder: inout BinaryEncoder,
        options: BinaryEncodingOptions
    ) throws {
        try withUnsafeMutablePointer(to: &encoder) { encoderPtr in
            var ctx = RepeatedBinaryEncodeContext(encoderPtr: encoderPtr, options: options, error: nil)
            try withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                let visitor: MessageWitnessOperation.StorageViewVisitor = { view, rawCtx in
                    let ctx = rawCtx.assumingMemoryBound(to: RepeatedBinaryEncodeContext.self)
                    do {
                        try view.pointee.serializeBytes(
                            into: &ctx.pointee.encoderPtr.pointee,
                            options: ctx.pointee.options
                        )
                    } catch {
                        ctx.pointee.error = error
                    }
                }
                for index in (0..<count).reversed() {
                    if isGroup {
                        try encoderPtr.pointee.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                        var req = ArrayElementVisitRequest(
                            index: index,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: visitor
                        )
                        withUnsafePointer(to: &req) { reqPtr in
                            submessageSchema.invokeWitness(
                                .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                            )
                        }
                        if let error = ctxPtr.pointee.error { throw error }
                        try encoderPtr.pointee.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)
                    } else {
                        let mark = encoderPtr.pointee.usedCount
                        var req = ArrayElementVisitRequest(
                            index: index,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: visitor
                        )
                        withUnsafePointer(to: &req) { reqPtr in
                            submessageSchema.invokeWitness(
                                .arrayElementWithStorageView(pointer: pointer, request: reqPtr)
                            )
                        }
                        if let error = ctxPtr.pointee.error { throw error }
                        try encoderPtr.pointee.prependFieldVarInt(
                            fieldNumber: fieldNumber,
                            wireFormat: .lengthDelimited,
                            value: UInt64(encoderPtr.pointee.usedCount - mark)
                        )
                    }
                }
            }
        }
    }

    /// Calls the given closure with each enum raw value held by this value, in reverse order.
    ///
    /// - Precondition: The field must be a repeated enum field.
    private func forEachEnumRawValueReversed(_ body: (Int32) throws -> Void) rethrows {
        let resolvedEnumSchema = enumSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for index in (0..<count).reversed() {
            var rawValue: Int32 = 0
            withUnsafeMutablePointer(to: &rawValue) {
                resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: index, result: $0))
            }
            try body(rawValue)
        }
    }
}
