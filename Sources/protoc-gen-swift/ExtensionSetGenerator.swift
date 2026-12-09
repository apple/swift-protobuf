// Sources/protoc-gen-swift/ExtensionSetGenerator.swift - Handle Proto2 extension
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Each instance of ExtensionGenerator represents a single Proto2 extension
/// and contains the logic necessary to emit the various required sources.
/// Note that this wraps the same FieldDescriptorProto used by MessageFieldGenerator,
/// even though the Swift source emitted is very, very different.
///
// -----------------------------------------------------------------------------
import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

/// Provides the generation for extensions in a file.
class ExtensionSetGenerator {

    /// Private helper used for the ExtensionSetGenerator.
    private class ExtensionGenerator: FieldGeneratorBase, FieldGenerator {
        let generatorOptions: GeneratorOptions
        let namer: SwiftProtobufNamer

        let comments: String
        let containingTypeSwiftFullName: String
        let swiftFullExtensionName: String

        var submessageOrEnumReference: SubmessageOrEnumReference?

        // For `FieldGenerator` conformance; extension fields are never oneof members.
        var oneofIndex: Int? { nil }

        // For `FieldGenerator` conformance; extension fields track presence differently so we
        // just zero it out in the field layout.
        var presence: FieldPresence {
            get { .hasBit(0) }
            set { preconditionFailure("this should be unreachable; it is a generator bug") }
        }

        init(descriptor: FieldDescriptor, generatorOptions: GeneratorOptions, namer: SwiftProtobufNamer) {
            self.generatorOptions = generatorOptions
            self.namer = namer

            swiftFullExtensionName = namer.fullName(extensionField: descriptor)

            comments = descriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
            containingTypeSwiftFullName = namer.fullName(message: descriptor.containingType)

            switch descriptor.type {
            case .group:
                let swiftSingularType = descriptor.swiftSingularType(namer: namer)
                submessageOrEnumReference = .message(
                    swiftTypeName: swiftSingularType,
                    protoFullName: descriptor.messageType!.fullName
                )
            case .message:
                if descriptor.isMap {
                    let entrySchemaName = MapEntryGenerator.schemaName(for: descriptor.messageType!)
                    submessageOrEnumReference = .map(schemaName: entrySchemaName, valueKind: .other)
                } else {
                    let swiftSingularType = descriptor.swiftSingularType(namer: namer)
                    submessageOrEnumReference = .message(
                        swiftTypeName: swiftSingularType,
                        protoFullName: descriptor.messageType!.fullName
                    )
                }
            case .enum:
                let swiftSingularType = descriptor.swiftSingularType(namer: namer)
                submessageOrEnumReference = .enum(
                    swiftTypeName: swiftSingularType,
                    protoFullName: descriptor.enumType!.fullName
                )
            default:
                submessageOrEnumReference = nil
            }

            super.init(descriptor: descriptor)
        }

        var extensionFieldType: String {
            let label: String
            if fieldDescriptor.isRequired {
                label = "Required"
            } else if fieldDescriptor.isRepeated {
                label = fieldDescriptor.isPacked ? "Packed" : "Repeated"
            } else {
                label = "Optional"
            }

            let modifier: String
            switch fieldDescriptor.type {
            case .group: modifier = "Group"
            case .message: modifier = "Message"
            case .enum: modifier = "Enum"
            default: modifier = ""
            }

            return "\(namer.swiftProtobufModulePrefix)\(label)\(modifier)ExtensionField"
        }

        func generateProtobufExtensionDeclarations(printer p: inout CodePrinter) throws {
            let extensionName: String
            if fieldDescriptor.containingType.useMessageSetWireFormat && fieldDescriptor.type == .message
                && (!fieldDescriptor.isRepeated && !fieldDescriptor.isRequired)
                && fieldDescriptor.messageType === fieldDescriptor.extensionScope
            {
                extensionName = fieldDescriptor.messageType!.fullName
            } else {
                extensionName = fieldDescriptor.fullName
            }

            let extensionSchemaCalculator = try MessageSchemaCalculator(
                extensionField: self,
                extensionName: generatorOptions.experimentalHiddenNames.contains(.fields) ? "" : extensionName,
                isMessageSetExtension: fieldDescriptor.containingType.useMessageSetWireFormat
            )
            let schemaLiteral = extensionSchemaCalculator.schemaLiteral
            let visibility = generatorOptions.visibilitySourceSnippet
            let isFileScope = fieldDescriptor.extensionScope == nil
            let scope = isFileScope ? "" : "static "
            // File-scope extension declarations are emitted as top-level `let`s,
            // so they need `nonisolated` directly. When nested in an extension
            // block, the surrounding `nonisolated extension` already covers them.
            let nonisolated = isFileScope ? "nonisolated " : ""
            let swiftRelativeExtensionName = namer.relativeName(extensionField: fieldDescriptor)

            let schemaType: String
            if generatorOptions.experimentalWeakImports {
                schemaType = "\(namer.swiftProtobufModulePrefix)ExtensionSchema"
            } else {
                let traitsType = fieldDescriptor.traitsType(namer: namer)
                schemaType =
                    "\(namer.swiftProtobufModulePrefix)MessageExtension<\(extensionFieldType)<\(traitsType)>, \(containingTypeSwiftFullName)>"
            }

            p.print(
                "\(comments)\(visibility)\(nonisolated)\(scope)let \(swiftRelativeExtensionName) = \(schemaType)("
            )
            p.withIndentation { p in
                p.print(#"schema: "\#(schemaLiteral)","#)

                // We generate these as separate functions because it increases the compiler's
                // ability to do identical function folding. For example, all extension fields that
                // extend the same message will generate identical `extendedMessageResolver`
                // closures, and the compiler/linker can merge them.
                //
                // Since an extension is just a single field, there will be either zero or one of
                // these.
                if let field = extensionSchemaCalculator.submessageOrEnumFields.first {
                    p.print(#"extendedMessageResolver: { \#(containingTypeSwiftFullName).messageSchema },"#)
                    let resolver: String
                    switch field.kind {
                    case .message(let swiftTypeName, let protoFullName):
                        if generatorOptions.experimentalWeakImports {
                            let symbol = namer.dynamicSymbolName(
                                forProtoFullName: protoFullName,
                                suffix: "_getMessageSchema"
                            )
                            resolver =
                                "\(namer.swiftProtobufModulePrefix)MessageSchema.resolveLazy(named: \"\(symbol)\").map(\(namer.swiftProtobufModulePrefix)SubmessageOrEnumSchema.message)"
                        } else {
                            resolver = ".message(\(swiftTypeName).messageSchema)"
                        }
                    case .enum(let swiftTypeName, let protoFullName):
                        if generatorOptions.experimentalWeakImports {
                            let symbol = namer.dynamicSymbolName(
                                forProtoFullName: protoFullName,
                                suffix: "_getEnumSchema"
                            )
                            resolver =
                                "\(namer.swiftProtobufModulePrefix)EnumSchema.resolveLazy(named: \"\(symbol)\").map(\(namer.swiftProtobufModulePrefix)SubmessageOrEnumSchema.enum)"
                        } else {
                            resolver = ".enum(\(swiftTypeName).enumSchema)"
                        }
                    case .map:
                        preconditionFailure("unreachable; extensions cannot be map fields")
                    }
                    p.print("submessageOrEnumResolver: { \(resolver) }")
                } else {
                    p.print(#"extendedMessageResolver: { \#(containingTypeSwiftFullName).messageSchema }"#)
                }
            }
            p.print(")")
        }

        func generateInterface(printer p: inout CodePrinter) {
            let visibility = generatorOptions.visibilitySourceSnippet
            let apiType = fieldDescriptor.swiftType(namer: namer)
            let extensionNames = namer.messagePropertyNames(extensionField: fieldDescriptor)
            let defaultValue = fieldDescriptor.swiftDefaultValue(namer: namer)

            // ExtensionSetGenerator provides the context to write out the properties.
            p.print(
                "",
                "\(comments)\(visibility)var \(extensionNames.value): \(apiType) {"
            )
            let isSingularMessage =
                !fieldDescriptor.isRepeated && (fieldDescriptor.type == .message || fieldDescriptor.type == .group)
            let isSingularEnum =
                !fieldDescriptor.isRepeated && fieldDescriptor.type == .enum
            let getCall: String
            let setCall: String
            if isSingularMessage && generatorOptions.experimentalWeakImports {
                getCall = "messageValue(of: \(swiftFullExtensionName))"
                setCall = "updateValue(of: \(swiftFullExtensionName), to: newValue)"
            } else if isSingularEnum && generatorOptions.experimentalWeakImports {
                getCall = "enumValue(of: \(swiftFullExtensionName), default: \(defaultValue))"
                setCall = "updateEnumValue(of: \(swiftFullExtensionName), to: newValue)"
            } else {
                getCall = "value(of: \(swiftFullExtensionName), default: \(defaultValue))"
                setCall = "updateValue(of: \(swiftFullExtensionName), to: newValue)"
            }
            p.printIndented(
                "get { _protobuf_extensionStorage().\(getCall) }",
                "set { _protobuf_uniqueExtensionStorage().\(setCall) }"
            )
            p.print("}")

            // Repeated extension fields can use .isEmpty and clear by setting to the empty list.
            // Everything else gets a "has" helper.
            if !fieldDescriptor.isRepeated {
                p.print(
                    "/// Returns true if extension `\(swiftFullExtensionName)`\n/// has been explicitly set.",
                    "\(visibility)var \(extensionNames.has): Bool { _protobuf_extensionStorage().hasValue(for: \(swiftFullExtensionName)) }"
                )
                p.print(
                    "/// Clears the value of extension `\(swiftFullExtensionName)`.",
                    "/// Subsequent reads from it will return its default value.",
                    "\(visibility)mutating func \(extensionNames.clear)() { _protobuf_uniqueExtensionStorage().clearValue(of: \(swiftFullExtensionName)) }"
                )
            }
        }
    }

    private let fileDescriptor: FileDescriptor
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer

    // The order of these is as they are created, so it keeps them grouped by
    // where they were declared.
    private var extensions: [ExtensionGenerator] = []

    var isEmpty: Bool { extensions.isEmpty }

    init(
        fileDescriptor: FileDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer
    ) {
        self.fileDescriptor = fileDescriptor
        self.generatorOptions = generatorOptions
        self.namer = namer
    }

    func add(extensionFields: [FieldDescriptor]) {
        for e in extensionFields {
            let extensionGenerator = ExtensionGenerator(
                descriptor: e,
                generatorOptions: generatorOptions,
                namer: namer
            )
            extensions.append(extensionGenerator)
        }
    }

    /// Returns the proto full names of all submessage and enum types referenced by extension
    /// fields in this file that extend `containingType`, so `containingType`'s `.pbschema.swift`
    /// `live_support` stub can retain their reflection and schema symbols when reflection is used.
    func referencedSubmessageAndEnumProtoFullNames(
        forContainingTypeProtoFullName containingType: String
    ) -> [String] {
        var result = [String]()
        for e in extensions where e.fieldDescriptor.containingType.fullName == containingType {
            switch e.submessageOrEnumReference {
            case .message(_, let protoFullName), .enum(_, let protoFullName):
                result.append(protoFullName)
            case .map, nil:
                break
            }
        }
        return result
    }

    /// Generates a Darwin-only `live_support` stub that keeps the reflection and schema symbols of submessage and enum
    /// types used by extensions in this file that extend messages defined in other files.
    ///
    /// Extensions of messages defined in this file are already covered by the extended message's own stub in
    /// `.pbschema.swift`. For extensions of messages from other files, nothing else references the payload type's
    /// schema object, so `-dead_strip` would drop it even when reflection-based formats (JSON, TextFormat) are used.
    /// The stub is emitted into `.pb.swift` alongside the extension objects so that it is loaded from a static archive
    /// whenever any extension in this file is used, while it is still stripped (along with the payload schemas) when
    /// reflection is never used.
    func generateCrossFileExtensionLiveSupport(printer p: inout CodePrinter) {
        guard generatorOptions.experimentalWeakImports else { return }

        var firstExtensionFullName: String?
        var referencedTypes = [(protoFullName: String, isDefinedInFile: Bool)]()
        var seenProtoFullNames = Set<String>()
        for e in extensions where e.fieldDescriptor.containingType.file !== fileDescriptor {
            let protoFullName: String
            let typeFile: FileDescriptor
            switch e.submessageOrEnumReference {
            case .message(_, let name):
                protoFullName = name
                typeFile = e.fieldDescriptor.messageType!.file
            case .enum(_, let name):
                protoFullName = name
                typeFile = e.fieldDescriptor.enumType!.file
            case .map, nil:
                continue
            }
            if firstExtensionFullName == nil {
                firstExtensionFullName = e.fieldDescriptor.fullName
            }
            if seenProtoFullNames.insert(protoFullName).inserted {
                referencedTypes.append((protoFullName, typeFile === fileDescriptor))
            }
        }
        guard let firstExtensionFullName else { return }

        let visibility = generatorOptions.visibilitySourceSnippet
        let spiSnippet =
            !visibility.isEmpty && generatorOptions.visibility == .public ? "@_spi(ForGeneratedCodeOnly)\n" : ""
        let liveSupportSymbol = namer.dynamicSymbolName(
            forProtoFullName: firstExtensionFullName,
            suffix: "_liveSupport"
        )
        let modulePrefix = namer.swiftProtobufModulePrefix

        p.print(
            "",
            "#if canImport(Darwin)"
        )
        for (protoFullName, isDefinedInFile) in referencedTypes where !isDefinedInFile {
            let targetSym = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getReflection")
            p.print(
                "@_silgen_name(\"\(targetSym)\")",
                "@Sendable private func __extern_\(targetSym)(_ out: UnsafeMutableRawPointer)",
                ""
            )
        }
        p.print(
            "\(spiSnippet)@section(\"__TEXT,__pb_refl,regular,pure_instructions+live_support\")",
            "\(visibility)func __\(liveSupportSymbol)(_ out: UnsafeMutableRawPointer) {",
            "    out.storeBytes(",
            "        of: \(modulePrefix)_protobuf_resolveReflection(named:),",
            "        as: (@convention(thin) @Sendable (Swift.StaticString) -> Swift.StaticString?).self",
            "    )",
            "    let p = out.assumingMemoryBound(to: \(modulePrefix)MessageSchema.DynamicLookupThunk.self)"
        )
        for (idx, (protoFullName, isDefinedInFile)) in referencedTypes.enumerated() {
            let targetSym = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getReflection")
            let thunk = isDefinedInFile ? "__\(targetSym)" : "__extern_\(targetSym)"
            p.print("    p[\(idx + 1)] = \(thunk)")
        }
        p.print(
            "}",
            "#endif"
        )
    }

    func generateMessageSwiftExtensions(printer p: inout CodePrinter) {
        guard !extensions.isEmpty else { return }

        p.print(
            """

            // MARK: - Extension Properties

            // Swift Extensions on the extended Messages to add easy access to the declared
            // extension fields. The names are based on the extension field name from the proto
            // declaration. To avoid naming collisions, the names are prefixed with the name of
            // the scope where the extend directive occurs.
            """
        )

        // Reorder the list so they are grouped by the Message being extended, but
        // maintaining the order they were within the file within those groups.
        let grouped: [ExtensionGenerator] = extensions.enumerated().sorted {
            // When they extend the same Message, use the original order.
            if $0.element.containingTypeSwiftFullName == $1.element.containingTypeSwiftFullName {
                return $0.offset < $1.offset
            }
            // Otherwise, sort by the Message being extended.
            return $0.element.containingTypeSwiftFullName < $1.element.containingTypeSwiftFullName
        }.map {
            // Now strip off the original index to just get the list of ExtensionGenerators
            // again.
            $0.element
        }

        // Loop through the group list and each time a new containing type is hit,
        // generate the Swift Extension block. This way there is only one Swift
        // Extension for each Message rather then one for every extension.  This make
        // the file a little easier to navigate.
        var currentType: String = ""
        for e in grouped {
            if currentType != e.containingTypeSwiftFullName {
                if !currentType.isEmpty {
                    p.outdent()
                    p.print("}")
                }
                currentType = e.containingTypeSwiftFullName
                p.print(
                    "",
                    "nonisolated extension \(currentType) {"
                )
                p.indent()
            }
            e.generateInterface(printer: &p)
        }
        p.outdent()
        p.print(
            "",
            "}"
        )
    }

    func generateFileProtobufExtensionRegistry(printer p: inout CodePrinter) {
        guard !extensions.isEmpty else { return }

        let pathParts = NamingUtils.splitPath(pathname: fileDescriptor.name)
        let filenameAsIdentifier = NamingUtils.toUpperCamelCase(pathParts.base)
        let filePrefix = namer.typePrefix(forFile: fileDescriptor)
        p.print(
            """

            // MARK: - File's ExtensionMap: \(filePrefix)\(filenameAsIdentifier)_Extensions

            /// A `\(namer.swiftProtobufModulePrefix)SimpleExtensionMap` that includes all of the extensions defined by
            /// this .proto file. It can be used in parsing, or it can be combined with other
            /// `\(namer.swiftProtobufModulePrefix)SimpleExtensionMap`s to create a larger `\(namer.swiftProtobufModulePrefix)SimpleExtensionMap`.
            \(generatorOptions.visibilitySourceSnippet)nonisolated let \(filePrefix)\(filenameAsIdentifier)_Extensions: \(namer.swiftProtobufModulePrefix)SimpleExtensionMap = [
            """
        )
        p.withIndentation { p in
            let lastIndex = extensions.count - 1
            for (i, e) in extensions.enumerated() {
                p.print("\(e.swiftFullExtensionName)\(i != lastIndex ? "," : "")")
            }
        }
        p.print("]")
    }

    func generateProtobufExtensionDeclarations(printer p: inout CodePrinter) throws {
        guard !extensions.isEmpty else { return }

        p.print(
            """

            // Extension Objects - The only reason these might be needed is when manually
            // constructing an `ExtensionMap`. Otherwise, use the above _Extension Properties_
            // accessors for the extension fields on the messages directly.
            """
        )

        func endScope() {
            p.outdent()
            p.print("}")
            p.outdent()
            p.print("}")
        }

        let visibility = generatorOptions.visibilitySourceSnippet
        var currentScope: Descriptor? = nil
        var addNewline = true
        for e in extensions {
            if currentScope !== e.fieldDescriptor.extensionScope {
                if currentScope != nil { endScope() }
                currentScope = e.fieldDescriptor.extensionScope
                let scopeSwiftFullName = namer.fullName(message: currentScope!)
                p.print(
                    "",
                    "nonisolated extension \(scopeSwiftFullName) {"
                )
                p.indent()
                p.print("\(visibility)enum Extensions {")
                p.indent()
                addNewline = false
            }

            if addNewline {
                p.print()
            } else {
                addNewline = true
            }
            try e.generateProtobufExtensionDeclarations(printer: &p)
        }
        if currentScope != nil { endScope() }
    }
}
