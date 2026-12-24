// Sources/protoc-gen-swift/MessageFieldGenerator.swift - Facts about a single message field
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// This code mostly handles the complex mapping between proto types and the types provided by the Swift Protobuf
/// Runtime.
///
// -----------------------------------------------------------------------------
import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

class MessageFieldGenerator: FieldGeneratorBase, FieldGenerator {
    private let generatorOptions: GeneratorOptions
    private let namer: SwiftProtobufNamer

    private let hasFieldPresence: Bool
    private let swiftName: String
    private let swiftHasName: String
    private let swiftClearName: String
    private let swiftType: String
    private let swiftDefaultValue: String
    private let comments: String

    var presence: FieldPresence = .hasBit(index: 0, byteOffset: 0)

    var oneofIndex: Int? { nil }

    private var isMap: Bool { fieldDescriptor.isMap }

    private var isMapValueNonNativeType: Bool {
        guard let valueDescriptor = fieldDescriptor.messageType?.mapKeyAndValue?.value else {
            return false
        }
        switch valueDescriptor.type {
        case .group, .message, .enum:
            return true
        default:
            return false
        }
    }
    // Note: this could still be a map (since those are repeated message fields
    private var isRepeated: Bool { fieldDescriptor.isRepeated }

    let submessageOrEnumReference: SubmessageOrEnumReference?

    init(
        descriptor: FieldDescriptor,
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer
    ) {
        precondition(descriptor.realContainingOneof == nil)

        self.generatorOptions = generatorOptions
        self.namer = namer

        hasFieldPresence = descriptor.hasPresence
        let names = namer.messagePropertyNames(
            field: descriptor,
            prefixed: "_",
            includeHasAndClear: hasFieldPresence
        )
        swiftName = names.name
        swiftHasName = names.has
        swiftClearName = names.clear
        swiftType = descriptor.swiftType(namer: namer)
        swiftDefaultValue = descriptor.swiftDefaultValue(namer: namer)
        comments = descriptor.protoSourceCommentsWithDeprecation(generatorOptions: generatorOptions)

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
                let valueDescriptor = descriptor.messageType!.mapKeyAndValue!.value
                let valueKind: SubmessageOrEnumReference.MapValueKind
                switch valueDescriptor.type {
                case .group, .message:
                    valueKind = .message(protoFullName: valueDescriptor.messageType!.fullName)
                case .enum:
                    valueKind = .enum(protoFullName: valueDescriptor.enumType!.fullName)
                default:
                    valueKind = .other
                }
                submessageOrEnumReference = .map(schemaName: entrySchemaName, valueKind: valueKind)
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

    func generateInterface(printer p: inout SourcePrinter) {
        // Compute the byte offset and mask for the field's has-bit.
        let hasByte: Int
        let hasMask: Int
        switch presence {
        case .hasBit(let index, let byteOffset):
            hasByte = byteOffset
            hasMask = 1 << (Int(index) & 7)
        case .oneofMember:
            preconditionFailure("oneof members should be handled by OneofGenerator.MemberFieldGenerator")
        }
        let hasBitArgument = "hasBit: (\(hasByte), \(hasMask))"

        // The `willBeSet` argument to `MessageStorage.updateValue` depends on a variety of
        // factors, such as the field's presence (or lack thereof) or whether it is a repeated
        // field.
        let willBeSetArgument: String
        let defaultValueArgument: String
        if hasFieldPresence {
            // When a field has presence, setting it *always* updates it, regardless of its value.
            willBeSetArgument = "willBeSet: true, "
            defaultValueArgument = "default: \(swiftDefaultValue), "
        } else if isMap {
            willBeSetArgument = "willBeSet: !newValue.isEmpty, "
            // For simplicity, the collection form of `value(at:...)` doesn't take a default value
            // argument because it would always be an empty collection.
            defaultValueArgument = ""
        } else if isRepeated {
            willBeSetArgument = "willBeSet: !newValue.isEmpty, "
            // For simplicity, the collection form of `value(at:...)` doesn't take a default value
            // argument because it would always be an empty collection.
            defaultValueArgument = ""
        } else {
            switch fieldDescriptor.type {
            case .string, .bytes:
                willBeSetArgument = "willBeSet: !newValue.isEmpty, "
                defaultValueArgument = ""
            case .enum:
                willBeSetArgument = "willBeSet: newValue != \(swiftDefaultValue), "
                defaultValueArgument = "default: \(swiftDefaultValue), "
            case .float, .double:
                // Compare the bit pattern so that `-0.0` is treated as a non-default value and
                // preserved, matching the behavior of the other runtimes.
                willBeSetArgument = "willBeSet: newValue.bitPattern != 0, "
                defaultValueArgument = ""
            case .message, .group:
                preconditionFailure("message/group fields should have been handled by hasFieldPresence")
            default:
                willBeSetArgument = "willBeSet: newValue != \(swiftDefaultValue), "
                defaultValueArgument = ""
            }
        }

        let atLabel = storageBucket == .stable ? "at" : "atIndex"
        let getCall: String
        let setCall: String
        let modifyPrepareCall: String?
        let modifyFinishCall: String?
        switch storageBucket {
        case .message:
            // When weak imports are enabled, we generate different accessors
            // that delegate to a witness to initialize the default value (when
            // the field is not set) and to deinitialize existing values.
            // Without weak imports, we prefer the more efficient approach of
            // passing the metatype directly to the runtime.
            if generatorOptions.experimentalWeakImports {
                getCall = "messageValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), \(hasBitArgument))"
                setCall =
                    "updateMessageValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), to: newValue, \(hasBitArgument))"
                modifyPrepareCall =
                    "MessageStorage.prepareMutableWeakMessage(&_storage, fieldNumber: \(number), \(hasBitArgument), as: \(swiftType).self)"
            } else {
                getCall = "messageValue(atIndex: \(storageOffsetOrIndex), \(hasBitArgument))"
                setCall =
                    "updateValue(\(atLabel): \(storageOffsetOrIndex), to: newValue, \(willBeSetArgument)\(hasBitArgument))"
                modifyPrepareCall =
                    "MessageStorage.prepareMutableMessage(&_storage, atIndex: \(storageOffsetOrIndex), \(hasBitArgument), as: \(swiftType).self)"
            }
            modifyFinishCall = nil
        case .repeated
        where generatorOptions.experimentalWeakImports
            && (fieldDescriptor.type == .message || fieldDescriptor.type == .group):
            getCall = "value(atIndex: \(storageOffsetOrIndex), \(hasBitArgument))"
            setCall =
                "updateRepeatedMessageValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), to: newValue, \(hasBitArgument))"
            modifyPrepareCall =
                "MessageStorage.prepareMutableRepeated(&_storage, atIndex: \(storageOffsetOrIndex), \(hasBitArgument), as: \(swiftType).self)"
            modifyFinishCall =
                "finishMutableWeakRepeated(at: _protobuf_ptr, fieldNumber: \(number), \(hasBitArgument))"
        case .repeated where generatorOptions.experimentalWeakImports && fieldDescriptor.type == .enum:
            getCall = "value(atIndex: \(storageOffsetOrIndex), \(hasBitArgument))"
            setCall =
                "updateRepeatedEnumValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), to: newValue, \(hasBitArgument))"
            modifyPrepareCall =
                "MessageStorage.prepareMutableRepeated(&_storage, atIndex: \(storageOffsetOrIndex), \(hasBitArgument), as: \(swiftType).self)"
            modifyFinishCall =
                "finishMutableWeakRepeated(at: _protobuf_ptr, fieldNumber: \(number), \(hasBitArgument))"
        case .repeated:
            getCall = "value(atIndex: \(storageOffsetOrIndex), \(hasBitArgument))"
            setCall =
                "updateValue(\(atLabel): \(storageOffsetOrIndex), to: newValue, \(willBeSetArgument)\(hasBitArgument))"
            modifyPrepareCall =
                "MessageStorage.prepareMutableRepeated(&_storage, atIndex: \(storageOffsetOrIndex), \(hasBitArgument), as: \(swiftType).self)"
            modifyFinishCall = "finishMutableRepeated(at: _protobuf_ptr, \(hasBitArgument))"
        case .map where generatorOptions.experimentalWeakImports && isMapValueNonNativeType:
            getCall = "mapValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), \(hasBitArgument))"
            setCall =
                "updateMapValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), to: newValue, \(hasBitArgument))"
            modifyPrepareCall =
                "MessageStorage.prepareMutableWeakMap(&_storage, fieldNumber: \(number), \(hasBitArgument), as: \(swiftType).self)"
            modifyFinishCall =
                "finishMutableWeakMap(at: _protobuf_ptr, fieldNumber: \(number), \(hasBitArgument))"
        case .map:
            getCall = "value(atIndex: \(storageOffsetOrIndex), \(hasBitArgument))"
            setCall =
                "updateValue(\(atLabel): \(storageOffsetOrIndex), to: newValue, \(willBeSetArgument)\(hasBitArgument))"
            modifyPrepareCall =
                "MessageStorage.prepareMutableMap(&_storage, atIndex: \(storageOffsetOrIndex), \(hasBitArgument), as: \(swiftType).self)"
            modifyFinishCall = "finishMutableMap(at: _protobuf_ptr, \(hasBitArgument))"
        case .string, .bytes:
            // Intentionally omit `_modify` for `String` and `Data` fields. In-place mutation of
            // string/bytes fields (such as `msg.name.append(...)`) is much rarer than appending to
            // repeated fields, inserting into maps, or mutating nested submessages, while emitting
            // `_modify` coroutines and unwind tables for every string/bytes field accounts for a
            // large fraction of generated binary size in big schemas.
            getCall = "value(\(atLabel): \(storageOffsetOrIndex), \(defaultValueArgument)\(hasBitArgument))"
            setCall =
                "updateValue(\(atLabel): \(storageOffsetOrIndex), to: newValue, \(willBeSetArgument)\(hasBitArgument))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        case .stable where fieldDescriptor.type == .enum && generatorOptions.experimentalWeakImports:
            // When weak imports are enabled, we generate different accessors
            // that delegate to a witness to initialize the enum from its raw
            // value and to extract the raw value in the setter.
            let hasPresenceArgument = hasFieldPresence ? "" : "hasPresence: false, "
            getCall =
                "enumValue(at: \(storageOffsetOrIndex), fieldNumber: \(number), \(defaultValueArgument)\(hasBitArgument))"
            setCall =
                "updateEnumValue(at: \(storageOffsetOrIndex), fieldNumber: \(number), to: newValue, \(hasPresenceArgument)\(hasBitArgument))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        default:
            getCall = "value(\(atLabel): \(storageOffsetOrIndex), \(defaultValueArgument)\(hasBitArgument))"
            setCall =
                "updateValue(\(atLabel): \(storageOffsetOrIndex), to: newValue, \(willBeSetArgument)\(hasBitArgument))"
            modifyPrepareCall = nil
            modifyFinishCall = nil
        }

        let modifyAccessor = p.capture { p in
            guard let modifyPrepareCall else { return }
            if let modifyFinishCall {
                p.emit { v in
                    """
                    _modify {
                      let _protobuf_ptr = \(v.pb)\(modifyPrepareCall)
                      defer { _storage.\(modifyFinishCall) }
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
        let fieldAnnotation = p.annotation(for: fieldDescriptor)
        p.emit { v in
            """

            \(comments)
            \(v.visibility) var \(swiftName, annotatedWith: fieldAnnotation): \(swiftType) {
              get { _storage.\(getCall) }
              set {
                \(v.pb)MessageStorage.ensureUnique(&_storage)
                _storage.\(setCall)
              }
              \(modifyAccessor)
            }
            """
        }

        guard hasFieldPresence else { return }

        let clearCall: String
        switch storageBucket {
        case .message:
            // When weak imports are enabled, we generate different `clear`
            // functions that delegate to a witness to deinitialize the value.
            // Without weak imports, we prefer the more efficient approach of
            // passing the metatype directly to the runtime.
            if generatorOptions.experimentalWeakImports {
                clearCall =
                    "clearMessageValue(atIndex: \(storageOffsetOrIndex), fieldNumber: \(number), \(hasBitArgument))"
            } else {
                clearCall =
                    "clearValue(\(atLabel): \(storageOffsetOrIndex), type: \(swiftType).self, \(hasBitArgument))"
            }
        case .stable where fieldDescriptor.type == .enum:
            // All singular enum fields can use the same `clear` function
            // because we store the raw value in memory; there's nothing to
            // deinitialize.
            clearCall = "clearEnumValue(at: \(storageOffsetOrIndex), \(hasBitArgument))"
        default:
            clearCall = "clearValue(\(atLabel): \(storageOffsetOrIndex), type: \(swiftType).self, \(hasBitArgument))"
        }

        let clearAnnotation = p.annotation(for: fieldDescriptor, semantic: .set)
        p.emit { v in
            """
            /// Returns true if `\(swiftName)` has been explicitly set.
            \(v.visibility) var \(swiftHasName, annotatedWith: fieldAnnotation): Swift.Bool { _storage.isPresent(\(hasBitArgument)) }
            /// Clears the value of `\(swiftName)`. Subsequent reads from it will return its default value.
            \(v.visibility) mutating func \(swiftClearName, annotatedWith: clearAnnotation)() {
              guard _storage.isPresent(\(hasBitArgument)) else { return }
              \(v.pb)MessageStorage.ensureUnique(&_storage)
              _storage.\(clearCall)
            }
            """
        }
    }
}
