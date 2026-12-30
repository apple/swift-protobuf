// Sources/protoc-gen-swift/MessageGenerator.swift - Per-message logic
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// This provides the overall support for building Swift structs to represent a proto message. In particular, this
/// handles the copy-on-write deferred for messages that require it.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

class MessageGenerator {
    private let descriptor: Descriptor
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer
    private let isImplicitWeakMessage: Bool
    private let inlineStorageKind: InlineStorageKind?
    private let swiftFullName: String
    private let swiftRelativeName: String
    private let fields: [any FieldGenerator]
    private let fieldsSortedByNumber: [any FieldGenerator]
    private let oneofs: [OneofGenerator]
    private let enums: [EnumGenerator]
    private let messages: [MessageGenerator]
    private let mapEntries: [String: MapEntryGenerator]
    private let messageSchemaCalculator: MessageSchemaCalculator
    private let compressedReflectionData: String

    init(
        descriptor: Descriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer,
        extensionSet: ExtensionSetGenerator
    ) throws {
        self.descriptor = descriptor
        self.generatorOptions = generatorOptions
        self.namer = namer
        // `Protos/Sources/SwiftProtobuf/implicit_weak_message.proto` is generated into
        // `Sources/SwiftProtobuf` alongside the Well-Known Types with `Visibility=Public` so we
        // don't have to hand-maintain its table-driven schema and reflection data. However,
        // `SwiftProtobuf_ImplicitWeakMessage` is purely an internal runtime placeholder used when a
        // weakly-linked message's schema or concrete type is dead-stripped by the linker, and is
        // never referenced by generated client code; recognizing it here forces `internal`
        // visibility (keeping it out of `SwiftProtobuf`'s public API) and adds its `init(schema:)`
        // initializer.
        self.isImplicitWeakMessage = (descriptor.fullName == "swift_protobuf.ImplicitWeakMessage")
        self.inlineStorageKind = descriptor.inlineStorageKind(
            experimentalWeakImports: generatorOptions.experimentalWeakImports
        )
        let ownerUsesInlineStorage = (inlineStorageKind != nil)
        swiftRelativeName = namer.relativeName(message: descriptor)
        swiftFullName = namer.fullName(message: descriptor)

        oneofs = descriptor.realOneofs.map {
            OneofGenerator(
                descriptor: $0,
                generatorOptions: generatorOptions,
                namer: namer,
                ownerUsesInlineStorage: ownerUsesInlineStorage
            )
        }

        let factory = MessageFieldFactory(
            generatorOptions: generatorOptions,
            namer: namer,
            oneofGenerators: oneofs,
            ownerUsesInlineStorage: ownerUsesInlineStorage
        )
        fields = descriptor.fields.map {
            factory.make(forFieldDescriptor: $0)
        }
        fieldsSortedByNumber = fields.sorted { $0.number < $1.number }

        extensionSet.add(extensionFields: descriptor.extensions)

        enums = try descriptor.enums.map {
            try EnumGenerator.makeEnumGenerator(descriptor: $0, generatorOptions: generatorOptions, namer: namer)
        }

        messages = try descriptor.messages.filter { !$0.options.mapEntry }.map {
            try MessageGenerator(
                descriptor: $0,
                generatorOptions: generatorOptions,
                namer: namer,
                extensionSet: extensionSet
            )
        }

        // Since map entry schemas contain a synthesized name based on the name of the
        // field, this dictionary will always contain unique entries for the map fields
        // that were found in the descriptor.
        mapEntries = try Dictionary(
            uniqueKeysWithValues: descriptor.fields.filter(\.isMap).map {
                let entryGenerator = try MapEntryGenerator(
                    descriptor: $0.messageType,
                    generatorOptions: generatorOptions,
                    namer: namer
                )
                return (entryGenerator.entrySchemaName, entryGenerator)
            }
        )

        let extensibilityMode: ExtensibilityMode
        if descriptor.useMessageSetWireFormat {
            extensibilityMode = .messageSet
        } else if !descriptor.messageExtensionRanges.isEmpty {
            extensibilityMode = .extensible
        } else {
            extensibilityMode = .nonextensible
        }
        self.messageSchemaCalculator = try MessageSchemaCalculator(
            fullyQualifiedName: generatorOptions.experimentalHiddenNames.contains(.types) ? "" : descriptor.fullName,
            fieldsSortedByNumber: fieldsSortedByNumber,
            extensibilityMode: extensibilityMode,
            hasNoTransitiveRequiredFields: !descriptor.fieldsMayContainRequiredFields()
        )
        if let inlineStorageKind {
            precondition(
                messageSchemaCalculator.stableSize <= inlineStorageKind.maxTrivialBytes,
                "\(descriptor.fullName): computed stableSize \(messageSchemaCalculator.stableSize) exceeds \(inlineStorageKind.runtimeTypeName) capacity \(inlineStorageKind.maxTrivialBytes)"
            )
        }
        // TODO: Look at using sortAndMergeContinuous like we do for extension ranges to potentially
        // shrink them further.
        self.compressedReflectionData = ReflectionTableCalculator(
            fields: fieldsSortedByNumber,
            reservedRanges: descriptor.reservedRanges,
            reservedNames: descriptor.reservedNames,
            suppressNames: generatorOptions.experimentalHiddenNames.contains(.fields)
        ).stringLiteral()
    }

    /// Runs `body` with `SourceEnvironment.visibility` overridden to internal (`""`) for
    /// `swift_protobuf.ImplicitWeakMessage`, preserving the ambient visibility for all other messages.
    private func withEffectiveVisibility(
        in printer: inout SourcePrinter,
        _ body: (inout SourcePrinter) -> Void
    ) {
        if isImplicitWeakMessage {
            printer.withEnvironment({ $0.visibility = "" }, body: body)
        } else {
            body(&printer)
        }
    }

    func generateMainStruct(
        printer p: inout SourcePrinter,
        parent: MessageGenerator?
    ) throws {
        // protoc does this validation; this is just here as a safety net because what is
        // generated and how the runtime works assumes this.
        if descriptor.useMessageSetWireFormat {
            guard fields.isEmpty else {
                throw GenerationError.message(
                    message: "\(descriptor.fullName) has the option message_set_wire_format but it also has fields."
                )
            }
        }
        for e in descriptor.extensions {
            guard e.containingType.useMessageSetWireFormat else { continue }

            guard e.type == .message else {
                throw GenerationError.message(
                    message:
                        "\(e.containingType.fullName) has the option message_set_wire_format but \(e.fullName) is a non message extension field."
                )
            }
            guard !e.isRequired && !e.isRepeated else {
                throw GenerationError.message(
                    message:
                        "\(e.containingType.fullName) has the option message_set_wire_format but \(e.fullName) cannot be required nor repeated extension field."
                )
            }
        }

        var conformances = [String]()

        // `Sendable` conformance for generated messages is unchecked because the `MessageStorage`
        // property is a class type with mutable state. However, the generated code ensures that
        // there are no data races because it uses `isKnownUniquelyReferenced` to implement
        // copy-on-write behavior.
        conformances.append("@unchecked Swift.Sendable")

        let comments = descriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)

        // Capture nested declarations under the ambient (non-overridden) environment so nested
        // types determine their own visibility independently.
        let bodyMembers = try p.capture { p in
            for f in fields {
                f.generateInterface(printer: &p)
            }

            for o in oneofs {
                o.generateMainEnum(printer: &p)
            }

            // Nested enums
            for e in enums {
                e.generateTypeDeclaration(to: &p)
            }

            // Nested messages
            for m in messages {
                try m.generateMainStruct(printer: &p, parent: self)
            }
        }

        withEffectiveVisibility(in: &p) { p in
            let storageSection = p.capture { p in
                if let inlineKind = inlineStorageKind {
                    p.emit { v in
                        """
                        \(v.visibility) init() {}

                        private var _storage = \(v.pb)\(inlineKind.runtimeTypeName)()
                        """
                    }
                } else {
                    let implicitWeakInit = p.capture { p in
                        guard isImplicitWeakMessage else { return }
                        p.emit { v in
                            """
                            \(v.visibility) init(schema: \(v.pb)MessageSchema) { self._storage = \(v.pb)MessageStorage.create(schema: schema) }
                            \(v.visibility) init(defaultStorageFor schema: \(v.pb)MessageSchema) { self._storage = schema.defaultStorage }
                            """
                        }
                    }
                    p.emit { v in
                        """
                        \(v.visibility) init() { self._storage = Self.messageSchema.defaultStorage }
                        \(implicitWeakInit)

                        private var _storage: \(v.pb)MessageStorage
                        \(v.visibility) func _protobuf_heapStorage(accessToken: \(v.pb)MessageStorageToken) -> Swift.Unmanaged<Swift.AnyObject>? { Swift.Unmanaged<Swift.AnyObject>.passUnretained(_storage) }
                        \(v.visibility) mutating func _protobuf_ensureUniqueHeapStorage(accessToken: \(v.pb)MessageStorageToken) -> Swift.Unmanaged<Swift.AnyObject>? {
                          \(v.pb)MessageStorage.ensureUnique(&_storage)
                          return Swift.Unmanaged<Swift.AnyObject>.passUnretained(_storage)
                        }
                        """
                    }
                }
            }

            let declAnnotation = p.annotation(for: descriptor)
            p.emit { v in
                """

                \(comments)
                \(v.visibility) nonisolated struct \(swiftRelativeName, annotatedWith: declAnnotation): \(conformances, style: .commaSeparated) {
                  // \(v.pbModule).Message conformance is added in an extension below. See the
                  // `Message` and `Message+*Additions` files in the SwiftProtobuf library for
                  // methods supported on all messages.
                  \(bodyMembers)

                  \(storageSection)
                }
                """
            }
        }
    }

    func collectDefinedProtoFullNames(into set: inout Set<String>) {
        set.insert(descriptor.fullName)
        for e in enums {
            set.insert(e.protoFullName)
        }
        for m in messages {
            m.collectDefinedProtoFullNames(into: &set)
        }
    }

    func generateRuntimeSupport(printer p: inout SourcePrinter, file: FileGenerator, parent: MessageGenerator?) {
        withEffectiveVisibility(in: &p) { p in
            let annotatedFullName = p.annotatedTypeName(swiftFullName, for: descriptor)

            if generatorOptions.experimentalWeakImports {
                let getterSymbol = namer.dynamicSymbolName(
                    forProtoFullName: descriptor.fullName,
                    suffix: "_getMessageSchema"
                )
                let witnessSymbol = namer.dynamicSymbolName(
                    forProtoFullName: descriptor.fullName,
                    suffix: "_getMessageWitness"
                )
                let mapWitnessSymbol = namer.dynamicSymbolName(
                    forProtoFullName: descriptor.fullName,
                    suffix: "_getMapWitness"
                )
                let spiAttribute: String? =
                    p.environment.visibility == "public" ? "@_spi(ForGeneratedCodeOnly)" : nil
                let witnessFunction: String
                let mapWitnessCall: String
                if let inlineKind = inlineStorageKind {
                    let storageType = "\(p.environment.pb)\(inlineKind.runtimeTypeName)"
                    witnessFunction =
                        "\(p.environment.pb)InlineMessageWitnesses<\(swiftFullName), \(storageType)>.perform"
                    mapWitnessCall =
                        "\(swiftFullName)._protobuf_inlineMapWitness(for: \(p.environment.pb)ProtobufMapKeyKind(rawValue: keyKindRaw)!, storage: \(storageType).self)"
                } else {
                    witnessFunction = "\(p.environment.pb)MessageWitnesses<\(swiftFullName)>.perform"
                    mapWitnessCall =
                        "\(swiftFullName)._protobuf_mapWitness(for: \(p.environment.pb)ProtobufMapKeyKind(rawValue: keyKindRaw)!)"
                }

                p.emit { v in
                    """

                    nonisolated extension \(annotatedFullName): \(v.pb)GeneratedMessage {
                      \(v.visibility) static let messageSchema = \(v.pb)MessageSchema.resolveGenerated(getter: __\(getterSymbol), witnessThunk: __\(witnessSymbol), mapWitnessThunk: __\(mapWitnessSymbol))
                    }

                    \(spiAttribute)
                    @_silgen_name("\(witnessSymbol)")
                    @Sendable \(v.visibility) func __\(witnessSymbol)(_ out: UnsafeMutableRawPointer) {
                        out.assumingMemoryBound(to: (\(v.pb)MessageSchema.InvokeWitnessFunction?).self).pointee = \(witnessFunction)
                    }

                    \(spiAttribute)
                    @_silgen_name("\(mapWitnessSymbol)")
                    @Sendable \(v.visibility) func __\(mapWitnessSymbol)(_ keyKindRaw: UInt8, _ out: UnsafeMutableRawPointer) {
                        out.assumingMemoryBound(to: (\(v.pb)MessageSchema.InvokeWitnessFunction?).self).pointee = \(mapWitnessCall)
                    }
                    """
                }
            } else {
                let schema = p.capture { generateMessageSchema(printer: &$0) }
                p.emit { v in
                    """

                    nonisolated extension \(annotatedFullName): \(v.pb)GeneratedMessage {
                      \(schema)
                    }
                    """
                }
            }
        }

        // Nested enums and messages
        for e in enums {
            e.generateRuntimeSupport(printer: &p)
        }
        for m in messages {
            m.generateRuntimeSupport(printer: &p, file: file, parent: self)
        }
    }

    func generateSchemaFileContent(
        printer p: inout SourcePrinter,
        extensionSet: ExtensionSetGenerator,
        definedProtoFullNames: Set<String>,
        externalReflectionSymbols: inout Set<String>
    ) {
        withEffectiveVisibility(in: &p) { p in
            let symbolPrefix = namer.dynamicSymbolName(forProtoFullName: descriptor.fullName, suffix: "")
            let getterSymbol = "\(symbolPrefix)_getMessageSchema"
            let witnessSymbol = "\(symbolPrefix)_getMessageWitness"
            let reflectionSymbol = "\(symbolPrefix)_getReflection"
            let liveSupportSymbol = "\(symbolPrefix)_liveSupport"
            let submessageOrEnumFields = messageSchemaCalculator.submessageOrEnumFields
            let resolverArg =
                submessageOrEnumFields.isEmpty
                ? ""
                : ", submessageOrEnumResolver: __\(symbolPrefix)_resolveSubmessageOrEnum"
            let spiAttribute: String? =
                p.environment.visibility == "public" ? "@_spi(ForGeneratedCodeOnly)" : nil

            let resolverAndMaps = p.capture { p in
                guard !submessageOrEnumFields.isEmpty else { return }
                let mapPrefix = "__\(symbolPrefix)_"
                let cases = p.captureList(submessageOrEnumFields, style: .lines) { p, field in
                    generateWeakSubmessageOrEnumResolverCase(for: field, mapNamePrefix: mapPrefix, printer: &p)
                }
                let maps = p.capture { p in
                    for field in submessageOrEnumFields {
                        if case .map(let schemaName, _) = field.kind, let entryGenerator = mapEntries[schemaName] {
                            p.emit()
                            entryGenerator.generateSchema(into: &p, isTopLevel: true, namePrefix: mapPrefix)
                        }
                    }
                }
                p.emit { v in
                    """

                    private func __\(symbolPrefix)_resolveSubmessageOrEnum(for token: \(v.pb)SubmessageOrEnumToken) -> \(v.pb)SubmessageOrEnumSchema? {
                      switch token.index {
                      \(cases)
                      default: preconditionFailure("invalid submessage/enum token; this is a generator bug")
                      }
                    }
                    \(maps)
                    """
                }
            }

            var referencedProtoFullNames = [String]()
            var seenProtoFullNames: Set<String> = [descriptor.fullName]
            func addReferencedProtoFullName(_ name: String) {
                if seenProtoFullNames.insert(name).inserted {
                    referencedProtoFullNames.append(name)
                }
            }
            for field in submessageOrEnumFields {
                switch field.kind {
                case .enum(_, let protoFullName, let isBundled), .message(_, let protoFullName, let isBundled):
                    if !isBundled {
                        addReferencedProtoFullName(protoFullName)
                    }
                case .map(let schemaName, _):
                    if let entryGenerator = mapEntries[schemaName],
                        let valueProtoFullName = entryGenerator.referencedValueProtoFullName
                    {
                        addReferencedProtoFullName(valueProtoFullName)
                    }
                }
            }
            for extProtoFullName in extensionSet.referencedSubmessageAndEnumProtoFullNames(
                forContainingTypeProtoFullName: descriptor.fullName
            ) {
                addReferencedProtoFullName(extProtoFullName)
            }

            let liveSupportRefs = p.captureList(referencedProtoFullNames.enumerated(), style: .lines) { p, entry in
                let (idx, protoFullName) = entry
                let targetSym = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getReflection")
                if definedProtoFullNames.contains(protoFullName) {
                    p.emit("p[\(idx + 2)] = __\(targetSym)")
                } else {
                    externalReflectionSymbols.insert(targetSym)
                    p.emit("p[\(idx + 2)] = __extern_\(targetSym)")
                }
            }

            p.emit { v in
                """

                private let __\(symbolPrefix)_schemaString: Swift.StaticString = "\(messageSchemaCalculator.schemaLiteral)"
                private let __\(symbolPrefix)_reflectionData: Swift.StaticString = "\(compressedReflectionData)"

                #if canImport(Darwin)
                private let __\(symbolPrefix)_schema = \(v.pb)MessageSchema(schema: __\(symbolPrefix)_schemaString, reflectionSymbol: "\(reflectionSymbol)", witnessSymbol: "\(witnessSymbol)"\(resolverArg), dynamicLookupThunk: __\(getterSymbol))
                #else
                private let __\(symbolPrefix)_schema = \(v.pb)MessageSchema(schema: __\(symbolPrefix)_schemaString, reflection: __\(symbolPrefix)_reflectionData, witnessSymbol: "\(witnessSymbol)"\(resolverArg), dynamicLookupThunk: __\(getterSymbol))
                #endif
                \(resolverAndMaps)

                \(spiAttribute)
                @_silgen_name("\(getterSymbol)")
                @Sendable \(v.visibility) func __\(getterSymbol)(_ out: UnsafeMutableRawPointer) {
                    out.assumingMemoryBound(to: (\(v.pb)MessageSchema?).self).pointee = __\(symbolPrefix)_schema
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
                    let p = out.assumingMemoryBound(to: \(v.pb)MessageSchema.DynamicLookupThunk.self)
                    p[1] = __\(reflectionSymbol)
                    \(liveSupportRefs)
                }
                #endif
                """
            }
        }

        // Nested enums and messages
        for e in enums {
            e.generateSchemaFileContent(printer: &p)
        }
        for m in messages {
            m.generateSchemaFileContent(
                printer: &p,
                extensionSet: extensionSet,
                definedProtoFullNames: definedProtoFullNames,
                externalReflectionSymbols: &externalReflectionSymbols
            )
        }
    }

    private func generateMessageSchema(printer p: inout SourcePrinter) {
        let submessageOrEnumFields = messageSchemaCalculator.submessageOrEnumFields
        let resolverArg =
            submessageOrEnumFields.isEmpty ? "" : ", submessageOrEnumResolver: _protobuf_resolveSubmessageOrEnum"
        let resolverAndMaps = p.capture { p in
            guard !submessageOrEnumFields.isEmpty else { return }
            let cases = p.captureList(submessageOrEnumFields, style: .lines) { p, field in
                generateStrongSubmessageOrEnumResolverCase(for: field, printer: &p)
            }
            let maps = p.capture { p in
                for field in submessageOrEnumFields {
                    if case .map(let schemaName, _) = field.kind, let entryGenerator = mapEntries[schemaName] {
                        entryGenerator.generateSchema(into: &p)
                    }
                }
            }
            p.emit { v in
                """

                private static func _protobuf_resolveSubmessageOrEnum(for token: \(v.pb)SubmessageOrEnumToken) -> \(v.pb)SubmessageOrEnumSchema? {
                  switch token.index {
                  \(cases)
                  default: preconditionFailure("invalid submessage/enum token; this is a generator bug")
                  }
                }
                \(maps)
                """
            }
        }

        let invokeWitnessArg: String
        if let inlineKind = inlineStorageKind {
            invokeWitnessArg =
                "\(p.environment.pb)InlineMessageWitnesses<Self, \(p.environment.pb)\(inlineKind.runtimeTypeName)>.perform"
        } else {
            invokeWitnessArg = "\(p.environment.pb)MessageWitnesses<Self>.perform"
        }
        p.emit { v in
            """
            private static let _protobuf_messageSchemaString: Swift.StaticString = "\(messageSchemaCalculator.schemaLiteral)"
            private static let _protobuf_reflectionData: Swift.StaticString = "\(compressedReflectionData)"

            \(v.visibility) static let messageSchema = \(v.pb)MessageSchema(schema: _protobuf_messageSchemaString, reflection: _protobuf_reflectionData, invokeWitness: \(invokeWitnessArg)\(resolverArg))
            \(resolverAndMaps)
            """
        }
    }

    private func generateStrongSubmessageOrEnumResolverCase(
        for field: SubmessageOrEnumField,
        printer p: inout SourcePrinter
    ) {
        switch field.kind {
        case .enum(let swiftTypeName, _, _):
            p.emit("case \(field.index): return .enum(\(swiftTypeName).enumSchema)")
        case .message(let swiftTypeName, _, _):
            p.emit("case \(field.index): return .message(\(swiftTypeName).messageSchema)")
        case .map(let schemaName, _):
            p.emit("case \(field.index): return .message(\(schemaName))")
        }
    }

    private func generateWeakSubmessageOrEnumResolverCase(
        for field: SubmessageOrEnumField,
        mapNamePrefix: String,
        printer p: inout SourcePrinter
    ) {
        switch field.kind {
        case .enum(let swiftTypeName, _, true):
            p.emit("case \(field.index): return .enum(\(swiftTypeName).enumSchema)")
        case .enum(_, let protoFullName, false):
            let symbol = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getEnumSchema")
            p.emit { v in
                "case \(field.index): return \(v.pb)EnumSchema.resolveLazy(named: \"\(symbol)\").map(\(v.pb)SubmessageOrEnumSchema.enum)"
            }
        case .message(let swiftTypeName, _, true):
            p.emit("case \(field.index): return .message(\(swiftTypeName).messageSchema)")
        case .message(_, let protoFullName, false):
            let symbol = namer.dynamicSymbolName(forProtoFullName: protoFullName, suffix: "_getMessageSchema")
            p.emit { v in
                "case \(field.index): return \(v.pb)MessageSchema.resolveLazy(named: \"\(symbol)\").map(\(v.pb)SubmessageOrEnumSchema.message)"
            }
        case .map(let schemaName, let valueKind):
            let fullSchemaName = "\(mapNamePrefix)\(schemaName)"
            switch valueKind {
            case .message(_, false), .enum(_, false):
                p.emit { v in
                    "case \(field.index): return \(fullSchemaName).map(\(v.pb)SubmessageOrEnumSchema.message)"
                }
            case .message(_, true), .enum(_, true), .other:
                p.emit("case \(field.index): return .message(\(fullSchemaName))")
            }
        }
    }
}

private struct MessageFieldFactory {
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer
    private let oneofs: [OneofGenerator]
    private let ownerUsesInlineStorage: Bool

    init(
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer,
        oneofGenerators: [OneofGenerator],
        ownerUsesInlineStorage: Bool
    ) {
        self.generatorOptions = generatorOptions
        self.namer = namer
        oneofs = oneofGenerators
        self.ownerUsesInlineStorage = ownerUsesInlineStorage
    }

    func make(forFieldDescriptor field: FieldDescriptor) -> any FieldGenerator {
        guard field.realContainingOneof == nil else {
            return oneofs[Int(field.oneofIndex!)].fieldGenerator(forFieldNumber: Int(field.number))
        }
        return MessageFieldGenerator(
            descriptor: field,
            generatorOptions: generatorOptions,
            namer: namer,
            ownerUsesInlineStorage: ownerUsesInlineStorage
        )
    }
}
