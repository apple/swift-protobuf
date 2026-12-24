// Sources/SwiftProtobuf/MessageStorage+BinaryEncoding.swift - Binary encoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `MessageStorage`.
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

extension MessageStorage {
    /// Serializes the message represented by this storage into binary format and returns the corresponding bytes.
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
    ///
    /// Returns `nil` (leaving ownership with the caller) if `startOffset` is out of bounds or if payload utilization is
    /// below 50%. Otherwise takes ownership of `buffer` and ensures `buffer.baseAddress` is eventually released via C
    /// `free` (including freeing immediately when the payload is empty).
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
        // Require at least 50% utilization (`count * 2 >= buffer.count`, written as
        // `count >= startOffset` to avoid arithmetic overflow) so long-lived `Data` values
        // bound unused leading slack at <= 2x and fall back to an exact-sized copy otherwise.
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

    /// Serializes the message represented by this storage into a temporary backwards-grown binary buffer and passes the
    /// resulting wire bytes to `body`.
    ///
    /// When `prependLength` is `true`, the message's byte length is prepended as a varint before the serialized message
    /// bytes (used by `BinaryDelimited`).
    func withSerializedBytes(
        options: BinaryEncodingOptions,
        prependLength: Bool = false,
        _ body: (UnsafeRawBufferPointer) throws -> Void
    ) throws {
        try withEncoder(options: options, prependLength: prependLength) { encoder in
            try body(encoder.bytes)
        }
    }

    /// Allocates the root stack scratch buffer and invokes `serializeWithScratchBuffer`.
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

    /// Runs binary serialization using the given initial scratch buffer and passes the populated encoder to `body`.
    ///
    /// Kept in a separate method outside `withUnsafeTemporaryAllocation` to work around the Swift 6.3/6.4 SILGen
    /// throwing-closure lowering bug documented in `MessageStorage+Witnesses.swift`.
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

    /// A recursion helper that serializes the message represented by this storage into the given binary encoder.
    func serializeBytes(into encoder: inout BinaryEncoder, options: BinaryEncodingOptions) throws {
        defer { _fixLifetime(self) }
        let (headerPtr, elementsPtr) = unsafePointers()
        let unmanagedSchema = headerPtr.pointee.unmanagedSchema

        if !options.allowPartial {
            let requiredCount = withSchema { $0.requiredCount }
            if requiredCount > 0 && !isMessageInitializedShallow(requiredCount: requiredCount) {
                throw BinaryEncodingError.missingRequiredFields
            }
        }

        // Write sections in reverse wire order so the final bytes appear as:
        // [normal fields (ascending)] [unknown fields] [extensions (ascending)].
        if let rare = headerPtr.pointee.rareStorage {
            try rare.serializeBytes(into: &encoder, options: options)
            try encoder.prependUnknown(data: rare.unknownFields.data)
        }

        let base = UnsafeRawPointer(elementsPtr)
        let forward = withSchema { $0.makeFieldIterator() }
        var fieldOffset = forward.end
        while fieldOffset > forward.offset {
            fieldOffset -= fieldSchemaSize
            let field = MessageSchema.Field(start: forward.baseAddress + fieldOffset, count: fieldSchemaSize)
            let isFieldPresent: Bool
            switch unmanagedSchema._withUnsafeGuaranteedRef({ $0.presence(of: field) }) {
            case .oneOfMember(let oneofOffset):
                isFieldPresent = base.load(fromByteOffset: oneofOffset, as: UInt32.self) == field.fieldNumber
            case .hasBit(let hasByteOffset, let mask):
                isFieldPresent = (base.load(fromByteOffset: hasByteOffset, as: UInt8.self) & mask) != 0
            }
            guard isFieldPresent else { continue }
            if field.fieldMode.cardinality == .map {
                try serializeMapField(
                    field,
                    into: &encoder,
                    options: options
                )
            } else if field.fieldMode.cardinality == .scalar
                && (field.rawFieldType == .message || field.rawFieldType == .group)
            {
                let submessageStorage = messageStorage(forAssumedPresentSingularMessageField: field)
                let fieldNumber = Int(field.fieldNumber)
                if field.rawFieldType == .group {
                    try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .endGroup)
                    try submessageStorage.serializeBytes(into: &encoder, options: options)
                    try encoder.prependTag(fieldNumber: fieldNumber, wireFormat: .startGroup)
                } else {
                    let mark = encoder.usedCount
                    try submessageStorage.serializeBytes(into: &encoder, options: options)
                    try encoder.prependFieldVarInt(
                        fieldNumber: fieldNumber,
                        wireFormat: .lengthDelimited,
                        value: UInt64(encoder.usedCount - mark)
                    )
                }
            } else {
                let byteOffset = withSchema { $0.byteOffset(of: field) }
                let value = PresentFieldValue(
                    field: field,
                    pointer: base + byteOffset,
                    subschemaSource: .containingMessage(unmanagedSchema)
                )
                try value.serializeBytes(into: &encoder, options: options)
            }
        }
    }

    /// Serializes a single map field in the storage into the given binary encoder.
    private func serializeMapField(
        _ field: MessageSchema.Field,
        into encoder: inout BinaryEncoder,
        options: BinaryEncodingOptions
    ) throws {
        guard
            let workingSpace = withSchema({
                MapEntryWorkingSpace.makeStorage(for: field.submessageIndex, in: $0)
            })
        else {
            return
        }
        let fieldNumber = Int(field.fieldNumber)
        // When deterministic ordering is enabled, iterate keys in descending order so backwards
        // emission produces ascending key order on the wire.
        try forEachMapEntry(
            in: field,
            useDeterministicOrdering: options.useDeterministicOrdering,
            descending: true,
            workingSpace: workingSpace
        ) { entryStorage in
            let mark = encoder.usedCount
            try entryStorage.serializeBytes(into: &encoder, options: options)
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
