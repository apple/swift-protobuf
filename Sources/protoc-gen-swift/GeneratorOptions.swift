// Sources/protoc-gen-swift/GeneratorOptions.swift - Wrapper for generator options
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobufPluginLibrary

package class GeneratorOptions {
    enum OutputNaming {
        case fullPath
        case pathToUnderscores
        case dropPath

        init?(flag: String) {
            switch flag.lowercased() {
            case "fullpath", "full_path":
                self = .fullPath
            case "pathtounderscores", "path_to_underscores":
                self = .pathToUnderscores
            case "droppath", "drop_path":
                self = .dropPath
            default:
                return nil
            }
        }
    }

    package enum EnumGeneration: String {
        case none
        case nonexhaustive
        case nonexhaustiveWarn

        init?(flag: String) {
            switch flag.lowercased() {
            case "none":
                self = .none
            case "nonexhaustive":
                self = .nonexhaustive
            case "nonexhaustivewarn":
                self = .nonexhaustiveWarn
            default:
                return nil
            }
        }
    }

    package enum Visibility: String {
        case `internal`
        case `public`
        case `package`

        init?(flag: String) {
            self.init(rawValue: flag.lowercased())
        }
    }

    package enum ImportDirective: Equatable {
        case accessLevel(Visibility)
        case plain
        case implementationOnly

        var isAccessLevel: Bool {
            switch self {
            case .accessLevel: return true
            default: return false
            }
        }

        var snippet: String {
            switch self {
            case let .accessLevel(visibility):
                return "\(visibility.rawValue) import"
            case .plain:
                return "import"
            case .implementationOnly:
                return "@_implementationOnly import"
            }
        }
    }

    package struct ExperimentalHiddenNames: OptionSet {
        package let rawValue: Int
        package init(rawValue: Int) {
            self.rawValue = rawValue
        }

        package static let fields = ExperimentalHiddenNames(rawValue: 1 << 0)
        package static let enumValues = ExperimentalHiddenNames(rawValue: 1 << 1)
        package static let types = ExperimentalHiddenNames(rawValue: 1 << 2)

        package static let all: ExperimentalHiddenNames = [.fields, .enumValues, .types]

        init?(flag: String) {
            var options: ExperimentalHiddenNames = []
            for part in flag.split(separator: ",") {
                switch part.trimmingCharacters(in: .whitespaces) {
                case "Fields":
                    options.insert(.fields)
                case "EnumValues":
                    options.insert(.enumValues)
                case "Types":
                    options.insert(.types)
                case "All":
                    options.insert(.all)
                default:
                    return nil
                }
            }
            self = options
        }
    }

    let outputNaming: OutputNaming
    let enumGeneration: EnumGeneration
    package let protoToModuleMappings: ProtoFileToModuleMappings
    let visibility: Visibility
    let importDirective: ImportDirective
    let experimentalStripNonfunctionalCodegen: Bool
    package let experimentalHiddenNames: ExperimentalHiddenNames

    // The Swift compiler may fail when checking whether large switch statements
    // are exhaustive. See
    // https://github.com/apple/swift-protobuf/issues/904
    // https://github.com/apple/swift-protobuf/issues/1856
    // for more details.
    // This is a "magic" value, currently picked based on the Swift 6.2
    // compiler, meaning if the error starts to show up
    // again, all one can do is lower the limit.
    let maxCasesInSwitch = 500

    /// A string snippet to insert for the visibility
    let visibilitySourceSnippet: String

    /// A string snippet to insert for the @nonexhaustive attribute, or empty if not applicable.
    var enumAnnotation: String {
        switch enumGeneration {
        case .none: return ""
        case .nonexhaustive: return "@nonexhaustive "
        case .nonexhaustiveWarn: return "@nonexhaustive(warn) "
        }
    }

    package init(parameter: any CodeGeneratorParameter) throws {
        var outputNaming: OutputNaming = .fullPath
        var enumGeneration: EnumGeneration = .none
        var moduleMapPaths: [String] = []
        var visibility: Visibility = .internal
        var swiftProtobufModuleName: String? = nil
        var implementationOnlyImports: Bool = false
        var useAccessLevelOnImports = false
        var experimentalStripNonfunctionalCodegen: Bool = false
        var experimentalHiddenNames: ExperimentalHiddenNames = []

        for pair in parameter.parsedPairs {
            switch pair.key {
            case "FileNaming":
                if let naming = OutputNaming(flag: pair.value) {
                    outputNaming = naming
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "EnumGeneration":
                if let generation = EnumGeneration(flag: pair.value) {
                    enumGeneration = generation
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "ProtoPathModuleMappings":
                if !pair.value.isEmpty {
                    moduleMapPaths.append(pair.value)
                }
            case "Visibility":
                if let value = Visibility(flag: pair.value) {
                    visibility = value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "SwiftProtobufModuleName":
                // This option is not documented in PLUGIN.md, because it's a feature
                // that would ordinarily not be required for a given adopter.
                if isValidSwiftIdentifier(pair.value) {
                    swiftProtobufModuleName = pair.value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "ImplementationOnlyImports":
                if let value = Bool(pair.value) {
                    implementationOnlyImports = value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "UseAccessLevelOnImports":
                if let value = Bool(pair.value) {
                    useAccessLevelOnImports = value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "experimental_strip_nonfunctional_codegen":
                if pair.value.isEmpty {  // Also support option without any value.
                    experimentalStripNonfunctionalCodegen = true
                } else if let value = Bool(pair.value) {
                    experimentalStripNonfunctionalCodegen = value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            case "ExperimentalHiddenNames":
                if let value = ExperimentalHiddenNames(flag: pair.value) {
                    experimentalHiddenNames = value
                } else {
                    throw GenerationError.invalidParameterValue(
                        name: pair.key,
                        value: pair.value
                    )
                }
            default:
                throw GenerationError.unknownParameter(name: pair.key)
            }
        }

        if moduleMapPaths.isEmpty {
            self.protoToModuleMappings = ProtoFileToModuleMappings(swiftProtobufModuleName: swiftProtobufModuleName)
        } else if moduleMapPaths.count == 1 {
            let path = moduleMapPaths[0]
            do {
                self.protoToModuleMappings = try ProtoFileToModuleMappings(
                    path: path,
                    swiftProtobufModuleName: swiftProtobufModuleName
                )
            } catch {
                throw GenerationError.wrappedError(
                    message: "Parameter 'ProtoPathModuleMappings=\(path)'",
                    error: error
                )
            }
        } else {
            var loaded: [(path: String, mappings: SwiftProtobuf_GenSwift_ModuleMappings)] = []
            for path in moduleMapPaths {
                do {
                    let mappings = try ProtoFileToModuleMappings.loadMappingsProto(path: path)
                    // Validate the file on its own so a self-conflict reports
                    // duplicateProtoPathMapping.
                    _ = try ProtoFileToModuleMappings(
                        moduleMappingsProto: mappings,
                        swiftProtobufModuleName: swiftProtobufModuleName
                    )
                    loaded.append((path: path, mappings: mappings))
                } catch {
                    throw GenerationError.wrappedError(
                        message: "Parameter 'ProtoPathModuleMappings=\(path)'",
                        error: error
                    )
                }
            }
            do {
                self.protoToModuleMappings = try ProtoFileToModuleMappings(
                    mergingModuleMappings: loaded,
                    swiftProtobufModuleName: swiftProtobufModuleName
                )
            } catch let error as ProtoFileToModuleMappings.LoadError {
                switch error {
                case .conflictingProtoPathMappings(
                    _,
                    _,
                    let firstMappingFile,
                    _,
                    let secondMappingFile
                ):
                    throw GenerationError.wrappedError(
                        message:
                            "Parameter 'ProtoPathModuleMappings=\(firstMappingFile), \(secondMappingFile)'",
                        error: error
                    )
                default:
                    let paths = moduleMapPaths.joined(separator: ", ")
                    throw GenerationError.wrappedError(
                        message: "Parameter 'ProtoPathModuleMappings=\(paths)'",
                        error: error
                    )
                }
            } catch {
                let paths = moduleMapPaths.joined(separator: ", ")
                throw GenerationError.wrappedError(
                    message: "Parameter 'ProtoPathModuleMappings=\(paths)'",
                    error: error
                )
            }
        }

        self.outputNaming = outputNaming
        self.enumGeneration = enumGeneration
        self.visibility = visibility

        switch visibility {
        case .internal:
            visibilitySourceSnippet = ""
        case .public:
            visibilitySourceSnippet = "public "
        case .package:
            visibilitySourceSnippet = "package "
        }

        self.experimentalStripNonfunctionalCodegen = experimentalStripNonfunctionalCodegen
        self.experimentalHiddenNames = experimentalHiddenNames

        switch (implementationOnlyImports, useAccessLevelOnImports) {
        case (false, false): self.importDirective = .plain
        case (false, true): self.importDirective = .accessLevel(visibility)
        case (true, false): self.importDirective = .implementationOnly
        case (true, true):
            throw GenerationError.message(
                message: """
                    When using access levels on imports the @_implementationOnly option is unnecessary.
                    Disable @_implementationOnly imports.
                    """
            )
        }

        // ------------------------------------------------------------------------
        // Now do "cross option" validations.

        if implementationOnlyImports && self.visibility != .internal {
            throw GenerationError.message(
                message: """
                    Cannot use @_implementationOnly imports when the proto visibility is public or package.
                    Either change the visibility to internal, or disable @_implementationOnly imports.
                    """
            )
        }

        // The majority case is that if `self.protoToModuleMappings.hasMappings` is
        // true, then `self.visibility` should be either `.public` or `.package`.
        // However, it is possible for someone to put top most proto files (ones
        // not imported into other proto files) in a different module, and use
        // internal visibility there. i.e. -
        //
        //    module One:
        //    - foo.pb.swift from foo.proto generated with "public" visibility.
        //    module Two:
        //    - bar.pb.swift from bar.proto (which does `import foo.proto`)
        //      generated with "internal" visibility.
        //
        // Since this support is possible/valid, there's no good way a "bad" case
        // (i.e. - if foo.pb.swift was generated with "internal" visibility). So
        // no options validation here, and instead developers would have to figure
        // this out via the compiler errors around missing type (when bar.pb.swift
        // gets unknown reference for thing that should be in module One via
        // foo.pb.swift).
    }
}
