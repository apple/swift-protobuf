// Sources/protoc-gen-swift/MapEntryGenerator.swift - Map entry logic
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Generates the metadata needed for messages to encode and decode
/// map entries.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

/// Generates the message layout strings for map entries.
class MapEntryGenerator {
    private let descriptor: Descriptor
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer
    private let swiftValueType: String
    private let entrySchemaCalculator: MessageSchemaCalculator

    /// The name of the static variable of type `MessageSchema` that will be generated into the
    /// containing message for the map entry.
    let entrySchemaName: String

    private let keyParticipantType: String
    private let valueParticipantType: String

    /// Computes the name of the static variable of type `MessageSchema` that will be generated into the
    /// containing message for the map entry with the given descriptor.
    static func schemaName(for descriptor: Descriptor) -> String {
        "_protobuf_mapEntrySchema_\(descriptor.name)"
    }

    init(
        descriptor: Descriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer,
    ) throws {
        assert(descriptor.mapKeyAndValue != nil, "should only be created for map entries")
        let keyDescriptor = descriptor.mapKeyAndValue!.key
        let valueDescriptor = descriptor.mapKeyAndValue!.value

        self.descriptor = descriptor
        self.generatorOptions = generatorOptions
        self.namer = namer
        self.swiftValueType = valueDescriptor.swiftType(namer: namer)

        let fields = descriptor.fields.map {
            MessageFieldGenerator(
                descriptor: $0,
                generatorOptions: generatorOptions,
                namer: namer
            )
        }
        let fieldsSortedByNumber = fields.sorted { $0.number < $1.number }

        self.entrySchemaCalculator = try MessageSchemaCalculator(
            fullyQualifiedName: generatorOptions.experimentalHiddenNames.contains(.types) ? "" : descriptor.fullName,
            fieldsSortedByNumber: fieldsSortedByNumber,
            extensibilityMode: .mapEntry
        )

        entrySchemaName = Self.schemaName(for: descriptor)
        keyParticipantType = participantTypeName(for: keyDescriptor, namer: namer)
        valueParticipantType = participantTypeName(for: valueDescriptor, namer: namer)
    }

    var referencedValueProtoFullName: String? {
        let valueDescriptor = descriptor.mapKeyAndValue!.value
        switch valueDescriptor.type {
        case .group, .message:
            return valueDescriptor.messageType!.fullName
        case .enum:
            return valueDescriptor.enumType!.fullName
        default:
            return nil
        }
    }

    func generateSchema(into printer: inout CodePrinter, isTopLevel: Bool = false, namePrefix: String = "") {
        let declKeyword = isTopLevel ? "private let" : "private static let"
        let fullSchemaName = "\(namePrefix)\(entrySchemaName)"
        printer.print(
            #"\#(declKeyword) \#(fullSchemaName)_string: Swift.StaticString = "\#(entrySchemaCalculator.schemaLiteral)""#
        )
        let keyDescriptor = descriptor.mapKeyAndValue!.key
        let valueDescriptor = descriptor.mapKeyAndValue!.value

        if generatorOptions.experimentalWeakImports {
            let keyKind: String?
            switch keyDescriptor.type {
            case .bool: keyKind = ".bool"
            case .int32, .sfixed32, .sint32: keyKind = ".int32"
            case .int64, .sfixed64, .sint64: keyKind = ".int64"
            case .uint32, .fixed32: keyKind = ".uint32"
            case .uint64, .fixed64: keyKind = ".uint64"
            case .string: keyKind = ".string"
            default: keyKind = nil
            }

            if let keyKind {
                switch valueDescriptor.type {
                case .group, .message:
                    let protoFullName = valueDescriptor.messageType!.fullName
                    let witnessSymbol = namer.dynamicSymbolName(
                        forProtoFullName: protoFullName,
                        suffix: "_getMapWitness"
                    )
                    let schemaSymbol = namer.dynamicSymbolName(
                        forProtoFullName: protoFullName,
                        suffix: "_getMessageSchema"
                    )
                    printer.print(
                        "\(declKeyword) \(fullSchemaName) = \(namer.swiftProtobufModulePrefix)MessageSchema.forLazyMapEntry(schema: \(fullSchemaName)_string, keyKind: \(keyKind), mapWitnessNamed: \"\(witnessSymbol)\", messageSchemaNamed: \"\(schemaSymbol)\")"
                    )
                    return

                case .enum:
                    let protoFullName = valueDescriptor.enumType!.fullName
                    let witnessSymbol = namer.dynamicSymbolName(
                        forProtoFullName: protoFullName,
                        suffix: "_getMapWitness"
                    )
                    let schemaSymbol = namer.dynamicSymbolName(
                        forProtoFullName: protoFullName,
                        suffix: "_getEnumSchema"
                    )
                    printer.print(
                        "\(declKeyword) \(fullSchemaName) = \(namer.swiftProtobufModulePrefix)MessageSchema.forLazyMapEntry(schema: \(fullSchemaName)_string, keyKind: \(keyKind), mapWitnessNamed: \"\(witnessSymbol)\", enumSchemaNamed: \"\(schemaSymbol)\")"
                    )
                    return

                default:
                    break
                }
            }
        }

        let modulePrefix = isTopLevel ? namer.swiftProtobufModulePrefix : "SwiftProtobuf."
        let qualifiedKeyType =
            isTopLevel ? "\(namer.swiftProtobufModulePrefix)\(keyParticipantType)" : keyParticipantType
        let qualifiedValueType =
            isTopLevel ? "\(namer.swiftProtobufModulePrefix)\(valueParticipantType)" : valueParticipantType
        printer.print(
            "\(declKeyword) \(fullSchemaName) = \(modulePrefix)MessageSchema(schema: \(fullSchemaName)_string, forMapEntryWithKeyType: \(qualifiedKeyType).self, valueType: \(qualifiedValueType).self)"
        )
    }
}

/// Returns the name of the participant/proxy type that generalizes memory access to the key or
/// value of a map entry.
private func participantTypeName(for field: FieldDescriptor, namer: SwiftProtobufNamer) -> String {
    switch field.type {
    case .bool:
        return "ProtobufMapBoolField"
    case .bytes:
        return "ProtobufMapDataField"
    case .double:
        return "ProtobufMapDoubleField"
    case .enum:
        return "ProtobufMapEnumField<\(field.swiftType(namer: namer))>"
    case .fixed32, .uint32:
        return "ProtobufMapUInt32Field"
    case .fixed64, .uint64:
        return "ProtobufMapUInt64Field"
    case .float:
        return "ProtobufMapFloatField"
    case .group, .message:
        return "ProtobufMapMessageField<\(field.swiftType(namer: namer))>"
    case .int32, .sfixed32, .sint32:
        return "ProtobufMapInt32Field"
    case .int64, .sfixed64, .sint64:
        return "ProtobufMapInt64Field"
    case .string:
        return "ProtobufMapStringField"
    }
}
