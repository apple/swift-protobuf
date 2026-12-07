// Tests/protoc-gen-swiftTests/Test_FileGenerator.swift - Test FileGenerator
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary
import XCTest
import protoc_gen_swift

final class Test_FileGenerator: XCTestCase {
    private struct FakeParameter: CodeGeneratorParameter {
        let parameter: String = ""
        let parsedPairs: [(key: String, value: String)] = []
    }

    private func generate(fileNamed name: String) throws -> (content: String, errorString: String?) {
        var proto = Google_Protobuf_FileDescriptorProto()
        proto.name = name
        proto.syntax = "proto3"
        let descriptorSet = DescriptorSet(protos: [proto])
        let options = try GeneratorOptions(parameter: FakeParameter())
        let generator = FileGenerator(fileDescriptor: descriptorSet.files[0], generatorOptions: options)
        var printer = CodePrinter(addNewlines: true)
        var errorString: String? = nil
        generator.generateOutputFile(printer: &printer, errorString: &errorString)
        return (printer.content, errorString)
    }

    func test_fileNameWithNewline() throws {
        // The newline ends the "// Source:" comment the name gets written into, so the rest of
        // the name would be generated as top level Swift code.
        let generated = try generate(fileNamed: "test\nimport Foundation\n//.proto")
        XCTAssertNotNil(generated.errorString)
        XCTAssertFalse(generated.content.contains("import Foundation"))
    }

    func test_fileNameWithCarriageReturn() throws {
        let generated = try generate(fileNamed: "test\rimport Foundation\r//.proto")
        XCTAssertNotNil(generated.errorString)
        XCTAssertFalse(generated.content.contains("import Foundation"))
    }

    func test_fileName() throws {
        let generated = try generate(fileNamed: "test.proto")
        XCTAssertNil(generated.errorString)
        XCTAssertTrue(generated.content.contains("// Source: test.proto"))
    }
}
