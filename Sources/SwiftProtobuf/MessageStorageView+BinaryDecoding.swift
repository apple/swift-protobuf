// Sources/SwiftProtobuf/MessageStorageView+BinaryDecoding.swift - Binary decoding for messages
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Binary decoding support for `MutableMessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MutableMessageStorageView {
    /// The target state to use when decoding a message from binary format.
    enum DecodingTarget {
        /// Decode into a new message instance.
        case newInstance
        /// Merge into an existing message instance.
        case existingInstance
    }

    /// State that is threaded through the recursive binary decoding functions.
    ///
    /// `.hasUnknownMapEntryEnum` is only ever inserted while decoding a map entry, which nested submessages, groups,
    /// and message set items never are, so they can share their parent's flags. Map entries are decoded with their own
    /// copy of the flags so that the bit stays isolated to that entry.
    private struct DecodingFlags: OptionSet {
        var rawValue: UInt8

        /// Whether all required fields have been shallowly present in every message decoded so far. Decoding only ever
        /// removes it.
        static let isInitializedShallow = Self(rawValue: 1 << 0)

        /// Whether the map entry being decoded contained an unrecognized closed enum value. Once inserted, it is never
        /// removed, so a later known value does not clear it.
        static let hasUnknownMapEntryEnum = Self(rawValue: 1 << 1)
    }

    /// Context passed through a `@convention(thin)` witness visitor when recursively decoding a submessage.
    private struct BinarySubmessageContext {
        var reader: UnsafeMutablePointer<WireFormatReader>
        var extensions: (any ExtensionMap)?
        var options: BinaryDecodingOptions
        var flags: UnsafeMutablePointer<DecodingFlags>
        var groupFieldNumber: UInt32
        var error: (any Error)? = nil
    }

    /// Decodes field values from the given binary-encoded buffer into this storage view.
    ///
    /// - Parameters:
    ///   - buffer: The binary-encoded message data to decode.
    ///   - extensions: The extension map to use.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    ///   - target: The ``DecodingTarget`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    func merge(
        byReadingFrom buffer: UnsafeRawBufferPointer,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        target: DecodingTarget
    ) throws {
        var reader = WireFormatReader(buffer: buffer, recursionBudget: options.messageDepthLimit)
        switch target {
        case .newInstance:
            var flags: DecodingFlags = .isInitializedShallow
            try merge(byReadingFrom: &reader, extensions: extensions, options: options, flags: &flags)
            if !options.allowPartial && !flags.contains(.isInitializedShallow) {
                // Fallback: A shallow check failure might be a false positive if a submessage was
                // parsed as incomplete initially but completed by a subsequent payload block in the
                // stream. We must run a full deep `isInitialized` check to verify actual completeness.
                guard isMessageInitializedRecursive else {
                    throw BinaryDecodingError.missingRequiredFields
                }
            }
        case .existingInstance:
            // Optimization: Since we are merging into an existing message structure, we must
            // always perform a final deep recursive `isInitialized` check at the end (because
            // required fields in pre-existing submessages not present in the binary payload
            // won't be visited during decoding). Therefore, we bypass all parsing-time shallow
            // validation checks by setting `allowPartial = true` during the merge execution.
            var subOptions = options
            subOptions.allowPartial = true
            var flags: DecodingFlags = []
            try merge(byReadingFrom: &reader, extensions: extensions, options: subOptions, flags: &flags)
            if !options.allowPartial && !isMessageInitializedRecursive {
                throw BinaryDecodingError.missingRequiredFields
            }
        }
    }

    // `merge` and `decodeNextField` are mutually recursive (through map entries), so keep `merge`
    // out of line. Otherwise the inliner unrolls the cycle into `decodeMessageSetItem` and
    // duplicates the decode loop at each call site; this way `decodeNextField` is inlined once,
    // into this loop.
    /// Decodes field values from the given wire format reader into this storage view.
    @inline(never)
    private func merge(
        byReadingFrom reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws {
        while reader.hasAvailableData {
            let tag = try reader.nextTag()
            let consumed = try decodeNextField(
                from: &reader,
                tag: tag,
                extensions: extensions,
                options: options,
                flags: &flags
            )
            if !consumed {
                try decodeUnknownField(from: &reader, tag: tag, discard: options.discardUnknownFields)
            }
        }
        if reader.isTrackingGroup {
            // If `nextTag` saw the expected end-group tag, it would have cleared out the reader's
            // group tracking state. If that didn't happen, then we ran out of data too early.
            throw BinaryDecodingError.truncated
        }
        // If partial decoding is not allowed, and we have any missing required fields, the message
        // is not initialized.
        if !options.allowPartial && flags.contains(.isInitializedShallow) {
            let requiredCount = withSchema { $0.requiredCount }
            if requiredCount > 0 && !readOnly.isMessageInitializedShallow(requiredCount: requiredCount) {
                flags.remove(.isInitializedShallow)
            }
        }
    }

    /// Decodes the next field from the binary reader, assuming that its tag has already been read.
    private func decodeNextField(
        from reader: inout WireFormatReader,
        tag: FieldTag,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws -> Bool {
        guard tag.wireFormat != .endGroup else {
            // Just consume it; `nextTag` has already validated that it matches the last started
            // group.
            return true
        }

        let (extensibilityMode, matchedField) = withSchema {
            ($0.extensibilityMode, $0[fieldNumber: UInt32(tag.fieldNumber)])
        }

        // If this is a message set, look for a group with field number 1 (item). If we find a
        // non-group item, return false so the caller treats it as an unknown field.
        if extensibilityMode == .messageSet && tag.fieldNumber == KnownField.messageSetItem.number {
            if tag.wireFormat == .startGroup {
                return try decodeMessageSetItem(
                    from: &reader,
                    extensions: extensions,
                    options: options,
                    flags: &flags
                )
            }
            return false
        }

        guard let field = matchedField else {
            // Try to decode as an extension if the field doesn't exist in the message itself.
            // We also do this if we're parsing a message set; in that case, some other serializer
            // may have not known about the message set wire format and coded it as a regular
            // extension, and we need to support that.
            if extensibilityMode == .extensible || extensibilityMode == .messageSet,
                let extensionSchema = withSchema({
                    extensions?[fieldNumber: UInt32(tag.fieldNumber), in: $0]
                }),
                try decodeFieldValue(
                    into: .extensionField(extensionSchema, uniqueRareStorage()),
                    from: &reader,
                    tag: tag,
                    extensions: extensions,
                    options: options,
                    flags: &flags
                )
            {
                // The extension consumed the field so we're done.
                return true
            }

            // No field or extension consumed it (it either didn't exist or it was a wire format
            // mismatch), so return false so the caller can put it into unknown fields.
            return false
        }

        switch field.fieldMode.cardinality {
        case .map:
            return try decodeMapField(
                field,
                from: &reader,
                tag: tag,
                extensions: extensions,
                options: options,
                flags: &flags
            )

        default:
            return try decodeFieldValue(
                into: .field(field),
                from: &reader,
                tag: tag,
                extensions: extensions,
                options: options,
                flags: &flags
            )
        }
    }

    /// Appends an unconsumed or unknown-enum map entry slice back to unknown fields.
    @inline(never)
    private func appendUnknownMapEntry(tag: FieldTag, slice: UnsafeRawBufferPointer) {
        let fieldTag = FieldTag(fieldNumber: tag.fieldNumber, wireFormat: .lengthDelimited)
        let bodySize = UInt64(slice.count)
        // A field tag (up to 5 bytes) and length varint (up to 10 bytes) always fit in 16 bytes.
        let rare = uniqueRareStorage()
        withUnsafeTemporaryAllocation(byteCount: 16, alignment: 1) { buffer in
            let base = buffer.baseAddress!
            var ptr = Varint.encode(fieldTag.rawValue, to: base)
            ptr = Varint.encode(bodySize, to: ptr)
            rare.unknownFields.append(
                protobufBytes: UnsafeRawBufferPointer(start: base, count: base.distance(to: ptr))
            )
        }
        rare.unknownFields.append(protobufBytes: slice)
    }

    /// Decodes one or more consecutive map entries for `field` sharing `tag` from the binary reader, reusing the stack
    /// working space, resolved map schema, layout, and (for inline value messages) `BoxedInlineStorage` across entries.
    private func decodeMapField(
        _ field: MessageSchema.Field,
        from reader: inout WireFormatReader,
        tag: FieldTag,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws -> Bool {
        guard tag.wireFormat == .lengthDelimited else { return false }
        let mapPointer = rawPointer(for: field)
        var didResolveMap = false
        try withSchema { ownerSchema in
            try MapEntryWorkingSpace.withWorkingSpace(for: field.submessageIndex, in: ownerSchema) { workingSpace in
                didResolveMap = true
                try workingSpace.withSchema { mapSchema in
                    let layout = MapEntryLayout(schema: mapSchema)
                    let keyField = KnownField.mapEntryKey(in: mapSchema)
                    let valueField = KnownField.mapEntryValue(in: mapSchema)
                    let isMessageValue = valueField.rawFieldType == .message || valueField.rawFieldType == .group
                    let valueSchema: MessageSchema? = isMessageValue ? mapSchema.messageSchema(for: valueField) : nil
                    let valueNeedsRequiredCheck = !options.allowPartial && (valueSchema?.requiredCount ?? 0) > 0
                    let canReuseInlineValueBox =
                        valueSchema != nil && !valueSchema!.isHeapBacked && !valueNeedsRequiredCheck
                    var mapInitialized = isPresent(field)
                    var isFirstEntry = true

                    while true {
                        if !isFirstEntry {
                            if canReuseInlineValueBox && workingSpace.isPresent(hasBit: layout.valueHasBit) {
                                if workingSpace.isPresent(hasBit: layout.keyHasBit) {
                                    if keyField.storageBucket != .stable {
                                        MutableMessageStorageView.deinitializeRawField(
                                            keyField,
                                            at: workingSpace.base + layout.keyOffset,
                                            schema: mapSchema
                                        )
                                    }
                                    workingSpace.zeroOut(
                                        pointer: workingSpace.base + layout.keyOffset,
                                        count: keyField.scalarStride
                                    )
                                    _ = workingSpace.updatePresence(hasBit: layout.keyHasBit, willBeSet: false)
                                }
                                let wsRarePtr = workingSpace.rarePtr
                                if wsRarePtr.pointee != nil {
                                    if isKnownUniquelyReferenced(&wsRarePtr.pointee),
                                        !wsRarePtr.pointee!.hasExtensions
                                    {
                                        wsRarePtr.pointee!.unknownFields.clearKeepingCapacity()
                                    } else {
                                        wsRarePtr.pointee = nil
                                    }
                                }
                                let vSchema = valueSchema!
                                let valueSlot = workingSpace.base + layout.valueOffset
                                let reused = valueSlot.withMemoryRebound(to: AnyObject.self, capacity: 1) {
                                    objSlot -> Bool in
                                    guard isKnownUniquelyReferenced(&objSlot.pointee) else { return false }
                                    let boxPtr = UnsafeMutableRawPointer(
                                        Unmanaged.passUnretained(objSlot.pointee).toOpaque()
                                    )
                                    let subView = MutableMessageStorageView(
                                        unmanagedSchema: .passUnretained(vSchema),
                                        base: boxPtr + Int(vSchema.inlineBoxStorageOffset)
                                    )
                                    subView.resetPreinitializedInlineForReuse()
                                    return true
                                }
                                if !reused {
                                    MutableMessageStorageView.deinitializeRawField(
                                        valueField,
                                        at: valueSlot,
                                        schema: mapSchema
                                    )
                                    workingSpace.zeroOut(
                                        pointer: valueSlot,
                                        count: MemoryLayout<UnsafeRawPointer>.stride
                                    )
                                    _ = workingSpace.updatePresence(hasBit: layout.valueHasBit, willBeSet: false)
                                }
                            } else {
                                workingSpace.resetForReuse()
                            }
                        }
                        isFirstEntry = false

                        let slice = try reader.nextLengthDelimitedSlice()
                        var subReader = WireFormatReader(buffer: slice, recursionBudget: reader.recursionBudget)
                        // Decode the entry with its own flags so `.hasUnknownMapEntryEnum` stays isolated to
                        // this entry.
                        var entryFlags = flags.intersection(.isInitializedShallow)
                        try workingSpace.merge(
                            byReadingFrom: &subReader,
                            extensions: extensions,
                            options: options,
                            flags: &entryFlags
                        )
                        if !entryFlags.contains(.isInitializedShallow) {
                            flags.remove(.isInitializedShallow)
                        }
                        if !entryFlags.contains(.hasUnknownMapEntryEnum) {
                            if valueNeedsRequiredCheck && flags.contains(.isInitializedShallow)
                                && !workingSpace.isPresent(hasBit: layout.valueHasBit)
                            {
                                flags.remove(.isInitializedShallow)
                            }
                            if !mapInitialized {
                                initializeMap(at: mapPointer, field: field, mapSchema: mapSchema)
                                mapInitialized = true
                            }
                            insertMapEntry(
                                at: mapPointer,
                                mapSchema: mapSchema,
                                layout: layout,
                                from: workingSpace.readOnly
                            )
                        } else if !options.discardUnknownFields {
                            appendUnknownMapEntry(tag: tag, slice: slice)
                        }

                        guard reader.hasAvailableData else { break }
                        let savedReader = reader
                        if let nextTag = try? reader.nextTag(), nextTag == tag {
                            continue
                        }
                        reader = savedReader
                        break
                    }
                }
            }
        }
        if !didResolveMap {
            let slice = try reader.nextLengthDelimitedSlice()
            if !options.discardUnknownFields {
                appendUnknownMapEntry(tag: tag, slice: slice)
            }
        }
        return true
    }

    /// Decodes the value of the next non-map field from the binary reader into the given slot, assuming that its tag
    /// has already been read.
    ///
    /// Regular fields of this message and extension fields share this implementation; they differ only in how the
    /// decoded value is stored (see `FieldSlot`). In both cases, unknown enum values are preserved in this message's
    /// unknown fields.
    ///
    /// - Parameters:
    ///   - slot: The field into which the value should be decoded.
    ///   - reader: The reader from which to read the next field's data.
    ///   - tag: The tag that was just read from the reader.
    ///   - extensions: The extension map to use.
    ///   - options: The decoding options.
    ///   - flags: The decoding state shared with the caller (see `DecodingFlags`).
    /// - Returns: True if the field was consumed, or false to indicate that it should be stored in unknown fields
    ///   (because the data on the wire did not match the expected wire format).
    private func decodeFieldValue(
        into slot: FieldSlot,
        from reader: inout WireFormatReader,
        tag: FieldTag,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws -> Bool {
        let field = slot.field
        switch field.fieldMode.cardinality {
        case .array:
            return try decodeRepeatedFieldValue(
                into: slot,
                from: &reader,
                tag: tag,
                extensions: extensions,
                options: options,
                flags: &flags
            )

        case .scalar:
            switch field.rawFieldType {
            case .bytes:
                guard tag.wireFormat == .lengthDelimited else { return false }
                try reader.nextLengthDelimitedSlice().withMemoryRebound(to: UInt8.self) { buffer in
                    updateValue(of: slot, to: Data(buffer: buffer))
                }

            case .enum:
                guard tag.wireFormat == .varint else { return false }
                try updateEnumValue(
                    of: slot,
                    from: &reader,
                    fieldNumber: tag.fieldNumber,
                    isRepeated: false,
                    discardUnknownFields: options.discardUnknownFields,
                    flags: &flags
                )

            case .group:
                guard tag.wireFormat == .startGroup else { return false }
                try decodeSingularSubmessage(
                    into: slot,
                    groupFieldNumber: UInt32(tag.fieldNumber),
                    from: &reader,
                    extensions: extensions,
                    options: options,
                    flags: &flags
                )

            case .message:
                guard tag.wireFormat == .lengthDelimited else { return false }
                try decodeSingularSubmessage(
                    into: slot,
                    groupFieldNumber: nil,
                    from: &reader,
                    extensions: extensions,
                    options: options,
                    flags: &flags
                )

            case .string:
                guard tag.wireFormat == .lengthDelimited else { return false }
                let buffer = try reader.nextLengthDelimitedSlice()
                guard let string = utf8ToString(bytes: buffer.baseAddress!, count: buffer.count) else {
                    throw BinaryDecodingError.invalidUTF8
                }
                updateValue(of: slot, to: string)

            default:
                return try updateNumericValue(of: slot, from: &reader, tag: tag)
            }

        default:
            preconditionFailure("Unreachable")
        }
        return true
    }

    /// Decodes a repeated field value from the binary reader into the given slot.
    private func decodeRepeatedFieldValue(
        into slot: FieldSlot,
        from reader: inout WireFormatReader,
        tag: FieldTag,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws -> Bool {
        switch slot.field.rawFieldType {
        case .bytes:
            guard tag.wireFormat == .lengthDelimited else { return false }
            try reader.nextLengthDelimitedSlice().withMemoryRebound(to: UInt8.self) { buffer in
                appendValue(Data(buffer: buffer), to: slot)
            }

        case .enum:
            switch tag.wireFormat {
            case .varint:
                try updateEnumValue(
                    of: slot,
                    from: &reader,
                    fieldNumber: tag.fieldNumber,
                    isRepeated: true,
                    discardUnknownFields: options.discardUnknownFields,
                    flags: &flags
                )
            case .lengthDelimited:
                try appendPackedEnumValues(
                    from: &reader,
                    to: slot,
                    fieldNumber: tag.fieldNumber,
                    discardUnknownFields: options.discardUnknownFields
                )
            default:
                return false
            }

        case .group:
            guard tag.wireFormat == .startGroup else { return false }
            try decodeRepeatedSubmessage(
                into: slot,
                groupFieldNumber: UInt32(tag.fieldNumber),
                from: &reader,
                extensions: extensions,
                options: options,
                flags: &flags
            )

        case .message:
            guard tag.wireFormat == .lengthDelimited else { return false }
            try decodeRepeatedSubmessage(
                into: slot,
                groupFieldNumber: nil,
                from: &reader,
                extensions: extensions,
                options: options,
                flags: &flags
            )

        case .string:
            guard tag.wireFormat == .lengthDelimited else { return false }
            let buffer = try reader.nextLengthDelimitedSlice()
            guard let string = utf8ToString(bytes: buffer.baseAddress!, count: buffer.count) else {
                throw BinaryDecodingError.invalidUTF8
            }
            appendValue(string, to: slot)

        default:
            return try appendNumericValues(from: &reader, to: slot, tag: tag)
        }
        return true
    }

    /// Decodes a singular numeric (non-enum) field and stores its value.
    ///
    /// Types that are identical on the wire share a single read: `fixed32`, `sfixed32`, and `float` are read as 32 raw
    /// bits, `fixed64`, `sfixed64`, and `double` as 64 raw bits, and the integer varint types as a single `UInt64`.
    /// Every type except `bool` is then stored by bit pattern through the same 32- or 64-bit path.
    ///
    /// - Returns: True if the value was consumed, or false if the wire format did not match the field's type.
    private func updateNumericValue(
        of slot: FieldSlot,
        from reader: inout WireFormatReader,
        tag: FieldTag
    ) throws -> Bool {
        let wireFormat = slot.field.wireFormat
        guard tag.wireFormat == wireFormat else { return false }
        switch wireFormat {
        case .fixed32:
            updateNumericValue(of: slot, toBitPattern: try reader.nextLittleEndianUInt32())
        case .fixed64:
            updateNumericValue(of: slot, toBitPattern: try reader.nextLittleEndianUInt64())
        default:
            let rawValue = try reader.nextVarint()
            switch slot.field.rawFieldType {
            case .bool:
                updateValue(of: slot, to: rawValue != 0)
            case .int32, .uint32:
                // If the number on the wire is larger than fits into 32 bits, this is not an error;
                // we truncate it.
                updateNumericValue(of: slot, toBitPattern: UInt32(truncatingIfNeeded: rawValue))
            case .sint32:
                let value = Int32(zigZagDecoded: UInt32(truncatingIfNeeded: rawValue))
                updateNumericValue(of: slot, toBitPattern: UInt32(bitPattern: value))
            case .sint64:
                updateNumericValue(of: slot, toBitPattern: UInt64(bitPattern: Int64(zigZagDecoded: rawValue)))
            default:
                assert(slot.field.rawFieldType == .int64 || slot.field.rawFieldType == .uint64)
                updateNumericValue(of: slot, toBitPattern: rawValue)
            }
        }
        return true
    }

    /// Stores the given bit pattern as the value of a singular numeric field whose in-memory representation has the
    /// same size as `Bits`, tracking its presence accordingly.
    ///
    /// The value is written as raw bits, which is valid for every trivial type of that size (for example, `Float`,
    /// `Int32`, and `UInt32` for 32-bit patterns).
    ///
    /// For fields without explicit presence, any nonzero bit pattern is treated as a non-default value, which matches
    /// the per-type checks (including preserving `-0.0` for floating point values).
    private func updateNumericValue<Bits: FixedWidthInteger & UnsignedInteger & BitwiseCopyable>(
        of slot: FieldSlot,
        toBitPattern bits: Bits
    ) {
        switch slot {
        case .field(let field):
            withSchema { schema in
                let offset = schema.byteOffset(of: field)
                switch schema.presence(of: field) {
                case .hasBit(let hasByteOffset, let hasMask):
                    (base + offset).storeBytes(of: bits, as: Bits.self)
                    _ = updatePresence(
                        hasBit: (hasByteOffset, hasMask),
                        willBeSet: schema.fieldHasPresence(field) || bits != 0
                    )
                case .oneOfMember(let oneofOffset):
                    updateValue(at: offset, to: bits, oneofPresence: (oneofOffset, field.fieldNumber))
                }
            }

        case .extensionField(let ext, let storage):
            // Trivial extension values are stored inline as raw bits, so storing `bits` is
            // equivalent to storing a value of the field's actual type. Extensions always have
            // explicit presence.
            storage.updateValue(of: ext, to: bits)
        }
    }

    /// Appends either a single unpacked value or multiple packed values to the array value of the given numeric
    /// (non-enum) repeated field, depending on the wire format of the tag.
    ///
    /// This is kept out of line so that the packed/unpacked dispatch is not duplicated for every numeric type in
    /// `decodeFieldValue`.
    ///
    /// - Returns: True if the value was consumed properly, or false if the wire format was not what was expected.
    @inline(never)
    private func appendNumericValues(
        from reader: inout WireFormatReader,
        to slot: FieldSlot,
        tag: FieldTag
    ) throws -> Bool {
        let unpackedWireFormat = slot.field.wireFormat
        let isPacked: Bool
        switch tag.wireFormat {
        case unpackedWireFormat:
            isPacked = false
        case .lengthDelimited:
            isPacked = true
        default:
            return false
        }

        switch unpackedWireFormat {
        case .fixed32, .fixed64:
            let elements =
                isPacked
                ? try reader.nextLengthDelimitedSlice()
                : try reader.nextFixedWidthSlice(byteCount: unpackedWireFormat == .fixed32 ? 4 : 8)
            // An empty packed slice contributes no elements, so it must not mark the field as
            // present.
            guard elements.count > 0 else { return true }
            try appendFixedWidthValues(from: elements, to: slot)

        default:
            guard isPacked else {
                try appendVarintValues(from: &reader, to: slot, isPacked: false, count: 1)
                return true
            }
            let elements = try reader.nextLengthDelimitedSlice()
            // An empty packed slice contributes no elements, so it must not mark the field as
            // present.
            guard let elementsPointer = elements.baseAddress, elements.count > 0 else { return true }
            // Recursion budget is irrelevant here because we should never recurse into groups or
            // messages here; they're not supported as packed fields.
            var elementsReader = WireFormatReader(buffer: elements, recursionBudget: 0)
            try appendVarintValues(
                from: &elementsReader,
                to: slot,
                isPacked: true,
                count: Varint.countVarintsInBuffer(start: elementsPointer, count: elements.count)
            )
        }
        return true
    }

    /// Appends the little-endian fixed-width values in the given non-empty buffer to the array value of the given
    /// `fixed32`, `sfixed32`, `float`, `fixed64`, `sfixed64`, or `double` field.
    private func appendFixedWidthValues(from elements: UnsafeRawBufferPointer, to slot: FieldSlot) throws {
        switch slot.field.rawFieldType {
        case .fixed32: try appendLittleEndianValues(from: elements, to: slot, as: UInt32.self)
        case .sfixed32: try appendLittleEndianValues(from: elements, to: slot, as: Int32.self)
        case .float: try appendLittleEndianValues(from: elements, to: slot, as: Float.self)
        case .fixed64: try appendLittleEndianValues(from: elements, to: slot, as: UInt64.self)
        case .sfixed64: try appendLittleEndianValues(from: elements, to: slot, as: Int64.self)
        default:
            assert(slot.field.rawFieldType == .double)
            try appendLittleEndianValues(from: elements, to: slot, as: Double.self)
        }
    }

    /// Copies the little-endian fixed-width values in the given non-empty buffer into the array value of the given
    /// field, initializing the array if necessary.
    ///
    /// The elements are copied as raw bytes (byte-swapping them in a single pass on big-endian platforms), so no
    /// per-type decoding is needed.
    @inline(never)
    private func appendLittleEndianValues<T: BitwiseCopyable>(
        from elements: UnsafeRawBufferPointer,
        to slot: FieldSlot,
        as type: T.Type
    ) throws {
        let size = MemoryLayout<T>.size
        // A partial trailing element means that the data was truncated. Check this before touching
        // the field so that it is never marked present with an empty array.
        guard elements.count % size == 0 else {
            throw BinaryDecodingError.truncated
        }
        let count = elements.count / size

        switch slot {
        case .field(let field):
            withArrayMarkingPresent(for: field, as: T.self) { array in
                Self.appendLittleEndianValues(from: elements, count: count, to: &array)
            }
        case .extensionField(let ext, let storage):
            Self.withExtensionArray(for: ext, in: storage, as: T.self) { array in
                Self.appendLittleEndianValues(from: elements, count: count, to: &array)
            }
        }
    }

    private static func appendLittleEndianValues<T: BitwiseCopyable>(
        from elements: UnsafeRawBufferPointer,
        count: Int,
        to array: inout [T]
    ) {
        let size = MemoryLayout<T>.size
        if count == 1 {
            // Load the element as a little-endian integer of the same width and reinterpret its
            // bytes as `T`. On little-endian platforms this folds into a single load; on big-endian
            // platforms it is a single byte swap.
            let value =
                size == 4
                ? withUnsafeBytes(of: UInt32(littleEndian: elements.loadUnaligned(as: UInt32.self))) {
                    $0.load(as: T.self)
                }
                : withUnsafeBytes(of: UInt64(littleEndian: elements.loadUnaligned(as: UInt64.self))) {
                    $0.load(as: T.self)
                }
            array.append(value)
            return
        }

        let newValues = [T](unsafeUninitializedCapacity: count) { buffer, initializedCount in
            Self.copyLittleEndianFixedWidthValues(
                from: elements,
                to: UnsafeMutableRawBufferPointer(buffer),
                elementSize: size
            )
            initializedCount = count
        }
        // For the first chunk, the new array has exactly the right capacity. Later chunks of a
        // field split across many chunks are appended, which grows the array geometrically and
        // keeps decoding linear.
        if array.isEmpty {
            array = newValues
        } else {
            array.append(contentsOf: newValues)
        }
    }

    /// Copies the little-endian 4- or 8-byte values in `source` into `destination` in native byte order.
    ///
    /// On little-endian platforms this is a single memory copy. On big-endian platforms each value is loaded as a
    /// little-endian integer and stored once, so the bytes are swapped in a single pass instead of being copied and
    /// then reversed in place.
    private static func copyLittleEndianFixedWidthValues(
        from source: UnsafeRawBufferPointer,
        to destination: UnsafeMutableRawBufferPointer,
        elementSize: Int
    ) {
        #if _endian(little)
        destination.copyMemory(from: source)
        #else
        var offset = 0
        while offset < source.count {
            if elementSize == 4 {
                let value = UInt32(littleEndian: source.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                destination.storeBytes(of: value, toByteOffset: offset, as: UInt32.self)
            } else {
                let value = UInt64(littleEndian: source.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
                destination.storeBytes(of: value, toByteOffset: offset, as: UInt64.self)
            }
            offset += elementSize
        }
        #endif
    }

    /// Reads varints from the reader and appends them to the array value of the given `bool`, `int32`, `sint32`,
    /// `uint32`, `int64`, `sint64`, or `uint64` field.
    ///
    /// - Parameters:
    ///   - reader: The reader from which the values should be read.
    ///   - slot: The field being decoded.
    ///   - isPacked: If true, the reader covers only the packed elements and is read to the end; otherwise, a single
    ///     value is read.
    ///   - count: The number of elements expected, used to reserve capacity.
    private func appendVarintValues(
        from reader: inout WireFormatReader,
        to slot: FieldSlot,
        isPacked: Bool,
        count: Int
    ) throws {
        switch slot.field.rawFieldType {
        case .bool:
            try appendBoolValues(from: &reader, to: slot, isPacked: isPacked, count: count)
        case .int32:
            try appendIntegerValues(from: &reader, to: slot, isPacked: isPacked, count: count, as: Int32.self)
        case .sint32:
            try appendIntegerValues(
                from: &reader,
                to: slot,
                isPacked: isPacked,
                count: count,
                zigZag: true,
                as: Int32.self
            )
        case .uint32:
            try appendIntegerValues(from: &reader, to: slot, isPacked: isPacked, count: count, as: UInt32.self)
        case .int64:
            try appendIntegerValues(from: &reader, to: slot, isPacked: isPacked, count: count, as: Int64.self)
        case .sint64:
            try appendIntegerValues(
                from: &reader,
                to: slot,
                isPacked: isPacked,
                count: count,
                zigZag: true,
                as: Int64.self
            )
        default:
            assert(slot.field.rawFieldType == .uint64)
            try appendIntegerValues(from: &reader, to: slot, isPacked: isPacked, count: count, as: UInt64.self)
        }
    }

    /// Reads varints from the reader and appends them to the array value of the given integer field.
    ///
    /// Values that are larger than fit into `T` are not an error; they are truncated. If `zigZag` is true, the
    /// (truncated) values are ZigZag-decoded.
    @inline(never)
    private func appendIntegerValues<T: FixedWidthInteger & BitwiseCopyable>(
        from reader: inout WireFormatReader,
        to slot: FieldSlot,
        isPacked: Bool,
        count: Int,
        zigZag: Bool = false,
        as type: T.Type
    ) throws {
        // Read the first value before touching the field so that a decoding error never leaves it
        // marked present with an empty array.
        let firstRaw = try reader.nextVarint()
        switch slot {
        case .field(let field):
            try withArrayMarkingPresent(for: field, as: T.self) { array in
                try Self.appendIntegerValues(
                    from: &reader,
                    firstRaw: firstRaw,
                    isPacked: isPacked,
                    count: count,
                    zigZag: zigZag,
                    to: &array
                )
            }
        case .extensionField(let ext, let storage):
            try Self.withExtensionArray(for: ext, in: storage, as: T.self) { array in
                try Self.appendIntegerValues(
                    from: &reader,
                    firstRaw: firstRaw,
                    isPacked: isPacked,
                    count: count,
                    zigZag: zigZag,
                    to: &array
                )
            }
        }
    }

    @inline(never)
    private static func appendIntegerValues<T: FixedWidthInteger & BitwiseCopyable>(
        from reader: inout WireFormatReader,
        firstRaw: UInt64,
        isPacked: Bool,
        count: Int,
        zigZag: Bool,
        to array: inout [T]
    ) throws {
        @inline(__always) func decode(_ rawValue: UInt64) -> T {
            let bits = T.Magnitude(truncatingIfNeeded: rawValue)
            return T(truncatingIfNeeded: zigZag ? (bits >> 1) ^ (0 &- (bits & 1)) : bits)
        }

        // Only reserve for the first chunk; see `appendLittleEndianValues`.
        if isPacked && array.isEmpty {
            array.reserveCapacity(count)
        }
        array.append(decode(firstRaw))
        while isPacked && reader.hasAvailableData {
            array.append(decode(try reader.nextVarint()))
        }
    }

    /// Reads varints from the reader and appends them to the array value of the given `bool` field.
    @inline(never)
    private func appendBoolValues(
        from reader: inout WireFormatReader,
        to slot: FieldSlot,
        isPacked: Bool,
        count: Int
    ) throws {
        // Read the first value before touching the field so that a decoding error never leaves it
        // marked present with an empty array.
        let first = try reader.nextVarint() != 0
        switch slot {
        case .field(let field):
            try withArrayMarkingPresent(for: field, as: Bool.self) { array in
                try Self.appendBoolValues(
                    from: &reader,
                    first: first,
                    isPacked: isPacked,
                    count: count,
                    to: &array
                )
            }
        case .extensionField(let ext, let storage):
            try Self.withExtensionArray(for: ext, in: storage, as: Bool.self) { array in
                try Self.appendBoolValues(
                    from: &reader,
                    first: first,
                    isPacked: isPacked,
                    count: count,
                    to: &array
                )
            }
        }
    }

    @inline(never)
    private static func appendBoolValues(
        from reader: inout WireFormatReader,
        first: Bool,
        isPacked: Bool,
        count: Int,
        to array: inout [Bool]
    ) throws {
        // Only reserve for the first chunk; see `appendLittleEndianValues`.
        if isPacked && array.isEmpty {
            array.reserveCapacity(count)
        }
        array.append(first)
        while isPacked && reader.hasAvailableData {
            array.append(try reader.nextVarint() != 0)
        }
    }

    /// Invokes `body` with mutable access to the array stored for a repeated extension field, inserting an empty array
    /// if absent.
    private static func withExtensionArray<T>(
        for ext: ExtensionSchema,
        in storage: RareStorage,
        as type: T.Type,
        _ body: (inout [T]) throws -> Void
    ) rethrows {
        try storage.withMutableStoredValue(
            for: ext,
            insertingIfAbsent: { ExtensionValueStorage(schema: ext, value: [T]()) },
            body: { value in
                try value.withUnsafeMutablePointerToValue(as: [T].self) { pointer in
                    try body(&pointer.pointee)
                }
            }
        )
    }

    /// Calls `body` with a mutable reference to the array value of the given regular repeated field, initializing it to
    /// an empty array and marking the field present if it was not already present.
    ///
    /// The caller must append at least one element to the array.
    private func withArrayMarkingPresent<T>(
        for field: MessageSchema.Field,
        as type: T.Type,
        _ body: (inout [T]) throws -> Void
    ) rethrows {
        assert(!slotsArePreinitialized)
        let pointer = rawPointer(for: field).bindMemory(to: [T].self, capacity: 1)
        if !isPresent(field) {
            pointer.initialize(to: [])
            markArrayFieldPresent(field)
        }
        try body(&pointer.pointee)
    }

    /// Marks the given repeated field as present after its array has been initialized.
    private func markArrayFieldPresent(_ field: MessageSchema.Field) {
        let presence = withSchema { $0.presence(of: field) }
        switch presence {
        case .hasBit(let hasByteOffset, let hasMask):
            _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
        case .oneOfMember(let oneofOffset):
            _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
        }
    }

    /// Updates the value of the given field by reading the next varint from the reader and treating it as the raw value
    /// of that enum field.
    ///
    /// This method handles both the singular case (by setting the field) and the repeated unpacked case (by appending
    /// to it).
    private func updateEnumValue(
        of slot: FieldSlot,
        from reader: inout WireFormatReader,
        fieldNumber: Int,
        isRepeated: Bool,
        discardUnknownFields: Bool,
        flags: inout DecodingFlags
    ) throws {
        // Read a single raw value from the wire.
        let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: try reader.nextVarint()))
        guard enumSchema(for: slot).isValidValue(rawValue) else {
            if withSchema({ $0.extensibilityMode == .mapEntry }) {
                // Record the unknown value and keep reading the rest of the entry so trailing
                // bytes are still validated. Leave the flag sticky so a later known value in the
                // same entry does not clear it.
                flags.insert(.hasUnknownMapEntryEnum)
                return
            }
            guard !discardUnknownFields else { return }

            // Serialize the invalid values into a binary blob that will be passed as a single
            // varint field into unknown fields. This includes cases where the enum schema is not
            // found (i.e., it was weak-linked and the linker dropped it).
            //
            // Note that because we've already read the value, we have to put it into unknown fields
            // ourselves. The `decodeUnknownField` flow assumes that we've only read the tag and
            // are positioned at the beginning of the value.
            let fieldTag = FieldTag(fieldNumber: fieldNumber, wireFormat: .varint)
            // A field tag (up to 5 bytes) and signed varint value (up to 10 bytes) always fit in 16 bytes.
            withUnsafeTemporaryAllocation(byteCount: 16, alignment: 1) { buffer in
                let base = buffer.baseAddress!
                var ptr = Varint.encode(fieldTag.rawValue, to: base)
                ptr = Varint.encode(Int64(rawValue), to: ptr)
                rareStorageForUnknownField(in: slot).unknownFields.append(
                    protobufBytes: UnsafeRawBufferPointer(start: base, count: base.distance(to: ptr))
                )
            }
            return
        }

        if isRepeated {
            appendEnumValue(withRawValue: rawValue, to: slot)
        } else {
            updateValue(of: slot, to: rawValue)
        }
    }

    /// Appends either a single enum value or multiple packed values to the array value of the given field, depending on
    /// the wire format of the corresponding tag.
    ///
    /// - Parameters:
    ///   - reader: The reader from which the values to append should be read.
    ///   - slot: The field being decoded.
    ///   - tag: The tag that was read from the wire.
    private func appendPackedEnumValues(
        from reader: inout WireFormatReader,
        to slot: FieldSlot,
        fieldNumber: Int,
        discardUnknownFields: Bool
    ) throws {
        assert(slot.field.rawFieldType == .enum, "Internal error: should only be called for enum fields")

        let elementsBuffer = try reader.nextLengthDelimitedSlice()
        guard elementsBuffer.baseAddress != nil, elementsBuffer.count > 0 else {
            return
        }

        // If we see any invalid values during decode them, save them here so we can write them
        // into unknown fields at the end.
        var invalidValues: [Int32] = []

        let resolvedEnumSchema = enumSchema(for: slot)

        // Recursion budget is irrelevant here because we're only reading enums.
        var elementsReader = WireFormatReader(buffer: elementsBuffer, recursionBudget: 0)
        while elementsReader.hasAvailableData {
            let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: try elementsReader.nextVarint()))

            // Keep track of all invalid values, including those from enums that were weak-linked
            // but dropped by the linker.
            if resolvedEnumSchema.isValidValue(rawValue) {
                appendEnumValue(withRawValue: rawValue, to: slot)
            } else if !discardUnknownFields {
                invalidValues.append(rawValue)
            }
        }

        // If there were no invalid values, or if we're discarding them, there's nothing more to do.
        guard !invalidValues.isEmpty else { return }

        // Serialize all of the invalid values into a binary blob that will be passed as a
        // single length-delimited field into unknown fields.
        //
        // Note that because we've already read the values, we have to put them into unknown fields
        // ourselves. The `decodeUnknownField` flow assumes that we've only read the tag and
        // are positioned at the beginning of the value.
        let fieldTag = FieldTag(fieldNumber: fieldNumber, wireFormat: .lengthDelimited)
        let bodySize = invalidValues.reduce(0) { $0 + Varint.encodedSize(of: Int64($1)) }
        let fieldSize = fieldTag.encodedSize + Varint.encodedSize(of: Int64(bodySize)) + bodySize
        var field = Data(count: fieldSize)
        field.withUnsafeMutableBytes { body in
            let base = body.baseAddress!
            var ptr = Varint.encode(fieldTag.rawValue, to: base)
            ptr = Varint.encode(Int64(bodySize), to: ptr)
            for value in invalidValues {
                ptr = Varint.encode(Int64(value), to: ptr)
            }
            assert(base.distance(to: ptr) == fieldSize)
            rareStorageForUnknownField(in: slot).unknownFields.append(protobufBytes: UnsafeRawBufferPointer(body))
        }
    }

    /// Decodes the next field in the reader as an unknown field.
    ///
    /// - Parameters:
    ///   - reader: The `WireFormatReader` from which to read the next field.
    ///   - tag: The tag representing the current field that was just read from the reader.
    ///   - discard: If true, the field's data should be skipped. Otherwise, it will be stored in the unknown fields
    ///     storage.
    /// - Throws: `BinaryDecodingError` if an error occurred while reading from the buffer.
    private func decodeUnknownField(from reader: inout WireFormatReader, tag: FieldTag, discard: Bool) throws {
        let slice = try reader.sliceBySkippingField(tag: tag)
        if !discard {
            uniqueRareStorage().unknownFields.append(protobufBytes: slice)
        }
    }

    /// Decodes a message set item from the reader.
    ///
    /// Message set items are encoded as a group with tag 1, containing:
    /// - Tag 2 (varint): type_id (field number of the extension)
    /// - Tag 3 (length-delimited): message (the extension value)
    private func decodeMessageSetItem(
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws -> Bool {
        // This is loosely based on the C++:
        //   ExtensionSet::ParseMessageSetItem()
        //   WireFormat::ParseAndMergeMessageSetItem()
        // And more implementation seem to draw from:
        //   upb_Decoder_DecodeMessageSetItem()

        var extensionSchema: ExtensionSchema?
        var messageBytes: UnsafeRawBufferPointer?
        // `withReaderForNextGroup` always advances the reader to wherever the closure stopped, so
        // run it on a copy and only commit the new position once the whole group was consumed.
        // When returning false, `reader` must still point at the start of the group so the caller
        // can skip all of it.
        var groupReader = reader
        let success = try groupReader.withReaderForNextGroup(
            withFieldNumber: KnownField.messageSetItem.number
        ) { subReader in
            while subReader.hasAvailableData {
                let subTag = try subReader.nextTag()
                guard subTag.wireFormat != .endGroup else {
                    break
                }

                switch UInt32(subTag.fieldNumber) {
                case KnownField.messageSetTypeID.number:
                    guard subTag.wireFormat == .varint else {
                        return false
                    }
                    let typeID = UInt32(truncatingIfNeeded: try subReader.nextVarint())
                    if extensionSchema != nil {
                        // Only keep the first type ID we see.
                        break
                    }
                    extensionSchema = withSchema {
                        extensions?[fieldNumber: typeID, in: $0]
                    }
                    if extensionSchema == nil {
                        return false
                    }

                case KnownField.messageSetMessage.number:
                    guard subTag.wireFormat == .lengthDelimited else {
                        return false
                    }
                    let value = try subReader.nextLengthDelimitedSlice()
                    if messageBytes == nil {
                        // Only keep the first message we see.
                        messageBytes = value
                    }

                default:
                    try decodeUnknownField(from: &subReader, tag: subTag, discard: true)
                }
            }
            if subReader.isTrackingGroup {
                throw BinaryDecodingError.truncated
            }
            return true
        }
        guard success else {
            // If this was not a well-formed group or the type ID did not correspond to
            // a known extension, return false so that the caller can put the entire
            // group into unknown fields.
            return false
        }
        reader = groupReader

        guard let extensionSchema, let messageBytes else {
            // If we didn't get both a type ID and a message, silently drop it.
            // (This is not considered a failure.)
            return true
        }

        // The extension payload is a message nested inside this one, so it costs one unit of the
        // recursion budget just like a regular message field or extension would. (The group that
        // wraps the item is not counted as a separate message.)
        guard reader.recursionBudget > 1 else {
            throw BinaryDecodingError.messageDepthLimit
        }
        var subReader = WireFormatReader(buffer: messageBytes, recursionBudget: reader.recursionBudget &- 1)
        try withUnsafeMutablePointer(to: &subReader) { readerPtr in
            try withUnsafeMutablePointer(to: &flags) { flagsPtr in
                var ctx = BinarySubmessageContext(
                    reader: readerPtr,
                    extensions: extensions,
                    options: options,
                    flags: flagsPtr,
                    groupFieldNumber: 0
                )
                withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                    uniqueRareStorage().visitMutableSingularMessageField(
                        extensionSchema,
                        context: UnsafeMutableRawPointer(ctxPtr),
                        visitor: { subView, rawCtx in
                            let c = rawCtx.assumingMemoryBound(to: BinarySubmessageContext.self)
                            do {
                                try subView.pointee.merge(
                                    byReadingFrom: &c.pointee.reader.pointee,
                                    extensions: c.pointee.extensions,
                                    options: c.pointee.options,
                                    flags: &c.pointee.flags.pointee
                                )
                                return true
                            } catch {
                                c.pointee.error = error
                                return false
                            }
                        }
                    )
                }
                if let error = ctx.error { throw error }
            }
        }
        return true
    }
}

// MARK: - Field slots

extension MutableMessageStorageView {
    /// The storage slot into which a binary-decoded field value is written: either a regular field of this message or
    /// an extension field.
    ///
    /// Regular fields and extension fields share the same field-level decoding logic. The methods below only differ in
    /// how they store the decoded value: regular fields are stored in this message's buffer and track their presence,
    /// while extension fields are inserted into the extension storage.
    private enum FieldSlot {
        /// A regular field of this message.
        case field(MessageSchema.Field)

        /// An extension field, stored in the given extension storage.
        case extensionField(ExtensionSchema, RareStorage)

        /// The field being decoded.
        var field: MessageSchema.Field {
            switch self {
            case .field(let field): return field
            case .extensionField(let ext, _): return ext.field
            }
        }
    }

    /// Returns a uniquely owned `RareStorage` for recording an unknown field encountered while decoding `slot`.
    ///
    /// For `.extensionField`, `decodeNextField` already obtained a uniquely referenced `RareStorage` and stored it
    /// inside `slot`; calling `uniqueRareStorage()` again while `slot` holds that strong reference would see a refcount
    /// of 2 and trigger an unnecessary deep copy on every unknown enum value.
    private func rareStorageForUnknownField(in slot: FieldSlot) -> RareStorage {
        switch slot {
        case .field: return uniqueRareStorage()
        case .extensionField(_, let storage): return storage
        }
    }

    /// Updates the `Bool` value of the given singular field.
    private func updateValue(of slot: FieldSlot, to newValue: Bool) {
        switch slot {
        case .field(let field): updateValue(of: field, to: newValue)
        case .extensionField(let ext, let storage): storage.updateValue(of: ext, to: newValue)
        }
    }

    /// Updates the `Int32` value of the given singular field.
    private func updateValue(of slot: FieldSlot, to newValue: Int32) {
        switch slot {
        case .field(let field): updateValue(of: field, to: newValue)
        case .extensionField(let ext, let storage): storage.updateValue(of: ext, to: newValue)
        }
    }

    /// Updates the `String` value of the given singular field.
    private func updateValue(of slot: FieldSlot, to newValue: String) {
        switch slot {
        case .field(let field): updateValue(of: field, to: newValue)
        case .extensionField(let ext, let storage): storage.updateValue(of: ext, to: newValue)
        }
    }

    /// Updates the `Data` value of the given singular field.
    private func updateValue(of slot: FieldSlot, to newValue: Data) {
        switch slot {
        case .field(let field): updateValue(of: field, to: newValue)
        case .extensionField(let ext, let storage): storage.updateValue(of: ext, to: newValue)
        }
    }

    /// Appends the given value to the given repeated field, initializing it if necessary.
    private func appendValue<T>(_ value: T, to slot: FieldSlot) {
        switch slot {
        case .field(let field): appendValue(value, to: field)
        case .extensionField(let ext, let storage): storage.appendValue(value, to: ext)
        }
    }

    /// Returns the enum schema of the given enum field.
    private func enumSchema(for slot: FieldSlot) -> EnumSchema {
        switch slot {
        case .field(let field): return enumSchema(for: field)
        case .extensionField(let ext, _): return ext.enumSchema
        }
    }

    /// Appends a new element with the given raw value to the given repeated enum field.
    private func appendEnumValue(withRawValue rawValue: Int32, to slot: FieldSlot) {
        switch slot {
        case .field(let field): appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: field)
        case .extensionField(let ext, let storage):
            storage.appendEnumValue(withRawValue: rawValue, toRepeatedEnumField: ext)
        }
    }

    /// Decodes a singular submessage or group into `slot`, using a low-stack direct `MessageStorage` path for
    /// heap-backed regular fields so deeply nested messages stay well within tight worker-thread stacks.
    private func decodeSingularSubmessage(
        into slot: FieldSlot,
        groupFieldNumber: UInt32?,
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws {
        if case .field(let field) = slot {
            let submessageSchema = messageSchema(for: field)
            if submessageSchema.isHeapBacked {
                let pointer = rawPointer(for: field)
                let wasPresent = isPresent(field)
                let slotPtr = pointer.bindMemory(to: MessageStorage.self, capacity: 1)
                let subStorage: MessageStorage
                if !wasPresent {
                    subStorage = MessageStorage.create(schema: submessageSchema)
                    slotPtr.initialize(to: subStorage)
                } else {
                    MessageStorage.ensureUnique(&slotPtr.pointee)
                    subStorage = slotPtr.pointee
                }
                let subView = subStorage.makeUniqueMutableStorageView()
                do {
                    if let groupFieldNumber {
                        try reader.withReaderForNextGroup(withFieldNumber: groupFieldNumber) { subReader in
                            try subView.merge(
                                byReadingFrom: &subReader,
                                extensions: extensions,
                                options: options,
                                flags: &flags
                            )
                        }
                    } else {
                        try reader.withReaderForNextLengthDelimitedSlice { subReader in
                            try subView.merge(
                                byReadingFrom: &subReader,
                                extensions: extensions,
                                options: options,
                                flags: &flags
                            )
                        }
                    }
                } catch {
                    if !wasPresent {
                        slotPtr.deinitialize(count: 1)
                        zeroOut(pointer: pointer, count: MemoryLayout<UnsafeRawPointer>.stride)
                    }
                    throw error
                }
                if !wasPresent {
                    switch withSchema({ $0.presence(of: field) }) {
                    case .hasBit(let hasByteOffset, let hasMask):
                        _ = updatePresence(hasBit: (hasByteOffset, hasMask), willBeSet: true)
                    case .oneOfMember(let oneofOffset):
                        clearPopulatedOneofMember(at: oneofOffset)
                        _ = updatePopulatedOneofMember((oneofOffset, field.fieldNumber))
                    }
                }
                return
            }
        }
        try decodeSingularSubmessageViaVisitor(
            into: slot,
            groupFieldNumber: groupFieldNumber,
            from: &reader,
            extensions: extensions,
            options: options,
            flags: &flags
        )
    }

    @inline(never)
    private func decodeSingularSubmessageViaVisitor(
        into slot: FieldSlot,
        groupFieldNumber: UInt32?,
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws {
        try withUnsafeMutablePointer(to: &reader) { readerPtr in
            try withUnsafeMutablePointer(to: &flags) { flagsPtr in
                var ctx = BinarySubmessageContext(
                    reader: readerPtr,
                    extensions: extensions,
                    options: options,
                    flags: flagsPtr,
                    groupFieldNumber: groupFieldNumber ?? 0
                )
                withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                    if groupFieldNumber != nil {
                        visitMutableSingular(
                            slot,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: { subView, rawCtx in
                                let c = rawCtx.assumingMemoryBound(to: BinarySubmessageContext.self)
                                do {
                                    try c.pointee.reader.pointee.withReaderForNextGroup(
                                        withFieldNumber: c.pointee.groupFieldNumber
                                    ) { subReader in
                                        try subView.pointee.merge(
                                            byReadingFrom: &subReader,
                                            extensions: c.pointee.extensions,
                                            options: c.pointee.options,
                                            flags: &c.pointee.flags.pointee
                                        )
                                    }
                                    return true
                                } catch {
                                    c.pointee.error = error
                                    return false
                                }
                            }
                        )
                    } else {
                        visitMutableSingular(
                            slot,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: { subView, rawCtx in
                                let c = rawCtx.assumingMemoryBound(to: BinarySubmessageContext.self)
                                do {
                                    try c.pointee.reader.pointee.withReaderForNextLengthDelimitedSlice { subReader in
                                        try subView.pointee.merge(
                                            byReadingFrom: &subReader,
                                            extensions: c.pointee.extensions,
                                            options: c.pointee.options,
                                            flags: &c.pointee.flags.pointee
                                        )
                                    }
                                    return true
                                } catch {
                                    c.pointee.error = error
                                    return false
                                }
                            }
                        )
                    }
                }
                if let error = ctx.error { throw error }
            }
        }
    }

    /// Decodes a repeated submessage or group element into `slot`, using a low-stack direct `MessageStorage` path for
    /// heap-backed regular fields.
    private func decodeRepeatedSubmessage(
        into slot: FieldSlot,
        groupFieldNumber: UInt32?,
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws {
        if case .field(let field) = slot,
            let heapStorage = appendUniqueHeapStorage(toRepeatedMessageField: field)
        {
            let subView = heapStorage._withUnsafeGuaranteedRef { $0.makeUniqueMutableStorageView() }
            if let groupFieldNumber {
                try reader.withReaderForNextGroup(withFieldNumber: groupFieldNumber) { subReader in
                    try subView.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        flags: &flags
                    )
                }
            } else {
                try reader.withReaderForNextLengthDelimitedSlice { subReader in
                    try subView.merge(
                        byReadingFrom: &subReader,
                        extensions: extensions,
                        options: options,
                        flags: &flags
                    )
                }
            }
            return
        }
        try decodeRepeatedSubmessageViaVisitor(
            into: slot,
            groupFieldNumber: groupFieldNumber,
            from: &reader,
            extensions: extensions,
            options: options,
            flags: &flags
        )
    }

    @inline(never)
    private func decodeRepeatedSubmessageViaVisitor(
        into slot: FieldSlot,
        groupFieldNumber: UInt32?,
        from reader: inout WireFormatReader,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        flags: inout DecodingFlags
    ) throws {
        try withUnsafeMutablePointer(to: &reader) { readerPtr in
            try withUnsafeMutablePointer(to: &flags) { flagsPtr in
                var ctx = BinarySubmessageContext(
                    reader: readerPtr,
                    extensions: extensions,
                    options: options,
                    flags: flagsPtr,
                    groupFieldNumber: groupFieldNumber ?? 0
                )
                withUnsafeMutablePointer(to: &ctx) { ctxPtr in
                    if groupFieldNumber != nil {
                        visitNewlyAppendedRepeated(
                            slot,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: { subView, rawCtx in
                                let c = rawCtx.assumingMemoryBound(to: BinarySubmessageContext.self)
                                do {
                                    try c.pointee.reader.pointee.withReaderForNextGroup(
                                        withFieldNumber: c.pointee.groupFieldNumber
                                    ) { subReader in
                                        try subView.pointee.merge(
                                            byReadingFrom: &subReader,
                                            extensions: c.pointee.extensions,
                                            options: c.pointee.options,
                                            flags: &c.pointee.flags.pointee
                                        )
                                    }
                                    return true
                                } catch {
                                    c.pointee.error = error
                                    return false
                                }
                            }
                        )
                    } else {
                        visitNewlyAppendedRepeated(
                            slot,
                            context: UnsafeMutableRawPointer(ctxPtr),
                            visitor: { subView, rawCtx in
                                let c = rawCtx.assumingMemoryBound(to: BinarySubmessageContext.self)
                                do {
                                    try c.pointee.reader.pointee.withReaderForNextLengthDelimitedSlice { subReader in
                                        try subView.pointee.merge(
                                            byReadingFrom: &subReader,
                                            extensions: c.pointee.extensions,
                                            options: c.pointee.options,
                                            flags: &c.pointee.flags.pointee
                                        )
                                    }
                                    return true
                                } catch {
                                    c.pointee.error = error
                                    return false
                                }
                            }
                        )
                    }
                }
                if let error = ctx.error { throw error }
            }
        }
    }

    /// Visits the mutable storage view of the given singular message or group field, initializing it if necessary.
    private func visitMutableSingular(
        _ slot: FieldSlot,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        switch slot {
        case .field(let field):
            visitMutableSingularMessageField(field, context: context, visitor: visitor)
        case .extensionField(let ext, let storage):
            storage.visitMutableSingularMessageField(ext, context: context, visitor: visitor)
        }
    }

    /// Appends a new element to the given repeated message or group field and visits its mutable view.
    private func visitNewlyAppendedRepeated(
        _ slot: FieldSlot,
        context: UnsafeMutableRawPointer,
        visitor: MessageWitnessOperation.MutableStorageViewVisitor
    ) {
        switch slot {
        case .field(let field):
            visitNewlyAppendedRepeatedMessageElement(in: field, context: context, visitor: visitor)
        case .extensionField(let ext, let storage):
            storage.visitNewlyAppendedRepeatedMessageElement(in: ext, context: context, visitor: visitor)
        }
    }
}
