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
/// Each instance of ExtensionGenerator represents a single Proto2 extension and contains the logic necessary to emit
/// the various required sources. Note that this wraps the same FieldDescriptorProto used by MessageFieldGenerator, even
/// though the Swift source emitted is very, very different.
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
            get { .hasBit(index: 0, byteOffset: 0) }
            set { preconditionFailure("this should be unreachable; it is a generator bug") }
        }

        init(descriptor: FieldDescriptor, generatorOptions: GeneratorOptions, namer: SwiftProtobufNamer) {
            assert(!descriptor.isMap, "Extensions cannot be map fields")
            self.generatorOptions = generatorOptions
            self.namer = namer

            swiftFullExtensionName = namer.fullName(extensionField: descriptor)

            comments = descriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)
            containingTypeSwiftFullName = namer.fullName(message: descriptor.containingType)

            switch descriptor.type {
            case .group, .message:
                let swiftSingularType = descriptor.swiftSingularType(namer: namer)
                submessageOrEnumReference = .message(
                    swiftTypeName: swiftSingularType,
                    protoFullName: descriptor.messageType!.fullName,
                    isBundled: descriptor.messageType!.file.isBundledProto
                )
            case .enum:
                let swiftSingularType = descriptor.swiftSingularType(namer: namer)
                submessageOrEnumReference = .enum(
                    swiftTypeName: swiftSingularType,
                    protoFullName: descriptor.enumType!.fullName,
                    isBundled: descriptor.enumType!.file.isBundledProto
                )
            default:
                submessageOrEnumReference = nil
            }

            super.init(descriptor: descriptor)
        }

        func extensionFieldType(pbPrefix: String) -> String {
            assert(!fieldDescriptor.isRequired, "Extensions cannot be required fields")
            let label: String
            if fieldDescriptor.isRepeated {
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

            return "\(pbPrefix)\(label)\(modifier)ExtensionField"
        }

        func generateProtobufExtensionDeclarations(printer p: inout SourcePrinter) throws {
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
            let isFileScope = fieldDescriptor.extensionScope == nil
            let scope = isFileScope ? "" : "static"
            // File-scope extension declarations are emitted as top-level `let`s,
            // so they need `nonisolated` directly. When nested in an extension
            // block, the surrounding `nonisolated extension` already covers them.
            let nonisolated = isFileScope ? "nonisolated" : ""
            let swiftRelativeExtensionName = namer.relativeName(extensionField: fieldDescriptor)
            let pbPrefix = p.environment.pb

            let schemaType: String
            if generatorOptions.experimentalWeakImports {
                schemaType = "\(pbPrefix)ExtensionSchema"
            } else {
                let traitsType = fieldDescriptor.traitsType(namer: namer)
                schemaType =
                    "\(pbPrefix)MessageExtension<\(extensionFieldType(pbPrefix: pbPrefix))<\(traitsType)>, \(containingTypeSwiftFullName)>"
            }

            // We generate these as separate functions because it increases the compiler's
            // ability to do identical function folding. For example, all extension fields that
            // extend the same message will generate identical `extendedMessageResolver`
            // closures, and the compiler/linker can merge them.
            //
            // Since an extension is just a single field, there will be either zero or one of
            // these.
            var args = [
                #"schema: "\#(schemaLiteral)""#,
                "extendedMessageResolver: { \(containingTypeSwiftFullName).messageSchema }",
            ]
            if let field = extensionSchemaCalculator.submessageOrEnumFields.first {
                let resolver: String
                switch field.kind {
                case .message(let swiftTypeName, let protoFullName, let isBundled):
                    if generatorOptions.experimentalWeakImports && !isBundled {
                        let symbol = namer.dynamicSymbolName(
                            forProtoFullName: protoFullName,
                            suffix: "_getMessageSchema"
                        )
                        resolver =
                            "\(pbPrefix)MessageSchema.resolveLazy(named: \"\(symbol)\").map(\(pbPrefix)SubmessageOrEnumSchema.message)"
                    } else {
                        resolver = ".message(\(swiftTypeName).messageSchema)"
                    }
                case .enum(let swiftTypeName, let protoFullName, let isBundled):
                    if generatorOptions.experimentalWeakImports && !isBundled {
                        let symbol = namer.dynamicSymbolName(
                            forProtoFullName: protoFullName,
                            suffix: "_getEnumSchema"
                        )
                        resolver =
                            "\(pbPrefix)EnumSchema.resolveLazy(named: \"\(symbol)\").map(\(pbPrefix)SubmessageOrEnumSchema.enum)"
                    } else {
                        resolver = ".enum(\(swiftTypeName).enumSchema)"
                    }
                case .map:
                    preconditionFailure("unreachable; extensions cannot be map fields")
                }
                args.append("submessageOrEnumResolver: { \(resolver) }")
            }

            let extAnnotation = p.annotation(for: fieldDescriptor)
            p.emit { v in
                """
                \(comments)
                \(v.visibility) \(nonisolated) \(scope) let \(swiftRelativeExtensionName, annotatedWith: extAnnotation) = \(schemaType)(
                  \(args, style: .multilineComma)
                )
                """
            }
        }

        func generateInterface(printer p: inout SourcePrinter) {
            let apiType = fieldDescriptor.swiftType(namer: namer)
            let extensionNames = namer.messagePropertyNames(extensionField: fieldDescriptor)
            let defaultValue = fieldDescriptor.swiftDefaultValue(namer: namer)

            let isSingularMessage =
                !fieldDescriptor.isRepeated && (fieldDescriptor.type == .message || fieldDescriptor.type == .group)
            let isSingularEnum =
                !fieldDescriptor.isRepeated && fieldDescriptor.type == .enum
            let getCall: String
            let setCall: String
            let modifyCalls: (slot: String, take: String, finish: String)?
            let useWeakImport = generatorOptions.experimentalWeakImports && fieldDescriptor.usesWeakImportReference
            if fieldDescriptor.isRepeated {
                getCall = "value(of: \(swiftFullExtensionName), default: \(defaultValue))"
                setCall = "updateValue(of: \(swiftFullExtensionName), to: newValue)"
                modifyCalls = (
                    slot: "lookupModifySlot(for: \(swiftFullExtensionName))",
                    take: "takeRepeated(at: _protobuf_slot, as: \(apiType).self)",
                    finish: "finishModifyRepeated(_protobuf_val, of: \(swiftFullExtensionName), slot: _protobuf_slot)"
                )
            } else if isSingularMessage {
                if useWeakImport {
                    getCall = "messageValue(of: \(swiftFullExtensionName))"
                    modifyCalls = (
                        slot: "ensureWeakMessageModifySlot(for: \(swiftFullExtensionName))",
                        take: "takeWeakMessage(at: _protobuf_slot, as: \(apiType).self)",
                        finish: "finishModifyWeakMessage(_protobuf_val, at: _protobuf_slot)"
                    )
                } else {
                    getCall = "value(of: \(swiftFullExtensionName), default: \(defaultValue))"
                    modifyCalls = (
                        slot: "lookupModifySlot(for: \(swiftFullExtensionName))",
                        take: "takeMessage(at: _protobuf_slot, as: \(apiType).self)",
                        finish:
                            "finishModifyMessage(_protobuf_val, of: \(swiftFullExtensionName), slot: _protobuf_slot)"
                    )
                }
                setCall = "updateValue(of: \(swiftFullExtensionName), to: newValue)"
            } else if isSingularEnum && useWeakImport {
                getCall = "enumValue(of: \(swiftFullExtensionName), default: \(defaultValue))"
                setCall = "updateEnumValue(of: \(swiftFullExtensionName), to: newValue)"
                modifyCalls = nil
            } else {
                // Intentionally omit `_modify` for scalar extensions, including `String` and
                // `Data`. In-place mutation of string/bytes extensions is rare compared to
                // repeated or message extensions, and omitting `_modify` avoids the extra
                // generated coroutine and unwind-table overhead for every such extension.
                getCall = "value(of: \(swiftFullExtensionName), default: \(defaultValue))"
                setCall = "updateValue(of: \(swiftFullExtensionName), to: newValue)"
                modifyCalls = nil
            }

            // ExtensionSetGenerator provides the context to write out the properties.
            let modifyAccessor = p.capture { p in
                guard let modifyCalls else { return }
                p.emit(
                    """
                    _modify {
                      let _protobuf_ext = _protobuf_uniqueExtensionStorage()
                      let _protobuf_slot = _protobuf_ext.\(modifyCalls.slot)
                      var _protobuf_val = _protobuf_ext.\(modifyCalls.take)
                      defer { _protobuf_ext.\(modifyCalls.finish) }
                      yield &_protobuf_val
                    }
                    """
                )
            }
            let fieldAnnotation = p.annotation(for: fieldDescriptor)
            p.emit { v in
                """

                \(comments)
                \(v.visibility) var \(extensionNames.value, annotatedWith: fieldAnnotation): \(apiType) {
                  get { _protobuf_extensionStorage().\(getCall) }
                  set { _protobuf_uniqueExtensionStorage().\(setCall) }
                  \(modifyAccessor)
                }
                """
            }

            // Repeated extension fields can use .isEmpty and clear by setting to the empty list.
            // Everything else gets a "has" helper.
            if !fieldDescriptor.isRepeated {
                let clearAnnotation = p.annotation(for: fieldDescriptor, semantic: .set)
                p.emit { v in
                    """
                    /// Returns true if extension `\(swiftFullExtensionName)`
                    /// has been explicitly set.
                    \(v.visibility) var \(extensionNames.has, annotatedWith: fieldAnnotation): Bool { _protobuf_extensionStorage().hasValue(for: \(swiftFullExtensionName)) }
                    /// Clears the value of extension `\(swiftFullExtensionName)`.
                    /// Subsequent reads from it will return its default value.
                    \(v.visibility) mutating func \(extensionNames.clear, annotatedWith: clearAnnotation)() { _protobuf_clearExtensionValue(of: \(swiftFullExtensionName)) }
                    """
                }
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

    /// Returns the proto full names of all submessage and enum types referenced by extension fields in this file that
    /// extend `containingType`, so `containingType`'s `.pbschema.swift` `live_support` stub can retain their reflection
    /// and schema symbols when reflection is used.
    func referencedSubmessageAndEnumProtoFullNames(
        forContainingTypeProtoFullName containingType: String
    ) -> [String] {
        var result = [String]()
        for e in extensions where e.fieldDescriptor.containingType.fullName == containingType {
            switch e.submessageOrEnumReference {
            case .message(_, let protoFullName, false), .enum(_, let protoFullName, false):
                result.append(protoFullName)
            case .message(_, _, true), .enum(_, _, true), .map, nil:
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
    func generateCrossFileExtensionLiveSupport(printer p: inout SourcePrinter) {
        guard generatorOptions.experimentalWeakImports else { return }

        var firstExtensionFullName: String?
        var referencedTypes = [(protoFullName: String, isDefinedInFile: Bool)]()
        var seenProtoFullNames = Set<String>()
        for e in extensions where e.fieldDescriptor.containingType.file !== fileDescriptor {
            let protoFullName: String
            let typeFile: FileDescriptor
            switch e.submessageOrEnumReference {
            case .message(_, let name, false):
                protoFullName = name
                typeFile = e.fieldDescriptor.messageType!.file
            case .enum(_, let name, false):
                protoFullName = name
                typeFile = e.fieldDescriptor.enumType!.file
            case .message(_, _, true), .enum(_, _, true), .map, nil:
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

        let spiAttribute: String? = p.environment.visibility == "public" ? "@_spi(ForGeneratedCodeOnly)" : nil
        let liveSupportSymbol = namer.dynamicSymbolName(
            forProtoFullName: firstExtensionFullName,
            suffix: "_liveSupport"
        )

        let externDecls = p.capture { p in
            for (protoFullName, isDefinedInFile) in referencedTypes where !isDefinedInFile {
                let targetSym = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getReflection")
                p.emit(
                    """
                    @_silgen_name("\(targetSym)")
                    @Sendable private func __extern_\(targetSym)(_ out: UnsafeMutableRawPointer)

                    """
                )
            }
        }
        let thunkAssignments = p.captureList(referencedTypes.enumerated(), style: .lines) { p, entry in
            let (idx, (protoFullName, isDefinedInFile)) = entry
            let targetSym = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getReflection")
            let thunk = isDefinedInFile ? "__\(targetSym)" : "__extern_\(targetSym)"
            p.emit("p[\(idx + 1)] = \(thunk)")
        }

        p.emit { v in
            """

            #if canImport(Darwin)
            \(externDecls)
            \(spiAttribute)
            @section("__TEXT,__pb_refl,regular,pure_instructions+live_support")
            \(v.visibility) func __\(liveSupportSymbol)(_ out: UnsafeMutableRawPointer) {
                out.storeBytes(
                    of: \(v.pb)_protobuf_resolveReflection(named:),
                    as: (@convention(thin) @Sendable (Swift.StaticString) -> Swift.StaticString?).self
                )
                let p = out.assumingMemoryBound(to: \(v.pb)MessageSchema.DynamicLookupThunk.self)
                \(thunkAssignments)
            }
            #endif
            """
        }
    }

    func generateMessageSwiftExtensions(printer p: inout SourcePrinter) {
        guard !extensions.isEmpty else { return }

        p.emit(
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

        // Partition into contiguous groups by containing type so there is one Swift extension
        // per extended Message rather than one per extension field.
        var typeGroups: [(containingType: String, containingDescriptor: Descriptor, extensions: [ExtensionGenerator])] =
            []
        for e in grouped {
            if let lastIndex = typeGroups.indices.last,
                typeGroups[lastIndex].containingType == e.containingTypeSwiftFullName
            {
                typeGroups[lastIndex].extensions.append(e)
            } else {
                typeGroups.append(
                    (
                        containingType: e.containingTypeSwiftFullName,
                        containingDescriptor: e.fieldDescriptor.containingType,
                        extensions: [e]
                    )
                )
            }
        }

        for (index, group) in typeGroups.enumerated() {
            let body = p.capture { p in
                for e in group.extensions {
                    e.generateInterface(printer: &p)
                }
            }
            let annotatedContainingType = p.annotatedTypeName(
                group.containingType,
                for: group.containingDescriptor
            )
            p.emit(
                """

                nonisolated extension \(annotatedContainingType) {
                  \(body)
                """
            )
            if index == typeGroups.count - 1 {
                p.emit()
            }
            p.emit("}")
        }
    }

    func generateFileProtobufExtensionRegistry(printer p: inout SourcePrinter) {
        guard !extensions.isEmpty else { return }

        let pathParts = NamingUtils.splitPath(pathname: fileDescriptor.name)
        let filenameAsIdentifier = NamingUtils.toUpperCamelCase(pathParts.base)
        let filePrefix = namer.typePrefix(forFile: fileDescriptor)
        let extensionNames = extensions.map(\.swiftFullExtensionName)

        p.emit { v in
            """

            // MARK: - File's ExtensionMap: \(filePrefix)\(filenameAsIdentifier)_Extensions

            /// A `\(v.pb)SimpleExtensionMap` that includes all of the extensions defined by
            /// this .proto file. It can be used in parsing, or it can be combined with other
            /// `\(v.pb)SimpleExtensionMap`s to create a larger `\(v.pb)SimpleExtensionMap`.
            \(v.visibility) nonisolated let \(filePrefix)\(filenameAsIdentifier)_Extensions: \(v.pb)SimpleExtensionMap = [
              \(extensionNames, style: .multilineComma)
            ]
            """
        }
    }

    func generateProtobufExtensionDeclarations(printer p: inout SourcePrinter) throws {
        guard !extensions.isEmpty else { return }

        p.emit(
            """

            // Extension Objects - The only reason these might be needed is when manually
            // constructing an `ExtensionMap`. Otherwise, use the above _Extension Properties_
            // accessors for the extension fields on the messages directly.
            """
        )

        var scopeGroups: [(scope: Descriptor?, extensions: [ExtensionGenerator])] = []
        for e in extensions {
            if let lastIndex = scopeGroups.indices.last,
                scopeGroups[lastIndex].scope === e.fieldDescriptor.extensionScope
            {
                scopeGroups[lastIndex].extensions.append(e)
            } else {
                scopeGroups.append((scope: e.fieldDescriptor.extensionScope, extensions: [e]))
            }
        }

        for group in scopeGroups {
            if let scope = group.scope {
                let scopeSwiftFullName = namer.fullName(message: scope)
                let annotatedScope = p.annotatedTypeName(scopeSwiftFullName, for: scope)
                let decls = try p.captureList(group.extensions, style: .blankLineSeparated) { p, ext in
                    try ext.generateProtobufExtensionDeclarations(printer: &p)
                }
                p.emit { v in
                    """

                    nonisolated extension \(annotatedScope) {
                      \(v.visibility) enum Extensions {
                        \(decls)
                      }
                    }
                    """
                }
            } else {
                for e in group.extensions {
                    p.emit()
                    try e.generateProtobufExtensionDeclarations(printer: &p)
                }
            }
        }
    }
}
