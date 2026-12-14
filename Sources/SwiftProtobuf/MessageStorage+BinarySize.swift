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
            serializedSize += serializedByteSize(of: field, mapEntryWorkingSpace: &mapEntryWorkingSpace)
        }
        serializedSize += unknownFields.data.count
        if let extensionStorage {
            serializedSize += extensionStorage.serializedBytesSize()
        }
        return serializedSize
    }

    /// Returns the serialized byte size of the value of the given field.
    ///
    /// - Precondition: The field is already known to be present.
    private func serializedByteSize(
        of field: MessageSchema.Field,
        mapEntryWorkingSpace: inout MapEntryWorkingSpace
    ) -> Int {
        // TODO: Unify our field number APIs around `UInt32` to avoid casting.
        let fieldNumber = Int(field.fieldNumber)
        let offset = schema.byteOffset(of: field)
        switch field.fieldMode.cardinality {
        case .map:
            return serializedByteSize(
                ofMapField: field,
                fieldNumber: fieldNumber,
                mapEntryWorkingSpace: &mapEntryWorkingSpace
            )

        case .array:
            let isPacked = field.fieldMode.isPacked
            switch field.rawFieldType {
            case .bytes:
                precondition(!isPacked, "a packed bytes field should not be reachable")
                let values = assumedPresentValue(at: offset, as: [Data].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            case .enum:
                return serializedByteSize(ofRepeatedEnumField: field, fieldNumber: fieldNumber)

            case .group:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                let count = elementCount(forAssumedPresentRepeatedMessageField: field)
                // It's slightly more efficient to pre-calculate the total size of the tags here
                // instead of adding it inside the loop, so we don't use `forEach...` here.
                var totalSize = count * (2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber))
                for i in 0..<count {
                    totalSize +=
                        messageStorage(at: i, inAssumedPresentRepeatedMessageField: field).serializedBytesSize()
                }
                return totalSize

            case .message:
                precondition(!isPacked, "a packed message/group field should not be reachable")
                var totalSize = 0
                forEachMessage(inAssumedPresentRepeatedMessageField: field) {
                    let messageSize = $0.serializedBytesSize()
                    totalSize +=
                        messageSize
                        // Include the size of the length-delimited tag.
                        + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                        // Include the varint-encoded length.
                        + Varint.encodedSize(of: UInt64(messageSize))
                    return .continue

                }
                return totalSize

            case .string:
                precondition(!isPacked, "a packed string field should not be reachable")
                let values = assumedPresentValue(at: offset, as: [String].self)
                let tagSize = FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                let dataSize = values.reduce(into: 0) { result, value in
                    let count = value.utf8.count
                    result += Varint.encodedSize(of: Int64(count)) + count
                }
                return (tagSize * values.count) + dataSize

            default:
                return serializedByteSize(
                    ofRepeatedNumericField: field,
                    fieldNumber: fieldNumber,
                    at: offset,
                    isPacked: isPacked
                )
            }

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                let count = assumedPresentValue(at: offset, as: Data.self).count
                return FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    + Varint.encodedSize(of: Int64(count)) + count

            case .group:
                let messageSize = messageStorage(forAssumedPresentSingularMessageField: field).serializedBytesSize()
                return messageSize
                    // Include the size of the start tag and end tag.
                    + 2 * FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)

            case .message:
                let messageSize = messageStorage(forAssumedPresentSingularMessageField: field).serializedBytesSize()
                return messageSize
                    // Include the size of the length-delimited tag.
                    + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                    // Include the varint-encoded length.
                    + Varint.encodedSize(of: UInt64(messageSize))

            case .string:
                let count = assumedPresentValue(at: offset, as: String.self).utf8.count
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
                    let value = Self.varintWireValue(of: field.rawFieldType, at: rawPointer(at: offset))
                    return tagSize + Varint.encodedSize(of: value)
                }
            }

        default:
            preconditionFailure("Unreachable")
        }
    }

    /// Returns the serialized byte size of the given repeated numeric (non-enum) field.
    private func serializedByteSize(
        ofRepeatedNumericField field: MessageSchema.Field,
        fieldNumber: Int,
        at offset: Int,
        isPacked: Bool
    ) -> Int {
        let rawFieldType = field.rawFieldType
        let wireFormat = field.wireFormat
        return withAssumedPresentNumericArrayBytes(of: rawFieldType, at: offset) { bytes in
            Self.serializedByteSize(
                ofNumericElements: bytes,
                rawFieldType: rawFieldType,
                wireFormat: wireFormat,
                fieldNumber: fieldNumber,
                isPacked: isPacked
            )
        }
    }

    /// Returns the serialized byte size of a repeated numeric (non-enum) field, given the raw bytes
    /// of its elements.
    ///
    /// Types whose size depends only on the number of elements (`bool`, which is always encoded as
    /// a single byte, and the 32- and 64-bit fixed types) share a single non-generic computation
    /// based on the element size, and the varint types share a single loop over the element bytes.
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

    /// Returns the size of a repeated field whose elements all have the same encoded size (i.e.,
    /// elements where we do not need the values themselves to determine the size).
    ///
    /// - Parameters:
    ///   - fieldNumber: The field number.
    ///   - count: The number of elements in the field.
    ///   - elementSize: The encoded size of each element: 1 for `bool`, 4 for `fixed32`,
    ///     `sfixed32`, and `float`, or 8 for `fixed64`, `sfixed64`, and `double`.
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

    /// Calls the given function with the raw bytes of the elements of the repeated numeric
    /// (non-enum) field stored at the given offset, which must already be known to be present, and
    /// returns its result.
    ///
    /// The array is accessed using its actual element type; only the element bytes are passed on,
    /// which lets the size and encoding loops be shared among types that use the same
    /// representation. This is deliberately not generic over the result so that it is emitted
    /// only once.
    @inline(never)
    func withAssumedPresentNumericArrayBytes(
        of rawFieldType: RawFieldType,
        at offset: Int,
        _ body: (UnsafeRawBufferPointer) -> Int
    ) -> Int {
        switch rawFieldType {
        case .bool:
            return typedPointer(at: offset, as: [Bool].self).pointee.withUnsafeBytes(body)
        case .int32, .sint32, .sfixed32:
            return typedPointer(at: offset, as: [Int32].self).pointee.withUnsafeBytes(body)
        case .uint32, .fixed32:
            return typedPointer(at: offset, as: [UInt32].self).pointee.withUnsafeBytes(body)
        case .float:
            return typedPointer(at: offset, as: [Float].self).pointee.withUnsafeBytes(body)
        case .int64, .sint64, .sfixed64:
            return typedPointer(at: offset, as: [Int64].self).pointee.withUnsafeBytes(body)
        case .uint64, .fixed64:
            return typedPointer(at: offset, as: [UInt64].self).pointee.withUnsafeBytes(body)
        default:
            assert(rawFieldType == .double)
            return typedPointer(at: offset, as: [Double].self).pointee.withUnsafeBytes(body)
        }
    }

    /// Returns the in-memory size of a single value of the given varint-encoded numeric type.
    static func varintElementWidth(of rawFieldType: RawFieldType) -> Int {
        switch rawFieldType {
        case .bool: return 1
        case .int32, .sint32, .uint32, .enum: return 4
        default: return 8
        }
    }

    /// Returns the unsigned 64-bit value that is written to the wire as a varint for the value of
    /// the given varint-encoded numeric type stored at the given pointer.
    ///
    /// Every varint-encoded type (`bool`, `enum`, `int32`, `sint32`, `uint32`, `int64`, `sint64`,
    /// and `uint64`) goes through this function, so the size computation and the encoder share a
    /// single `UInt64` varint core.
    static func varintWireValue(of rawFieldType: RawFieldType, at pointer: UnsafeRawPointer) -> UInt64 {
        switch rawFieldType {
        case .bool:
            return pointer.load(as: Bool.self) ? 1 : 0
        case .int32, .enum:
            // Negative values must be sign-extended to 64 bits.
            return UInt64(bitPattern: Int64(pointer.load(as: Int32.self)))
        case .uint32:
            return UInt64(pointer.load(as: UInt32.self))
        case .sint32:
            return UInt64(UInt32(zigZagEncoded: pointer.load(as: Int32.self)))
        case .sint64:
            return UInt64(zigZagEncoded: pointer.load(as: Int64.self))
        default:
            assert(rawFieldType == .int64 || rawFieldType == .uint64)
            return pointer.load(as: UInt64.self)
        }
    }

    /// Returns the serialized byte size of the given repeated enum field.
    ///
    /// This function takes the field number as a separate argument even though it can be computed
    /// from the `MessageSchema.Field` to avoid the (minor but non-zero) cost of decoding it again
    /// from the schema, since that has already been done by the caller.
    private func serializedByteSize(ofRepeatedEnumField field: MessageSchema.Field, fieldNumber: Int) -> Int {
        var totalEnumsSize = 0
        let count = elementCount(forAssumedPresentRepeatedEnumField: field)
        for i in 0..<count {
            let value = rawValue(at: i, inAssumedPresentRepeatedEnumField: field)
            totalEnumsSize += Varint.encodedSize(of: value)
        }
        if field.fieldMode.isPacked {
            // Packed: we need to add a single (length-delimited) tag and a varint for the length.
            return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber)
                + Varint.encodedSize(of: UInt64(totalEnumsSize))
        }
        // Unpacked: there will be a separate tag for each value.
        return totalEnumsSize + FieldTag.encodedSize(ofTagWithFieldNumber: fieldNumber) * count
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
