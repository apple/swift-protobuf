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

extension CodePrinter {
    /// Temporary bridge allowing generators migrated to `SourcePrinter` to emit into an unmigrated `CodePrinter` caller
    /// while keeping each migration commit independently buildable.
    mutating func appendFromSourcePrinter(
        generatorOptions: GeneratorOptions,
        namer: SwiftProtobufNamer,
        _ body: (inout SourcePrinter) throws -> Void
    ) rethrows {
        var environment = SourceEnvironment()
        environment.configure(generatorOptions: generatorOptions, namer: namer)
        var sourcePrinter = SourcePrinter(environment: environment)
        try body(&sourcePrinter)
        let content = sourcePrinter.content
        if !content.isEmpty {
            self.print(content, newlines: false)
        }
    }
}
