// Tests/protoc-gen-swiftTests/Test_MessageSchemaLimits.swift - Tests for message schema limits
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary
import Testing
import protoc_gen_swift

/// A minimal field generator that only provides what the schema calculator needs.
private final class LayoutField: FieldGenerator {
    let number: Int
    let rawFieldType: RawFieldType
    let fieldMode: FieldMode
    let oneofIndex: Int?
    let submessageOrEnumReference: SubmessageOrEnumReference?
    var presence: FieldPresence = .hasBit(index: 0, byteOffset: 0)
    var storageOffsetOrIndex = 0

    init(
        number: Int,
        type: RawFieldType = .bool,
        fieldMode: FieldMode = .init(rawValue: 0),
        oneofIndex: Int? = nil,
        reference: SubmessageOrEnumReference? = nil
    ) {
        self.number = number
        self.rawFieldType = type
        self.fieldMode = fieldMode
        self.oneofIndex = oneofIndex
        self.submessageOrEnumReference = reference
    }

    var isRequired: Bool { false }
    var hasPresence: Bool { true }
    var protoName: String { "f\(number)" }
    var textName: String { protoName }
    var jsonName: String { protoName }
    var stableStride: Int {
        switch rawFieldType {
        case .bool: return 1
        case .int64: return 8
        default: return 4
        }
    }
    func generateInterface(printer: inout SourcePrinter) {}
}

/// Returns a field mode with only the extension flag set.
private func extensionMode() -> FieldMode {
    var mode = FieldMode(rawValue: 0)
    mode.isExtension = true
    return mode
}

/// Creates `count` fields numbered from 1 using `make` to build each one.
private func makeFields(_ count: Int, _ make: (Int) -> LayoutField = { LayoutField(number: $0 + 1) }) -> [LayoutField] {
    (0..<count).map(make)
}

private func calculate(name: String = "pkg.Big", _ fields: [LayoutField]) throws -> MessageSchemaCalculator {
    try MessageSchemaCalculator(fullyQualifiedName: name, fieldsSortedByNumber: fields)
}

/// Expects `body` to throw an error whose description contains `expected`.
private func expectError(
    containing expected: String,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: () throws -> Void
) {
    do {
        try body()
        Issue.record("Expected an error containing \"\(expected)\"", sourceLocation: sourceLocation)
    } catch {
        #expect("\(error)".contains(expected), sourceLocation: sourceLocation)
    }
}

struct MessageSchemaLimitsTests: ~Copyable {
    @Test func `has-bit count is limited to 8192`() throws {
        _ = try calculate(makeFields(8_192))
        expectError(containing: "8193 fields outside of a oneof") { _ = try calculate(makeFields(8_193)) }
    }

    @Test func `field count is limited to 65536`() {
        expectError(containing: "65537 fields") { _ = try calculate(makeFields(65_537)) }
    }

    @Test(arguments: [0, 0x2000_0000])
    func `field numbers outside the valid range are rejected`(number: Int) {
        expectError(containing: "field number \(number)") { _ = try calculate([LayoutField(number: number)]) }
    }

    @Test func `the largest field number is accepted`() throws {
        _ = try calculate([LayoutField(number: 0x1FFF_FFFF)])
    }

    @Test func `oneof offsets are limited to 8191`() throws {
        // Each oneof uses a 4-byte discriminator starting at offset 0 (there are no has-bits), so
        // the 2049th oneof would be stored past offset 8191.
        func oneofs(_ count: Int) -> [LayoutField] {
            makeFields(count) { LayoutField(number: $0 + 1, type: .int32, oneofIndex: $0) }
        }
        _ = try calculate(oneofs(2_048))
        expectError(containing: "oneof") { _ = try calculate(oneofs(2_049)) }
    }

    @Test func `oneof discriminators fall back to offset 0 when 64-bit fields would exceed 8191`() throws {
        // 1,024 int64 fields occupy 8,192 bytes, which would push a trailing oneof past 8,191.
        // Placing oneofs at offset 0 keeps up to 2,048 oneofs representable even alongside large
        // 64-bit field counts.
        let int64Fields = makeFields(1_024) { LayoutField(number: $0 + 1, type: .int64) }
        let oneofs = (0..<2_048).map { LayoutField(number: 1_025 + $0, type: .int32, oneofIndex: $0) }
        _ = try calculate(int64Fields + oneofs)
        #expect(oneofOffset(of: oneofs[0]) == 0)
        #expect(oneofOffset(of: oneofs[2_047]) == 8_188)

        let tooManyOneofs = (0..<2_049).map { LayoutField(number: 1_025 + $0, type: .int32, oneofIndex: $0) }
        expectError(containing: "oneof") { _ = try calculate(int64Fields + tooManyOneofs) }
    }

    @Test func `an extreme oneof index is rejected instead of overflowing`() {
        expectError(containing: "oneof") {
            _ = try calculate([LayoutField(number: 1, type: .int32, oneofIndex: Int.max)])
        }
    }

    @Test func `stable field offsets are limited to 18 bits`() throws {
        // Oneof members don't use has-bits, so they can be used to grow the stable storage.
        func int64OneofMembers(_ count: Int) -> [LayoutField] {
            makeFields(count) { LayoutField(number: $0 + 1, type: .int64, oneofIndex: 0) }
        }
        // The single discriminator takes 4 bytes, so the fields start at offset 8 and the last of
        // 32,768 fields would be stored at offset 0x40000.
        _ = try calculate(int64OneofMembers(32_767))
        expectError(containing: "storage offset for field") { _ = try calculate(int64OneofMembers(32_768)) }
    }

    @Test func `unstable bucket offsets are limited to 16 bits`() throws {
        // On 64-bit platforms, the bytes bucket would start past offset 65535.
        let strings = makeFields(4_100) { LayoutField(number: $0 + 1, type: .string) }
        _ = try calculate(strings)
        expectError(containing: "storage layout") {
            _ = try calculate(strings + [LayoutField(number: 4_101, type: .bytes)])
        }
    }

    @Test func `submessage and enum indices are limited to 14 bits`() throws {
        func enumOneofMembers(_ count: Int) -> [LayoutField] {
            makeFields(count) {
                LayoutField(
                    number: $0 + 1,
                    type: .enum,
                    oneofIndex: 0,
                    reference: .enum(swiftTypeName: "E\($0)", protoFullName: "pkg.E\($0)", isBundled: false)
                )
            }
        }
        _ = try calculate(enumOneofMembers(0x3FFF))
        expectError(containing: "distinct message or enum types") { _ = try calculate(enumOneofMembers(0x4000)) }
    }

    @Test func `message names are limited to 14 bits of length`() throws {
        _ = try calculate(name: String(repeating: "M", count: 0x3FFF), [LayoutField(number: 1)])
        expectError(containing: "fully-qualified name") {
            _ = try calculate(name: String(repeating: "M", count: 0x4000), [LayoutField(number: 1)])
        }
    }

    @Test func `extension names are limited to 14 bits of length`() throws {
        let field = LayoutField(number: 100, fieldMode: extensionMode())
        _ = try MessageSchemaCalculator(extensionField: field, extensionName: String(repeating: "E", count: 0x3FFF))
        expectError(containing: "extension name") {
            _ = try MessageSchemaCalculator(extensionField: field, extensionName: String(repeating: "E", count: 0x4000))
        }
    }

    @Test(arguments: [-1, 0, 0x2000_0000, 0x7FFF_FFFF])
    func `extension numbers outside the valid range are rejected`(number: Int) {
        let field = LayoutField(number: number, fieldMode: extensionMode())
        expectError(containing: "field number \(number)") {
            _ = try MessageSchemaCalculator(extensionField: field, extensionName: "pkg.ext")
        }
    }

    @Test(arguments: [-1, 0, 0x8000_0000])
    func `message set extension numbers outside the valid range are rejected`(number: Int) {
        let field = LayoutField(number: number, type: .message, fieldMode: extensionMode())
        expectError(containing: "field number \(number)") {
            _ = try MessageSchemaCalculator(
                extensionField: field,
                extensionName: "pkg.ext",
                isMessageSetExtension: true
            )
        }
    }

    @Test(arguments: [
        (0x1FFF_FFFF, false),
        (1, true),
        (0x1FFF_FFFF, true),
        (0x2000_0000, true),
        (0x7FFF_FFFF, true),
    ])
    func `the largest extension numbers round-trip with their field mode`(number: Int, isMessageSet: Bool) throws {
        var modes = [FieldMode]()
        for cardinality in [FieldMode.Cardinality.scalar, .array, .map] {
            for isPacked in [false, true] {
                var mode = extensionMode()
                mode.cardinality = cardinality
                mode.isPacked = isPacked
                modes.append(mode)
            }
        }
        for mode in modes {
            let field = LayoutField(number: number, type: .message, fieldMode: mode)
            let bytes = try MessageSchemaCalculator(
                extensionField: field,
                extensionName: "pkg.ext",
                isMessageSetExtension: isMessageSet
            ).schemaBytes

            // Decode bytes 1-5 the same way the runtime does: a 31-bit field number with the field mode
            // in bits 3-6 of the last byte.
            let b = bytes[1...5].map { UInt32($0) }
            #expect(b.allSatisfy { $0 < 0x80 })
            let decodedNumber = b[0] | (b[1] << 7) | (b[2] << 14) | (b[3] << 21) | ((b[4] & 0x07) << 28)
            #expect(Int(decodedNumber) == number)
            #expect(FieldMode(rawValue: UInt8(b[4]) & 0x78) == mode)
        }
    }

    @Test(arguments: [0, 1, 0x1000, 0x1FFF])
    func `oneof presence round-trips through two base-128 bytes`(offset: Int) {
        var writer = SchemaWriter()
        writer.writeBase128Int(UInt64(FieldPresence.oneofMember(UInt16(offset)).rawPresence), byteWidth: 2)
        #expect(writer.bytes.count == 2)
        #expect(writer.bytes.allSatisfy { $0 < 0x80 })

        // Decode it the same way the runtime does: a 14-bit value with bit 13 marking a oneof.
        let raw = UInt16(writer.bytes[0]) | (UInt16(writer.bytes[1]) << 7)
        #expect(raw >= 0x2000)
        #expect(Int(~(raw | 0xC000)) == offset)
    }

    @Test func `hasNoTransitiveRequiredFields packs into bit 20 of requiredCount`() throws {
        let withFlag = try MessageSchemaCalculator(
            fullyQualifiedName: "pkg.NoReq",
            fieldsSortedByNumber: [LayoutField(number: 1)],
            hasNoTransitiveRequiredFields: true
        ).schemaBytes
        #expect(withFlag[7] == 0)
        #expect(withFlag[8] == 0)
        #expect(withFlag[9] == 0x40)

        let withoutFlag = try MessageSchemaCalculator(
            fullyQualifiedName: "pkg.MaybeReq",
            fieldsSortedByNumber: [LayoutField(number: 1)],
            hasNoTransitiveRequiredFields: false
        ).schemaBytes
        #expect(withoutFlag[7] == 0)
        #expect(withoutFlag[8] == 0)
        #expect(withoutFlag[9] == 0)
    }

    @Test func `enum names are limited to 14 bits of length`() throws {
        _ = try EnumSchemaCalculator(
            fullyQualifiedName: String(repeating: "E", count: 0x3FFF),
            isClosed: true,
            rawValues: [0]
        )
        expectError(containing: "fully-qualified name") {
            _ = try EnumSchemaCalculator(
                fullyQualifiedName: String(repeating: "E", count: 0x4000),
                isClosed: false,
                rawValues: [0]
            )
        }
    }

    @Test func `open enum value counts are limited to 20 bits`() {
        let values = Array(0..<Int32(1 << 20))
        expectError(containing: "too many values") {
            _ = try EnumSchemaCalculator(fullyQualifiedName: "pkg.Big", isClosed: false, rawValues: values)
        }
    }

    @Test func `generator reports schema limit errors`() throws {
        // A message whose fully-qualified name is too long for the schema.
        var message = Google_Protobuf_DescriptorProto()
        message.name = String(repeating: "M", count: 0x4000)
        var field = Google_Protobuf_FieldDescriptorProto()
        field.name = "f"
        field.jsonName = "f"
        field.number = 1
        field.label = .optional
        field.type = .bool
        message.field = [field]

        var file = Google_Protobuf_FileDescriptorProto()
        file.name = "limits.proto"
        file.package = "limits"
        file.messageType = [message]

        let descriptorSet = DescriptorSet(protos: [file])
        let generator = FileGenerator(
            fileDescriptor: try #require(descriptorSet.fileDescriptor(named: file.name)),
            generatorOptions: try GeneratorOptions(parameter: EmptyParameter())
        )
        var printer = SourcePrinter()
        var errorString: String? = nil
        generator.generateOutputFile(printer: &printer, errorString: &errorString)
        let error = try #require(errorString)
        #expect(error.contains("fully-qualified name"))
    }
}

/// Returns the offset of the discriminator used by the given oneof member.
private func oneofOffset(of field: LayoutField) -> Int? {
    guard case .oneofMember(let offset) = field.presence else { return nil }
    return Int(offset)
}

/// Returns the has-bit index of the given field that is not a oneof member.
private func hasBitIndex(of field: LayoutField) -> Int? {
    guard case .hasBit(let index, _) = field.presence else { return nil }
    return Int(index)
}

/// Returns the storage byte offset of the has-bit for the given non-oneof field.
private func hasBitByteOffset(of field: LayoutField) -> Int? {
    guard case .hasBit(_, let byteOffset) = field.presence else { return nil }
    return byteOffset
}

/// Decodes the size of the stable-size storage region (the offset of the first nontrivial field) from the schema
/// header.
private func stableSize(of calculator: MessageSchemaCalculator) -> Int {
    let b = calculator.schemaBytes[1...3].map { Int($0) }
    return (b[0] | (b[1] << 7) | (b[2] << 14)) & 0x7_FFFF
}

struct MessageSchemaLayoutTests {
    @Test func `small messages pack alignment-descending with has-bits at the end`() throws {
        // Int64Value shape: int64 (8B) + 1 has-bit (1B) = 9B (no leading padding).
        let singleInt64 = LayoutField(number: 1, type: .int64)
        let int64Calc = try calculate([singleInt64])
        #expect(int64Calc.schemaBytes[0] == 0)
        #expect(singleInt64.storageOffsetOrIndex == 0)
        #expect(hasBitIndex(of: singleInt64) == 0)
        #expect(hasBitByteOffset(of: singleInt64) == 8)
        #expect(int64Calc.hasBitsOffset == 8)
        #expect(stableSize(of: int64Calc) == 9)

        // Timestamp/Duration shape: int64 (8B) + int32 (4B) + 2 has-bits (1B) = 13B.
        let seconds = LayoutField(number: 1, type: .int64)
        let nanos = LayoutField(number: 2, type: .int32)
        let tsCalc = try calculate([seconds, nanos])
        #expect(seconds.storageOffsetOrIndex == 0)
        #expect(nanos.storageOffsetOrIndex == 8)
        #expect(hasBitByteOffset(of: seconds) == 12)
        #expect(hasBitByteOffset(of: nanos) == 12)
        #expect(tsCalc.hasBitsOffset == 12)
        #expect(stableSize(of: tsCalc) == 13)

        // LatLng shape: 2x int64/double (16B) + 2 has-bits (1B) = 17B.
        let lat = LayoutField(number: 1, type: .int64)
        let lng = LayoutField(number: 2, type: .int64)
        let latLngCalc = try calculate([lat, lng])
        #expect(lat.storageOffsetOrIndex == 0)
        #expect(lng.storageOffsetOrIndex == 8)
        #expect(latLngCalc.hasBitsOffset == 16)
        #expect(stableSize(of: latLngCalc) == 17)
    }

    @Test func `a message with only oneof members has no has-bits`() throws {
        let int32Member = LayoutField(number: 1, type: .int32, oneofIndex: 0)
        let int64Member = LayoutField(number: 2, type: .int64, oneofIndex: 0)
        let calculator = try calculate([int32Member, int64Member])

        // 8-byte fields come first, followed by the 4-byte discriminator and 4-byte fields.
        #expect(int64Member.storageOffsetOrIndex == 0)
        #expect(oneofOffset(of: int32Member) == 8)
        #expect(oneofOffset(of: int64Member) == 8)
        #expect(int32Member.storageOffsetOrIndex == 12)
        #expect(calculator.hasBitsOffset == 16)
        #expect(stableSize(of: calculator) == 16)
    }

    @Test func `a oneof uses a single discriminator regardless of its member count`() throws {
        let members = makeFields(10) { LayoutField(number: $0 + 1, oneofIndex: 0) }
        let calculator = try calculate(members)

        #expect(members.allSatisfy { oneofOffset(of: $0) == 0 })
        #expect(members.map(\.storageOffsetOrIndex).sorted() == Array(4..<14))
        #expect(stableSize(of: calculator) == 14)
    }

    @Test func `oneof discriminators are ordered by oneof index regardless of field order`() throws {
        let first = LayoutField(number: 1, oneofIndex: 1)
        let second = LayoutField(number: 2, type: .int32, oneofIndex: 0)
        let third = LayoutField(number: 3, type: .int64, oneofIndex: 1)
        let calculator = try calculate([first, second, third])

        // 8-byte field at 0, then the two discriminators at 8 and 12, then 4-byte at 16, then 1-byte at 20.
        #expect(third.storageOffsetOrIndex == 0)
        #expect(oneofOffset(of: second) == 8)
        #expect(oneofOffset(of: first) == 12)
        #expect(oneofOffset(of: third) == 12)
        #expect(second.storageOffsetOrIndex == 16)
        #expect(first.storageOffsetOrIndex == 20)
        #expect(stableSize(of: calculator) == 21)
    }

    @Test func `has-bits follow alignment-descending fields and oneof discriminators`() throws {
        let bools = makeFields(3) { LayoutField(number: $0 + 1) }
        let firstOneof = [
            LayoutField(number: 4, type: .int32, oneofIndex: 0),
            LayoutField(number: 5, type: .int32, oneofIndex: 0),
        ]
        let secondOneof = LayoutField(number: 6, type: .int64, oneofIndex: 1)
        let calculator = try calculate(bools + firstOneof + [secondOneof])

        // Layout: int64 [0..8), oneof 0 [8..12), oneof 1 [12..16), 2x int32 [16..24), 3x bool [24..27), has-bits
        // [27..28).
        #expect(secondOneof.storageOffsetOrIndex == 0)
        #expect(firstOneof.allSatisfy { oneofOffset(of: $0) == 8 })
        #expect(oneofOffset(of: secondOneof) == 12)
        #expect(firstOneof.map(\.storageOffsetOrIndex).sorted() == [16, 20])
        #expect(bools.map(\.storageOffsetOrIndex).sorted() == [24, 25, 26])
        #expect(bools.compactMap { hasBitIndex(of: $0) }.sorted() == [0, 1, 2])
        #expect(bools.compactMap { hasBitByteOffset(of: $0) } == [27, 27, 27])
        #expect(calculator.hasBitsOffset == 27)
        #expect(stableSize(of: calculator) == 28)
    }
}

private struct EmptyParameter: CodeGeneratorParameter {
    let parameter: String = ""
    let parsedPairs: [(key: String, value: String)] = []
}
