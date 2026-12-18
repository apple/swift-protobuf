// Sources/SwiftProtobuf/PresentFieldValue+BinarySize.swift - Binary size calculation of a field value
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary size computation for `PresentFieldValue`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension PresentFieldValue {
    /// Returns the size in bytes required to serialize this field (its tag(s) and value).
    func serializedByteSize() -> Int {
        // TODO: Unify our field number APIs around `UInt32` to avoid casting.
        let fieldNumber = Int(field.fieldNumber)
        switch field.fieldMode.cardinality {
        case .array:
            let isPacked = field.fieldMode.isPacked
            switch field.rawFieldType {
            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                let values = value(as: [Data].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            case .enum:
                return serializedByteSize(ofRepeatedEnumFieldWithNumber: fieldNumber, isPacked: isPacked)

            case .group:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                // Each element has a start tag and an end tag.
                let tagsSize = 2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                var totalSize = 0
                forEachSubmessageStorage {
                    totalSize += tagsSize + $0.serializedBytesSize()
                }
                return totalSize

            case .message:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                var totalSize = 0
                forEachSubmessageStorage {
                    let messageSize = $0.serializedBytesSize()
                    totalSize +=
                        messageSize
                        // Include the size of the length-delimited tag.
                        + tagSize
                        // Include the varint-encoded length.
                        + Varint.encodedSize(of: UInt64(messageSize))
                }
                return totalSize

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                let values = value(as: [String].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.utf8.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            default:
                let rawFieldType = field.rawFieldType
                let wireFormat = field.wireFormat
                return Self.withNumericArrayBytes(of: rawFieldType, at: pointer) { bytes in
                    Self.serializedByteSize(
                        ofNumericElements: bytes,
                        rawFieldType: rawFieldType,
                        wireFormat: wireFormat,
                        fieldNumber: fieldNumber,
                        isPacked: isPacked
                    )
                }
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                let count = value(as: Data.self).count
                return FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    + Varint.encodedSize(of: Int64(count)) + count

            case .group:
                let messageSize = submessageStorage.serializedBytesSize()
                return messageSize
                    // Include the size of the start tag and end tag.
                    + 2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)

            case .message:
                let messageSize = submessageStorage.serializedBytesSize()
                return messageSize
                    // Include the size of the length-delimited tag.
                    + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    // Include the varint-encoded length.
                    + Varint.encodedSize(of: UInt64(messageSize))

            case .string:
                let count = value(as: String.self).utf8.count
                return FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    + Varint.encodedSize(of: Int64(count)) + count

            default:
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                switch field.wireFormat {
                case .fixed32:
                    return tagSize + 4
                case .fixed64:
                    return tagSize + 8
                default:
                    return tagSize + Varint.encodedSize(of: Self.varintWireValue(of: field.rawFieldType, at: pointer))
                }
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Returns the serialized byte size of a repeated numeric (non-enum) field, given the raw bytes of its elements.
    ///
    /// Types whose size depends only on the number of elements (`bool`, which is always encoded as a single byte, and
    /// the 32- and 64-bit fixed types) share a single non-generic computation based on the element size, and the varint
    /// types share a single loop over the element bytes.
    @inline(never)
    private static func serializedByteSize(
        ofNumericElements bytes: UnsafeRawBufferPointer,
        rawFieldType: RawFieldType,
        wireFormat: WireFormat,
        fieldNumber: Int,
        isPacked: Bool
    ) -> Int {
        let elementSize: Int
        switch wireFormat {
        case .fixed32:
            elementSize = 4
        case .fixed64:
            elementSize = 8
        case _ where rawFieldType == .bool:
            elementSize = 1
        default:
            let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
            let width = varintElementWidth(of: rawFieldType)
            var dataSize = 0
            var elementOffset = 0
            while elementOffset < bytes.count {
                dataSize += Varint.encodedSize(
                    of: varintWireValue(of: rawFieldType, at: bytes.baseAddress! + elementOffset)
                )
                elementOffset += width
            }
            return isPacked
                ? tagSize + Varint.encodedSize(of: Int64(dataSize)) + dataSize
                : (tagSize * (bytes.count / width)) + dataSize
        }
        return fixedWidthRepeatedFieldSize(
            fieldNumber: fieldNumber,
            count: bytes.count / elementSize,
            elementSize: elementSize,
            isPacked: isPacked
        )
    }

    /// Returns the size of a repeated field whose elements all have the same encoded size (i.e., elements where we do
    /// not need the values themselves to determine the size).
    ///
    /// - Parameters:
    ///   - fieldNumber: The field number.
    ///   - count: The number of elements in the field.
    ///   - elementSize: The encoded size of each element: 1 for `bool`, 4 for `fixed32`, `sfixed32`, and `float`, or 8
    ///     for `fixed64`, `sfixed64`, and `double`.
    ///   - isPacked: Whether the field uses packed encoding.
    private static func fixedWidthRepeatedFieldSize(
        fieldNumber: Int,
        count: Int,
        elementSize: Int,
        isPacked: Bool
    ) -> Int {
        let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
        if isPacked {
            let dataSize = count * elementSize
            return tagSize + Varint.encodedSize(of: Int64(dataSize)) + dataSize
        }
        return (tagSize + elementSize) * count
    }

    /// Returns the serialized byte size of the repeated enum field.
    ///
    /// This function takes the field number as a separate argument even though it can be computed from the field to
    /// avoid the (minor but non-zero) cost of decoding it again from the schema, since that has already been done by
    /// the caller.
    private func serializedByteSize(ofRepeatedEnumFieldWithNumber fieldNumber: Int, isPacked: Bool) -> Int {
        var totalEnumsSize = 0
        var count = 0
        forEachEnumRawValue {
            totalEnumsSize += Varint.encodedSize(of: $0)
            count += 1
        }
        if isPacked {
            // Packed: we need to add a single (length-delimited) tag and a varint for the length.
            return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                + Varint.encodedSize(of: UInt64(totalEnumsSize))
        }
        // Unpacked: there will be a separate tag for each value.
        return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber) * count
    }

    /// Calls the given closure with the storage of each submessage held by this value, in order.
    ///
    /// - Precondition: The field must be a repeated message or group field.
    private func forEachSubmessageStorage(_ body: (MessageStorage) throws -> Void) rethrows {
        let submessageSchema = messageSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            submessageSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for index in 0..<count {
            var submessageStorage: Unmanaged<MessageStorage>? = nil
            withUnsafeMutablePointer(to: &submessageStorage) {
                submessageSchema.invokeWitness(.arrayGetElementStorage(pointer: pointer, index: index, result: $0))
            }
            try body(submessageStorage!.takeUnretainedValue())
        }
    }

    /// Calls the given closure with each enum raw value held by this value, in order.
    ///
    /// - Precondition: The field must be a repeated enum field.
    private func forEachEnumRawValue(_ body: (Int32) throws -> Void) rethrows {
        let resolvedEnumSchema = enumSchema
        var count = 0
        withUnsafeMutablePointer(to: &count) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: pointer, result: $0))
        }
        for index in 0..<count {
            var rawValue: Int32 = 0
            withUnsafeMutablePointer(to: &rawValue) {
                resolvedEnumSchema.invokeWitness(.arrayGetElementRawValue(pointer: pointer, index: index, result: $0))
            }
            try body(rawValue)
        }
    }
}
