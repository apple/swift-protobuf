// Sources/protoc-gen-swift/EnumGenerator.swift - Enum logic
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// This file handles the generation of a Swift enum for each .proto enum.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

/// The name of the case used to represent unrecognized values in proto3.
/// This case has an associated value containing the raw integer value.
private let unrecognizedCaseName = "UNRECOGNIZED"

/// Generates a Swift enum from a protobuf enum descriptor.
class EnumGenerator {
    // TODO: Move these conformances back onto the `Enum` protocol when we do a major release.
    fileprivate static let requiredProtocolConformancesForEnums = ["Swift.CaseIterable"].joined(separator: ", ")

    fileprivate let enumDescriptor: EnumDescriptor
    fileprivate let generatorOptions: GeneratorOptions
    fileprivate let namer: SwiftProtobufNamer
    fileprivate let visibility: String

    /// The aliasInfo for the values.
    private let aliasInfo: EnumDescriptor.ValueAliasInfo

    /// The values that aren't aliases, sorted by number.
    fileprivate let mainEnumValueDescriptorsSorted: [EnumValueDescriptor]

    fileprivate let swiftRelativeName: String
    fileprivate let swiftFullName: String

    /// The Swift expression that is equivalent to the default value of the enum (its first case).
    fileprivate var swiftDefaultValue: String

    fileprivate var enumSchemaCalculator: EnumSchemaCalculator
    fileprivate var compressedReflectionData: String

    /// The defined values in the enum, ignoring aliases.
    fileprivate var valuesIgnoringAliases: [EnumValueDescriptor] {
        aliasInfo.mainValues
    }

    /// Returns an instance of the appropriate generator subclass for the given enum descriptor.
    static func makeEnumGenerator(
        descriptor: EnumDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer
    ) throws -> EnumGenerator {
        try descriptor.isClosed
            ? ClosedEnumGenerator(descriptor: descriptor, generatorOptions: generatorOptions, namer: namer)
            : OpenEnumGenerator(descriptor: descriptor, generatorOptions: generatorOptions, namer: namer)
    }

    fileprivate init(
        descriptor: EnumDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer
    ) throws {
        self.enumDescriptor = descriptor
        self.generatorOptions = generatorOptions
        self.namer = namer

        if descriptor.fullName == "swift_protobuf.ImplicitWeakEnum" {
            visibility = ""
        } else {
            visibility = generatorOptions.visibilitySourceSnippet
        }

        aliasInfo = EnumDescriptor.ValueAliasInfo(enumDescriptor: descriptor)

        mainEnumValueDescriptorsSorted = aliasInfo.mainValues.sorted(by: {
            $0.number < $1.number
        })

        swiftRelativeName = namer.relativeName(enum: descriptor)
        swiftFullName = namer.fullName(enum: descriptor)
        swiftDefaultValue = namer.dottedRelativeName(enumValue: enumDescriptor.values.first!)

        self.enumSchemaCalculator = try EnumSchemaCalculator(
            fullyQualifiedName: generatorOptions.experimentalHiddenNames.contains(.types)
                ? "" : enumDescriptor.fullName,
            isClosed: enumDescriptor.isClosed,
            enumValues: mainEnumValueDescriptorsSorted
        )
        self.compressedReflectionData = ReflectionTableCalculator(
            enumValues: mainEnumValueDescriptorsSorted,
            aliasInfo: aliasInfo,
            suppressNames: generatorOptions.experimentalHiddenNames.contains(.enumValues)
        ).stringLiteral()
    }

    /// Prints the main Swift type declaration for the protobuf enum.
    ///
    /// This method must be implemented by subclasses.
    func generateTypeDeclaration(to printer: inout CodePrinter) {
        fatalError("Must be implemented by subclass")
    }

    /// Prints the Swift declaration that corresponds to the given protobuf enum case.
    ///
    /// This method must be implemented by subclasses.
    func generateCaseDeclaration(for valueDescriptor: EnumValueDescriptor, to printer: inout CodePrinter) {
        fatalError("Must be implemented by subclass")
    }

    var protoFullName: String {
        enumDescriptor.fullName
    }

    func generateRuntimeSupport(printer p: inout CodePrinter) {
        if generatorOptions.experimentalWeakImports {
            let getterSymbol = namer.dynamicSymbolName(
                forProtoFullName: enumDescriptor.fullName,
                suffix: "_getEnumSchema"
            )
            let witnessSymbol = namer.dynamicSymbolName(
                forProtoFullName: enumDescriptor.fullName,
                suffix: "_getEnumWitness"
            )
            let mapWitnessSymbol = namer.dynamicSymbolName(
                forProtoFullName: enumDescriptor.fullName,
                suffix: "_getMapWitness"
            )
            let spiSnippet =
                !visibility.isEmpty && generatorOptions.visibility == .public ? "@_spi(ForGeneratedCodeOnly)\n" : ""

            p.print(
                "",
                "nonisolated extension \(swiftFullName) {"
            )
            p.withIndentation { p in
                p.print(
                    "\(visibility)static let enumSchema = \(namer.swiftProtobufModulePrefix)EnumSchema.resolveGenerated(getter: __\(getterSymbol), witnessThunk: __\(witnessSymbol), mapWitnessThunk: __\(mapWitnessSymbol))"
                )
            }
            p.print(
                "}",
                "",
                "\(spiSnippet)@_silgen_name(\"\(witnessSymbol)\")",
                "@Sendable \(visibility)func __\(witnessSymbol)(_ out: UnsafeMutableRawPointer) {",
                "    out.assumingMemoryBound(to: (\(namer.swiftProtobufModulePrefix)EnumSchema.InvokeWitnessFunction?).self).pointee = \(namer.swiftProtobufModulePrefix)EnumWitnesses<\(swiftFullName)>.perform",
                "}",
                "",
                "\(spiSnippet)@_silgen_name(\"\(mapWitnessSymbol)\")",
                "@Sendable \(visibility)func __\(mapWitnessSymbol)(_ keyKindRaw: UInt8, _ out: UnsafeMutableRawPointer) {",
                "    out.assumingMemoryBound(to: (\(namer.swiftProtobufModulePrefix)MessageSchema.InvokeWitnessFunction?).self).pointee = \(swiftFullName)._protobuf_mapWitness(for: \(namer.swiftProtobufModulePrefix)ProtobufMapKeyKind(rawValue: keyKindRaw)!)",
                "}"
            )
        } else {
            p.print(
                "",
                "nonisolated extension \(swiftFullName) {"
            )
            p.withIndentation { p in
                p.print(
                    #"private static let _protobuf_enumSchemaString: Swift.StaticString = "\#(enumSchemaCalculator.schemaLiteral)""#,
                    #"private static let _protobuf_reflectionData: Swift.StaticString = "\#(compressedReflectionData)""#,
                    "\(visibility)static let enumSchema = \(namer.swiftProtobufModulePrefix)EnumSchema(schema: _protobuf_enumSchemaString, reflection: _protobuf_reflectionData, invokeWitness: \(namer.swiftProtobufModulePrefix)EnumWitnesses<Self>.perform)"
                )
            }
            p.print("}")
        }
    }

    func generateSchemaFileContent(printer p: inout CodePrinter) {
        let symbolPrefix = namer.dynamicSymbolName(forProtoFullName: enumDescriptor.fullName, suffix: "")
        let getterSymbol = "\(symbolPrefix)_getEnumSchema"
        let witnessSymbol = "\(symbolPrefix)_getEnumWitness"
        let reflectionSymbol = "\(symbolPrefix)_getReflection"
        let liveSupportSymbol = "\(symbolPrefix)_liveSupport"
        let spiSnippet =
            !visibility.isEmpty && generatorOptions.visibility == .public ? "@_spi(ForGeneratedCodeOnly)\n" : ""

        p.print(
            "",
            #"private let __\#(symbolPrefix)_schemaString: Swift.StaticString = "\#(enumSchemaCalculator.schemaLiteral)""#,
            #"private let __\#(symbolPrefix)_reflectionData: Swift.StaticString = "\#(compressedReflectionData)""#,
            "",
            "#if canImport(Darwin)",
            "private let __\(symbolPrefix)_schema = \(namer.swiftProtobufModulePrefix)EnumSchema(schema: __\(symbolPrefix)_schemaString, reflectionSymbol: \"\(reflectionSymbol)\", witnessSymbol: \"\(witnessSymbol)\", dynamicLookupThunk: __\(getterSymbol))",
            "#else",
            "private let __\(symbolPrefix)_schema = \(namer.swiftProtobufModulePrefix)EnumSchema(schema: __\(symbolPrefix)_schemaString, reflection: __\(symbolPrefix)_reflectionData, witnessSymbol: \"\(witnessSymbol)\", dynamicLookupThunk: __\(getterSymbol))",
            "#endif",
            "",
            "\(spiSnippet)@_silgen_name(\"\(getterSymbol)\")",
            "@Sendable \(visibility)func __\(getterSymbol)(_ out: UnsafeMutableRawPointer) {",
            "    out.assumingMemoryBound(to: (\(namer.swiftProtobufModulePrefix)EnumSchema?).self).pointee = __\(symbolPrefix)_schema",
            "}",
            "",
            "#if canImport(Darwin)",
            "\(spiSnippet)@_silgen_name(\"\(reflectionSymbol)\")",
            "@Sendable \(visibility)func __\(reflectionSymbol)(_ out: UnsafeMutableRawPointer) {",
            "    out.assumingMemoryBound(to: (Swift.StaticString?).self).pointee = __\(symbolPrefix)_reflectionData",
            "    _ = __\(symbolPrefix)_schema",
            "}",
            "",
            "\(spiSnippet)@section(\"__TEXT,__pb_refl,regular,pure_instructions+live_support\")",
            "\(visibility)func __\(liveSupportSymbol)(_ out: UnsafeMutableRawPointer) {",
            "    out.storeBytes(",
            "        of: \(namer.swiftProtobufModulePrefix)_protobuf_resolveReflection(named:),",
            "        as: (@convention(thin) @Sendable (Swift.StaticString) -> Swift.StaticString?).self",
            "    )",
            "    let p = out.assumingMemoryBound(to: \(namer.swiftProtobufModulePrefix)EnumSchema.DynamicLookupThunk.self)",
            "    p[1] = __\(reflectionSymbol)",
            "}",
            "#endif"
        )
    }

    /// Iterates over the cases in the protobuf enum and generates the appropriate cases or static
    /// properties.
    ///
    /// This default implementation simply calls either `generateCaseDeclaration` or
    /// `generateAliasDeclaration` as appropriate for each case in the enum. Subclasses can override
    /// this if they wish to print additional code immediately before or after those cases.
    func generateCaseDeclarations(to p: inout CodePrinter) {
        for enumValueDescriptor in namer.uniquelyNamedValues(valueAliasInfo: aliasInfo) {
            printComments(of: enumValueDescriptor, to: &p)
            if let aliasOf = aliasInfo.original(of: enumValueDescriptor) {
                generateAliasDeclaration(alias: enumValueDescriptor, original: aliasOf, to: &p)
            } else {
                generateCaseDeclaration(for: enumValueDescriptor, to: &p)
            }
        }
    }

    /// Prints the comments for the given enum value descriptor, if it has any.
    private func printComments(of valueDescriptor: EnumValueDescriptor, to p: inout CodePrinter) {
        let comments = valueDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
        if !comments.isEmpty {
            p.print()
        }
        // Suppress the final newline because the comment itself will have one.
        p.print(comments, newlines: false)
    }

    /// Prints the static property corresponding to an enum value alias.
    private func generateAliasDeclaration(
        alias aliasDescriptor: EnumValueDescriptor,
        original originalDescriptor: EnumValueDescriptor,
        to p: inout CodePrinter
    ) {
        let aliasName = namer.relativeName(enumValue: aliasDescriptor)
        let originalName = namer.relativeName(enumValue: originalDescriptor)
        p.print("\(visibility)static let \(aliasName) = \(originalName)")
    }
}

/// Generates an open protobuf enum as a Swift enum.
private final class OpenEnumGenerator: EnumGenerator {
    override func generateTypeDeclaration(to p: inout CodePrinter) {
        let comments = enumDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
        // `@nonexhaustive` is only valid on `public` or `package` declarations; skip it
        // when visibility is forced internal (e.g. `swift_protobuf.ImplicitWeakEnum`).
        let enumAnnotation = visibility.isEmpty ? "" : generatorOptions.enumAnnotation
        p.print(
            "",
            "\(comments)\(enumAnnotation)\(visibility)nonisolated enum \(swiftRelativeName): \(namer.swiftProtobufModulePrefix)Enum, \(Self.requiredProtocolConformancesForEnums) {"
        )
        p.withIndentation { p in
            p.print("\(visibility)typealias RawValue = Swift.Int")

            // Cases/aliases
            generateCaseDeclarations(to: &p)

            // Generate the default initializer.
            p.print(
                "",
                "\(visibility)init() {"
            )
            p.printIndented("self = \(swiftDefaultValue)")
            p.print(
                "}",
                ""
            )

            // Since open enums can't be declared with the raw value in their inheritance clause,
            // we have to generate the `RawRepresentable` initializer and property requirements
            // ourselves.
            generateInitRawValue(to: &p)
            p.print()
            generateRawValueProperty(to: &p)
            generateCaseIterableConformance(to: &p)

        }
        p.print(
            "",
            "}"
        )
    }

    override func generateCaseDeclarations(to p: inout CodePrinter) {
        super.generateCaseDeclarations(to: &p)
        p.print("case \(unrecognizedCaseName)(Swift.Int)")
    }

    override func generateCaseDeclaration(for enumValueDescriptor: EnumValueDescriptor, to p: inout CodePrinter) {
        let relativeName = namer.relativeName(enumValue: enumValueDescriptor)
        p.print("case \(relativeName) // = \(enumValueDescriptor.number)")
    }

    /// Generates `init?(rawValue:)` for the enum.
    ///
    /// - Parameter p: The code printer.
    private func generateInitRawValue(to p: inout CodePrinter) {
        p.print("\(visibility)init?(rawValue: Swift.Int) {")
        p.withIndentation { p in
            p.print("switch rawValue {")
            for v in mainEnumValueDescriptorsSorted {
                let dottedName = namer.dottedRelativeName(enumValue: v)
                p.print("case \(v.number): self = \(dottedName)")
            }
            if !enumDescriptor.isClosed {
                p.print("default: self = .\(unrecognizedCaseName)(rawValue)")
            } else {
                p.print("default: return nil")
            }
            p.print("}")
        }
        p.print("}")
    }

    /// Generates the `rawValue` property of the enum.
    ///
    /// - Parameter p: The code printer.
    private func generateRawValueProperty(to p: inout CodePrinter) {
        // See https://github.com/apple/swift-protobuf/issues/904 for full
        // details on why maxCasesInSwitch is necessary.
        let maxCasesInSwitch = generatorOptions.maxCasesInSwitch
        let neededCases = mainEnumValueDescriptorsSorted.count + (enumDescriptor.isClosed ? 0 : 1)
        let useMultipleSwitches = neededCases > maxCasesInSwitch

        p.print("\(visibility)var rawValue: Swift.Int {")
        p.withIndentation { p in
            if useMultipleSwitches {
                for (i, v) in mainEnumValueDescriptorsSorted.enumerated() {
                    if (i % maxCasesInSwitch) == 0 {
                        if i > 0 {
                            p.print(
                                "default: break",
                                "}"
                            )
                        }
                        p.print("switch self {")
                    }
                    let dottedName = namer.dottedRelativeName(enumValue: v)
                    p.print("case \(dottedName): return \(v.number)")
                }
                if !enumDescriptor.isClosed {
                    p.print("case .\(unrecognizedCaseName)(let i): return i")
                }
                p.print(
                    """
                    default: break
                    }

                    // Can't get here, all the cases are listed in the above switches.
                    // See https://github.com/apple/swift-protobuf/issues/904 for more details.
                    fatalError()
                    """
                )
            } else {
                p.print("switch self {")
                for v in mainEnumValueDescriptorsSorted {
                    let dottedName = namer.dottedRelativeName(enumValue: v)
                    p.print("case \(dottedName): return \(v.number)")
                }
                if !enumDescriptor.isClosed {
                    p.print("case .\(unrecognizedCaseName)(let i): return i")
                }
                p.print("}")
            }

        }
        p.print("}")
    }

    private func generateCaseIterableConformance(to p: inout CodePrinter) {
        guard !enumDescriptor.isClosed else { return }

        p.print(
            "",
            "// The compiler won't synthesize support with the \(unrecognizedCaseName) case.",
            "\(visibility)static let allCases: [\(swiftFullName)] = ["
        )
        p.withIndentation { p in
            for v in valuesIgnoringAliases {
                let dottedName = namer.dottedRelativeName(enumValue: v)
                p.print("\(dottedName),")
            }
        }
        p.print("]")
    }

}

/// Generates a closed protobuf enum as a Swift enum.
private final class ClosedEnumGenerator: EnumGenerator {
    override func generateTypeDeclaration(to p: inout CodePrinter) {
        p.print(
            "",
            "\(enumDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions))\(visibility)nonisolated enum \(swiftRelativeName): Swift.Int, \(namer.swiftProtobufModulePrefix)Enum, \(Self.requiredProtocolConformancesForEnums) {"
        )
        p.withIndentation { p in
            // Cases/aliases
            generateCaseDeclarations(to: &p)

            // Generate the default initializer.
            p.print(
                "",
                "\(visibility)init() {"
            )
            p.printIndented("self = \(swiftDefaultValue)")
            p.print("}")
        }
        p.print(
            "",
            "}"
        )

    }

    override func generateCaseDeclaration(for enumValueDescriptor: EnumValueDescriptor, to p: inout CodePrinter) {
        let relativeName = namer.relativeName(enumValue: enumValueDescriptor)
        p.print("case \(relativeName) = \(enumValueDescriptor.number)")
    }
}
