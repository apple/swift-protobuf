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

/// The name of the case used to represent unrecognized values in proto3. This case has an associated value containing
/// the raw integer value.
private let unrecognizedCaseName = "UNRECOGNIZED"

/// Generates a Swift enum from a protobuf enum descriptor.
class EnumGenerator {
    // TODO: Move these conformances back onto the `Enum` protocol when we do a major release.
    fileprivate static let requiredProtocolConformancesForEnums = ["Swift.CaseIterable"].joined(separator: ", ")

    fileprivate let enumDescriptor: EnumDescriptor
    fileprivate let generatorOptions: GeneratorOptions
    fileprivate let namer: SwiftProtobufNamer
    fileprivate let isImplicitWeakEnum: Bool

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
        // `Protos/Sources/SwiftProtobuf/implicit_weak_message.proto` is generated into
        // `Sources/SwiftProtobuf` alongside the Well-Known Types with `Visibility=Public` so we
        // don't have to hand-maintain its table-driven schema and reflection data. However,
        // `SwiftProtobuf_ImplicitWeakEnum` is purely an internal runtime placeholder used when a
        // weakly-linked enum's schema or concrete type is dead-stripped by the linker, and is never
        // referenced by generated client code; recognizing it here forces `internal` visibility so
        // it stays out of `SwiftProtobuf`'s public API.
        self.isImplicitWeakEnum = (descriptor.fullName == "swift_protobuf.ImplicitWeakEnum")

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

    /// Runs `body` with `SourceEnvironment.visibility` overridden to internal (`""`) for
    /// `swift_protobuf.ImplicitWeakEnum`, preserving the ambient visibility for all other enums.
    fileprivate func withEffectiveVisibility(
        in printer: inout SourcePrinter,
        _ body: (inout SourcePrinter) -> Void
    ) {
        if isImplicitWeakEnum {
            printer.withEnvironment({ $0.visibility = "" }, body: body)
        } else {
            body(&printer)
        }
    }

    /// Prints the main Swift type declaration for the protobuf enum.
    ///
    /// This method must be implemented by subclasses.
    func generateTypeDeclaration(to printer: inout SourcePrinter) {
        fatalError("Must be implemented by subclass")
    }

    /// Prints the Swift declaration that corresponds to the given protobuf enum case.
    ///
    /// This method must be implemented by subclasses.
    func generateCaseDeclaration(for valueDescriptor: EnumValueDescriptor, to printer: inout SourcePrinter) {
        fatalError("Must be implemented by subclass")
    }

    var protoFullName: String {
        enumDescriptor.fullName
    }

    func generateRuntimeSupport(printer p: inout SourcePrinter) {
        withEffectiveVisibility(in: &p) { p in
            let annotatedFullName = p.annotatedTypeName(swiftFullName, for: enumDescriptor)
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
                let spiAttribute: String? =
                    p.environment.visibility == "public" ? "@_spi(ForGeneratedCodeOnly)" : nil

                p.emit { v in
                    """

                    nonisolated extension \(annotatedFullName) {
                      \(v.visibility) static let enumSchema = \(v.pb)EnumSchema.resolveGenerated(getter: __\(getterSymbol), witnessThunk: __\(witnessSymbol), mapWitnessThunk: __\(mapWitnessSymbol))
                    }

                    \(spiAttribute)
                    @_silgen_name("\(witnessSymbol)")
                    @Sendable \(v.visibility) func __\(witnessSymbol)(_ out: UnsafeMutableRawPointer) {
                        out.assumingMemoryBound(to: (\(v.pb)EnumSchema.InvokeWitnessFunction?).self).pointee = \(v.pb)EnumWitnesses<\(swiftFullName)>.perform
                    }

                    \(spiAttribute)
                    @_silgen_name("\(mapWitnessSymbol)")
                    @Sendable \(v.visibility) func __\(mapWitnessSymbol)(_ keyKindRaw: UInt8, _ out: UnsafeMutableRawPointer) {
                        out.assumingMemoryBound(to: (\(v.pb)MessageSchema.InvokeWitnessFunction?).self).pointee = \(swiftFullName)._protobuf_mapWitness(for: \(v.pb)ProtobufMapKeyKind(rawValue: keyKindRaw)!)
                    }
                    """
                }
            } else {
                p.emit { v in
                    """

                    nonisolated extension \(annotatedFullName) {
                      private static let _protobuf_enumSchemaString: Swift.StaticString = "\(enumSchemaCalculator.schemaLiteral)"
                      private static let _protobuf_reflectionData: Swift.StaticString = "\(compressedReflectionData)"
                      \(v.visibility) static let enumSchema = \(v.pb)EnumSchema(schema: _protobuf_enumSchemaString, reflection: _protobuf_reflectionData, invokeWitness: \(v.pb)EnumWitnesses<Self>.perform)
                    }
                    """
                }
            }
        }
    }

    func generateSchemaFileContent(printer p: inout SourcePrinter) {
        withEffectiveVisibility(in: &p) { p in
            let symbolPrefix = namer.dynamicSymbolName(forProtoFullName: enumDescriptor.fullName, suffix: "")
            let getterSymbol = "\(symbolPrefix)_getEnumSchema"
            let witnessSymbol = "\(symbolPrefix)_getEnumWitness"
            let reflectionSymbol = "\(symbolPrefix)_getReflection"
            let liveSupportSymbol = "\(symbolPrefix)_liveSupport"
            let spiAttribute: String? =
                p.environment.visibility == "public" ? "@_spi(ForGeneratedCodeOnly)" : nil

            p.emit { v in
                """

                private let __\(symbolPrefix)_schemaString: Swift.StaticString = "\(enumSchemaCalculator.schemaLiteral)"
                private let __\(symbolPrefix)_reflectionData: Swift.StaticString = "\(compressedReflectionData)"

                #if canImport(Darwin)
                private let __\(symbolPrefix)_schema = \(v.pb)EnumSchema(schema: __\(symbolPrefix)_schemaString, reflectionSymbol: "\(reflectionSymbol)", witnessSymbol: "\(witnessSymbol)", dynamicLookupThunk: __\(getterSymbol))
                #else
                private let __\(symbolPrefix)_schema = \(v.pb)EnumSchema(schema: __\(symbolPrefix)_schemaString, reflection: __\(symbolPrefix)_reflectionData, witnessSymbol: "\(witnessSymbol)", dynamicLookupThunk: __\(getterSymbol))
                #endif

                \(spiAttribute)
                @_silgen_name("\(getterSymbol)")
                @Sendable \(v.visibility) func __\(getterSymbol)(_ out: UnsafeMutableRawPointer) {
                    out.assumingMemoryBound(to: (\(v.pb)EnumSchema?).self).pointee = __\(symbolPrefix)_schema
                }

                #if canImport(Darwin)
                \(spiAttribute)
                @_silgen_name("\(reflectionSymbol)")
                @Sendable \(v.visibility) func __\(reflectionSymbol)(_ out: UnsafeMutableRawPointer) {
                    out.assumingMemoryBound(to: (Swift.StaticString?).self).pointee = __\(symbolPrefix)_reflectionData
                    _ = __\(symbolPrefix)_schema
                }

                \(spiAttribute)
                @section("__TEXT,__pb_refl,regular,pure_instructions+live_support")
                \(v.visibility) func __\(liveSupportSymbol)(_ out: UnsafeMutableRawPointer) {
                    out.storeBytes(
                        of: \(v.pb)_protobuf_resolveReflection(named:),
                        as: (@convention(thin) @Sendable (Swift.StaticString) -> Swift.StaticString?).self
                    )
                    let p = out.assumingMemoryBound(to: \(v.pb)EnumSchema.DynamicLookupThunk.self)
                    p[1] = __\(reflectionSymbol)
                }
                #endif
                """
            }
        }
    }

    /// Iterates over the cases in the protobuf enum and generates the appropriate cases or static properties.
    ///
    /// This default implementation simply calls either `generateCaseDeclaration` or `generateAliasDeclaration` as
    /// appropriate for each case in the enum. Subclasses can override this if they wish to print additional code
    /// immediately before or after those cases.
    func generateCaseDeclarations(to p: inout SourcePrinter) {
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
    private func printComments(of valueDescriptor: EnumValueDescriptor, to p: inout SourcePrinter) {
        let comments = valueDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
        if !comments.isEmpty {
            p.emit()
            p.emit("\(comments)")
        }
    }

    /// Prints the static property corresponding to an enum value alias.
    private func generateAliasDeclaration(
        alias aliasDescriptor: EnumValueDescriptor,
        original originalDescriptor: EnumValueDescriptor,
        to p: inout SourcePrinter
    ) {
        let aliasName = namer.relativeName(enumValue: aliasDescriptor)
        let originalName = namer.relativeName(enumValue: originalDescriptor)
        let aliasAnnotation = p.annotation(for: aliasDescriptor)
        p.emit { v in
            "\(v.visibility) static let \(aliasName, annotatedWith: aliasAnnotation) = \(originalName)"
        }
    }
}

/// Generates an open protobuf enum as a Swift enum.
private final class OpenEnumGenerator: EnumGenerator {
    fileprivate override init(
        descriptor: EnumDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer
    ) throws {
        assert(!descriptor.isClosed, "OpenEnumGenerator should only be created for open enums")
        try super.init(descriptor: descriptor, generatorOptions: generatorOptions, namer: namer)
    }

    override func generateTypeDeclaration(to p: inout SourcePrinter) {
        withEffectiveVisibility(in: &p) { p in
            let comments = enumDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
            // `@nonexhaustive` is only valid on `public` or `package` declarations; skip it
            // when visibility is forced internal (e.g. `swift_protobuf.ImplicitWeakEnum`).
            let enumAnnotation = p.environment.visibility.isEmpty ? "" : generatorOptions.enumAnnotation
            let cases = p.capture { generateCaseDeclarations(to: &$0) }
            let members = [
                p.capture { generateInitRawValue(to: &$0) },
                p.capture { generateRawValueProperty(to: &$0) },
                p.capture { generateCaseIterableConformance(to: &$0) },
            ]

            let declAnnotation = p.annotation(for: enumDescriptor)
            p.emit { v in
                """

                \(comments)
                \(enumAnnotation) \(v.visibility) nonisolated enum \(swiftRelativeName, annotatedWith: declAnnotation): \(v.pb)Enum, \(Self.requiredProtocolConformancesForEnums) {
                  \(v.visibility) typealias RawValue = Swift.Int
                  \(cases)

                  \(v.visibility) init() {
                    self = \(swiftDefaultValue)
                  }

                  \(members, style: .blankLineSeparated)

                }
                """
            }
        }
    }

    override func generateCaseDeclarations(to p: inout SourcePrinter) {
        super.generateCaseDeclarations(to: &p)
        p.emit("case \(unrecognizedCaseName)(Swift.Int)")
    }

    override func generateCaseDeclaration(for enumValueDescriptor: EnumValueDescriptor, to p: inout SourcePrinter) {
        let relativeName = namer.relativeName(enumValue: enumValueDescriptor)
        let valueAnnotation = p.annotation(for: enumValueDescriptor)
        p.emit("case \(relativeName, annotatedWith: valueAnnotation) // = \(enumValueDescriptor.number)")
    }

    /// Generates `init?(rawValue:)` for the enum.
    ///
    /// - Parameter p: The source printer.
    private func generateInitRawValue(to p: inout SourcePrinter) {
        let cases = p.captureList(mainEnumValueDescriptorsSorted, style: .lines) { p, value in
            let dottedName = namer.dottedRelativeName(enumValue: value)
            p.emit("case \(value.number): self = \(dottedName)")
        }
        p.emit { v in
            """
            \(v.visibility) init?(rawValue: Swift.Int) {
              switch rawValue {
              \(cases)
              default: self = .\(unrecognizedCaseName)(rawValue)
              }
            }
            """
        }
    }

    /// Generates the `rawValue` property of the enum.
    ///
    /// - Parameter p: The source printer.
    private func generateRawValueProperty(to p: inout SourcePrinter) {
        // See https://github.com/apple/swift-protobuf/issues/904 for full
        // details on why maxCasesInSwitch is necessary.
        let maxCasesInSwitch = generatorOptions.maxCasesInSwitch
        let neededCases = mainEnumValueDescriptorsSorted.count + 1
        let useMultipleSwitches = neededCases > maxCasesInSwitch

        let body = p.capture { p in
            if useMultipleSwitches {
                for (i, v) in mainEnumValueDescriptorsSorted.enumerated() {
                    if (i % maxCasesInSwitch) == 0 {
                        if i > 0 {
                            p.emit(
                                """
                                default: break
                                }
                                """
                            )
                        }
                        p.emit("switch self {")
                    }
                    let dottedName = namer.dottedRelativeName(enumValue: v)
                    p.emit("case \(dottedName): return \(v.number)")
                }
                p.emit("case .\(unrecognizedCaseName)(let i): return i")
                p.emit(
                    """
                    default: break
                    }

                    // Can't get here, all the cases are listed in the above switches.
                    // See https://github.com/apple/swift-protobuf/issues/904 for more details.
                    fatalError()
                    """
                )
            } else {
                let cases = p.captureList(mainEnumValueDescriptorsSorted, style: .lines) { p, value in
                    let dottedName = namer.dottedRelativeName(enumValue: value)
                    p.emit("case \(dottedName): return \(value.number)")
                }
                p.emit(
                    """
                    switch self {
                    \(cases)
                    case .\(unrecognizedCaseName)(let i): return i
                    }
                    """
                )
            }
        }

        p.emit { v in
            """
            \(v.visibility) var rawValue: Swift.Int {
              \(body)
            }
            """
        }
    }

    private func generateCaseIterableConformance(to p: inout SourcePrinter) {

        let cases = valuesIgnoringAliases.map { namer.dottedRelativeName(enumValue: $0) }
        p.emit { v in
            """
            // The compiler won't synthesize support with the \(unrecognizedCaseName) case.
            \(v.visibility) static let allCases: [\(swiftFullName)] = [
              \(cases, style: .multilineCommaTrailing)
            ]
            """
        }
    }
}

/// Generates a closed protobuf enum as a Swift enum.
private final class ClosedEnumGenerator: EnumGenerator {
    override func generateTypeDeclaration(to p: inout SourcePrinter) {
        withEffectiveVisibility(in: &p) { p in
            let comments = enumDescriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
            let cases = p.capture { generateCaseDeclarations(to: &$0) }
            let declAnnotation = p.annotation(for: enumDescriptor)
            p.emit { v in
                """

                \(comments)
                \(v.visibility) nonisolated enum \(swiftRelativeName, annotatedWith: declAnnotation): Swift.Int, \(v.pb)Enum, \(Self.requiredProtocolConformancesForEnums) {
                  \(cases)

                  \(v.visibility) init() {
                    self = \(swiftDefaultValue)
                  }

                }
                """
            }
        }
    }

    override func generateCaseDeclaration(for enumValueDescriptor: EnumValueDescriptor, to p: inout SourcePrinter) {
        let relativeName = namer.relativeName(enumValue: enumValueDescriptor)
        let valueAnnotation = p.annotation(for: enumValueDescriptor)
        p.emit("case \(relativeName, annotatedWith: valueAnnotation) = \(enumValueDescriptor.number)")
    }
}
