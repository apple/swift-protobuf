// Sources/SwiftProtobuf/MessageStorageView+BinaryEncoding.swift - Binary encoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `MessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(Bionic)
import Bionic
#elseif canImport(WASILibc)
import WASILibc
#elseif os(Windows)
import CRT
#elseif !hasFeature(Embedded)
#error("Unable to identify your C library")
#endif

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorageView {
    /// Serializes the message represented by this view into binary format and returns the corresponding bytes.
    func serializedBytes<Bytes: SwiftProtobufContiguousBytes>(
        options: BinaryEncodingOptions
    ) throws -> Bytes {
        var result: Bytes?
        try withEncoder(options: options) { encoder in
            #if !hasFeature(Embedded)
            if Bytes.self == Data.self {
                #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || canImport(Bionic) || canImport(WASILibc) || os(Windows)
                if let owned = encoder.ownedMallocBuffer,
                    let adopted = Self.adoptMallocBufferAsData(
                        owned.buffer,
                        startOffset: owned.startOffset
                    )
                {
                    encoder.relinquishOwnedBuffer()
                    result = (adopted as! Bytes)
                    return
                }
                #endif
                let bytes = encoder.bytes
                let data: Data
                if let base = bytes.baseAddress, !bytes.isEmpty {
                    data = Data(bytes: base, count: bytes.count)
                } else {
                    data = Data()
                }
                result = (data as! Bytes)
                return
            } else if Bytes.self == [UInt8].self {
                let bytes = encoder.bytes
                let array: [UInt8]
                if let src = bytes.baseAddress, !bytes.isEmpty {
                    array = [UInt8](unsafeUninitializedCapacity: bytes.count) { dst, initializedCount in
                        UnsafeMutableRawPointer(dst.baseAddress!).copyMemory(from: src, byteCount: bytes.count)
                        initializedCount = bytes.count
                    }
                } else {
                    array = []
                }
                result = (array as! Bytes)
                return
            }
            #endif
            if let owned = encoder.ownedMallocBuffer,
                let adopted = Bytes(
                    takingOwnershipOfMallocBuffer: owned.buffer,
                    startOffset: owned.startOffset
                )
            {
                encoder.relinquishOwnedBuffer()
                result = adopted
            } else {
                let bytes = encoder.bytes
                if bytes.isEmpty || bytes.baseAddress == nil {
                    result = Bytes(repeating: 0, count: 0)
                } else {
                    result = Bytes(bytes)
                }
            }
        }
        return result!
    }

    #if !hasFeature(Embedded) && (canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || canImport(Bionic) || canImport(WASILibc) || os(Windows))
    /// Attempts to adopt a `malloc`-allocated buffer whose valid payload occupies `buffer[startOffset..<buffer.count]`
    /// into a `Data` without copying.
    static func adoptMallocBufferAsData(
        _ buffer: UnsafeMutableRawBufferPointer,
        startOffset: Int
    ) -> Data? {
        guard startOffset >= 0 && startOffset <= buffer.count else {
            return nil
        }
        guard let base = buffer.baseAddress else {
            guard buffer.count == 0 else {
                return nil
            }
            return Data()
        }
        let count = buffer.count - startOffset
        guard count > 0 else {
            free(base)
            return Data()
        }
        guard count >= startOffset else {
            return nil
        }
        let deallocator: Data.Deallocator =
            startOffset == 0
            ? .free
            : .custom { bytes, _ in
                free(bytes - startOffset)
            }
        return Data(bytesNoCopy: base + startOffset, count: count, deallocator: deallocator)
    }
    #endif

    /// Serializes the message represented by this view into a temporary backwards-grown binary buffer and passes the
    /// resulting wire bytes to `body`.
    func withSerializedBytes(
        options: BinaryEncodingOptions,
        prependLength: Bool = false,
        _ body: (UnsafeRawBufferPointer) throws -> Void
    ) throws {
        try withEncoder(options: options, prependLength: prependLength) { encoder in
            try body(encoder.bytes)
        }
    }

    private func withEncoder(
        options: BinaryEncodingOptions,
        prependLength: Bool = false,
        _ body: (inout BinaryEncoder) throws -> Void
    ) throws {
        try withUnsafeTemporaryAllocation(byteCount: 256, alignment: 1) { scratch in
            try serializeWithScratchBuffer(
                scratch,
                options: options,
                prependLength: prependLength,
                body
            )
        }
    }

    private func serializeWithScratchBuffer(
        _ scratch: UnsafeMutableRawBufferPointer,
        options: BinaryEncodingOptions,
        prependLength: Bool,
        _ body: (inout BinaryEncoder) throws -> Void
    ) throws {
        var encoder = BinaryEncoder(forWritingInto: scratch)
        try serializeBytes(into: &encoder, options: options)
        if prependLength {
            try encoder.prependDelimitedLength()
        }
        try body(&encoder)
    }

    /// A recursion helper that serializes the message represented by this view into the given binary encoder.
    func serializeBytes(into encoder: inout BinaryEncoder, options: BinaryEncodingOptions) throws {
        try withSchema { schema in
            if !options.allowPartial {
                let requiredCount = schema.requiredCount
                if requiredCount > 0 && !isMessageInitializedShallow(requiredCount: requiredCount) {
                    throw BinaryEncodingError.missingRequiredFields
                }
            }

            // Write sections in reverse wire order so the final bytes appear as:
            // [normal fields (ascending)] [unknown fields] [extensions (ascending)].
            if let rareRaw = (base + Int(schema.rareOffset)).load(as: UnsafeRawPointer?.self) {
                try Unmanaged<RareStorage>.fromOpaque(rareRaw)._withUnsafeGuaranteedRef { rare in
                    try rare.serializeBytes(into: &encoder, options: options)
                    try encoder.prependUnknown(data: rare.unknownFields.data)
                }
            }

            let forward = schema.makeFieldIterator()
            let hasBitsOffset = schema.hasBitsOffset
            var fieldOffset = forward.end
            while fieldOffset > forward.offset {
                fieldOffset -= fieldSchemaSize
                let field = MessageSchema.Field(start: forward.baseAddress + fieldOffset, count: fieldSchemaSize)
                let rawPresence = field.rawPresence
                let isFieldPresent: Bool
                if rawPresence >= 0x2000 {
                    let oneofOffset = Int(~(UInt16(rawPresence) | 0xc000))
                    isFieldPresent = base.load(fromByteOffset: oneofOffset, as: UInt32.self) == field.fieldNumber
                } else {
                    isFieldPresent =
                        (base.load(fromByteOffset: hasBitsOffset &+ (rawPresence &>> 3), as: UInt8.self)
                            & (1 &<< UInt8(rawPresence & 7))) != 0
                }
                guard isFieldPresent else { continue }
                if field.fieldMode.cardinality == .map {
                    if case .message(let mapSchema)? = schema.submessageOrEnumResolver(
                        SubmessageOrEnumToken(index: field.submessageIndex)
                    ) {
                        try serializeMapField(
                            field,
                            at: base + schema.byteOffset(of: field),
                            mapSchema: mapSchema,
                            into: &encoder,
                            options: options
                        )
                    }
                } else if field.fieldMode.cardinality == .scalar
                    && (field.rawFieldType == .message || field.rawFieldType == .group)
                {
                    let fieldNumber = Int(field.fieldNumber)
                    let subView = singularSubmessageStorageView(
                        forAssumedPresentField: field,
                        at: base + schema.byteOffset(of: field),
                        parentSchema: schema
                    )
                    if field.rawFieldType == .group {
                        try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                        try subView.serializeBytes(into: &encoder, options: options)
                        try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)
                    } else {
                        let mark = encoder.usedCount
                        try subView.serializeBytes(into: &encoder, options: options)
                        try encoder.prependFieldVarInt(
                            fieldNumber: fieldNumber,
                            wireFormat: .lengthDelimited,
                            value: UInt64(encoder.usedCount - mark)
                        )
                    }
                } else {
                    let value = PresentFieldValue(
                        field: field,
                        pointer: base + schema.byteOffset(of: field),
                        subschemaSource: .containingMessage(unmanagedSchema)
                    )
                    try value.serializeBytes(into: &encoder, options: options)
                }
            }
        }
    }

    private func serializeMapField(
        _ field: MessageSchema.Field,
        at pointer: UnsafeRawPointer,
        mapSchema: MessageSchema,
        into encoder: inout BinaryEncoder,
        options: BinaryEncodingOptions
    ) throws {
        let fieldNumber = Int(field.fieldNumber)
        let keyField = KnownField.mapEntryKey(in: mapSchema)
        let valueField = KnownField.mapEntryValue(in: mapSchema)
        let keyOffset = mapSchema.byteOffset(of: keyField)
        let valueOffset = mapSchema.byteOffset(of: valueField)
        let valueIsMessage = valueField.rawFieldType == .message || valueField.rawFieldType == .group
        let valueSubmessageSchema: MessageSchema? = valueIsMessage ? mapSchema.messageSchema(for: valueField) : nil
        let unmanagedMapSchema = Unmanaged.passUnretained(mapSchema)
        // When deterministic ordering is enabled, iterate keys in descending order so backwards
        // emission produces ascending key order on the wire.
        try forEachMapEntry(
            at: pointer,
            mapSchema: mapSchema,
            useDeterministicOrdering: options.useDeterministicOrdering,
            descending: true
        ) { entryView in
            let mark = encoder.usedCount
            // Map entry fields are encoded in descending field-number order (value=2, then key=1).
            if let valueSubmessageSchema {
                let subView = entryView.singularSubmessageStorageView(
                    forAssumedPresentFieldAt: entryView.base + valueOffset,
                    schema: valueSubmessageSchema
                )
                let valueMark = encoder.usedCount
                try subView.serializeBytes(into: &encoder, options: options)
                try encoder.prependFieldVarInt(
                    fieldNumber: 2,
                    wireFormat: .lengthDelimited,
                    value: UInt64(encoder.usedCount - valueMark)
                )
            } else {
                let value = PresentFieldValue(
                    field: valueField,
                    pointer: entryView.base + valueOffset,
                    subschemaSource: .containingMessage(unmanagedMapSchema)
                )
                try value.serializeBytes(into: &encoder, options: options)
            }
            let key = PresentFieldValue(
                field: keyField,
                pointer: entryView.base + keyOffset,
                subschemaSource: .containingMessage(unmanagedMapSchema)
            )
            try key.serializeBytes(into: &encoder, options: options)
            try encoder.prependFieldVarInt(
                fieldNumber: fieldNumber,
                wireFormat: .lengthDelimited,
                value: UInt64(encoder.usedCount - mark)
            )
            return .continue
        }
    }
}

extension MessageSchema {
    /// Calls the given closure with each field schema in the message, in descending field number order.
    func forEachFieldReversed(_ body: (Field) throws -> Void) rethrows {
        let forward = makeFieldIterator()
        let baseAddress = forward.baseAddress
        let start = forward.offset
        var offset = forward.end
        while offset > start {
            offset -= fieldSchemaSize
            try body(Field(start: baseAddress + offset, count: fieldSchemaSize))
        }
    }
}
