// Sources/SwiftProtobuf/ExtensionStorage+BinarySize.swift - Binary size calculation for extensions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Computes the binary-encoded size of `ExtensionStorage`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension ExtensionStorage {
    /// Computes and returns the size in bytes required to serialize this message.
    public func serializedBytesSize() -> Int {
        var serializedSize = 0
        forEachStoredValue { _, value in
            if value.isMessageSetItem {
                let messageSize = value.messageStorageOfSingularMessageField.serializedBytesSize()
                serializedSize +=
                    messageSetItemTagsEncodedSize
                    + Varint.encodedSize(of: UInt64(value.schema.field.fieldNumber))
                    + Varint.encodedSize(of: UInt64(messageSize))
                    + messageSize
            } else {
                serializedSize += value.withPresentValue { $0.serializedByteSize() }
            }
        }
        return serializedSize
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

/// The size of all the tags needed to write out an extension in MessageSet format: the item start and end group tags,
/// the type ID tag, and the message tag.
private var messageSetItemTagsEncodedSize: Int {
    2 * FieldTag.encodedSize(ofTagWithFieldNumber: Int(KnownField.messageSetItem.number))
        + FieldTag.encodedSize(ofTagWithFieldNumber: Int(KnownField.messageSetTypeID.number))
        + FieldTag.encodedSize(ofTagWithFieldNumber: Int(KnownField.messageSetMessage.number))
}
