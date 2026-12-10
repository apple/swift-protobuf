// Sources/protoc-gen-swift/ReflectionTableCalculator.swift - Reflection table calculator
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implements the logic that computes the compressed reflection data that is
/// associated with a message or enum. This table includes the field or enum
/// case names and default values.
///
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary

/// Calculates the compressed reflection data for a generated message or enum.
///
/// This data includes field names, JSON field names, and default values.
package struct ReflectionTableCalculator {
    /// Describes the name of a field or enum case.
    struct Names {
        /// The proto name of the field or the name of the enum case.
        var protoName: String

        /// The JSON name of the field or enum case, if it differs from the proto name.
        ///
        /// If nil, the JSON name is assumed to be the same as the proto name.
        var jsonName: String?

        /// The text format name of the field, if it differs from the proto name.
        ///
        /// This is only non-nil for group-like fields, whose text format name is the name of the
        /// message type. If nil, the text format name is assumed to be the same as the proto name.
        var textName: String?
    }

    /// The names of the fields or enum cases.
    ///
    /// When this type is used to store fields, each value array will only have one element. When
    /// it is being used to store enum case values, there will be multiple elements if there are
    /// aliases (the first is always the primary name), and we store the unsigned bit-pattern
    /// equivalent of the case values, which may be negative.
    private var names: [UInt32: [Names]] = [:]

    /// The ranges of any reserved field numbers (used for messages only).
    private var reservedRanges: [Range<Int32>] = []

    /// The names of any reserved field names (used for messages only).
    private var reservedNames: [String] = []

    // TODO: Add default values for fields.

    /// Initializes a new reflection table calculator for a message with the given fields.
    package init(
        fields: [any FieldGenerator],
        reservedRanges: [Range<Int32>],
        reservedNames: [String],
        suppressNames: Bool = false
    ) {
        self.reservedRanges = reservedRanges
        self.reservedNames = suppressNames ? [] : reservedNames

        // TODO: When we add default values for fields, we'll need to call `addField` even when
        // suppressing names; we can push the `suppressNames` parameter down into that function to
        // add the default but skip the name.
        guard !suppressNames else { return }
        for field in fields {
            addField(field)
        }
    }

    /// Initializes a new reflection table calculator for an enum with the given values and alias
    /// information.
    package init(
        enumValues: [EnumValueDescriptor],
        aliasInfo: EnumDescriptor.ValueAliasInfo,
        suppressNames: Bool = false
    ) {
        guard !suppressNames else { return }
        for enumValue in enumValues {
            addEnumValue(enumValue, aliases: aliasInfo.aliases(enumValue) ?? [])
        }
    }

    /// Adds information about a message field to the reflection tables.
    private mutating func addField(_ field: any FieldGenerator) {
        let fieldNumber = UInt32(field.number)
        let protoName = field.protoName
        let jsonName = field.jsonName
        let textName = field.textName
        // Compare raw UTF-8 code units (see `addEnumValue` below) rather than using `String.==`.
        let names = UTF8Name.withTemporary(viewing: protoName) { protoUTF8 in
            Names(
                protoName: protoName,
                jsonName: protoUTF8.utf8CodeUnitsEqual(jsonName) ? nil : jsonName,
                textName: protoUTF8.utf8CodeUnitsEqual(textName) ? nil : textName
            )
        }
        self.names[fieldNumber] = [names]
    }

    /// Adds information about an enum value and all of its aliases to the reflection tables.
    private mutating func addEnumValue(_ enumValue: EnumValueDescriptor, aliases: [EnumValueDescriptor]) {
        let valueNumber = UInt32(bitPattern: enumValue.number)
        // descriptor.cc (i.e. - protoc) validates that if 'pb.enumvalue.json' is used on an enum
        // value where there are aliases, they all must have the *same* value set
        // (descriptor_unittest.cc also confirms this). Meaning that there aren't multiple json
        // names when there are aliases. json_enumval_custom_string_test.cc also goes on to
        // test/confirm that the proto name and the json name are always accepted for json.
        let customJSONName: String? =
            (enumValue.options.hasPb_Enumvalue_json && enumValue.options.Pb_Enumvalue_json.hasString)
            ? enumValue.options.Pb_Enumvalue_json.string
            : nil
        // Compare raw UTF-8 code units using `UTF8Name` (matching `ReflectionTable` at runtime)
        // rather than Swift `String.==`, which performs Unicode canonical equivalence (e.g.
        // treating "K" and "\u{212A}" as equal) and would drop custom JSON names whose UTF-8
        // bytes differ from `enumValue.name`.
        let jsonName: String? =
            customJSONName.flatMap { candidate in
                UTF8Name.withTemporary(viewing: candidate) {
                    $0.utf8CodeUnitsEqual(enumValue.name) ? nil : candidate
                }
            }
        var list = [Names(protoName: enumValue.name, jsonName: jsonName)]
        for alias in aliases {
            list.append(Names(protoName: alias.name))
        }
        names[valueNumber] = list
    }

    /// Returns the uncompressed table data.
    ///
    /// This is exposed for testing. Generators should call `stringLiteral()` instead.
    package func uncompressedData() -> [UInt8] {
        var result: [UInt8] = []

        /// Keeps track of the original name stored at the given offset for ease of sorting the
        /// name -> number tables alphabetically.
        struct NameOffsetKey: Equatable, Hashable {
            var offset: UInt32
            var name: String
        }

        /// Adds zero padding to the result buffer to ensure that it is properly aligned for the
        /// next value to be written of type `T`.
        func align<T: BinaryInteger & FixedWidthInteger>(to type: T.Type) {
            let misalignment = result.count % MemoryLayout<T>.alignment
            if misalignment != 0 {
                result.append(contentsOf: repeatElement(0, count: MemoryLayout<T>.alignment - misalignment))
            }
        }

        /// Encodes an integer in the result buffer, ensuring that the buffer is properly aligned
        /// and the value is stored in little endian form.
        func appendInteger<T: BinaryInteger & FixedWidthInteger>(_ value: T) {
            align(to: T.self)
            withUnsafeBytes(of: T(littleEndian: value)) { bytes in
                result.append(contentsOf: bytes)
            }
        }

        /// Reserves space for an aligned integer of the given type and returns the index where it
        /// should be written later by calling `updateInteger`.
        func appendSection(body: () -> Void) {
            assert(result.count % MemoryLayout<UInt32>.alignment == 0, "Section header must be 32-bit aligned")

            let nextSectionOffsetIndex = result.endIndex
            // Fill the placeholder with something other than 0 to help debugging if we need it.
            appendInteger(UInt32(0xcccc_cccc))
            body()
            align(to: UInt32.self)
            updateInteger(at: nextSectionOffsetIndex, to: UInt32(result.count))
        }

        /// Updates an integer in the result buffer at the given index, ensuring that the value is
        /// stored in little endian form.
        func updateInteger<T: BinaryInteger & FixedWidthInteger>(at index: Int, to value: T) {
            withUnsafeBytes(of: T(littleEndian: value)) { bytes in
                result[index..<(index + bytes.count)] = Array(bytes)[...]
            }
        }

        // Build the string blob and index tables.
        var numberToProtoOffset: [UInt32: UInt32] = [:]
        var protoOffsetToNumber: [NameOffsetKey: UInt32] = [:]
        var jsonOffsetToNumber: [NameOffsetKey: UInt32] = [:]
        var groupTextOffsetToNumber: [NameOffsetKey: UInt32] = [:]
        var namesBlob: [UInt8] = []
        for number in names.keys.sorted() {
            let namesAndAliases = names[number]!
            for (index, names) in namesAndAliases.enumerated() {
                // Record the offset of the proto name.
                let protoOffset = UInt32(namesBlob.count)
                protoOffsetToNumber[.init(offset: protoOffset, name: names.protoName)] = number

                // Append the name to the blob.
                namesBlob.append(contentsOf: names.protoName.utf8)
                namesBlob.append(0)

                // Record the offset of the JSON name and append it to the blob if it's different
                // from the proto name.
                var numberToProtoOffsetTag: UInt32 = 0
                if let jsonName = names.jsonName {
                    // If the JSON name is distinct, use the MSB of the offset in the number -> name
                    // offset map to indicate that JSON serialization will need to scan forward to
                    // the next name.
                    numberToProtoOffsetTag |= hasDistinctJSONNameTag

                    let jsonOffset = UInt32(namesBlob.count)
                    jsonOffsetToNumber[.init(offset: jsonOffset, name: jsonName)] = number
                    namesBlob.append(contentsOf: jsonName.utf8)
                    namesBlob.append(0)
                }

                // Likewise, record the offset of the text format name (only for group-like
                // fields) and append it to the blob after the JSON name if it's different from the
                // proto name.
                if let textName = names.textName {
                    numberToProtoOffsetTag |= hasDistinctTextNameTag

                    let textOffset = UInt32(namesBlob.count)
                    groupTextOffsetToNumber[.init(offset: textOffset, name: textName)] = number
                    namesBlob.append(contentsOf: textName.utf8)
                    namesBlob.append(0)
                }

                // Only record the number -> offset mapping for the primary name (in the case of an
                // enum with aliases).
                if index == 0 {
                    numberToProtoOffset[number] = protoOffset | numberToProtoOffsetTag
                }
            }
        }

        // Add any reserved names to the table.
        for name in reservedNames {
            // Record the offset of the reserved name, and use field number 0 (invalid) to
            // indicate that it's a reserved name.
            let protoOffset = UInt32(namesBlob.count)
            protoOffsetToNumber[.init(offset: protoOffset, name: name)] = 0

            // Append the name to the blob.
            namesBlob.append(contentsOf: name.utf8)
            namesBlob.append(0)
        }
        guard
            protoOffsetToNumber.count <= Int(UInt16.max)
                && jsonOffsetToNumber.count <= Int(UInt16.max)
                && groupTextOffsetToNumber.count <= Int(UInt16.max)
                && namesBlob.count <= Int(nameOffsetMask)
        else {
            // Nobody should ever hit this.
            fatalError(
                """
                The current metadata format only supports a maximum of 65535 entries in each name \
                table and 2^30 bytes of name data.
                """
            )
        }

        // Split the reserved ranges into those that have a single element and those that are
        // larger.
        var singleElementReservedRanges: [Int32] = []
        var multipleElementReservedRanges: [Range<Int32>] = []
        for range in reservedRanges {
            if range.count == 1 {
                singleElementReservedRanges.append(range.lowerBound)
            } else {
                multipleElementReservedRanges.append(range)
            }
        }
        guard
            reservedNames.count <= Int(UInt16.max)
                && singleElementReservedRanges.count <= Int(UInt16.max)
                && multipleElementReservedRanges.count <= Int(UInt16.max)
        else {
            // Nobody should ever hit this.
            fatalError(
                """
                The current metadata format only supports a maximum of 65535 reserved names, \
                65535 single-element reserved ranges, and 65535 multi-element reserved ranges.
                """
            )
        }
        singleElementReservedRanges.sort()
        multipleElementReservedRanges.sort { $0.lowerBound < $1.lowerBound }

        // This section contains bidirectional mappings between numbers and names.
        appendSection {
            // Number of fields with JSON names that differ from their proto names, 16-bit little
            // endian.
            appendInteger(UInt16(jsonOffsetToNumber.count))

            // Number of reserved names, 16-bit little endian.
            appendInteger(UInt16(reservedNames.count))

            // Total number of entries in the proto name to number table, 16-bit little endian.
            appendInteger(UInt16(protoOffsetToNumber.count))

            // Number of group-like fields with text format names that differ from their proto
            // names, 16-bit little endian.
            appendInteger(UInt16(groupTextOffsetToNumber.count))

            // Field/case number to proto offset table (UInt32 -> UInt32), in field/case number
            // order. Note that enum values are stored as their unsigned bit-pattern, so the effective
            // sort order is 0...2^31-1, then -2^31...-1. The runtime must therefore perform an
            // unsigned search when looking up enum values.
            for (number, protoOffset) in numberToProtoOffset.sorted(by: { $0.key < $1.key }) {
                appendInteger(number)
                appendInteger(protoOffset)
            }

            // Compare names using `UTF8Name` (matching `ReflectionTable`'s runtime binary search)
            // rather than Swift `String.<`. Swift's `String.<` orders by Unicode canonical
            // equivalence (e.g. treating "e\u{0301}" and "\u{00E9}" as equal and ordering
            // "\u{212A}" with "K" instead of after ASCII), which disagrees with
            // `UTF8Name.lexicographicallyPrecedes` at runtime and would misorder lookup tables
            // for non-ASCII / non-NFC names. Tie-break by offset for deterministic serialization.
            let byUTF8Order: ((key: NameOffsetKey, value: UInt32), (key: NameOffsetKey, value: UInt32)) -> Bool = {
                lhs,
                rhs in
                UTF8Name.withTemporary(viewing: lhs.key.name) { lhsUTF8 in
                    if lhsUTF8.utf8CodeUnitsEqual(rhs.key.name) {
                        return lhs.key.offset < rhs.key.offset
                    }
                    return lhsUTF8.lexicographicallyPrecedes(rhs.key.name)
                }
            }

            // Proto name offset to field/case number (UInt32 -> UInt32), in UTF-8 byte order.
            for (offsetAndName, number) in protoOffsetToNumber.sorted(by: byUTF8Order) {
                appendInteger(offsetAndName.offset)
                appendInteger(number)
            }

            // JSON format name offset to field/case number (UInt32 -> UInt32), in UTF-8 byte order.
            for (offsetAndName, number) in jsonOffsetToNumber.sorted(by: byUTF8Order) {
                appendInteger(offsetAndName.offset)
                appendInteger(number)
            }

            // Group text format name offset to field number (UInt32 -> UInt32), in UTF-8 byte
            // order.
            for (offsetAndName, number) in groupTextOffsetToNumber.sorted(by: byUTF8Order) {
                appendInteger(offsetAndName.offset)
                appendInteger(number)
            }

            // Name data blob, null-delimited entries.
            result.append(contentsOf: namesBlob)
        }

        // This section contains the reserved field numbers and ranges.
        appendSection {
            guard !singleElementReservedRanges.isEmpty || !multipleElementReservedRanges.isEmpty else {
                return
            }
            // Number of single-element reserved ranges, 16-bit little endian.
            appendInteger(UInt16(singleElementReservedRanges.count))

            // Number of multiple-element reserved ranges, 16-bit little endian.
            appendInteger(UInt16(multipleElementReservedRanges.count))

            // Single-element reserved ranges, in ascending order of the reserved number.
            for number in singleElementReservedRanges {
                appendInteger(number)
            }

            // Multiple-element reserved ranges, in ascending order of the lower bound.
            for range in multipleElementReservedRanges {
                appendInteger(range.lowerBound)
                appendInteger(range.upperBound)
            }
        }

        // TODO: Encode non-zero/non-empty default values.
        return result
    }

    /// Returns the Swift string literal that encodes the compressed table data.
    func stringLiteral() -> String {
        let result = uncompressedData()
        let compressed = Compression.compress(result)
        var literal = ""
        for byte in compressed {
            switch byte {
            case UInt8(ascii: "\0"): literal += "\\0"
            case UInt8(ascii: "\t"): literal += "\\t"
            case UInt8(ascii: "\n"): literal += "\\n"
            case UInt8(ascii: "\r"): literal += "\\r"
            case UInt8(ascii: "\""): literal += "\\\""
            case UInt8(ascii: "\\"): literal += "\\\\"
            case UInt8(ascii: " ")...UInt8(ascii: "~"):
                literal.unicodeScalars.append(UnicodeScalar(byte))
            default:
                literal += "\\u{\(String(byte, radix: 16))}"
            }
        }
        return literal
    }
}

/// The bit set in a `numberToProtoOffset` entry when the field or enum case has a JSON name that
/// differs from its proto name.
private let hasDistinctJSONNameTag: UInt32 = 0x8000_0000

/// The bit set in a `numberToProtoOffset` entry when the group-like field has a text format name
/// that differs from its proto name.
private let hasDistinctTextNameTag: UInt32 = 0x4000_0000

/// The bits of a `numberToProtoOffset` entry that hold the offset of the proto name.
private let nameOffsetMask: UInt32 = 0x3fff_ffff
