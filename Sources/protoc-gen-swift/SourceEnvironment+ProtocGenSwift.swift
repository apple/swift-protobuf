// Sources/protoc-gen-swift/SourceEnvironment+ProtocGenSwift.swift - Typed SourceEnvironment keys
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Strongly typed `SourceEnvironment` keys for ambient `protoc-gen-swift` settings (`visibility`, `pb`, and
/// `pbModule`).
///
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary

private enum VisibilityKey: SourceVariableKey {
    static let defaultValue = ""
}

private enum ProtobufPrefixKey: SourceVariableKey {
    static let defaultValue = ""
}

private enum ProtobufModuleKey: SourceVariableKey {
    static let defaultValue = "SwiftProtobuf"
}

extension SourceEnvironment {
    /// The Swift access-control keyword for generated declarations (`"public"`, `"package"`, or `""`).
    var visibility: String {
        get { self[VisibilityKey.self] }
        set { self[VisibilityKey.self] = newValue }
    }

    /// The `SwiftProtobuf.` module qualifier prefix (for example, `"SwiftProtobuf."` or `""`).
    var pb: String {
        get { self[ProtobufPrefixKey.self] }
        set { self[ProtobufPrefixKey.self] = newValue }
    }

    /// The SwiftProtobuf runtime module name (for example, `"SwiftProtobuf"`).
    var pbModule: String {
        get { self[ProtobufModuleKey.self] }
        set { self[ProtobufModuleKey.self] = newValue }
    }

    /// Populates ambient environment variables from `generatorOptions` and `namer`.
    mutating func configure(generatorOptions: GeneratorOptions, namer: SwiftProtobufNamer) {
        visibility = generatorOptions.visibility.keyword
        pb = namer.swiftProtobufModulePrefix
        pbModule = namer.swiftProtobufModuleName
    }
}

/// Emits a possibly qualified Swift type name (such as `Outer.Inner` or `Module.Outer.Inner`), attaching a
/// `SourceAnnotation` only to its trailing simple identifier component (`Inner`).
struct AnnotatedTypeName: SourceRepresentable, Sendable {
    let fullName: String
    let annotation: SourceAnnotation?

    func emitSource(into printer: inout SourcePrinter) {
        if let dotIndex = fullName.lastIndex(of: ".") {
            let splitIndex = fullName.index(after: dotIndex)
            let qualifier = fullName[..<splitIndex]
            let simpleName = fullName[splitIndex...]
            printer.emit("\(qualifier)\(simpleName, annotatedWith: annotation)", terminator: "")
        } else {
            printer.emit("\(fullName, annotatedWith: annotation)", terminator: "")
        }
    }
}

extension SourcePrinter {
    /// Returns a `SourceAnnotation` for `descriptor` only when this printer has an active `annotationCollector`,
    /// avoiding location-path computation when annotations are disabled.
    func annotation<T: ProvidesLocationPath>(
        for descriptor: T,
        semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil
    ) -> SourceAnnotation? {
        guard annotationCollector != nil else { return nil }
        return descriptor.sourceAnnotation(semantic: semantic)
    }

    /// Returns an `AnnotatedTypeName` that annotates only the trailing simple identifier of `fullName` when this
    /// printer has an active `annotationCollector`.
    func annotatedTypeName<T: ProvidesLocationPath>(
        _ fullName: String,
        for descriptor: T,
        semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil
    ) -> AnnotatedTypeName {
        AnnotatedTypeName(
            fullName: fullName,
            annotation: annotation(for: descriptor, semantic: semantic)
        )
    }
}
