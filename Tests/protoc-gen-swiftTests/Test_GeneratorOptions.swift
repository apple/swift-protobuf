// Tests/protoc-gen-swiftTests/Test_GeneratorOptions.swift - Test GeneratorOptions
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary
import Testing
import protoc_gen_swift

private struct FakeParameter: CodeGeneratorParameter {
    let parameter: String = ""
    let parsedPairs: [(key: String, value: String)]

    init(pairs: [(key: String, value: String)]) {
        self.parsedPairs = pairs
    }
}

private func withMappingFiles<T>(
    _ contents: String...,
    body: ([String]) throws -> T
) throws -> T {
    var urls: [URL] = []
    defer {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
    for content in contents {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try content.write(to: url, atomically: true, encoding: .utf8)
        urls.append(url)
    }
    return try body(urls.map(\.path))
}

private func loadMappings(_ paths: [String], runtime: String? = nil) throws -> ProtoFileToModuleMappings {
    var pairs = paths.map { ("ProtoPathModuleMappings", $0) }
    if let runtime = runtime {
        pairs.append(("SwiftProtobufModuleName", runtime))
    }
    return try GeneratorOptions(parameter: FakeParameter(pairs: pairs)).protoToModuleMappings
}

@Test func repeatedModuleMappings() throws {
    try withMappingFiles(
        #"mapping { module_name: "One" proto_file_path: "a.proto" }"#,
        #"mapping { module_name: "Two" proto_file_path: "b.proto" }"#
    ) { paths in
        let mappings = try loadMappings(paths)
        #expect(mappings.mappings["a.proto"] == "One")
        #expect(mappings.mappings["b.proto"] == "Two")
    }
}

@Test func identicalModuleMappings() throws {
    let contents = #"mapping { module_name: "One" proto_file_path: "a.proto" }"#
    try withMappingFiles(contents, contents) { paths in
        let mappings = try loadMappings(paths)
        #expect(mappings.mappings["a.proto"] == "One")
    }
}

@Test func conflictingModuleMappings() throws {
    try withMappingFiles(
        #"mapping { module_name: "One" proto_file_path: "a.proto" }"#,
        #"mapping { module_name: "Two" proto_file_path: "a.proto" }"#
    ) { paths in
        let first = paths[0]
        let second = paths[1]
        let error = #expect(throws: (any Error).self) {
            try loadMappings([first, second])
        }
        let expected = ProtoFileToModuleMappings.LoadError.conflictingProtoPathMappings(
            path: "a.proto",
            firstModule: "One",
            firstMappingFile: first,
            secondModule: "Two",
            secondMappingFile: second
        )
        let message = String(describing: try #require(error))
        #expect(message.contains(first))
        #expect(message.contains(second))
        #expect(message.contains(String(describing: expected)))
    }
}

@Test func selfConflictingModuleMapping() throws {
    try withMappingFiles(
        """
        mapping { module_name: "One" proto_file_path: "a.proto" }
        mapping { module_name: "Two" proto_file_path: "a.proto" }
        """,
        #"mapping { module_name: "Three" proto_file_path: "b.proto" }"#
    ) { files in
        let path = files[0]
        let valid = files[1]
        let expected = ProtoFileToModuleMappings.LoadError.duplicateProtoPathMapping(
            path: "a.proto",
            firstModule: "One",
            secondModule: "Two"
        )
        for paths in [[path], [valid, path]] {
            let error = #expect(throws: (any Error).self) {
                try loadMappings(paths)
            }
            let message = String(describing: try #require(error))
            #expect(message.contains(path))
            #expect(!message.contains(valid))
            #expect(message.contains(String(describing: expected)))
        }
    }
}

@Test func mergingRejectsMalformedModuleMappings() throws {
    typealias LoadError = ProtoFileToModuleMappings.LoadError
    let valid = #"mapping { module_name: "One" proto_file_path: "a.proto" }"#
    let cases: [(String, LoadError)] = [
        (#"mapping { proto_file_path: "b.proto" }"#, .entryMissingModuleName(mappingIndex: 1)),
        (#"mapping { module_name: "Two" }"#, .entryHasNoProtoPaths(mappingIndex: 1)),
    ]
    for (malformed, expected) in cases {
        let first = try SwiftProtobuf_GenSwift_ModuleMappings(textFormatString: valid)
        let second = try SwiftProtobuf_GenSwift_ModuleMappings(textFormatString: valid + malformed)
        #expect(throws: expected) {
            try ProtoFileToModuleMappings(
                mergingModuleMappings: [(path: "first", mappings: first), (path: "second", mappings: second)],
                swiftProtobufModuleName: nil
            )
        }
    }
}

@Test func invalidFirstModuleMapping() throws {
    try withMappingFiles(
        "mapping {",
        #"mapping { module_name: "Two" proto_file_path: "b.proto" }"#
    ) { paths in
        let first = paths[0]
        let second = paths[1]
        let error = #expect(throws: (any Error).self) {
            try loadMappings([first, second])
        }
        let message = String(describing: try #require(error))
        #expect(message.contains(first))
        #expect(!message.contains(second))
    }
}

@Test func singleAndEmptyModuleMappings() throws {
    try withMappingFiles(#"mapping { module_name: "One" proto_file_path: "a.proto" }"#) { paths in
        let path = paths[0]
        let mappings = try loadMappings(["", path, ""], runtime: "CustomRuntime")
        #expect(mappings.mappings["a.proto"] == "One")
        #expect(mappings.mappings["google/protobuf/timestamp.proto"] == "CustomRuntime")

        let empty = try loadMappings([""], runtime: "CustomRuntime")
        #expect(!empty.hasMappings)
        #expect(empty.mappings["google/protobuf/timestamp.proto"] == "CustomRuntime")
    }
}

@Test func experimentalHiddenNames() throws {
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Fields")]))
        #expect(options.experimentalHiddenNames == .fields)
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "EnumValues")])
        )
        #expect(options.experimentalHiddenNames == .enumValues)
    }
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Types")]))
        #expect(options.experimentalHiddenNames == .types)
    }
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "All")]))
        #expect(options.experimentalHiddenNames == .all)
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Fields,Types")])
        )
        #expect(options.experimentalHiddenNames == [.fields, .types])
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "unknownFeature")]))
    }
}

@Test func experimentalWeakImports() throws {
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalWeakImports", "true")]))
        #expect(options.experimentalWeakImports)
    }
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalWeakImports", "")]))
        #expect(options.experimentalWeakImports)
    }
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalWeakImports", "false")]))
        #expect(!options.experimentalWeakImports)
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalWeakImports", "invalid")]))
    }
}

@Test func enumGeneration() throws {
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: []))
        #expect(options.enumGeneration == .none)
        #expect(options.enumAnnotation == "")
    }
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("EnumGeneration", "None")]))
        #expect(options.enumGeneration == .none)
        #expect(options.enumAnnotation == "")
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("Visibility", "Public"),
                ("EnumGeneration", "NonExhaustive"),
            ])
        )
        #expect(options.enumGeneration == .nonexhaustive)
        #expect(options.enumAnnotation == "@nonexhaustive")
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("Visibility", "Package"),
                ("EnumGeneration", "NonexhaustiveWarn"),
            ])
        )
        #expect(options.enumGeneration == .nonexhaustiveWarn)
        #expect(options.enumAnnotation == "@nonexhaustive(warn)")
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(parameter: FakeParameter(pairs: [("EnumGeneration", "NonExhaustive")]))
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("Visibility", "Internal"),
                ("EnumGeneration", "NonexhaustiveWarn"),
            ])
        )
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("ImplementationOnlyImports", "true"),
                ("EnumGeneration", "NonExhaustive"),
            ])
        )
    }
    #expect(throws: (any Error).self) {
        try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("Visibility", "Public"),
                ("EnumGeneration", "invalid"),
            ])
        )
    }
}

@Test func enumGenerationCodegen() throws {
    func generate(protoTextFormat: String, pairs: [(key: String, value: String)]) throws -> String {
        let fileProto = try Google_Protobuf_FileDescriptorProto(textFormatString: protoTextFormat)
        let descriptorSet = DescriptorSet(protos: [fileProto])
        let fileDescriptor = try #require(descriptorSet.files.first)
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: pairs))
        let generator = FileGenerator(fileDescriptor: fileDescriptor, generatorOptions: options)
        var printer = SourcePrinter()
        var errorString: String?
        generator.generateOutputFile(printer: &printer, errorString: &errorString)
        #expect(errorString == nil)
        return printer.content
    }

    let proto3Fixture = """
        name: "open_and_oneof.proto"
        syntax: "proto3"
        enum_type {
          name: "OpenEnum"
          value { name: "OPEN_ENUM_UNSPECIFIED" number: 0 }
        }
        message_type {
          name: "Holder"
          field {
            name: "text"
            number: 1
            label: LABEL_OPTIONAL
            type: TYPE_STRING
            oneof_index: 0
            json_name: "text"
          }
          oneof_decl { name: "payload" }
        }
        """

    let publicNonexhaustive = try generate(
        protoTextFormat: proto3Fixture,
        pairs: [("Visibility", "Public"), ("EnumGeneration", "NonExhaustive")]
    )
    #expect(publicNonexhaustive.contains("@nonexhaustive public nonisolated enum OpenEnum:"))
    #expect(publicNonexhaustive.contains("@nonexhaustive public nonisolated enum OneOf_Payload:"))

    let packageWarn = try generate(
        protoTextFormat: proto3Fixture,
        pairs: [("Visibility", "Package"), ("EnumGeneration", "NonexhaustiveWarn")]
    )
    #expect(packageWarn.contains("@nonexhaustive(warn) package nonisolated enum OpenEnum:"))
    #expect(packageWarn.contains("@nonexhaustive(warn) package nonisolated enum OneOf_Payload:"))

    let closedFixture = """
        name: "closed.proto"
        syntax: "proto2"
        enum_type {
          name: "ClosedEnum"
          value { name: "CLOSED_ZERO" number: 0 }
        }
        """
    let closedOutput = try generate(
        protoTextFormat: closedFixture,
        pairs: [("Visibility", "Public"), ("EnumGeneration", "NonExhaustive")]
    )
    #expect(closedOutput.contains("\npublic nonisolated enum ClosedEnum:"))
    #expect(!closedOutput.contains("@nonexhaustive"))

    // `swift_protobuf.ImplicitWeakEnum` is forced internal even under `Visibility=Public`,
    // so it must not receive `@nonexhaustive` (which Swift rejects on internal declarations).
    let implicitWeakFixture = """
        name: "implicit_weak_message.proto"
        package: "swift_protobuf"
        syntax: "editions"
        edition: EDITION_2023
        enum_type {
          name: "ImplicitWeakEnum"
          value { name: "ZERO" number: 0 }
        }
        """
    let implicitWeakOutput = try generate(
        protoTextFormat: implicitWeakFixture,
        pairs: [("Visibility", "Public"), ("EnumGeneration", "NonExhaustive")]
    )
    #expect(implicitWeakOutput.contains("\nnonisolated enum SwiftProtobuf_ImplicitWeakEnum:"))
    #expect(!implicitWeakOutput.contains("@nonexhaustive"))
}

@Test func generatedCodeInfoCommentPrefix() throws {
    do {
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: []))
        #expect(options.generatedCodeInfoCommentPrefix == nil)
        #expect(options.normalizedGeneratedCodeInfoCommentPrefix == nil)
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("GeneratedCodeInfoCommentPrefix", "google.protobuf.GeneratedCodeInfo:")
            ])
        )
        #expect(options.generatedCodeInfoCommentPrefix == "google.protobuf.GeneratedCodeInfo:")
        #expect(options.normalizedGeneratedCodeInfoCommentPrefix == "// google.protobuf.GeneratedCodeInfo: ")
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("GeneratedCodeInfoCommentPrefix", "// google.protobuf.GeneratedCodeInfo:")
            ])
        )
        #expect(options.generatedCodeInfoCommentPrefix == "// google.protobuf.GeneratedCodeInfo:")
        #expect(options.normalizedGeneratedCodeInfoCommentPrefix == "// google.protobuf.GeneratedCodeInfo: ")
    }
    do {
        let options = try GeneratorOptions(
            parameter: FakeParameter(pairs: [
                ("GeneratedCodeInfoCommentPrefix", "  // google.protobuf.GeneratedCodeInfo:  ")
            ])
        )
        #expect(options.generatedCodeInfoCommentPrefix == "// google.protobuf.GeneratedCodeInfo:")
        #expect(options.normalizedGeneratedCodeInfoCommentPrefix == "// google.protobuf.GeneratedCodeInfo: ")
    }
    for invalid in ["", "   ", "prefix\nline2", "prefix\rline2", "prefix\r\nline2", "prefix\n"] {
        #expect(throws: (any Error).self) {
            try GeneratorOptions(
                parameter: FakeParameter(pairs: [("GeneratedCodeInfoCommentPrefix", invalid)])
            )
        }
    }
}
