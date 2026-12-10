// Sources/SwiftProtobuf/ReflectionTable.swift - Reflection data table
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Manages access to the reflection data for a message or enum (its names and
/// default values).
///
// -----------------------------------------------------------------------------

/// Provides access to the reflection data embedded in a generated message or enum.
///
/// ## Reflection Table Layout
///
/// Unlike the message and enum schemas, which use a base-128 encoding to allow them to be packed
/// into UTF-8 `StaticString`s, reflection tables are packed *after* being compressed. This means
/// that the uncompressed table layout, which is described below, can use standard little-endian
/// fixed-size integers.
///
/// The reflection table consists of a sequence of sections. The first 4 bytes of the table contain
/// the offset to the next section (Section 1).
///
/// ### Global Layout
///
/// To support future extensions without breaking ABI, the layout is divided into sections. Each
/// section starts with a 4-byte little-endian integer indicating the offset to the next section.
/// It is possible for a section to be empty (the offset to the next section will simply be the
/// current offset + 4). All sections are 4-byte aligned.
///
/// ```
/// +-------------------+
/// | Bytes 0-3         |
/// | Offset to Sec 1   |
/// +-------------------+
/// | Section 0 Data    |
/// | ...               |
/// +-------------------+
/// | Section 1 Header  |
/// | (Offset to Sec 2) |
/// +-------------------+
/// | Section 1 Data    |
/// | ...               |
/// +-------------------+
/// ```
///
/// ### Section 0 Layout
///
/// Section 0 contains the main reflection data (names and numbers). Offsets are all relative to the
/// beginning of the section.
///
/// ```
/// +---------------------+---------------------+------------------+---------------------+-----------------+
/// | Bytes 0-1           | Bytes 2-3           | Bytes 4-5        | Bytes 6-7           | Bytes 8...      |
/// | Distinct JSON count | Reserved name count | Proto name count | Distinct text count | Tables and text |
/// +---------------------+---------------------+------------------+---------------------+-----------------+
/// ```
///
/// *   **Distinct JSON count**: The number of fields whose JSON names differ from their proto names.
/// *   **Reserved name count**: The number of reserved names.
/// *   **Proto name count**: The total count of entries in the proto name to number table.
/// *   **Distinct text count**: The number of group-like fields whose text format names (the name of
///     the message type) differ from their proto names.
///
/// Following the header are the tables and the name data blob:
///
/// *   **Field number to proto offset table** (size: `fieldCount * 8` bytes): A sequence of pairs of
///     `UInt32` values `[FieldNumber, TaggedProtoOffset]`. The low 30 bits of `TaggedProtoOffset`
///     are an offset into the name data blob. Bit 31 indicates whether the field has a distinct
///     JSON name (1) or not (0), and bit 30 indicates whether the field has a distinct text format
///     name (1) or not (0).
/// *   **Proto offset to field number table** (size: `protoNameTableCount * 8` bytes): A sequence
///     of pairs of `UInt32` values `[ProtoOffset, FieldNumber]`. This table is sorted by the string
///     value at `ProtoOffset` to allow binary search. Reserved names are also stored in this table,
///     with a field number of 0.
/// *   **JSON name offset to field number table** (size: `distinctJSONNameCount * 8` bytes): A
///     sequence of pairs of `UInt32` values `[JSONOffset, FieldNumber]`. This table is sorted by
///     the string value at `JSONOffset` to allow binary search.
/// *   **Group text name offset to field number table** (size: `distinctTextNameCount * 8` bytes):
///     A sequence of pairs of `UInt32` values `[TextOffset, FieldNumber]`. This table is sorted by
///     the string value at `TextOffset` to allow binary search.
/// *   **Name data blob**: A sequence of null-terminated UTF-8 strings containing the field names.
///     For each field, the proto name is followed by the JSON name (if distinct) and then the text
///     format name (if distinct).
///
/// ### Section 1 Layout
///
/// Section 1 contains reserved field numbers.
///
/// ```
/// +----------------------+---------------------+------------+
/// | Bytes 0-1            | Bytes 2-3           | Bytes 4... |
/// | Single element count | Multi-element count | Ranges     |
/// +----------------------+---------------------+------------+
/// ```
///
/// *   **Single element count**: The number of single-element reserved ranges.
/// *   **Multi element count**: The number of multi-element reserved ranges.
/// *   **Ranges**: The data area containing the reserved field numbers, split into two parts:
///     1. **Single-element ranges** (`singleCount * 4` bytes): A sequence of `UInt32` values
///        representing individual reserved field numbers.
///     2. **Multi-element ranges** (`multiCount * 8` bytes): A sequence of pairs of `UInt32`
///        values `[LowerBound, UpperBound]`. Each pair represents a range of reserved field
///        numbers from `LowerBound` (inclusive) up to `UpperBound` (exclusive).
package struct ReflectionTable: Sendable {
    /// The number of fields in the owning message.
    private let fieldCount: Int

    /// The raw reflection data for the message or enum.
    ///
    /// This data may come from a variety of sources: in the case of generated messages/enums, it is
    /// a compressed data blob that is uncompressed and cached on demand. For map entries, it is
    /// embedded directly into a static stored property. A future version of this library could
    /// support reflection by generating this from a descriptor provided by the client. In all
    /// cases, the data is immutable so passing around these tables should be a lightweight
    /// operation.
    private let data: [UInt8]

    /// Creates a new reflection table from the given raw data.
    package init(fieldCount: Int, data: [UInt8]) {
        self.fieldCount = fieldCount
        self.data = data
    }
}

// TODO: Add APIs to read default values.

/// The offset of the data in the first section of the reflection table (which is simply the first
/// byte after the initial `UInt32` offset to the next section).
private let firstSectionStart = MemoryLayout<UInt32>.size

/// Loads a little-endian `UInt16` from the given buffer at the specified offset.
@inline(__always)
private func loadUInt16(from bytes: UnsafeRawBufferPointer, at offset: Int) -> UInt16 {
    UInt16(littleEndian: bytes.load(fromByteOffset: offset, as: UInt16.self))
}

/// Loads a little-endian `UInt32` from the given buffer at the specified offset.
@inline(__always)
private func loadUInt32(from bytes: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
    UInt32(littleEndian: bytes.load(fromByteOffset: offset, as: UInt32.self))
}

/// The bit set in a tagged proto offset when the field or enum case has a JSON name that differs
/// from its proto name.
private let hasDistinctJSONNameTag: UInt32 = 0x8000_0000

/// The bit set in a tagged proto offset when the group-like field has a text format name that
/// differs from its proto name.
private let hasDistinctTextNameTag: UInt32 = 0x4000_0000

/// The bits of a tagged proto offset that hold the offset into the name data blob.
private let nameOffsetMask: UInt32 = 0x3fff_ffff

extension ReflectionTable {
    /// Returns the proto name for the given field number.
    package func protoName(forFieldNumber fieldNumber: UInt32) -> UTF8Name? {
        guard protoNameTableCount > 0 else { return nil }
        guard let taggedOffset = taggedProtoOffset(forFieldNumber: fieldNumber) else { return nil }
        return nthName(at: taggedOffset, skipping: 0)
    }

    /// Returns the text format name for the given field number.
    ///
    /// This is the name of the message type for group-like fields and the proto name for all other
    /// fields.
    package func textName(forFieldNumber fieldNumber: UInt32) -> UTF8Name? {
        guard protoNameTableCount > 0 else { return nil }
        guard let taggedOffset = taggedProtoOffset(forFieldNumber: fieldNumber) else { return nil }
        let skipping: Int
        if taggedOffset & hasDistinctTextNameTag == 0 {
            skipping = 0
        } else {
            // The text format name comes after the JSON name, if present.
            skipping = taggedOffset & hasDistinctJSONNameTag == 0 ? 1 : 2
        }
        return nthName(at: taggedOffset, skipping: skipping)
    }

    /// Returns the text name for the given enum case.
    package func textName(forEnumCase enumCase: Int32) -> UTF8Name? {
        textName(forFieldNumber: UInt32(bitPattern: enumCase))
    }

    /// Returns the JSON name for the given field number.
    package func jsonName(forFieldNumber fieldNumber: UInt32) -> UTF8Name? {
        guard protoNameTableCount > 0 else { return nil }
        guard let taggedOffset = taggedProtoOffset(forFieldNumber: fieldNumber) else { return nil }
        return nthName(at: taggedOffset, skipping: taggedOffset & hasDistinctJSONNameTag == 0 ? 0 : 1)
    }

    /// Returns the JSON name for the given enum case.
    package func jsonName(forEnumCase enumCase: Int32) -> UTF8Name? {
        jsonName(forFieldNumber: UInt32(bitPattern: enumCase))
    }

    /// Returns the field number with the given exact UTF-8 proto name.
    package func fieldNumber(forProtoName name: UTF8Name) -> UInt32? {
        let num = rawNumber(forProtoName: name)
        // We might hit a reserved name with a number of 0, so convert that to nil.
        return num == 0 ? nil : num
    }

    /// Returns the field number with the given proto name.
    package func fieldNumber(forProtoName name: String) -> UInt32? {
        let num = rawNumber(forProtoName: name)
        // We might hit a reserved name with a number of 0, so convert that to nil.
        return num == 0 ? nil : num
    }

    /// Returns the field number with the given text format name.
    ///
    /// Text format accepts the proto name of any field, as well as the name of the message type for
    /// group-like fields.
    private func fieldNumber(forTextName name: UTF8Name) -> UInt32? {
        // A reserved name has a number of 0. Group text names are checked even in that case, since
        // a reserved name may match the message type name of a group-like field (but never its
        // proto name).
        if let num = rawNumber(forProtoName: name), num != 0 {
            return num
        }
        return rawNumber(forGroupTextName: name)
    }

    /// Returns the field number with the given text format name.
    ///
    /// Text format accepts the proto name of any field, as well as the name of the message type for
    /// group-like fields.
    package func fieldNumber(forTextName name: String) -> UInt32? {
        UTF8Name.withTemporary(viewing: name) { fieldNumber(forTextName: $0) }
    }

    /// Returns the enum case with the given text name.
    package func enumCase(forTextName name: String) -> Int32? {
        rawNumber(forProtoName: name).map(Int32.init(bitPattern:))
    }

    /// Returns the field number with the given JSON name.
    ///
    /// JSON accepts the JSON name or the proto name of any field. If one field's JSON name is the
    /// same as another field's proto name, the JSON name takes precedence.
    package func fieldNumber(forJSONName name: String) -> UInt32? {
        let num = rawNumber(forJSONName: name) ?? rawNumber(forProtoName: name)
        // We might hit a reserved name with a number of 0, so convert that to nil.
        return num == 0 ? nil : num
    }

    /// Returns the enum case with the given JSON name.
    package func enumCase(forJSONName name: String) -> Int32? {
        guard let number = rawNumber(forJSONName: name) ?? rawNumber(forProtoName: name) else { return nil }
        return Int32(bitPattern: number)
    }
}

extension ReflectionTable {
    /// Returns true if the given field number is reserved.
    package func isNumberReserved(_ number: UInt32) -> Bool {
        // Use a linear search for now since the number of reserved fields is likely small and this
        // will only be hit if we see a field number we don't recognize in text format parsing. If
        // this ever shows up as a bottleneck, we can dynamically choose a binary search or linear
        // search based on a threshold in the future.
        precondition(data.count >= firstSectionStart, "malformed reflection data")
        let bounds = sectionBounds(forSection: 1)
        let sectionStart = bounds.start
        let sectionEnd = bounds.end

        // Fast path: Section is empty (no reserved numbers)
        guard sectionEnd != sectionStart else {
            return false
        }

        return data.withUnsafeBytes { bytes in
            let singleCount = Int(loadUInt16(from: bytes, at: sectionStart))
            let multiCount = Int(loadUInt16(from: bytes, at: sectionStart &+ MemoryLayout<UInt16>.size))
            let currentOffset = sectionStart &+ 2 &* MemoryLayout<UInt16>.size

            // Single-element ranges
            guard currentOffset &+ singleCount &* MemoryLayout<UInt32>.size <= sectionEnd else { return false }
            for i in 0..<singleCount {
                let offset = currentOffset &+ i &* MemoryLayout<UInt32>.size
                if loadUInt32(from: bytes, at: offset) == number {
                    return true
                }
            }

            // Multi-element ranges
            let multiStart = currentOffset &+ singleCount &* MemoryLayout<UInt32>.size
            guard multiStart &+ multiCount &* (2 &* MemoryLayout<UInt32>.size) <= sectionEnd else { return false }
            for i in 0..<multiCount {
                let offset = multiStart &+ i &* 2 &* MemoryLayout<UInt32>.size
                let lower = loadUInt32(from: bytes, at: offset)
                let upper = loadUInt32(from: bytes, at: offset &+ MemoryLayout<UInt32>.size)
                if number >= lower && number < upper {
                    return true
                }
            }

            return false
        }
    }

    /// Returns true if the given name is reserved.
    package func isNameReserved(_ name: String) -> Bool {
        guard reservedNameCount > 0 else { return false }
        return rawNumber(forProtoName: name) == 0
    }

    /// Returns the bounds of the given section.
    ///
    /// - Parameter index: The zero-based index of the section.
    /// - Returns: A tuple containing the start offset of the section data and the end offset.
    private func sectionBounds(forSection index: Int) -> (start: Int, end: Int) {
        precondition(index >= 0, "Invalid section index")

        return data.withUnsafeBytes { bytes in
            if index == 0 {
                let start = firstSectionStart
                let end = Int(loadUInt32(from: bytes, at: 0))
                return (start, end)
            }

            var currentOffset = 0  // Start at Section 1 header at byte 0
            for _ in 0..<index {
                currentOffset = Int(loadUInt32(from: bytes, at: currentOffset))
            }

            let start = currentOffset &+ MemoryLayout<UInt32>.size
            let end = Int(loadUInt32(from: bytes, at: currentOffset))
            return (start, end)
        }
    }
}

extension ReflectionTable {
    /// Returns the count of fields with distinct JSON names (i.e., that differ from
    /// their proto names).
    @inline(__always) @_alwaysEmitIntoClient
    private var distinctJSONNameCount: Int {
        data.withUnsafeBytes { bytes in
            Int(loadUInt16(from: bytes, at: firstSectionStart))
        }
    }

    /// Returns the count of reserved names.
    @inline(__always) @_alwaysEmitIntoClient
    private var reservedNameCount: Int {
        data.withUnsafeBytes { bytes in
            Int(loadUInt16(from: bytes, at: firstSectionStart &+ 2))
        }
    }

    /// Returns the total count of entries in the proto name to number table.
    @inline(__always) @_alwaysEmitIntoClient
    private var protoNameTableCount: Int {
        data.withUnsafeBytes { bytes in
            Int(loadUInt16(from: bytes, at: firstSectionStart &+ 4))
        }
    }

    /// Returns the count of group-like fields with distinct text format names (i.e., that differ
    /// from their proto names).
    @inline(__always) @_alwaysEmitIntoClient
    private var distinctTextNameCount: Int {
        data.withUnsafeBytes { bytes in
            Int(loadUInt16(from: bytes, at: firstSectionStart &+ 6))
        }
    }

    /// The offset of the proto name to number table within the reflection data.
    @inline(__always) @_alwaysEmitIntoClient
    private var protoNameTableOffset: Int {
        3 &* MemoryLayout<UInt32>.size
            &+ 2 &* fieldCount &* MemoryLayout<UInt32>.size
    }

    /// The offset of the JSON name to number table within the reflection data.
    @inline(__always) @_alwaysEmitIntoClient
    private var jsonNameTableOffset: Int {
        protoNameTableOffset
            &+ 2 &* protoNameTableCount &* MemoryLayout<UInt32>.size
    }

    /// The offset of the group text name to number table within the reflection data.
    @inline(__always) @_alwaysEmitIntoClient
    private var groupTextNameTableOffset: Int {
        jsonNameTableOffset
            &+ 2 &* distinctJSONNameCount &* MemoryLayout<UInt32>.size
    }

    /// The offset of the name table within the reflection data.
    @inline(__always) @_alwaysEmitIntoClient
    private var nameTableOffset: Int {
        groupTextNameTableOffset
            &+ 2 &* distinctTextNameCount &* MemoryLayout<UInt32>.size
    }

    /// Returns the field or enum case number associated with the given exact UTF-8 proto name.
    ///
    /// The returned number is 0 if the name is reserved.
    private func rawNumber(forProtoName name: UTF8Name) -> UInt32? {
        number(for: name, inTableStartingAt: protoNameTableOffset, count: protoNameTableCount)
    }

    /// Returns the field or enum case number associated with the given proto name.
    ///
    /// The returned number is 0 if the name is reserved.
    private func rawNumber(forProtoName name: String) -> UInt32? {
        number(for: name, inTableStartingAt: protoNameTableOffset, count: protoNameTableCount)
    }

    /// Returns the field or enum case number associated with the given JSON name.
    private func rawNumber(forJSONName name: String) -> UInt32? {
        number(for: name, inTableStartingAt: jsonNameTableOffset, count: distinctJSONNameCount)
    }

    /// Returns the field number associated with the given group text format name.
    private func rawNumber(forGroupTextName name: UTF8Name) -> UInt32? {
        let count = distinctTextNameCount
        guard count > 0 else { return nil }
        return number(for: name, inTableStartingAt: groupTextNameTableOffset, count: count)
    }

    /// Returns the offset of the proto name for the given field number.
    ///
    /// The returned offset is "tagged" so that bit 31 indicates whether the corresponding JSON name
    /// is distinct from the proto name and bit 30 indicates whether the corresponding text format
    /// name is distinct from the proto name (if a bit is 0, the name is the same as the proto name;
    /// if 1, it is different).
    private func taggedProtoOffset(forFieldNumber fieldNumber: UInt32) -> UInt32? {
        guard fieldCount > 0 else { return nil }
        let tableStart = 3 &* MemoryLayout<UInt32>.size
        return data.withUnsafeBytes { bytes in
            var low = 0
            var high = fieldCount &- 1

            while low <= high {
                let mid = (low &+ high) / 2
                let offset = tableStart &+ mid &* (2 &* MemoryLayout<UInt32>.size)
                let currentNumber = loadUInt32(from: bytes, at: offset)

                if currentNumber == fieldNumber {
                    return loadUInt32(from: bytes, at: offset &+ MemoryLayout<UInt32>.size)
                } else if currentNumber < fieldNumber {
                    low = mid &+ 1
                } else {
                    high = mid &- 1
                }
            }
            return nil
        }
    }

    /// Returns the field number for a name, looking in the given table.
    private func number(for name: String, inTableStartingAt tableStart: Int, count: Int) -> UInt32? {
        UTF8Name.withTemporary(viewing: name) {
            number(for: $0, inTableStartingAt: tableStart, count: count)
        }
    }

    /// Returns the field number for an exact UTF-8 name, looking in the given table.
    private func number(for name: UTF8Name, inTableStartingAt tableStart: Int, count: Int) -> UInt32? {
        guard count > 0 else { return nil }
        return data.withUnsafeBytes { bytes in
            var low = 0
            var high = count &- 1

            while low <= high {
                let mid = (low &+ high) / 2
                let entryOffset = tableStart &+ mid &* (2 &* MemoryLayout<UInt32>.size)
                let stringOffset = loadUInt32(from: bytes, at: entryOffset)

                let currentName = self.nthName(at: stringOffset, skipping: 0)
                let order = currentName.compareUTF8CodeUnits(to: name)
                if order == 0 {
                    return loadUInt32(from: bytes, at: entryOffset &+ MemoryLayout<UInt32>.size)
                } else if order < 0 {
                    low = mid &+ 1
                } else {
                    high = mid &- 1
                }
            }
            return nil
        }
    }

    /// Returns the string at the given offset in the name table, after skipping the given number of
    /// null-terminated strings.
    ///
    /// Any tag bits in `taggedOffset` are ignored. Skipped strings may be empty (for example, an
    /// empty custom JSON name).
    private func nthName(at taggedOffset: UInt32, skipping: Int) -> UTF8Name {
        let start = nameTableOffset &+ Int(taggedOffset & nameOffsetMask)
        return data.withUnsafeBytes { bytes in
            let base = bytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
            var p = base + start
            for _ in 0..<skipping {
                while p.pointee != 0 {
                    p += 1
                }
                p += 1  // Skip the null terminator of the previous string.
            }
            var count = 0
            while p[count] != 0 {
                count += 1
            }
            return UTF8Name(start: UnsafeRawPointer(p), count: count)
        }
    }
}

extension ReflectionTable {
    /// Guards decompression of reflection tables across all message and enum schemas.
    static let decompressionLock = Lock()

    /// The state of a reflection table reference, which is either the name of a symbol that can
    /// be dynamically resolved to obtain the compressed data, a pointer to compressed data that
    /// will be decompressed on demand, or an uncompressed `ReflectionTable`.
    enum State: @unchecked Sendable {
        #if canImport(Darwin)
        case unloaded(StaticString)
        #endif
        case compressed(UnsafeRawBufferPointer)
        case uncompressed(ReflectionTable)

        /// Returns the uncompressed reflection table, decompressing it if necessary and mutating
        /// self to hold the uncompressed table for future calls.
        mutating func decompressingIfNeeded(fieldCount: Int) -> ReflectionTable {
            switch self {
            case .uncompressed(let table):
                return table
            case .compressed(let buffer):
                let decompressed = ReflectionTable(
                    fieldCount: fieldCount,
                    data: Compression.decompress(buffer)
                )
                self = .uncompressed(decompressed)
                return decompressed
            #if canImport(Darwin)
            case .unloaded(let symbolName):
                // This is the only reference to `_protobuf_resolveReflection` in the library. If
                // reflection is used anywhere (i.e., this type and function are not dead-stripped),
                // that will transitively keep all of the other reflection support symbols alive so
                // that there is no risk of data loss if the concrete types are not otherwise used.
                guard let reflection = _protobuf_resolveReflection(named: symbolName) else {
                    preconditionFailure(
                        "Failed to resolve reflection data symbol '\(symbolName)'; this is a linker or generator bug"
                    )
                }
                precondition(
                    reflection.hasPointerRepresentation,
                    "The reflection string should have a pointer-based representation; this is a generator bug"
                )
                let decompressed = ReflectionTable(
                    fieldCount: fieldCount,
                    data: Compression.decompress(reflection.rawBufferPointer)
                )
                self = .uncompressed(decompressed)
                return decompressed
            #endif
            }
        }
    }

    /// The fixed reflection table for the pseudo-message used to represent map entries.
    package static let mapEntry = ReflectionTable(
        fieldCount: 2,
        data: [
            56, 0, 0, 0,  // Offset to Section 1
            0, 0,  // distinctJSONNameCount (0)
            0, 0,  // reservedNameCount (0)
            2, 0,  // protoNameTableCount (2)
            0, 0,  // distinctTextNameCount (0)
            // Field number to proto offset table
            1, 0, 0, 0,  // field 1
            0, 0, 0, 0,  // offset 0
            2, 0, 0, 0,  // field 2
            4, 0, 0, 0,  // offset 4
            // Proto offset to field number table (sorted by name)
            0, 0, 0, 0,  // offset 0 ("key")
            1, 0, 0, 0,  // field 1
            4, 0, 0, 0,  // offset 4 ("value")
            2, 0, 0, 0,  // field 2
            // Name data blob (null terminated)
            UInt8(ascii: "k"), UInt8(ascii: "e"), UInt8(ascii: "y"), 0,
            UInt8(ascii: "v"), UInt8(ascii: "a"), UInt8(ascii: "l"), UInt8(ascii: "u"),
            UInt8(ascii: "e"), 0,
            // Alignment padding
            0, 0,
            60, 0, 0, 0,  // Offset of Section 2
        ]
    )
}
