// Sources/SwiftProtobuf/ExtensionStorage+BinaryEncoding.swift - Binary encoding for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `ExtensionStorage`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension ExtensionStorage {
    /// Serializes the extension fields in the receiver to the given encoder.
    func serializeBytes(into encoder: inout BinaryEncoder, options: BinaryEncodingOptions) throws {
        try forEachStoredValueReversed { _, value in
            if value.isMessageSetItem {
                let subMessageStorage = value.messageStorageOfSingularMessageField
                try encoder.prependTag(messageSetItemEndTag)
                let mark = encoder.usedCount
                try subMessageStorage.serializeBytes(into: &encoder, options: options)
                try encoder.prependFieldVarInt(
                    tag: messageSetMessageTag,
                    value: UInt64(encoder.usedCount - mark)
                )
                try encoder.prependFieldVarInt(
                    tag: messageSetTypeIDTag,
                    value: UInt64(value.schema.cachedFieldNumber)
                )
                try encoder.prependTag(messageSetItemStartTag)
            } else {
                try value.withPresentValue { try $0.serializeBytes(into: &encoder, options: options) }
            }
        }
    }

    /// Calls the given closure with the field number and value of each stored extension, in descending order by field
    /// number.
    ///
    /// The values are only borrowed for the duration of each call; the storage must not be mutated until the closure
    /// returns.
    private func forEachStoredValueReversed(
        _ body: (UInt32, borrowing ExtensionValueStorage) throws -> Void
    ) rethrows {
        guard let entries else { return }
        var i = entryCount
        while i > 0 {
            i &-= 1
            try body(entries[i].fieldNumber, entries[i].value)
        }
    }
}

extension ExtensionValueStorage {
    /// Indicates whether this value is serialized as a MessageSet item, which is the case for singular message
    /// extensions of a message that uses the MessageSet wire format.
    fileprivate var isMessageSetItem: Bool {
        let field = schema.field
        return field.fieldMode.cardinality == .scalar && field.rawFieldType == .message
            && schema.extendedMessage.extensibilityMode == .messageSet
    }
}

private var messageSetItemStartTag: FieldTag {
    .init(fieldNumber: Int(KnownField.messageSetItem.number), wireFormat: .startGroup)
}
private var messageSetItemEndTag: FieldTag {
    .init(fieldNumber: Int(KnownField.messageSetItem.number), wireFormat: .endGroup)
}
private var messageSetTypeIDTag: FieldTag {
    .init(fieldNumber: Int(KnownField.messageSetTypeID.number), wireFormat: .varint)
}
private var messageSetMessageTag: FieldTag {
    .init(fieldNumber: Int(KnownField.messageSetMessage.number), wireFormat: .lengthDelimited)
}
