// Sources/protoc-gen-swift/Descriptor+Extensions.swift - Additions to Descriptors
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobufPluginLibrary

extension FileDescriptor {
    var isBundledProto: Bool {
        SwiftProtobufInfo.isBundledProto(file: self)
    }

    // Returns true if the file will need to import Foundation.
    //
    // `bytes` fields are modeled as `Data`, that is currently the only reason
    // why the generated sources need to `import Foundation`.
    var needsFoundationImport: Bool {
        if extensions.contains(where: { $0.type == .bytes }) {
            return true
        }

        if messages.contains(where: { $0.needsFoundationImport }) {
            return true
        }

        return false
    }

    // Returns a string of any import lines for the give file based on the file's
    // imports. The string may include multiple lines.
    //
    // Protocol Buffers has the concept of "public imports", these are imports
    // into a file that expose everything from within the file to the new
    // context. From the docs -
    // https://protobuf.dev/programming-guides/proto/#importing
    //   `import public` dependencies can be transitively relied upon by anyone
    //    importing the proto containing the import public statement.
    // To properly expose the types for use, it means in each file, the public
    // imports from the dependencies (recursively) have to be hoisted and
    // reexported. This way someone importing a given module still sees the type
    // even when moved.
    //
    // NOTE: There is a weakness for Swift with protobuf extensions. To make
    // the protobuf extensions easier to use, a Swift extension is declared with
    // field exposed as a property on the extended message. There is no way
    // to reexport the Swift `extension` and/or added properties. But the raw
    // types are re-exported to minimize the breaking of code if a type is moved
    // between files/modules.
    //
    // `reexportPublicImports` will cause the `import public` types to be
    // reexported to avoid breaking downstream code using a type that might have
    // moved between .proto files.
    //
    // `asImplementationOnly` will cause all of the import directives to be
    // marked as `@_implementationOnly`. It will also cause all of the `file`'s
    // `publicDependencies` to instead be recursively pulled up as direct imports
    // to ensure the generate file compiles, and no `import public` files are
    // re-exported.
    //
    // Aside: This could be moved into the plugin library, but it doesn't seem
    // like anyone else would need the logic. Swift GRPC support probably stick
    // with the support for the module mappings.
    package func computeImports(
        namer: SwiftProtobufNamer,
        directive: GeneratorOptions.ImportDirective,
        reexportPublicImports: Bool,
        weakLinked: Bool = false
    ) -> String {
        // The namer should be configured with the module this file generated for.
        assert(namer.targetModule == (namer.mappings.moduleName(forFile: self) ?? ""))
        // Both options can't be enabled.
        assert(!reexportPublicImports || directive != .implementationOnly)

        guard namer.mappings.hasMappings else {
            // No module mappings? Everything must be the same module, so no Swift
            // imports will be needed.
            return ""
        }

        if dependencies.isEmpty {
            // No proto dependencies (imports), then no Swift imports will be needed.
            return ""
        }

        let prefix = weakLinked ? "@_weakLinked " : ""
        let importSnippet = "\(prefix)\(directive.snippet)"
        var imports = Set<String>()
        for dependency in dependencies {
            if SwiftProtobufInfo.isBundledProto(file: dependency) {
                continue  // No import needed for the runtime, that's always added.
            }
            if reexportPublicImports && publicDependencies.contains(where: { $0 === dependency }) {
                // When re-exporting, the `import public` types will be imported
                // instead of importing the module.
                continue
            }
            if let depModule = namer.mappings.moduleName(forFile: dependency),
                depModule != namer.targetModule
            {
                // Different module, import it.
                imports.insert("\(importSnippet) \(depModule)")
            }
        }

        // If not re-exporting imports, then there is nothing special needed for
        // `import public` files, as any transitive `import public` directives
        // would have already re-exported the types, so everything this file needs
        // will be covered by the above imports.
        let exportingImports: [String] =
            reexportPublicImports
            ? computeSymbolReExports(
                namer: namer,
                useAccessLevelOnImports: directive.isAccessLevel,
                weakLinked: weakLinked
            )
            : [String]()

        var result = imports.sorted().joined(separator: "\n")
        if !exportingImports.isEmpty {
            if !result.isEmpty {
                result.append("\n")
            }
            result.append("// Use of 'import public' causes re-exports:\n")
            result.append(exportingImports.sorted().joined(separator: "\n"))
        }
        return result
    }

    // Internal helper to `computeImports(...)`.
    private func computeSymbolReExports(
        namer: SwiftProtobufNamer,
        useAccessLevelOnImports: Bool,
        weakLinked: Bool = false
    ) -> [String] {
        var result = [String]()

        // To handle re-exporting, recursively walk all the `import public` files
        // and make this module do a Swift exporting import of the specific
        // symbols. That will keep any type that gets moved between .proto files
        // still exposed from the same modules so as not to break developer
        // authored code.
        var toScan = publicDependencies
        var visited = Set<String>()
        let prefix = weakLinked ? "@_weakLinked " : ""
        let exportedImportDirective = "\(prefix)@_exported\(useAccessLevelOnImports ? " public" : "") import"
        while let dependency = toScan.popLast() {
            let dependencyName = dependency.name
            if visited.contains(dependencyName) { continue }
            visited.insert(dependencyName)

            if SwiftProtobufInfo.isBundledProto(file: dependency) {
                continue  // Bundlined file, nothing to do.
            }
            guard let depModule = namer.mappings.moduleName(forFile: dependency) else {
                continue  // No mapping, assume same module, nothing to do.
            }
            if depModule == namer.targetModule {
                // Same module, nothing to do (that generated file will do any re-exports).
                continue
            }

            toScan.append(contentsOf: dependency.publicDependencies)

            // NOTE: This re-exports/imports from the module that defines the type.
            // If Xcode/SwiftPM ever were to do some sort of "layering checks" to
            // ensure there is a direct dependency on the thing being imported, this
            // could be updated do the re-export/import from the middle step in
            // chained imports.

            for m in dependency.messages {
                result.append("\(exportedImportDirective) struct \(namer.fullName(message: m))")
            }
            for e in dependency.enums {
                result.append("\(exportedImportDirective) enum \(namer.fullName(enum: e))")
            }
            // There is nothing we can do for the Swift extensions declared on the
            // extended Messages, best we can do is expose the raw extensions
            // themselves.
            for e in dependency.extensions {
                result.append("\(exportedImportDirective) let \(namer.fullName(extensionField: e))")
            }
        }
        return result
    }
}

/// The fixed-size inline storage struct used for small generated messages that do not require a heap-allocated
/// `MessageStorage`.
package enum InlineStorageKind: Equatable {
    /// Zero-field messages (`InlineStorage_T0`).
    case t0
    /// Trivial-only messages with `stableSize <= 8` (`InlineStorage_T8`).
    case t8
    /// Trivial-only messages with `stableSize <= 16` (`InlineStorage_T16`).
    case t16
    /// Trivial-only messages with `stableSize <= 24` (`InlineStorage_T24`).
    case t24
    /// Trivial-only messages with `stableSize <= 40` (`InlineStorage_T40`).
    case t40
    /// Messages with `stableSize <= 8` and a single `String` field (`InlineStorage_T8_S1`).
    case t8_s1
    /// Messages with `stableSize <= 8` and a single `Data` field (`InlineStorage_T8_D1`).
    case t8_d1

    /// The unqualified Swift type name of the corresponding runtime storage struct in `SwiftProtobuf`.
    var runtimeTypeName: String {
        switch self {
        case .t0: return "InlineStorage_T0"
        case .t8: return "InlineStorage_T8"
        case .t16: return "InlineStorage_T16"
        case .t24: return "InlineStorage_T24"
        case .t40: return "InlineStorage_T40"
        case .t8_s1: return "InlineStorage_T8_S1"
        case .t8_d1: return "InlineStorage_T8_D1"
        }
    }

    /// Maximum trivial prefix byte count that fits in this inline storage shape.
    var maxTrivialBytes: Int {
        switch self {
        case .t0: return 0
        case .t8, .t8_s1, .t8_d1: return 8
        case .t16: return 16
        case .t24: return 24
        case .t40: return 40
        }
    }
}

extension Descriptor {
    /// Returns true if the message should use the message set wireformat.
    var useMessageSetWireFormat: Bool { options.messageSetWireFormat }

    /// Returns the inline storage shape for this message if it qualifies for inline storage, or `nil` if it uses
    /// heap-allocated `MessageStorage`.
    ///
    /// Qualification depends on the message's `Descriptor` and the build-wide `experimentalWeakImports` flag so callers
    /// in other modules always agree with the defining module on whether a referenced message type is stored inline.
    ///
    /// Non-bundled messages compiled with `experimentalWeakImports` keep 1-word `MessageStorage` because dead-stripped
    /// weakly-linked submessages fall back to `SwiftProtobuf_ImplicitWeakMessage`, which relies on 1-pointer
    /// `MessageStorage` layout compatibility. Bundled well-known types live in `SwiftProtobuf` (compiled without weak
    /// imports) and therefore still use inline storage.
    ///
    /// - Important: Because non-bundled message struct layout depends on `experimentalWeakImports`, all non-bundled
    ///   proto targets in a build graph must enable or disable `ExperimentalWeakImports` uniformly (all-or-nothing) to
    ///   avoid ABI/layout mismatches between defining modules and callers.
    package func inlineStorageKind(experimentalWeakImports: Bool) -> InlineStorageKind? {
        // `swift_protobuf.ImplicitWeakMessage` holds an arbitrary runtime schema passed to `init(schema:)`,
        // and map entries are decoded directly on the stack via `MapEntryWorkingSpace`.
        if fullName == "swift_protobuf.ImplicitWeakMessage" || options.mapEntry {
            return nil
        }
        if experimentalWeakImports && !file.isBundledProto {
            return nil
        }

        var stable8Count = 0
        var stable4Count = 0
        var stable1Count = 0
        var stringCount = 0
        var bytesCount = 0
        var nonOneofCount = 0
        var maxOneofIndex = -1

        for field in fields {
            if field.isMap || field.isRepeated {
                return nil
            }
            switch field.type {
            case .message, .group:
                return nil
            case .string:
                stringCount += 1
            case .bytes:
                bytesCount += 1
            case .double, .int64, .uint64, .fixed64, .sfixed64, .sint64:
                stable8Count += 1
            case .float, .int32, .uint32, .fixed32, .sfixed32, .sint32, .enum:
                stable4Count += 1
            case .bool:
                stable1Count += 1
            }

            if let oneof = field.realContainingOneof {
                maxOneofIndex = max(maxOneofIndex, oneof.index)
            } else {
                nonOneofCount += 1
            }
        }

        if stringCount + bytesCount > 1 {
            return nil
        }

        // Exact alignment-descending `stableSize` matching `MessageSchemaCalculator`:
        // `8-byte -> oneofs -> 4-byte -> 1-byte -> has-bits` (no internal padding between sections).
        // Any message that would trigger the >8191B oneof fallback already has `stableSize > 40`.
        let oneofCount = maxOneofIndex + 1
        let stableSize =
            stable8Count * 8
            + oneofCount * 4
            + stable4Count * 4
            + stable1Count
            + (nonOneofCount + 7) / 8

        if stringCount == 1 {
            return stableSize <= 8 ? .t8_s1 : nil
        }
        if bytesCount == 1 {
            return stableSize <= 8 ? .t8_d1 : nil
        }

        switch stableSize {
        case 0: return .t0
        case 1...8: return .t8
        case 9...16: return .t16
        case 17...24: return .t24
        case 25...40: return .t40
        default: return nil
        }
    }

    /// Returns true if any non-extension field of this message is required or transitively references a message that
    /// has required fields or extension ranges.
    ///
    /// This does not return true solely because `self` itself has extension ranges, because runtime initialization
    /// checks inspect `self`'s own `extensionStorage` separately. Any reachable submessage (including `self` if
    /// reachable through a cycle) that has extension ranges returns true because an extension on that nested message
    /// could be uninitialized.
    func fieldsMayContainRequiredFields() -> Bool {
        var visited = Set<ObjectIdentifier>()
        return fieldsMayContainRequiredFields(visited: &visited)
    }

    private func mayContainRequiredFields(visited: inout Set<ObjectIdentifier>) -> Bool {
        guard visited.insert(ObjectIdentifier(self)).inserted else {
            return false
        }
        if useMessageSetWireFormat || !messageExtensionRanges.isEmpty {
            return true
        }
        return fieldsMayContainRequiredFields(visited: &visited)
    }

    private func fieldsMayContainRequiredFields(visited: inout Set<ObjectIdentifier>) -> Bool {
        for field in fields {
            if field.isRequired {
                return true
            }
            if field.type == .message || field.type == .group {
                if let submessage = field.messageType,
                    submessage.mayContainRequiredFields(visited: &visited)
                {
                    return true
                }
            }
        }
        return false
    }

    /// Returns true if the file will need to import Foundation.
    ///
    /// `bytes` fields are modeled as `Data`, that is currently the only reason why the generated sources need to
    /// `import Foundation`.
    var needsFoundationImport: Bool {
        if fields.contains(where: { $0.type == .bytes }) {
            return true
        }
        if extensions.contains(where: { $0.type == .bytes }) {
            return true
        }

        // Now recurse through sub-messages.
        if messages.contains(where: { $0.needsFoundationImport }) {
            return true
        }

        return false
    }

    /// The `extensionRanges` are in the order they appear in the original .proto file; this orders them and then merges
    /// any ranges that are actually contiguous (i.e. - [(21,30),(10,20)] -> [(10,30)])
    ///
    /// This also uses Range<> since the options that could be on `extensionRanges` no longer can apply as the things
    /// have been merged.
    package var _normalizedExtensionRanges: [Range<Int32>] {
        self.messageExtensionRanges.map({ $0.start..<$0.end }).sortAndMergeContinuous()
    }

    /// The `extensionRanges` from `normalizedExtensionRanges`, but takes a step further in that any ranges that do
    /// _not_ have any fields inbetween them are also merged together. These can then be used in context where it is ok
    /// to include field numbers that have to be extension or unknown fields.
    ///
    /// This also uses Range<> since the options that could be on `extensionRanges` no longer can apply as the things
    /// have been merged.
    package var _ambitiousExtensionRanges: [Range<Int32>] {
        var merged = self._normalizedExtensionRanges
        if merged.count > 1 {
            var fieldNumbersReversedIterator =
                self.fields.map({ Int($0.number) }).sorted(by: { $0 > $1 }).makeIterator()
            var nextFieldNumber = fieldNumbersReversedIterator.next()
            while nextFieldNumber != nil && merged.last!.lowerBound < nextFieldNumber! {
                nextFieldNumber = fieldNumbersReversedIterator.next()
            }

            for i in (0..<(merged.count - 1)).reversed() {
                if nextFieldNumber == nil || merged[i].lowerBound > nextFieldNumber! {
                    // No fields left or range starts after the next field, merge it with
                    // the previous one.
                    merged[i] = merged[i].lowerBound..<merged[i + 1].upperBound
                    merged.remove(at: i + 1)
                } else {
                    // can't merge, find the next field number below this range.
                    while nextFieldNumber != nil && merged[i].lowerBound < nextFieldNumber! {
                        nextFieldNumber = fieldNumbersReversedIterator.next()
                    }
                }
            }
        }
        return merged
    }
}

extension FieldDescriptor {
    func swiftSingularType(namer: SwiftProtobufNamer) -> String {
        guard messageType?.mapKeyAndValue == nil else {
            preconditionFailure("Should not be called")
        }

        switch type {
        case .double: return "Double"
        case .float: return "Float"
        case .int64: return "Int64"
        case .uint64: return "UInt64"
        case .int32: return "Int32"
        case .fixed64: return "UInt64"
        case .fixed32: return "UInt32"
        case .bool: return "Bool"
        case .string: return "String"
        case .group: return namer.fullName(message: messageType!)
        case .message: return namer.fullName(message: messageType!)
        case .bytes: return "Data"
        case .uint32: return "UInt32"
        case .enum: return namer.fullName(enum: enumType!)
        case .sfixed32: return "Int32"
        case .sfixed64: return "Int64"
        case .sint32: return "Int32"
        case .sint64: return "Int64"
        }
    }

    func swiftType(namer: SwiftProtobufNamer) -> String {
        if case (let keyField, let valueField)? = messageType?.mapKeyAndValue {
            let keyType = keyField.swiftType(namer: namer)
            let valueType = valueField.swiftType(namer: namer)
            return "[\(keyType): \(valueType)]"
        }

        let result = swiftSingularType(namer: namer)
        if isRepeated {
            return "[\(result)]"
        }
        return result
    }

    package func swiftDefaultValue(namer: SwiftProtobufNamer) -> String {
        if isMap {
            return "[:]"
        }
        if isRepeated {
            return "[]"
        }

        if let defaultValue = defaultValue {
            switch type {
            case .double:
                switch defaultValue {
                case "inf": return "Double.infinity"
                case "-inf": return "-Double.infinity"
                case "nan": return "Double.nan"
                case "-nan": return "Double.nan"
                case "-0": return "-0.0"
                default: return defaultValue
                }
            case .float:
                switch defaultValue {
                case "inf": return "Float.infinity"
                case "-inf": return "-Float.infinity"
                case "nan": return "Float.nan"
                case "-nan": return "Float.nan"
                case "-0": return "-0.0"
                default: return defaultValue
                }
            case .string:
                return stringToEscapedStringLiteral(defaultValue)
            case .bytes:
                return escapedToDataLiteral(defaultValue)
            case .enum:
                let enumValue = enumType!.value(named: defaultValue)!
                return namer.dottedRelativeName(enumValue: enumValue)
            default:
                return defaultValue
            }
        }

        switch type {
        case .bool: return "false"
        case .string: return "String()"
        case .bytes: return "Data()"
        case .group, .message:
            return namer.fullName(message: messageType!) + "()"
        case .enum:
            return namer.dottedRelativeName(enumValue: enumType!.values.first!)
        default:
            return "0"
        }
    }

    /// Calculates the traits type used for extensions.
    func traitsType(namer: SwiftProtobufNamer) -> String {
        switch type {
        case .double: return "\(namer.swiftProtobufModulePrefix)ProtobufDouble"
        case .float: return "\(namer.swiftProtobufModulePrefix)ProtobufFloat"
        case .int64: return "\(namer.swiftProtobufModulePrefix)ProtobufInt64"
        case .uint64: return "\(namer.swiftProtobufModulePrefix)ProtobufUInt64"
        case .int32: return "\(namer.swiftProtobufModulePrefix)ProtobufInt32"
        case .fixed64: return "\(namer.swiftProtobufModulePrefix)ProtobufFixed64"
        case .fixed32: return "\(namer.swiftProtobufModulePrefix)ProtobufFixed32"
        case .bool: return "\(namer.swiftProtobufModulePrefix)ProtobufBool"
        case .string: return "\(namer.swiftProtobufModulePrefix)ProtobufString"
        case .group, .message: return namer.fullName(message: messageType!)
        case .bytes: return "\(namer.swiftProtobufModulePrefix)ProtobufBytes"
        case .uint32: return "\(namer.swiftProtobufModulePrefix)ProtobufUInt32"
        case .enum: return namer.fullName(enum: enumType!)
        case .sfixed32: return "\(namer.swiftProtobufModulePrefix)ProtobufSFixed32"
        case .sfixed64: return "\(namer.swiftProtobufModulePrefix)ProtobufSFixed64"
        case .sint32: return "\(namer.swiftProtobufModulePrefix)ProtobufSInt32"
        case .sint64: return "\(namer.swiftProtobufModulePrefix)ProtobufSInt64"
        }
    }
}

extension EnumDescriptor {

    func value(named: String) -> EnumValueDescriptor? {
        for v in values {
            if v.name == named {
                return v
            }
        }
        return nil
    }

    /// Helper object that computes the alias relationships of `EnumValueDescriptor`s for a given `EnumDescriptor`.
    package final class ValueAliasInfo {
        /// The `EnumValueDescriptor`s that are not aliases of another value. In the same order as the values on the
        /// `EnumDescriptor`.
        package let mainValues: [EnumValueDescriptor]

        /// Find the alias values for the given value.
        ///
        /// - Parameter value: The value descriptor to look up.
        /// - Returns The list of value descriptors that are aliases for this value, or `nil` if there are no alias (or
        ///   if this was an alias).
        package func aliases(_ value: EnumValueDescriptor) -> [EnumValueDescriptor]? {
            assert(mainValues.first!.enumType === value.enumType)
            return aliasesMap[value.index]
        }

        /// Find the original for an alias.
        ///
        /// - Parameter of: The value descriptor to look up.
        /// - Returns The original/main value if this was an alias otherwise `nil`.
        package func original(of: EnumValueDescriptor) -> EnumValueDescriptor? {
            assert(mainValues.first!.enumType === of.enumType)
            return aliasOfMap[of.index]
        }

        /// Mapping from index of a "main" value to the aliases for it.
        private let aliasesMap: [Int: [EnumValueDescriptor]]

        /// Mapping from value's index the main value if it was an alias.
        private let aliasOfMap: [Int: EnumValueDescriptor]

        /// Initialize the mappings for the given `EnumDescriptor`.
        package init(enumDescriptor descriptor: EnumDescriptor) {
            var mainValues = [EnumValueDescriptor]()
            var aliasesMap = [Int: [EnumValueDescriptor]]()
            var aliasOfMap = [Int: EnumValueDescriptor]()

            var firstValues = [Int32: EnumValueDescriptor]()
            for v in descriptor.values {
                if let aliasing = firstValues[v.number] {
                    aliasesMap[aliasing.index, default: []].append(v)
                    aliasOfMap[v.index] = aliasing
                } else {
                    firstValues[v.number] = v
                    mainValues.append(v)
                }
            }

            self.mainValues = mainValues
            self.aliasesMap = aliasesMap
            self.aliasOfMap = aliasOfMap
        }
    }

}

extension FieldDescriptor {
    /// Returns `true` if `experimentalWeakImports` applies to the message, enum, or map-value type referenced by this
    /// field.
    ///
    /// Bundled well-known types live inside `SwiftProtobuf`, which is always strongly linked and does not export
    /// weak-import dynamic lookup symbols.
    var usesWeakImportReference: Bool {
        if isMap {
            guard let valueField = messageType?.mapKeyAndValue?.value else { return false }
            return valueField.usesWeakImportReference
        }
        if let messageType {
            return !messageType.file.isBundledProto
        }
        if let enumType {
            return !enumType.file.isBundledProto
        }
        return false
    }
}
