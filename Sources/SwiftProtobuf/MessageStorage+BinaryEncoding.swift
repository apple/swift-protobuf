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
            if field.fieldMode.cardinality == .map {
                try serializeMapField(
                    field,
                    into: &encoder,
                    mapEntryWorkingSpace: &mapEntryWorkingSpace,
                    options: options
                )
            } else {
                try presentValue(of: field).serializeBytes(into: &encoder, options: options)
            }
        }
        encoder.appendUnknown(data: unknownFields.data)
        try extensionStorage?.serializeBytes(into: &encoder, options: options)
    }

    /// Serializes a single map field in the storage into the given binary encoder.
    private func serializeMapField(
        _ field: MessageSchema.Field,
        into encoder: inout BinaryEncoder,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace,
        options: BinaryEncodingOptions
    ) throws {
        guard let workingSpace = mapEntryWorkingSpace.storage(for: field.submessageIndex) else {
            return
        }
        let fieldNumber = Int(field.fieldNumber)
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
    }
}
