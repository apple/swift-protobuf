// Sources/SwiftProtobuf/ExtensionStorage+BinaryEncoding.swift - Binary encoding for extensions
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary encoding support for `ExtensionStorage.`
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
        try forEachStoredValue { _, value in
            if value.isMessageSetItem {
                let subMessageStorage = value.messageStorageOfSingularMessageField
                encoder.startField(tag: messageSetItemStartTag)
                encoder.putFieldVarInt(tag: messageSetTypeIDTag, value: UInt64(value.schema.field.fieldNumber))
                encoder.putFieldVarInt(tag: messageSetMessageTag, value: subMessageStorage.serializedBytesSize())
                try subMessageStorage.serializeBytes(into: &encoder, options: options)
                encoder.startField(tag: messageSetItemEndTag)
            } else {
                try value.withPresentValue { try $0.serializeBytes(into: &encoder, options: options) }
            }
        }
    }
}

extension ExtensionValueStorage {
    /// Indicates whether this value is serialized as a MessageSet item, which is the case for
    /// singular message extensions of a message that uses the MessageSet wire format.
    var isMessageSetItem: Bool {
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

// The size of all the tags needed to write out an extension in MessageSet format.
var messageSetItemTagsEncodedSize: Int {
    messageSetItemStartTag.encodedSize
        + messageSetItemEndTag.encodedSize
        + messageSetTypeIDTag.encodedSize
        + messageSetMessageTag.encodedSize
}
