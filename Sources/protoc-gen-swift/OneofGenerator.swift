// Sources/protoc-gen-swift/OneofGenerator.swift - Oneof handling
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// This class represents a single Oneof in the proto and generates an efficient algebraic enum to store it in memory.
///
// -----------------------------------------------------------------------------
import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

class OneofGenerator {
    /// Custom FieldGenerator that caches come calculated strings, and bridges all methods over to the OneofGenerator.
    class MemberFieldGenerator: FieldGeneratorBase, FieldGenerator {
        private weak var oneof: OneofGenerator!

        let swiftName: String
        let dottedSwiftName: String
        let swiftType: String
        let hasExplicitDefaultValue: Bool
        let swiftDefaultValue: String
        let comments: String

        var presence: FieldPresence = .oneofMember(0)

        fileprivate var oneofOffset: UInt16 {
            switch presence {
            case .hasBit:
                preconditionFailure("regular fields should be handled by MemberFieldGenerator")
            case .oneofMember(let offset):
                return offset
            }
        }

        var oneofIndex: Int? { oneof.oneofDescriptor.index }

        let submessageOrEnumReference: SubmessageOrEnumReference?

        init(descriptor: FieldDescriptor, generatorOptions: GeneratorOptions, namer: SwiftProtobufNamer) {
            precondition(descriptor.oneofIndex != nil)

            // Set after creation.
            oneof = nil

            let names = namer.messagePropertyNames(
                field: descriptor,
                prefixed: ".",
                includeHasAndClear: false
            )
            swiftName = names.name
            dottedSwiftName = names.prefixed
            swiftType = descriptor.swiftType(namer: namer)
            hasExplicitDefaultValue = descriptor.defaultValue != nil
            swiftDefaultValue = descriptor.swiftDefaultValue(namer: namer)
            comments = descriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)

            switch descriptor.type {
            case .group, .message:
                submessageOrEnumReference = .message(
                    swiftTypeName: swiftType,
                    protoFullName: descriptor.messageType!.fullName,
                    isBundled: descriptor.messageType!.file.isBundledProto
                )
            case .enum:
                submessageOrEnumReference = .enum(
                    swiftTypeName: swiftType,
                    protoFullName: descriptor.enumType!.fullName,
                    isBundled: descriptor.enumType!.file.isBundledProto
                )
            default:
                submessageOrEnumReference = nil
            }

            super.init(descriptor: descriptor)
        }

        func setParent(_ oneof: OneofGenerator) {
            self.oneof = oneof
        }

        // MARK: Forward all the FieldGenerator methods to the OneofGenerator

        func generateInterface(printer p: inout SourcePrinter) {
            oneof.generateInterface(printer: &p, field: self)
        }
    }

    private let oneofDescriptor: OneofDescriptor
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer
    private let ownerUsesInlineStorage: Bool

    private let fields: [MemberFieldGenerator]
    private let swiftRelativeName: String
    private let swiftFullName: String
    private let comments: String

    private let swiftFieldName: String

    init(
        descriptor: OneofDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer,
        ownerUsesInlineStorage: Bool
    ) {
        self.oneofDescriptor = descriptor
        self.generatorOptions = generatorOptions
        self.namer = namer
        self.ownerUsesInlineStorage = ownerUsesInlineStorage

        comments = descriptor.protoSourceComments(generatorOptions: generatorOptions)

        swiftRelativeName = namer.relativeName(oneof: descriptor)
        swiftFullName = namer.fullName(oneof: descriptor)
        let names = namer.messagePropertyName(oneof: descriptor)
        swiftFieldName = names.name

        fields = descriptor.fields.map {
            MemberFieldGenerator(
                descriptor: $0,
                generatorOptions: generatorOptions,
                namer: namer
            )
        }
        // Now that self is fully initialized, set the parent references.
        for f in fields {
            f.setParent(self)
        }
    }

    func fieldGenerator(forFieldNumber fieldNumber: Int) -> any FieldGenerator {
        for f in fields {
            if f.number == fieldNumber {
                return f
            }
        }
        fatalError("Can't happen")
    }

    func generateMainEnum(printer p: inout SourcePrinter) {
        let enumAnnotation = p.environment.visibility.isEmpty ? "" : generatorOptions.enumAnnotation
        let oneofAnnotation = p.annotation(for: oneofDescriptor)
        let cases = p.captureList(fields, style: .lines) { p, f in
            let fieldAnnotation = p.annotation(for: f.fieldDescriptor)
            p.emit(
                """
                \(f.comments)
                case \(f.swiftName, annotatedWith: fieldAnnotation)(\(f.swiftType))
                """
            )
        }
        let weakImportEquality = p.capture { p in
            if generatorOptions.experimentalWeakImports {
                generateWeakImportEquality(printer: &p)
            }
        }

        // Repeat the comment from the oneof to provide some context
        // to this enum we generated.
        p.emit { v in
            """

            \(comments)
            \(enumAnnotation) \(v.visibility) nonisolated enum \(swiftRelativeName, annotatedWith: oneofAnnotation): Swift.Equatable, Swift.Sendable {
              \(cases)
              \(weakImportEquality)
            }
            """
        }
    }

    private func generateWeakImportEquality(printer p: inout SourcePrinter) {
        let parentMessage = namer.fullName(message: oneofDescriptor.containingType)
        let body = p.capture { p in
            if fields.isEmpty {
                p.emit("return true")
            } else {
                let switchCases = p.captureList(fields, style: .lines) { p, f in
                    let comparison: String
                    if f.fieldDescriptor.usesWeakImportReference {
                        switch f.rawFieldType {
                        case .group, .message:
                            comparison =
                                "withUnsafePointer(to: l) { lPtr in withUnsafePointer(to: r) { rPtr in \(parentMessage).messageSchema.submessageSchema(for: \(f.number)).areEqual(lPtr, rPtr) } }"
                        case .enum:
                            comparison =
                                "withUnsafePointer(to: l) { lPtr in withUnsafePointer(to: r) { rPtr in \(parentMessage).messageSchema.enumSchema(for: \(f.number)).areEqual(lPtr, rPtr) } }"
                        default:
                            comparison = "l == r"
                        }
                    } else {
                        comparison = "l == r"
                    }
                    p.emit("case (.\(f.swiftName)(let l), .\(f.swiftName)(let r)): return \(comparison)")
                }
                p.emit(
                    """
                    switch (lhs, rhs) {
                    \(switchCases)
                    \(if: fields.count > 1, "default: return false")
                    }
                    """
                )
            }
        }

        p.emit { v in
            """

            \(v.visibility) static func == (lhs: \(swiftRelativeName), rhs: \(swiftRelativeName)) -> Bool {
              \(body)
            }
            """
        }
    }

    private func generateOneofEnumProperty(printer p: inout SourcePrinter, oneofOffset: UInt16) {
        // TODO: Investigate whether we need to split any of these switches up for very large oneofs
        // (see https://github.com/apple/swift-protobuf/pull/1866 and other related issues).
        let getCases = p.captureList(fields, style: .lines) { p, f in
            p.emit("case \(f.number): return .\(f.swiftName)(\(f.swiftName))")
        }
        let setCases = p.captureList(fields, style: .lines) { p, f in
            p.emit("case .\(f.swiftName)(let value)?: self.\(f.swiftName) = value")
        }

        let clearNilCase = p.capture { p in
            if ownerUsesInlineStorage {
                p.emit("_storage.clearPopulatedOneofMember(at: \(Int(oneofOffset)), schema: Self.messageSchema)")
            } else {
                p.emit { v in
                    """
                    if _storage.populatedOneofMember(at: \(Int(oneofOffset))) != 0 {
                      \(v.pb)MessageStorage.ensureUnique(&_storage)
                      _storage.clearPopulatedOneofMember(at: \(Int(oneofOffset)))
                    }
                    """
                }
            }
        }

        let oneofAnnotation = p.annotation(for: oneofDescriptor)
        p.emit { v in
            """

            \(comments)
            \(v.visibility) var \(swiftFieldName, annotatedWith: oneofAnnotation): \(swiftFullName)? {
              get {
                let populatedField = _storage.populatedOneofMember(at: \(Int(oneofOffset)))
                switch populatedField {
                case 0: return nil
                \(getCases)
                default: preconditionFailure("Internal logic error; populated oneof field \\(populatedField) is not a member of this oneof")
                }
              }
              set {
                switch newValue {
                case nil:
                  \(clearNilCase)
                \(setCases)
                }
              }
            }
            """
        }
    }

    // MARK: Things brindged from MemberFieldGenerator

    func generateInterface(printer p: inout SourcePrinter, field: MemberFieldGenerator) {
        // First field causes the oneof enum to get generated.
        if field === fields.first {
            generateOneofEnumProperty(printer: &p, oneofOffset: field.oneofOffset)
        }

        let oneofPresence = "(\(field.oneofOffset), \(field.number))"

        // Only generate a default value expression for the getter if the proto contained an
        // explicitly written default value (or if it is an enum field, since we don't have a
        // suitable default value in that overload).
        let defaultValueArgument: String
        switch field.rawFieldType {
        case .enum:
            defaultValueArgument = "default: \(field.swiftDefaultValue), "
        default:
            defaultValueArgument = field.hasExplicitDefaultValue ? "default: \(field.swiftDefaultValue), " : ""
        }

        let atLabel = field.storageBucket == .stable ? "at" : "atIndex"
        let useWeakImport = generatorOptions.experimentalWeakImports && field.fieldDescriptor.usesWeakImportReference
        let inlineSubmessageKind =
            field.storageBucket == .message
            ? field.fieldDescriptor.messageType?.inlineStorageKind(
                experimentalWeakImports: generatorOptions.experimentalWeakImports
            )
            : nil
        let getCall: String
        let setCall: String
        let modifyPrepareCall: String?
        let modifyFinishCall: String?
        var modifyIsBoxedInline = false
        switch field.storageBucket {
        case .message:
            // When weak imports are enabled, we generate different accessors
            // that delegate to a witness to initialize the default value (when
            // the field is not set). Without weak imports (or for bundled
            // well-known types, which live in `SwiftProtobuf` and are always
            // strongly linked), we prefer the more efficient approach of
            // passing the metatype directly to the runtime.
            //
            // Unlike regular message fields, setters of oneof fields already
            // delegate to the message witness to deinitialize the old value,
            // because the type of the currently populated oneof case can only
            // be known at runtime (it may be different than the field being
            // set).
            if let inlineKind = inlineSubmessageKind {
                modifyIsBoxedInline = true
                let storageType = "\(p.environment.pb)\(inlineKind.runtimeTypeName).self"
                getCall =
                    "boxedInlineMessageValue(atIndex: \(field.storageOffsetOrIndex), oneofPresence: \(oneofPresence), storage: \(storageType))"
                setCall =
                    "updateBoxedInlineMessageValue(atIndex: \(field.storageOffsetOrIndex), to: newValue, oneofPresence: \(oneofPresence), storage: \(storageType))"
                modifyPrepareCall =
                    "MessageStorage.prepareMutableOneofBoxedInlineMessage(&_storage, atIndex: \(field.storageOffsetOrIndex), oneofPresence: \(oneofPresence), as: \(field.swiftType).self, storage: \(storageType))"
                modifyFinishCall =
                    "MessageStorage.finishMutableBoxedInlineMessage(_protobuf_ptr, storage: \(storageType))"
            } else if useWeakImport {
                getCall =
                    "messageValue(atIndex: \(field.storageOffsetOrIndex), fieldNumber: \(field.number), oneofPresence: \(oneofPresence))"
                setCall =
                    "updateValue(\(atLabel): \(field.storageOffsetOrIndex), to: newValue, oneofPresence: \(oneofPresence))"
                modifyPrepareCall =
                    "MessageStorage.prepareMutableOneofWeakMessage(&_storage, fieldNumber: \(field.number), oneofPresence: \(oneofPresence), as: \(field.swiftType).self)"
                modifyFinishCall = nil
            } else {
                getCall = "messageValue(atIndex: \(field.storageOffsetOrIndex), oneofPresence: \(oneofPresence))"
                setCall =
                    "updateValue(\(atLabel): \(field.storageOffsetOrIndex), to: newValue, oneofPresence: \(oneofPresence))"
                modifyPrepareCall =
                    "MessageStorage.prepareMutableOneofMessage(&_storage, atIndex: \(field.storageOffsetOrIndex), oneofPresence: \(oneofPresence), as: \(field.swiftType).self)"
                modifyFinishCall = nil
            }
        case .string, .bytes:
            // Intentionally omit `_modify` for `String` and `Data` oneof fields. In-place
            // mutation of string/bytes fields is much rarer than mutating nested submessages,
            // while emitting `_modify` coroutines and unwind tables for every string/bytes field
            // adds significant generated binary size in large schemas.
            let inlineSchemaArg = ownerUsesInlineStorage ? ", schema: Self.messageSchema" : ""
            getCall =
                "value(\(atLabel): \(field.storageOffsetOrIndex), \(defaultValueArgument)oneofPresence: \(oneofPresence))"
            setCall =
                "updateValue(\(atLabel): \(field.storageOffsetOrIndex), to: newValue, oneofPresence: \(oneofPresence)\(inlineSchemaArg))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        case .stable where field.rawFieldType == .enum && useWeakImport:
            // When weak imports are enabled, we generate different accessors
            // that delegate to a witness to initialize the enum from its raw
            // value and to extract the raw value in the setter.
            let schemaArgument = ownerUsesInlineStorage ? "schema: Self.messageSchema, " : ""
            getCall =
                "enumValue(at: \(field.storageOffsetOrIndex), fieldNumber: \(field.number), \(schemaArgument)\(defaultValueArgument)oneofPresence: \(oneofPresence))"
            setCall =
                "updateEnumValue(at: \(field.storageOffsetOrIndex), fieldNumber: \(field.number), \(schemaArgument)to: newValue, oneofPresence: \(oneofPresence))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        default:
            let inlineSchemaArg = ownerUsesInlineStorage ? ", schema: Self.messageSchema" : ""
            getCall =
                "value(\(atLabel): \(field.storageOffsetOrIndex), \(defaultValueArgument)oneofPresence: \(oneofPresence))"
            setCall =
                "updateValue(\(atLabel): \(field.storageOffsetOrIndex), to: newValue, oneofPresence: \(oneofPresence)\(inlineSchemaArg))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        }

        // The individual member accessors manipulate the underlying storage directly.
        let modifyAccessor = p.capture { p in
            guard let modifyPrepareCall else { return }
            if modifyIsBoxedInline, let modifyFinishCall {
                p.emit { v in
                    """
                    _modify {
                      let _protobuf_ptr = \(v.pb)\(modifyPrepareCall)
                      defer {
                        \(v.pb)\(modifyFinishCall)
                        Swift.withExtendedLifetime(_storage) {}
                      }
                      yield &_protobuf_ptr.pointee
                    }
                    """
                }
            } else {
                p.emit { v in
                    """
                    _modify {
                      let _protobuf_ptr = \(v.pb)\(modifyPrepareCall)
                      defer { Swift.withExtendedLifetime(_storage) {} }
                      yield &_protobuf_ptr.pointee
                    }
                    """
                }
            }
        }
        let setterBody = p.capture { p in
            if ownerUsesInlineStorage {
                p.emit("set { _storage.\(setCall) }")
            } else {
                p.emit { v in
                    """
                    set {
                      \(v.pb)MessageStorage.ensureUnique(&_storage)
                      _storage.\(setCall)
                    }
                    """
                }
            }
        }
        let fieldAnnotation = p.annotation(for: field.fieldDescriptor)
        p.emit { v in
            """

            \(field.comments)
            \(v.visibility) var \(field.swiftName, annotatedWith: fieldAnnotation): \(field.swiftType) {
              get { return _storage.\(getCall) }
              \(setterBody)
              \(modifyAccessor)
            }
            """
        }
    }
}
