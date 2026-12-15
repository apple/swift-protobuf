// Sources/SwiftProtobufPluginLibrary/SwiftProtobufNamer.swift - A helper that generates SwiftProtobuf names.
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// A helper that can generate SwiftProtobuf names from types.
///
// -----------------------------------------------------------------------------

import Foundation

public final class SwiftProtobufNamer {
    var filePrefixCache = [String: String]()
    var enumValueRelativeNameCache = [String: String]()
    public let mappings: ProtoFileToModuleMappings
    public let targetModule: String

    public var swiftProtobufModuleName: String { mappings.swiftProtobufModuleName }

    public var swiftProtobufModulePrefix: String {
        guard targetModule != mappings.swiftProtobufModuleName else {
            return ""
        }
        return "\(mappings.swiftProtobufModuleName)."
    }

    /// Initializes a a new namer, assuming everything will be in the same Swift module.
    public convenience init() {
        self.init(protoFileToModuleMappings: ProtoFileToModuleMappings(), targetModule: "")
    }

    /// Initializes a a new namer.  All names will be generated as from the pov of the
    /// given file using the provided file to module mapper.
    public convenience init(
        currentFile file: FileDescriptor,
        protoFileToModuleMappings mappings: ProtoFileToModuleMappings
    ) {
        let targetModule = mappings.moduleName(forFile: file) ?? ""
        self.init(protoFileToModuleMappings: mappings, targetModule: targetModule)
    }

    /// Internal initializer.
    init(
        protoFileToModuleMappings mappings: ProtoFileToModuleMappings,
        targetModule: String
    ) {
        self.mappings = mappings
        self.targetModule = targetModule
    }

    private var topLevelForbiddenTypeNames: Set<String> {
        // Contextual type keywords (`any`, `some`, `each`) only conflict when
        // referenced unqualified at top level; leave nested types such as
        // `Outer.any` unchanged to avoid breaking existing APIs.
        [self.swiftProtobufModuleName, "any", "some", "each"]
    }

    /// Calculate the relative name for the given message.
    public func relativeName(message: Descriptor) -> String {
        if message.containingType != nil {
            return NamingUtils.sanitize(messageName: message.name, forbiddenTypeNames: [self.swiftProtobufModuleName])
        } else {
            let prefix = typePrefix(forFile: message.file)
            return NamingUtils.sanitize(
                messageName: prefix + message.name,
                forbiddenTypeNames: self.topLevelForbiddenTypeNames
            )
        }
    }

    /// Calculate the full name for the given message.
    public func fullName(message: Descriptor) -> String {
        let relativeName = self.relativeName(message: message)
        guard let containingType = message.containingType else {
            return modulePrefix(file: message.file) + relativeName
        }
        return fullName(message: containingType) + "." + relativeName
    }

    /// Calculate the relative name for the given enum.
    public func relativeName(enum e: EnumDescriptor) -> String {
        if e.containingType != nil {
            return NamingUtils.sanitize(enumName: e.name, forbiddenTypeNames: [self.swiftProtobufModuleName])
        } else {
            let prefix = typePrefix(forFile: e.file)
            return NamingUtils.sanitize(
                enumName: prefix + e.name,
                forbiddenTypeNames: self.topLevelForbiddenTypeNames
            )
        }
    }

    /// Calculate the full name for the given enum.
    public func fullName(enum e: EnumDescriptor) -> String {
        let relativeName = self.relativeName(enum: e)
        guard let containingType = e.containingType else {
            return modulePrefix(file: e.file) + relativeName
        }
        return fullName(message: containingType) + "." + relativeName
    }

    /// Compute the short names to use for the values of this enum.
    private func computeRelativeNames(enum e: EnumDescriptor) {
        let stripper = NamingUtils.PrefixStripper(prefix: e.name)

        /// Determine the initial candidate name for the name before
        /// doing duplicate checks.
        func candidateName(_ enumValue: EnumValueDescriptor) -> String {
            let baseName = enumValue.name
            if let stripped = stripper.strip(from: baseName) {
                return NamingUtils.toLowerCamelCase(stripped)
            }
            return NamingUtils.toLowerCamelCase(baseName)
        }

        // Group first by unsanitized candidate name in proto declaration order
        // so previously valid collisions on reserved enum case names (e.g.
        // `E_INIT = 0; INIT = 1;`) keep their original `init_0` / `init_1`
        // names instead of gaining an extra underscore.
        var rawBuckets: [(candidate: String, values: [EnumValueDescriptor])] = []
        var rawBucketIndices: [String: Int] = [:]
        for enumValue in e.values {
            let candidate = candidateName(enumValue)
            if let index = rawBucketIndices[candidate] {
                rawBuckets[index].values.append(enumValue)
            } else {
                rawBucketIndices[candidate] = rawBuckets.count
                rawBuckets.append((candidate: candidate, values: [enumValue]))
            }
        }

        // Coalesce remaining single-number raw buckets by their sanitized,
        // backtick-stripped identifier so post-sanitize collisions (e.g.
        // `RawValue` and `RAW_VALUE_`) are caught without depending on
        // dictionary hash order.
        var collidingBuckets: [(base: String, values: [EnumValueDescriptor])] = []
        var sanitizedBuckets: [(key: String, sanitized: String, values: [EnumValueDescriptor])] = []
        var sanitizedBucketIndices: [String: Int] = [:]
        for bucket in rawBuckets {
            let firstNumber = bucket.values[0].number
            let hasMultipleValues = bucket.values.contains(where: { $0.number != firstNumber })
            if hasMultipleValues {
                collidingBuckets.append((base: bucket.candidate, values: bucket.values))
            } else {
                let sanitized = NamingUtils.sanitize(enumCaseName: bucket.candidate)
                let key = NamingUtils.trimBackticks(sanitized)
                if let index = sanitizedBucketIndices[key] {
                    sanitizedBuckets[index].values.append(contentsOf: bucket.values)
                } else {
                    sanitizedBucketIndices[key] = sanitizedBuckets.count
                    sanitizedBuckets.append((key: key, sanitized: sanitized, values: bucket.values))
                }
            }
        }

        // Reserve names for non-colliding buckets first so appending a suffix
        // to resolve a collision cannot steal another entry's natural name.
        // Key without backticks because backtick-quoted keywords share the same
        // identifier in Swift.
        var usedNames: [String: (number: Int32, name: String)] = [:]
        for bucket in sanitizedBuckets {
            // There are two possible cases when a bucket has multiple entries:
            // 1. All entries share the same numeric value (aliases that mapped
            //    to the same name), so they collapse to one Swift case name.
            // 2. At least two distinct numeric values mapped to the same name,
            //    so each gets a numeric suffix below.
            let firstNumber = bucket.values[0].number
            let hasMultipleValues = bucket.values.contains(where: { $0.number != firstNumber })
            if hasMultipleValues {
                collidingBuckets.append((base: bucket.key, values: bucket.values))
            } else {
                usedNames[bucket.key] = (number: firstNumber, name: bucket.sanitized)
                for enumValue in bucket.values {
                    enumValueRelativeNameCache[enumValue.fullName] = bucket.sanitized
                }
            }
        }
        collidingBuckets.sort(by: { $0.values[0].index < $1.values[0].index })

        for bucket in collidingBuckets {
            for enumValue in bucket.values {
                // Can't put a negative sign, so use "n" and the unsigned magnitude
                // to avoid overflowing on `Int32.min`.
                let suffix =
                    enumValue.number >= 0
                    ? "_\(enumValue.number)"
                    : "_n\(enumValue.number.magnitude)"
                var rawName = bucket.base + suffix
                while true {
                    let sanitized = NamingUtils.sanitize(enumCaseName: rawName)
                    let key = NamingUtils.trimBackticks(sanitized)
                    if let existing = usedNames[key] {
                        if existing.number == enumValue.number {
                            enumValueRelativeNameCache[enumValue.fullName] = existing.name
                            break
                        }
                        rawName = key + "_"
                    } else {
                        usedNames[key] = (number: enumValue.number, name: sanitized)
                        enumValueRelativeNameCache[enumValue.fullName] = sanitized
                        break
                    }
                }
            }
        }
    }

    /// Calculate the relative name for the given enum value.
    public func relativeName(enumValue: EnumValueDescriptor) -> String {
        if let name = enumValueRelativeNameCache[enumValue.fullName] {
            return name
        }
        computeRelativeNames(enum: enumValue.enumType)
        return enumValueRelativeNameCache[enumValue.fullName]!
    }

    /// Calculate the full name for the given enum value.
    public func fullName(enumValue: EnumValueDescriptor) -> String {
        fullName(enum: enumValue.enumType) + "." + relativeName(enumValue: enumValue)
    }

    /// The relative name with a leading dot so it can be used where
    /// the type is known.
    public func dottedRelativeName(enumValue: EnumValueDescriptor) -> String {
        let relativeName = self.relativeName(enumValue: enumValue)
        return "." + NamingUtils.trimBackticks(relativeName)
    }

    /// Filters the Enum's values to those that will have unique Swift
    /// names. Only poorly named proto enum alias values get filtered
    /// away, so the assumption is they aren't really needed from an
    /// api pov.
    ///
    /// Note: `EnumValueDescriptor.aliasOf` and `EnumValueDescriptor.aliases`
    /// are no longer populated, so this deprecated method always returns all
    /// values without filtering out duplicate-named aliases.
    @available(*, deprecated, message: "Please open a GitHub issue if you think functionality is missing.")
    public func uniquelyNamedValues(enum e: EnumDescriptor) -> [EnumValueDescriptor] {
        e.values.filter {
            // Original are kept as is. The computations for relative
            // name already adds values for collisions with different
            // values.
            guard let aliasOf = $0.aliasOf else { return true }
            let relativeName = self.relativeName(enumValue: $0)
            let aliasOfRelativeName = self.relativeName(enumValue: aliasOf)
            // If the relative name matches for the alias and original, drop
            // the alias.
            guard relativeName != aliasOfRelativeName else { return false }
            // Only include this alias if it is the first one with this name.
            // (handles alias with different cases in their names that get
            // mangled to a single Swift name.)
            let firstAlias = aliasOf.aliases.firstIndex {
                let otherRelativeName = self.relativeName(enumValue: $0)
                return relativeName == otherRelativeName
            }
            return aliasOf.aliases[firstAlias!] === $0
        }
    }

    /// Calculate the relative name for the given oneof.
    public func relativeName(oneof: OneofDescriptor) -> String {
        let camelCase = NamingUtils.toUpperCamelCase(oneof.name)
        return NamingUtils.sanitize(oneofName: "OneOf_\(camelCase)", forbiddenTypeNames: [self.swiftProtobufModuleName])
    }

    /// Calculate the full name for the given oneof.
    public func fullName(oneof: OneofDescriptor) -> String {
        fullName(message: oneof.containingType) + "." + relativeName(oneof: oneof)
    }

    /// Calculate the relative name for the given entension.
    ///
    /// - Precondition: `extensionField` must be FieldDescriptor for an extension.
    public func relativeName(extensionField field: FieldDescriptor) -> String {
        precondition(field.isExtension)

        if field.extensionScope != nil {
            return NamingUtils.sanitize(messageScopedExtensionName: field.namingBase)
        } else {
            let swiftPrefix = typePrefix(forFile: field.file)
            return swiftPrefix + "Extensions_" + field.namingBase
        }
    }

    /// Calculate the full name for the given extension.
    ///
    /// - Precondition: `extensionField` must be FieldDescriptor for an extension.
    public func fullName(extensionField field: FieldDescriptor) -> String {
        precondition(field.isExtension)

        let relativeName = self.relativeName(extensionField: field)
        guard let extensionScope = field.extensionScope else {
            return modulePrefix(file: field.file) + relativeName
        }
        let extensionScopeSwiftFullName = fullName(message: extensionScope)
        let relativeNameNoBackticks = NamingUtils.trimBackticks(relativeName)
        return extensionScopeSwiftFullName + ".Extensions." + relativeNameNoBackticks
    }

    public typealias MessageFieldNames = (name: String, prefixed: String, has: String, clear: String)

    /// Calculate the names to use for the Swift fields on the message.
    ///
    /// If `prefixed` is not empty, the name prefixed with that will also be included.
    ///
    /// If `includeHasAndClear` is False, the has:, clear: values in the result will
    /// be the empty string.
    ///
    /// - Precondition: `field` must be FieldDescriptor that's isn't for an extension.
    public func messagePropertyNames(
        field: FieldDescriptor,
        prefixed: String,
        includeHasAndClear: Bool
    ) -> MessageFieldNames {
        precondition(!field.isExtension)

        let lowerName = NamingUtils.toLowerCamelCase(field.namingBase)
        let fieldName = NamingUtils.sanitize(fieldName: lowerName)
        let prefixedFieldName =
            prefixed.isEmpty ? "" : NamingUtils.sanitize(fieldName: "\(prefixed)\(lowerName)", basedOn: lowerName)

        if !includeHasAndClear {
            return MessageFieldNames(name: fieldName, prefixed: prefixedFieldName, has: "", clear: "")
        }

        let upperName = NamingUtils.toUpperCamelCase(field.namingBase)
        let hasName = NamingUtils.sanitize(fieldName: "has\(upperName)", basedOn: lowerName)
        let clearName = NamingUtils.sanitize(fieldName: "clear\(upperName)", basedOn: lowerName)

        return MessageFieldNames(name: fieldName, prefixed: prefixedFieldName, has: hasName, clear: clearName)
    }

    public typealias OneofFieldNames = (name: String, prefixed: String)

    /// Calculate the name to use for the Swift field on the message.
    public func messagePropertyName(oneof: OneofDescriptor, prefixed: String = "_") -> OneofFieldNames {
        let lowerName = NamingUtils.toLowerCamelCase(oneof.name)
        let fieldName = NamingUtils.sanitize(fieldName: lowerName)
        let prefixedFieldName = NamingUtils.sanitize(fieldName: "\(prefixed)\(lowerName)", basedOn: lowerName)
        return OneofFieldNames(name: fieldName, prefixed: prefixedFieldName)
    }

    public typealias MessageExtensionNames = (value: String, has: String, clear: String)

    /// Calculate the names to use for the Swift Extension on the extended
    /// message.
    ///
    /// - Precondition: `extensionField` must be FieldDescriptor for an extension.
    public func messagePropertyNames(extensionField field: FieldDescriptor) -> MessageExtensionNames {
        precondition(field.isExtension)

        let fieldBaseName = NamingUtils.toLowerCamelCase(field.namingBase)

        let fieldName: String
        let hasName: String
        let clearName: String

        if let extensionScope = field.extensionScope {
            let extensionScopeSwiftFullName = fullName(message: extensionScope)
            // Don't worry about any sanitize api on these names; since there is a
            // Message name on the front, it should never hit a reserved word.
            //
            // fieldBaseName is the lowerCase name even though we put more on the
            // front, this seems to help make the field name stick out a little
            // compared to the message name scoping it on the front.
            fieldName = NamingUtils.periodsToUnderscores(extensionScopeSwiftFullName + "_" + fieldBaseName)
            let fieldNameFirstUp = NamingUtils.uppercaseFirstCharacter(fieldName)
            hasName = "has" + fieldNameFirstUp
            clearName = "clear" + fieldNameFirstUp
        } else {
            // If there was no package and no prefix, fieldBaseName could be a reserved
            // word, so sanitize. These's also the slim chance the prefix plus the
            // extension name resulted in a reserved word, so the sanitize is always
            // needed.
            let swiftPrefix = typePrefix(forFile: field.file)
            let prefixedName = swiftPrefix + fieldBaseName
            fieldName = NamingUtils.sanitize(fieldName: prefixedName)
            if swiftPrefix.isEmpty {
                // No prefix, so go back to UpperCamelCasing the extension name, and then
                // sanitize it like we did for the lower form.
                let upperName = NamingUtils.toUpperCamelCase(field.namingBase)
                hasName = NamingUtils.sanitize(fieldName: "has\(upperName)", basedOn: fieldBaseName)
                clearName = NamingUtils.sanitize(fieldName: "clear\(upperName)", basedOn: fieldBaseName)
            } else {
                // Since there was a prefix, ensure the first letter is capitalized and
                // sanitize `has`/`clear` based on `prefixedName` so reserved-word suffixes
                // carry over without wrapping backticks around the base name (or relying on
                // `trimBackticks` if a caller passes an unvalidated `swift_prefix`).
                let fieldNameFirstUp = NamingUtils.uppercaseFirstCharacter(prefixedName)
                hasName = NamingUtils.sanitize(fieldName: "has\(fieldNameFirstUp)", basedOn: prefixedName)
                clearName = NamingUtils.sanitize(fieldName: "clear\(fieldNameFirstUp)", basedOn: prefixedName)
            }
        }

        return MessageExtensionNames(value: fieldName, has: hasName, clear: clearName)
    }

    /// Calculate the prefix to use for this file, it is derived from the
    /// proto package or swift_prefix file option.
    public func typePrefix(forFile file: FileDescriptor) -> String {
        if let result = filePrefixCache[file.name] {
            return result
        }

        let result = NamingUtils.typePrefix(
            protoPackage: file.package,
            fileOptions: file.options
        )
        filePrefixCache[file.name] = result
        return result
    }

    /// Internal helper to find the module prefix for a symbol given a file.
    func modulePrefix(file: FileDescriptor) -> String {
        guard let prefix = mappings.moduleName(forFile: file) else {
            return String()
        }

        if prefix == targetModule {
            return String()
        }

        return "\(prefix)."
    }
}
