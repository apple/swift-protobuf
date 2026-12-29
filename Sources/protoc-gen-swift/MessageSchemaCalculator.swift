// Sources/protoc-gen-swift/MessageSchemaCalculator.swift - Message schema calculator
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implements the logic that computes the in-memory layout of a message and the string representation used to encode it
/// in the generated message.
///
// -----------------------------------------------------------------------------

import SwiftProtobuf

/// Iterates over the fields of a message to compute the encoded schema string that will be emitted into generated code.
package struct MessageSchemaCalculator {
    /// Manages the generation of the Swift string literal that encodes the message schema in the generated source.
    private var schemaWriter: SchemaWriter

    /// Collects submessage information as it is encountered while iterating over the fields of the message.
    private var submessageOrEnumCollector = SubmessageOrEnumCollector()

    /// The Swift string literal (without surrounding quotes) that encodes the message schema in the generated source.
    var schemaLiteral: String {
        schemaWriter.schemaCode
    }

    /// The raw UTF-8 bytes of the encoded message schema, exposed for testing.
    package var schemaBytes: [UInt8] { schemaWriter.bytes }

    /// The byte offset of the has-bits subregion within the message's in-memory storage.
    package let hasBitsOffset: Int

    /// The total byte size of the fixed-size trivial storage region (scalars, oneof discriminators, and has-bits).
    package let stableSize: Int

    /// The fully-qualified names of all submessages used by the message whose schema is being calculated.
    ///
    /// The first element in this array corresponds to the submessage with index 1, and the rest increase accordingly.
    var submessageOrEnumFields: [SubmessageOrEnumField] {
        submessageOrEnumCollector.usedFields.sorted { $0.value.index < $1.value.index }.map { $0.value }
    }

    /// Creates a new message schema calculator for a message containing the given fields.
    ///
    /// - Throws: `GenerationError` if the message cannot be represented by the schema encoding (for example, if it has
    ///   too many fields or its storage layout is too large).
    package init(
        fullyQualifiedName: String,
        fieldsSortedByNumber: [any FieldGenerator],
        extensibilityMode: ExtensibilityMode = .nonextensible,
        hasNoTransitiveRequiredFields: Bool = false
    ) throws {
        self.schemaWriter = .init()

        func layoutError(_ reason: String) -> GenerationError {
            .message(message: "\(fullyQualifiedName): \(reason)")
        }

        let fieldCount = fieldsSortedByNumber.count
        guard fieldCount <= maxFieldCount else {
            throw layoutError("has \(fieldCount) fields, but at most \(maxFieldCount) are supported.")
        }
        guard fullyQualifiedName.utf8.count <= maxNameLength else {
            throw layoutError("the fully-qualified name is longer than \(maxNameLength) bytes.")
        }
        for field in fieldsSortedByNumber {
            guard field.number >= 1 && field.number <= maxFieldNumber else {
                throw layoutError("field number \(field.number) is outside the supported range.")
            }
        }

        // Compute the field density threshold. This is the largest value `N` such that all fields
        // `1..<N` are defined.
        var lastFieldNumber = 0
        for field in fieldsSortedByNumber {
            guard field.number == lastFieldNumber + 1 else {
                break
            }
            lastFieldNumber = field.number
        }
        let denseBelow = lastFieldNumber + 1

        let fieldsSortedByPresence = fieldsSortedByNumber.sorted {
            // Requires fields should be first, followed by fields that have explicit presence (but
            // are not required).
            if $0.isRequired {
                return !$1.isRequired
            }
            return $0.hasPresence && !$1.hasPresence
        }
        var requiredCount = 0
        var explicitPresenceCount = 0
        var hasBitIndex: UInt16 = 0
        var nonOneofFields = [(field: any FieldGenerator, index: UInt16)]()
        var deferredOneofMembers = [any FieldGenerator]()
        let nonOneofFieldCount = fieldsSortedByNumber.lazy.filter { $0.oneofIndex == nil }.count
        guard nonOneofFieldCount <= maxHasBitCount else {
            throw layoutError(
                "has \(nonOneofFieldCount) fields outside of a oneof, but at most \(maxHasBitCount) are supported."
            )
        }
        for field in fieldsSortedByPresence {
            if field.oneofIndex != nil {
                deferredOneofMembers.append(field)
            } else {
                nonOneofFields.append((field, hasBitIndex))
                hasBitIndex += 1

                if field.isRequired {
                    requiredCount += 1
                }
                if field.hasPresence {
                    explicitPresenceCount += 1
                }
            }
        }
        assert(
            requiredCount <= explicitPresenceCount,
            "internal error: requiredCount should not be higher than explicitPresenceCount"
        )
        assert(
            explicitPresenceCount <= nonOneofFieldCount,
            "internal error: explicitPresenceCount should not be higher than the number of fields outside of a oneof"
        )

        // Group fields into their respective storage buckets.
        var stable8Fields = [any FieldGenerator]()
        var stable4Fields = [any FieldGenerator]()
        var stable1Fields = [any FieldGenerator]()
        var repeatedFields = [any FieldGenerator]()
        var mapFields = [any FieldGenerator]()
        var messageFields = [any FieldGenerator]()
        var stringFields = [any FieldGenerator]()
        var bytesFields = [any FieldGenerator]()

        for field in fieldsSortedByNumber {
            switch field.storageBucket {
            case .stable:
                switch field.stableStride {
                case 8: stable8Fields.append(field)
                case 4: stable4Fields.append(field)
                case 1: stable1Fields.append(field)
                default: preconditionFailure("Unexpected stable stride \(field.stableStride)")
                }
            case .repeated:
                repeatedFields.append(field)
            case .map:
                mapFields.append(field)
            case .message:
                messageFields.append(field)
            case .string:
                stringFields.append(field)
            case .bytes:
                bytesFields.append(field)
            default:
                preconditionFailure("Unreachable")
            }
        }

        // Lay out the trivial prefix alignment-descending (`8-byte -> oneofs -> 4-byte -> 1-byte ->
        // has-bits`) to eliminate leading padding before 64-bit fields and pack small messages
        // tightly. If a message has so many 64-bit fields that placing oneof discriminators after
        // them would exceed the 14-bit oneof offset limit (8,191 bytes), place the oneof
        // discriminators at offset 0 before the 64-bit fields instead.
        var byteOffset = 0
        var maxOneofIndex = -1
        for field in deferredOneofMembers {
            let oneofIndex = field.oneofIndex!
            precondition(oneofIndex >= 0, "internal error: oneof index should not be negative")
            let (scaledOneofIndex, overflowedMultiply) = oneofIndex.multipliedReportingOverflow(
                by: MemoryLayout<UInt32>.stride
            )
            guard !overflowedMultiply, scaledOneofIndex <= maxPresenceValue else {
                throw layoutError("the storage offset for a oneof exceeds \(maxPresenceValue) bytes.")
            }
            maxOneofIndex = max(maxOneofIndex, oneofIndex)
        }

        let stable8Bytes = stable8Fields.count * MemoryLayout<UInt64>.stride
        let placeOneofsFirst: Bool
        if !deferredOneofMembers.isEmpty {
            let (maxOneofOffsetAfterStable8, overflowed) = stable8Bytes.addingReportingOverflow(
                maxOneofIndex * MemoryLayout<UInt32>.stride
            )
            placeOneofsFirst = overflowed || maxOneofOffsetAfterStable8 > maxPresenceValue
        } else {
            placeOneofsFirst = false
        }

        func layOutOneofs() throws {
            guard !deferredOneofMembers.isEmpty else { return }
            let misalignment = byteOffset % MemoryLayout<UInt32>.alignment
            if misalignment != 0 {
                byteOffset += MemoryLayout<UInt32>.alignment - misalignment
            }
            for field in deferredOneofMembers {
                let oneofIndex = field.oneofIndex!
                let (scaledOneofIndex, overflowedMultiply) = oneofIndex.multipliedReportingOverflow(
                    by: MemoryLayout<UInt32>.stride
                )
                let (oneofOffset, overflowedAdd) = byteOffset.addingReportingOverflow(scaledOneofIndex)
                guard !overflowedMultiply, !overflowedAdd, oneofOffset <= maxPresenceValue else {
                    throw layoutError("the storage offset for a oneof exceeds \(maxPresenceValue) bytes.")
                }
                field.presence = .oneofMember(UInt16(oneofOffset))
            }
            byteOffset += (maxOneofIndex + 1) * MemoryLayout<UInt32>.stride
        }

        var collector = SubmessageOrEnumCollector()

        func layOutStable(_ fields: [any FieldGenerator], stride: Int) throws {
            guard !fields.isEmpty else { return }
            let misalignment = byteOffset % stride
            if misalignment != 0 {
                byteOffset += stride - misalignment
            }
            for field in fields {
                guard byteOffset <= maxStableFieldOffset else {
                    throw layoutError(
                        "the storage offset for field \(field.number) exceeds \(maxStableFieldOffset) bytes."
                    )
                }
                field.storageOffsetOrIndex = byteOffset
                byteOffset += stride
                collector.collect(field)
            }
        }

        if placeOneofsFirst {
            try layOutOneofs()
            try layOutStable(stable8Fields, stride: 8)
        } else {
            try layOutStable(stable8Fields, stride: 8)
            try layOutOneofs()
        }
        try layOutStable(stable4Fields, stride: 4)
        try layOutStable(stable1Fields, stride: 1)

        // Place has-bits at the end of the trivial prefix (1-byte aligned, no trailing padding).
        let hasBitsOffset = byteOffset
        self.hasBitsOffset = hasBitsOffset
        for (field, index) in nonOneofFields {
            field.presence = .hasBit(index: index, byteOffset: hasBitsOffset + Int(index) / 8)
        }
        byteOffset += (nonOneofFieldCount + 7) / 8

        let stableSize = byteOffset
        guard stableSize <= maxStableSize else {
            throw layoutError("the fixed-size storage exceeds \(maxStableSize) bytes.")
        }
        self.stableSize = stableSize

        // The runtime computes the starting offset of each non-empty unstable-size bucket and
        // stores it in 16 bits, so check that those offsets fit using the largest (64-bit)
        // layout of each bucket's element type.
        var unstableOffset = stableSize
        for (count, stride) in [
            (repeatedFields.count, 8), (mapFields.count, 8), (messageFields.count, 8),
            (stringFields.count, 16), (bytesFields.count, 16),
        ] where count > 0 {
            unstableOffset = (unstableOffset + 7) & ~7
            guard unstableOffset <= Int(UInt16.max) else {
                throw layoutError("the storage layout exceeds the maximum supported size.")
            }
            unstableOffset += count * stride
        }

        // Helper to assign zero-based indices to unstable-size fields within their respective buckets.
        func assignIndices(to bucket: [any FieldGenerator]) {
            for (index, field) in bucket.enumerated() {
                field.storageOffsetOrIndex = index
                collector.collect(field)
            }
        }
        assignIndices(to: repeatedFields)
        assignIndices(to: mapFields)
        assignIndices(to: messageFields)
        assignIndices(to: stringFields)
        assignIndices(to: bytesFields)
        self.submessageOrEnumCollector = collector
        guard submessageOrEnumCollector.usedFields.count <= maxSubmessageOrEnumIndex else {
            throw layoutError("references more than \(maxSubmessageOrEnumIndex) distinct message or enum types.")
        }

        // Now we have all the information we need to generate the schema string. First we write
        // the header, then the fields in order of field number.
        assert(
            !hasNoTransitiveRequiredFields || requiredCount == 0,
            "internal error: a message with required fields cannot set hasNoTransitiveRequiredFields"
        )
        schemaWriter.writeBase128Int(0, byteWidth: 1)
        let encodedSize = UInt64(stableSize) | (UInt64(extensibilityMode.rawValue) << 14)
        schemaWriter.writeBase128Int(encodedSize, byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(fieldsSortedByNumber.count), byteWidth: 3)
        let encodedRequiredCount =
            UInt64(requiredCount) | (hasNoTransitiveRequiredFields && requiredCount == 0 ? (UInt64(0x40) << 14) : 0)
        schemaWriter.writeBase128Int(encodedRequiredCount, byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(explicitPresenceCount), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(denseBelow), byteWidth: 3)

        // Append 5 independent 3-byte base-128 bucket counts
        schemaWriter.writeBase128Int(UInt64(repeatedFields.count), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(mapFields.count), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(messageFields.count), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(stringFields.count), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(bytesFields.count), byteWidth: 3)

        for field in fieldsSortedByNumber {
            schemaWriter.writeBase128Int(packedFieldNumberAndMode(of: field), byteWidth: 5)

            // Pack 3-bit StorageBucket into the top 3 bits (bits 18-20) of the 21-bit offset/index payload
            let rawOffsetOrIndex = UInt64(field.storageOffsetOrIndex)
            let bucket = field.storageBucket
            let packedOffsetOrIndex = rawOffsetOrIndex | (UInt64(bucket.rawValue) << 18)
            schemaWriter.writeBase128Int(packedOffsetOrIndex, byteWidth: 3)

            schemaWriter.writeBase128Int(UInt64(field.presence.rawPresence), byteWidth: 2)
            schemaWriter.writeBase128Int(
                UInt64(submessageOrEnumCollector.fieldNumberToIndexMap[field.number, default: 0]),
                byteWidth: 2
            )
            schemaWriter.writeBase128Int(UInt64(field.rawFieldType.rawValue), byteWidth: 1)
        }
        schemaWriter.writeBase128Int(UInt64(fullyQualifiedName.utf8.count), byteWidth: 2)
        schemaWriter.writeString(fullyQualifiedName)
    }

    /// Creates a new message schema writer for a single extension field.
    ///
    /// - Parameters:
    ///   - extensionField: The extension field whose schema should be written.
    ///   - extensionName: The fully-qualified name of the extension.
    ///   - isMessageSetExtension: Whether the extension extends a message that uses the message set wire format. Such
    ///     extensions can use field numbers up to `Int32.max`, since their field number is encoded as the `type_id` of
    ///     a message set item rather than in a tag.
    /// - Throws: `GenerationError` if the extension cannot be represented by the schema encoding.
    package init(extensionField: any FieldGenerator, extensionName: String, isMessageSetExtension: Bool = false) throws
    {
        guard extensionName.utf8.count <= maxNameLength else {
            throw GenerationError.message(
                message: "\(extensionName): the extension name is longer than \(maxNameLength) bytes."
            )
        }
        let maxExtensionFieldNumber = isMessageSetExtension ? maxMessageSetExtensionFieldNumber : maxFieldNumber
        guard extensionField.number >= 1 && extensionField.number <= maxExtensionFieldNumber else {
            throw GenerationError.message(
                message: "\(extensionName): field number \(extensionField.number) is outside the supported range."
            )
        }
        submessageOrEnumCollector.collect(extensionField)

        self.hasBitsOffset = 0
        self.stableSize = 0
        self.schemaWriter = .init()
        schemaWriter.writeBase128Int(0, byteWidth: 1)
        schemaWriter.writeBase128Int(packedFieldNumberAndMode(of: extensionField), byteWidth: 5)
        schemaWriter.writeBase128Int(UInt64(0), byteWidth: 3)
        schemaWriter.writeBase128Int(UInt64(0), byteWidth: 2)
        schemaWriter.writeBase128Int(
            UInt64(submessageOrEnumCollector.fieldNumberToIndexMap[extensionField.number, default: 0]),
            byteWidth: 2
        )
        schemaWriter.writeBase128Int(UInt64(extensionField.rawFieldType.rawValue), byteWidth: 1)

        schemaWriter.writeBase128Int(UInt64(extensionName.utf8.count), byteWidth: 2)
        schemaWriter.writeString(extensionName)
    }
}

/// Returns the 35-bit value that is written as the 5-byte base-128 integer at the start of a field schema.
///
/// The field number occupies the low 31 bits (bytes 0-3 and bits 0-2 of byte 4), and the field mode occupies bits 3-6
/// of byte 4. Since byte 4 holds bits 28-34 of the value, the raw field mode (whose bits are already positioned
/// relative to byte 4) is shifted left by 28.
private func packedFieldNumberAndMode(of field: any FieldGenerator) -> UInt64 {
    UInt64(field.number) | (UInt64(field.fieldMode.rawValue) << 28)
}

/// The maximum number of fields in a message.
private let maxFieldCount = 65_536

/// The largest field number for regular fields and extensions, which is the largest field number that fits in a wire
/// format tag.
private let maxFieldNumber = 0x1FFF_FFFF

/// The largest field number for extensions of messages that use the message set wire format. Their field numbers are
/// encoded as the `int32` `type_id` of a message set item, and the field schema has room for 31 bits.
private let maxMessageSetExtensionFieldNumber = Int(Int32.max)

/// The largest value that can be stored in the 14-bit presence slot of a field schema (has-bit indices and `oneof`
/// offsets are encoded as signed 14-bit values).
private let maxPresenceValue = 0x1FFF

/// The maximum number of has-bits (i.e., fields that are not `oneof` members) in a message.
private let maxHasBitCount = maxPresenceValue + 1

/// The largest byte offset of a stable-size field (18 bits; the storage bucket uses the rest).
private let maxStableFieldOffset = 0x3_FFFF

/// The largest size of the stable-size storage region (19 bits; the extensibility mode uses the rest).
private let maxStableSize = 0x7_FFFF

/// The largest submessage or enum index (a 2-byte base-128 integer).
private let maxSubmessageOrEnumIndex = 0x3FFF

/// The longest fully-qualified message or extension name (a 2-byte base-128 length).
private let maxNameLength = 0x3FFF

/// Collects the message and enum types referenced by a message whose schema is being generated, assigning each one a
/// unique index that will be used when looking them up by the runtime.
private struct SubmessageOrEnumCollector {
    /// Tracks the field numbers of any submessage fields and the corresponding index of that submessage.
    var fieldNumberToIndexMap: [Int: Int] = [:]

    /// Tracks which submessage types have already been encountered, along with their field generator and index.
    var usedFields: [SubmessageOrEnumReference: SubmessageOrEnumField] = [:]

    /// Tracks the index that will be assigned to the next newly encountered submessage.
    private var nextIndex = 1

    /// Tracks the submessage with the given type name and field number.
    mutating func collect(_ field: any FieldGenerator) {
        guard let kind = field.submessageOrEnumReference else { return }
        let submessageOrEnumIndex: Int
        if let foundIndex = usedFields[kind]?.index {
            submessageOrEnumIndex = foundIndex
        } else {
            submessageOrEnumIndex = nextIndex
            usedFields[kind] = SubmessageOrEnumField(
                kind: kind,
                index: submessageOrEnumIndex
            )
            nextIndex += 1
        }
        fieldNumberToIndexMap[field.number] = submessageOrEnumIndex
    }
}

/// Information about a submessage or enum field that needs extra information to generate it.
struct SubmessageOrEnumField {
    /// The kind and name of the submessage or enum.
    var kind: SubmessageOrEnumReference

    /// The index of the submessage, which will be used to generate submessage tokens.
    var index: Int
}
