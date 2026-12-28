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
import SwiftProtobufPluginLibrary
import XCTest
import protoc_gen_swift

final class Test_GeneratorOptions: XCTestCase {
    private struct FakeParameter: CodeGeneratorParameter {
        let parameter: String
        let parsedPairs: [(key: String, value: String)]

        init(pairs: [(key: String, value: String)]) {
            self.parameter = ""
            self.parsedPairs = pairs
        }
    }

    private func mappingFile(_ contents: String) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.path
    }

    private func loadMappings(_ paths: [String], runtime: String? = nil) throws -> ProtoFileToModuleMappings {
        var pairs = paths.map { ("ProtoPathModuleMappings", $0) }
        if let runtime = runtime {
            pairs.append(("SwiftProtobufModuleName", runtime))
        }
        return try GeneratorOptions(parameter: FakeParameter(pairs: pairs)).protoToModuleMappings
    }

    func testRepeatedModuleMappings() throws {
        let first = try mappingFile(#"mapping { module_name: "One" proto_file_path: "a.proto" }"#)
        let second = try mappingFile(#"mapping { module_name: "Two" proto_file_path: "b.proto" }"#)
        let mappings = try loadMappings([first, second])
        XCTAssertEqual(mappings.mappings["a.proto"], "One")
        XCTAssertEqual(mappings.mappings["b.proto"], "Two")
    }

    func testIdenticalModuleMappings() throws {
        let contents = #"mapping { module_name: "One" proto_file_path: "a.proto" }"#
        let mappings = try loadMappings([mappingFile(contents), mappingFile(contents)])
        XCTAssertEqual(mappings.mappings["a.proto"], "One")
    }

    func testConflictingModuleMappings() throws {
        let first = try mappingFile(#"mapping { module_name: "One" proto_file_path: "a.proto" }"#)
        let second = try mappingFile(#"mapping { module_name: "Two" proto_file_path: "a.proto" }"#)
        XCTAssertThrowsError(try loadMappings([first, second])) { error in
            let expected = ProtoFileToModuleMappings.LoadError.conflictingProtoPathMappings(
                path: "a.proto",
                firstModule: "One",
                firstMappingFile: first,
                secondModule: "Two",
                secondMappingFile: second
            )
            let message = String(describing: error)
            XCTAssertTrue(message.contains(first))
            XCTAssertTrue(message.contains(second))
            XCTAssertTrue(message.contains(String(describing: expected)))
        }
    }

    func testSelfConflictingModuleMapping() throws {
        let path = try mappingFile(
            """
            mapping { module_name: "One" proto_file_path: "a.proto" }
            mapping { module_name: "Two" proto_file_path: "a.proto" }
            """
        )
        let valid = try mappingFile(#"mapping { module_name: "Three" proto_file_path: "b.proto" }"#)
        let expected = ProtoFileToModuleMappings.LoadError.duplicateProtoPathMapping(
            path: "a.proto",
            firstModule: "One",
            secondModule: "Two"
        )
        for paths in [[path], [valid, path]] {
            XCTAssertThrowsError(try loadMappings(paths)) { error in
                let message = String(describing: error)
                XCTAssertTrue(message.contains(path))
                XCTAssertFalse(message.contains(valid))
                XCTAssertTrue(message.contains(String(describing: expected)))
            }
        }
    }

    func testMergingRejectsMalformedModuleMappings() throws {
        typealias LoadError = ProtoFileToModuleMappings.LoadError
        let valid = #"mapping { module_name: "One" proto_file_path: "a.proto" }"#
        let cases: [(String, LoadError)] = [
            (#"mapping { proto_file_path: "b.proto" }"#, .entryMissingModuleName(mappingIndex: 1)),
            (#"mapping { module_name: "Two" }"#, .entryHasNoProtoPaths(mappingIndex: 1)),
        ]
        for (malformed, expected) in cases {
            let first = try SwiftProtobuf_GenSwift_ModuleMappings(textFormatString: valid)
            let second = try SwiftProtobuf_GenSwift_ModuleMappings(textFormatString: valid + malformed)
            XCTAssertThrowsError(
                try ProtoFileToModuleMappings(
                    mergingModuleMappings: [(path: "first", mappings: first), (path: "second", mappings: second)],
                    swiftProtobufModuleName: nil
                )
            ) { error in
                XCTAssertEqual(error as? LoadError, expected)
            }
        }
    }

    func testInvalidFirstModuleMapping() throws {
        let first = try mappingFile("mapping {")
        let second = try mappingFile(#"mapping { module_name: "Two" proto_file_path: "b.proto" }"#)
        XCTAssertThrowsError(try loadMappings([first, second])) { error in
            let message = String(describing: error)
            XCTAssertTrue(message.contains(first))
            XCTAssertFalse(message.contains(second))
        }
    }

    func testSingleAndEmptyModuleMappings() throws {
        let path = try mappingFile(#"mapping { module_name: "One" proto_file_path: "a.proto" }"#)
        let mappings = try loadMappings(["", path, ""], runtime: "CustomRuntime")
        XCTAssertEqual(mappings.mappings["a.proto"], "One")
        XCTAssertEqual(mappings.mappings["google/protobuf/timestamp.proto"], "CustomRuntime")

        let empty = try loadMappings([""], runtime: "CustomRuntime")
        XCTAssertFalse(empty.hasMappings)
        XCTAssertEqual(empty.mappings["google/protobuf/timestamp.proto"], "CustomRuntime")
    }

    func testExperimentalHiddenNames() throws {
        do {
            let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Fields")]))
            XCTAssertEqual(options.experimentalHiddenNames, .fields)
        }
        do {
            let options = try GeneratorOptions(
                parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "EnumValues")])
            )
            XCTAssertEqual(options.experimentalHiddenNames, .enumValues)
        }
        do {
            let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Types")]))
            XCTAssertEqual(options.experimentalHiddenNames, .types)
        }
        do {
            let options = try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "All")]))
            XCTAssertEqual(options.experimentalHiddenNames, .all)
        }
        do {
            let options = try GeneratorOptions(
                parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "Fields,Types")])
            )
            XCTAssertEqual(options.experimentalHiddenNames, [.fields, .types])
        }
        XCTAssertThrowsError(
            try GeneratorOptions(parameter: FakeParameter(pairs: [("ExperimentalHiddenNames", "unknownFeature")]))
        )
    }
}
