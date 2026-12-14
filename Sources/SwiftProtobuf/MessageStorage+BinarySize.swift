// Sources/SwiftProtobuf/MessageStorage+BinarySize.swift - Binary size calculation for messages
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Computes the binary-encoded size of `MessageStorage.`
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorage {
    /// Computes and returns the size in bytes required to serialize this message.
    func serializedBytesSize() -> Int {
        var serializedSize = 0
        var mapEntryWorkingSpace = MapEntryWorkingSpace(ownerSchema: schema)
        for field in schema.fields {
            guard isPresent(field) else { continue }
            if field.fieldMode.cardinality == .map {
                serializedSize += serializedByteSize(
                    ofMapField: field,
                    // TODO: Unify our field number APIs around `UInt32` to avoid casting.
                    fieldNumber: Int(field.fieldNumber),
                    mapEntryWorkingSpace: &mapEntryWorkingSpace
                )
            } else {
                serializedSize += presentValue(of: field).serializedByteSize()
            }
        }
        serializedSize += unknownFields.data.count
        if let extensionStorage {
            serializedSize += extensionStorage.serializedBytesSize()
        }
        return serializedSize
    }

    /// Returns the serialized byte size of the given map field.
    ///
    /// This function takes the field number as a separate argument even though it can be computed
    /// from the `MessageSchema.Field` to avoid the (minor but non-zero) cost of decoding it again
    /// from the schema, since that has already been done by the caller.
    private func serializedByteSize(
        ofMapField field: MessageSchema.Field,
        fieldNumber: Int,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace
    ) -> Int {
        var totalEntriesSize = 0
        guard let workingSpace = mapEntryWorkingSpace.storage(for: field.submessageIndex) else {
            return 0
        }
        forEachMapEntry(
            in: field,
            // Deterministic ordering doesn't matter when calculating the size.
            useDeterministicOrdering: false,
            workingSpace: workingSpace
        ) {
            let entrySize = $0.serializedBytesSize()
            totalEntriesSize +=
                entrySize
                // Include the size of the length-delimited tag.
                + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                // Include the varint-encoded length.
                + Varint.encodedSize(of: UInt64(entrySize))
            return .continue
        }
        return totalEntriesSize
    }
}
