// Sources/protoc-gen-swift/SwiftGeneratorPlugin.swift
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// A protoc plugin is a code generator that accepts a protobuf-encoded request on stdin and writes the protobuf-encoded
/// response to stdout. When protoc sees a command-line option of the form `--foo_out=<path>`, it will run a program
/// called `protoc-gen-foo` as the corresponding plugin.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import SwiftProtobufPluginLibrary

@main
package struct SwiftGeneratorPlugin: CodeGenerator {
    private static let generatedCodeInfoBase64LineWidth = 76

    package init() {}

    package func generate(
        files: [SwiftProtobufPluginLibrary.FileDescriptor],
        parameter: any CodeGeneratorParameter,
        protoCompilerContext: any SwiftProtobufPluginLibrary.ProtoCompilerContext,
        generatorOutputs: any SwiftProtobufPluginLibrary.GeneratorOutputs
    ) throws {
        let options = try GeneratorOptions(parameter: parameter)

        auditProtoCVersion(context: protoCompilerContext)
        var errorString: String? = nil
        let annotationCommentPrefix = options.normalizedGeneratedCodeInfoCommentPrefix
        for fileDescriptor in files {
            let fileGenerator = FileGenerator(fileDescriptor: fileDescriptor, generatorOptions: options)
            var printer = SourcePrinter(
                annotationCollector: annotationCommentPrefix != nil ? GeneratedCodeInfoAnnotationCollector() : nil
            )
            fileGenerator.generateOutputFile(printer: &printer, errorString: &errorString)
            if let errorString = errorString {
                // If generating multiple files, scope the message with the file that triggered it.
                let fullError = files.count > 1 ? "\(fileDescriptor.name): \(errorString)" : errorString
                throw GenerationError.message(message: fullError)
            }
            var contents = printer.content
            if let annotationCommentPrefix,
                let collector = printer.annotationCollector as? GeneratedCodeInfoAnnotationCollector
            {
                let generatedCodeInfo = collector.generatedCodeInfo
                if !generatedCodeInfo.annotation.isEmpty {
                    let serialized: Data = try generatedCodeInfo.serializedBytes()
                    let base64 = serialized.base64EncodedString()
                    contents += Self.formatGeneratedCodeInfoComment(
                        base64: base64,
                        linePrefix: annotationCommentPrefix
                    )
                }
            }
            try generatorOutputs.add(fileName: fileGenerator.outputFilename, contents: contents)

            // If weak imports are enabled, also generate the `.pbschema.swift` files that allow us
            // to preserve schema information when reflection is used while still stripping the rest
            // of the type definitions.
            if options.experimentalWeakImports {
                var schemaPrinter = SourcePrinter()
                try fileGenerator.generateOutputSchemaFile(printer: &schemaPrinter)
                try generatorOutputs.add(fileName: fileGenerator.outputSchemaFilename, contents: schemaPrinter.content)
            }
        }
    }

    private static func formatGeneratedCodeInfoComment(
        base64: String,
        linePrefix: String
    ) -> String {
        guard !base64.isEmpty else { return "" }
        var lines = [String]()
        var index = base64.startIndex
        while index < base64.endIndex {
            let end =
                base64.index(
                    index,
                    offsetBy: generatedCodeInfoBase64LineWidth,
                    limitedBy: base64.endIndex
                ) ?? base64.endIndex
            lines.append("\(linePrefix)\(base64[index..<end])")
            index = end
        }
        return "\n" + lines.joined(separator: "\n") + "\n"
    }

    package var supportedFeatures: [SwiftProtobufPluginLibrary.Google_Protobuf_Compiler_CodeGeneratorResponse.Feature] =
        [
            .proto3Optional, .supportsEditions,
        ]

    package var supportedEditionRange: ClosedRange<Google_Protobuf_Edition> {
        Google_Protobuf_Edition.proto2...Google_Protobuf_Edition.edition2026
    }

    package var version: String? { "\(SwiftProtobuf.Version.versionString)" }
    package var copyrightLine: String? { "\(Version.copyright)" }
    package var projectURL: String? { "https://github.com/apple/swift-protobuf" }

    package var customOptionExtensions: [ExtensionSchema] {
        [Pb_Enumvalue_Extensions_json]
    }

    private func auditProtoCVersion(context: any SwiftProtobufPluginLibrary.ProtoCompilerContext) {
        guard context.version != nil else {
            Stderr.print("WARNING: unknown version of protoc, use 3.2.x or later to ensure JSON support is correct.")
            return
        }
        // 3.2.x is what added the compiler_version, so there is no need to
        // ensure that the version of protoc being used is newer, if the field
        // is there, the JSON support should be good.
    }

    // Provide an expanded version of help.
    package func printHelp() {
        print(
            """
            \(CommandLine.programName): Convert parsed proto definitions into Swift

            \(Version.copyright)

            Note:  This is a plugin for protoc and should not normally be run
            directly.

            If you invoke a recent version of protoc with the --swift_out=<dir>
            option, then protoc will search the current PATH for protoc-gen-swift
            and use it to generate Swift output.

            In particular, if you have renamed this program, you will need to
            adjust the protoc command-line option accordingly.

            The generated Swift output requires the SwiftProtobuf \(version!)
            library be included in your project.

            If you use `swift build` to compile your project, add this to
            Package.swift:

               dependencies: [
                 .package(name: "SwiftProtobuf", url: "https://github.com/apple/swift-protobuf.git", from: "\(version!)"),
               ]

            Usage: \(CommandLine.programName) [options] [filename...]

              -h|--help:  Print this help message
              --version:  Print the program version

            """
        )
    }

}
