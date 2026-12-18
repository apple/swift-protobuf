// Tests/protoc-gen-swiftTests/Test_SourceAnnotations.swift - Test protoc-gen-swift SourceAnnotations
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

@Suite struct SourceAnnotationTests {
    private struct FakeParameter: CodeGeneratorParameter {
        let parameter: String = ""
        let parsedPairs: [(key: String, value: String)]

        init(pairs: [(key: String, value: String)] = []) {
            self.parsedPairs = pairs
        }
    }

    private struct ExtractedAnnotation: Equatable {
        let text: String
        let sourceFile: String
        let path: [Int32]
        let semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic?
    }

    private func generate(
        fileProto: Google_Protobuf_FileDescriptorProto,
        pairs: [(key: String, value: String)] = []
    ) throws -> (output: String, annotations: [ExtractedAnnotation]) {
        let descriptorSet = DescriptorSet(protos: [fileProto])
        let fileDescriptor = try #require(descriptorSet.fileDescriptor(named: fileProto.name))
        let options = try GeneratorOptions(parameter: FakeParameter(pairs: pairs))
        let generator = FileGenerator(fileDescriptor: fileDescriptor, generatorOptions: options)

        var annotatedPrinter = SourcePrinter(annotationCollector: GeneratedCodeInfoAnnotationCollector())
        var errorString: String?
        generator.generateOutputFile(printer: &annotatedPrinter, errorString: &errorString)
        #expect(errorString == nil)

        // Enabling annotation collection must never change generated Swift source text.
        var plainPrinter = SourcePrinter()
        var plainError: String?
        generator.generateOutputFile(printer: &plainPrinter, errorString: &plainError)
        #expect(plainError == nil)
        #expect(annotatedPrinter.content == plainPrinter.content)

        let collector = try #require(annotatedPrinter.annotationCollector as? GeneratedCodeInfoAnnotationCollector)
        let utf8Bytes = Array(annotatedPrinter.content.utf8)

        let extracted = try collector.generatedCodeInfo.annotation.map { annotation -> ExtractedAnnotation in
            let begin = Int(annotation.begin)
            let end = Int(annotation.end)
            try #require(begin >= 0 && begin <= end && end <= utf8Bytes.count)
            let sliced = String(decoding: utf8Bytes[begin..<end], as: UTF8.self)
            return ExtractedAnnotation(
                text: sliced,
                sourceFile: annotation.sourceFile,
                path: annotation.path,
                semantic: annotation.hasSemantic ? annotation.semantic : nil
            )
        }

        return (annotatedPrinter.content, extracted)
    }

    private func makeProto2FileDescriptorProto() -> Google_Protobuf_FileDescriptorProto {
        var file = Google_Protobuf_FileDescriptorProto()
        file.name = "test_annotations.proto"
        file.package = "test_pkg"
        file.syntax = "proto2"

        // Top-level closed enum [5, 0] with allow_alias
        var topEnum = Google_Protobuf_EnumDescriptorProto()
        topEnum.name = "TopEnum"
        topEnum.options.allowAlias = true

        var val0 = Google_Protobuf_EnumValueDescriptorProto()
        val0.name = "TOP_ZERO"
        val0.number = 0

        var val1 = Google_Protobuf_EnumValueDescriptorProto()
        val1.name = "TOP_ONE"
        val1.number = 1

        var val2 = Google_Protobuf_EnumValueDescriptorProto()
        val2.name = "TOP_ONE_ALIAS"
        val2.number = 1

        topEnum.value = [val0, val1, val2]
        file.enumType = [topEnum]

        // Nested message [4, 0, 3, 0]
        var nestedMsg = Google_Protobuf_DescriptorProto()
        nestedMsg.name = "Nested"
        var nestedField = Google_Protobuf_FieldDescriptorProto()
        nestedField.name = "label"
        nestedField.number = 1
        nestedField.label = .optional
        nestedField.type = .string
        nestedField.jsonName = "label"
        nestedMsg.field = [nestedField]

        // Nested enum [4, 0, 4, 0]
        var nestedEnum = Google_Protobuf_EnumDescriptorProto()
        nestedEnum.name = "NestedEnum"
        var nestedEnumVal = Google_Protobuf_EnumValueDescriptorProto()
        nestedEnumVal.name = "NESTED_ZERO"
        nestedEnumVal.number = 0
        nestedEnum.value = [nestedEnumVal]

        // Top-level message [4, 0]
        var mainMsg = Google_Protobuf_DescriptorProto()
        mainMsg.name = "SampleMessage"

        var optField = Google_Protobuf_FieldDescriptorProto()
        optField.name = "title"
        optField.number = 1
        optField.label = .optional
        optField.type = .string
        optField.jsonName = "title"

        var repField = Google_Protobuf_FieldDescriptorProto()
        repField.name = "tags"
        repField.number = 2
        repField.label = .repeated
        repField.type = .string
        repField.jsonName = "tags"

        var oneofDecl = Google_Protobuf_OneofDescriptorProto()
        oneofDecl.name = "payload"

        var oneofInt = Google_Protobuf_FieldDescriptorProto()
        oneofInt.name = "code"
        oneofInt.number = 3
        oneofInt.label = .optional
        oneofInt.type = .int32
        oneofInt.oneofIndex = 0
        oneofInt.jsonName = "code"

        var oneofStr = Google_Protobuf_FieldDescriptorProto()
        oneofStr.name = "note"
        oneofStr.number = 4
        oneofStr.label = .optional
        oneofStr.type = .string
        oneofStr.oneofIndex = 0
        oneofStr.jsonName = "note"

        mainMsg.field = [optField, repField, oneofInt, oneofStr]
        mainMsg.oneofDecl = [oneofDecl]
        mainMsg.nestedType = [nestedMsg]
        mainMsg.enumType = [nestedEnum]

        var extRange = Google_Protobuf_DescriptorProto.ExtensionRange()
        extRange.start = 100
        extRange.end = 200
        mainMsg.extensionRange = [extRange]

        // Message-scoped extension [4, 0, 6, 0]
        var scopedExt = Google_Protobuf_FieldDescriptorProto()
        scopedExt.name = "scoped_flag"
        scopedExt.extendee = ".test_pkg.SampleMessage"
        scopedExt.number = 101
        scopedExt.label = .optional
        scopedExt.type = .bool
        scopedExt.jsonName = "scopedFlag"
        mainMsg.extension = [scopedExt]

        file.messageType = [mainMsg]

        // File-level extension [7, 0]
        var fileExt = Google_Protobuf_FieldDescriptorProto()
        fileExt.name = "file_tag"
        fileExt.extendee = ".test_pkg.SampleMessage"
        fileExt.number = 100
        fileExt.label = .optional
        fileExt.type = .string
        fileExt.jsonName = "fileTag"
        file.extension = [fileExt]

        return file
    }

    @Test func proto2DeclarationsAndByteOffsets() throws {
        let file = makeProto2FileDescriptorProto()
        let (_, annotations) = try generate(fileProto: file)

        func expectPresent(
            text: String,
            path: [Int32],
            semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil,
            sourceLocation: SourceLocation = #_sourceLocation
        ) {
            let expected = ExtractedAnnotation(
                text: text,
                sourceFile: "test_annotations.proto",
                path: path,
                semantic: semantic
            )
            #expect(annotations.contains(expected), sourceLocation: sourceLocation)
        }

        // Top-level closed enum [5, 0], cases, alias, and runtime extension
        expectPresent(text: "TestPkg_TopEnum", path: [5, 0])
        expectPresent(text: "topZero", path: [5, 0, 2, 0])
        expectPresent(text: "topOne", path: [5, 0, 2, 1])
        expectPresent(text: "topOneAlias", path: [5, 0, 2, 2])

        // Top-level message [4, 0] (struct declaration + runtime extension)
        let msgAnnotations = annotations.filter { $0.text == "TestPkg_SampleMessage" && $0.path == [4, 0] }
        #expect(msgAnnotations.count >= 2)

        // Optional field [4, 0, 2, 0]: getter/setter, has*, clear* (.set)
        expectPresent(text: "title", path: [4, 0, 2, 0])
        expectPresent(text: "hasTitle", path: [4, 0, 2, 0])
        expectPresent(text: "clearTitle", path: [4, 0, 2, 0], semantic: .set)

        // Repeated field [4, 0, 2, 1]
        expectPresent(text: "tags", path: [4, 0, 2, 1])

        // Oneof [4, 0, 8, 0] and its member fields [4, 0, 2, 2], [4, 0, 2, 3]
        expectPresent(text: "OneOf_Payload", path: [4, 0, 8, 0])
        expectPresent(text: "payload", path: [4, 0, 8, 0])
        let codeAnnotations = annotations.filter { $0.text == "code" && $0.path == [4, 0, 2, 2] }
        #expect(codeAnnotations.count == 2)  // property accessor + oneof enum case
        let noteAnnotations = annotations.filter { $0.text == "note" && $0.path == [4, 0, 2, 3] }
        #expect(noteAnnotations.count == 2)

        // Nested message [4, 0, 3, 0] (struct declaration + runtime extension, both slicing to "Nested")
        // and nested field [4, 0, 3, 0, 2, 0]
        #expect(annotations.filter { $0.text == "Nested" && $0.path == [4, 0, 3, 0] }.count == 2)
        expectPresent(text: "label", path: [4, 0, 3, 0, 2, 0])
        expectPresent(text: "hasLabel", path: [4, 0, 3, 0, 2, 0])
        expectPresent(text: "clearLabel", path: [4, 0, 3, 0, 2, 0], semantic: .set)

        // Nested enum [4, 0, 4, 0] (enum declaration + runtime extension, both slicing to "NestedEnum")
        // and nested enum value [4, 0, 4, 0, 2, 0]
        #expect(annotations.filter { $0.text == "NestedEnum" && $0.path == [4, 0, 4, 0] }.count == 2)
        expectPresent(text: "nestedZero", path: [4, 0, 4, 0, 2, 0])

        // No annotation should span a qualified dotted type name (e.g., "Outer.Inner").
        #expect(!annotations.contains(where: { $0.text.contains(".") }))

        // File-level extension [7, 0]: property, has*, clear* (.set), extension object
        expectPresent(text: "TestPkg_fileTag", path: [7, 0])
        expectPresent(text: "hasTestPkg_fileTag", path: [7, 0])
        expectPresent(text: "clearTestPkg_fileTag", path: [7, 0], semantic: .set)
        expectPresent(text: "TestPkg_Extensions_file_tag", path: [7, 0])

        // Message-scoped extension [4, 0, 6, 0]: property, has*, clear* (.set), extension object
        expectPresent(text: "TestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0])
        expectPresent(text: "hasTestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0])
        expectPresent(text: "clearTestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0], semantic: .set)
        expectPresent(text: "scoped_flag", path: [4, 0, 6, 0])
    }

    @Test func proto3OpenEnumAndOptionalField() throws {
        var file = Google_Protobuf_FileDescriptorProto()
        file.name = "proto3_annotations.proto"
        file.syntax = "proto3"

        var openEnum = Google_Protobuf_EnumDescriptorProto()
        openEnum.name = "Status"
        openEnum.options.allowAlias = true

        var v0 = Google_Protobuf_EnumValueDescriptorProto()
        v0.name = "STATUS_UNSPECIFIED"
        v0.number = 0
        var v1 = Google_Protobuf_EnumValueDescriptorProto()
        v1.name = "STATUS_OK"
        v1.number = 1
        var v2 = Google_Protobuf_EnumValueDescriptorProto()
        v2.name = "STATUS_SUCCESS"
        v2.number = 1
        openEnum.value = [v0, v1, v2]
        file.enumType = [openEnum]

        var msg = Google_Protobuf_DescriptorProto()
        msg.name = "Response"

        var implicitField = Google_Protobuf_FieldDescriptorProto()
        implicitField.name = "count"
        implicitField.number = 1
        implicitField.label = .optional
        implicitField.type = .int32
        implicitField.jsonName = "count"

        var syntheticOneof = Google_Protobuf_OneofDescriptorProto()
        syntheticOneof.name = "_detail"

        var explicitOptField = Google_Protobuf_FieldDescriptorProto()
        explicitOptField.name = "detail"
        explicitOptField.number = 2
        explicitOptField.label = .optional
        explicitOptField.type = .string
        explicitOptField.oneofIndex = 0
        explicitOptField.proto3Optional = true
        explicitOptField.jsonName = "detail"

        msg.field = [implicitField, explicitOptField]
        msg.oneofDecl = [syntheticOneof]
        file.messageType = [msg]

        let (_, annotations) = try generate(fileProto: file)

        // Open enum [5, 0] + cases + alias + runtime support
        #expect(annotations.filter { $0.text == "Status" && $0.path == [5, 0] }.count == 2)
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "unspecified",
                    sourceFile: "proto3_annotations.proto",
                    path: [5, 0, 2, 0],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "ok",
                    sourceFile: "proto3_annotations.proto",
                    path: [5, 0, 2, 1],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "success",
                    sourceFile: "proto3_annotations.proto",
                    path: [5, 0, 2, 2],
                    semantic: nil
                )
            )
        )

        // Implicit-presence scalar field has no has*/clear*
        #expect(annotations.filter { $0.path == [4, 0, 2, 0] }.map(\.text) == ["count"])

        // Proto3 optional field has getter/setter, has*, and clear* (.set)
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "detail",
                    sourceFile: "proto3_annotations.proto",
                    path: [4, 0, 2, 1],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "hasDetail",
                    sourceFile: "proto3_annotations.proto",
                    path: [4, 0, 2, 1],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "clearDetail",
                    sourceFile: "proto3_annotations.proto",
                    path: [4, 0, 2, 1],
                    semantic: .set
                )
            )
        )
    }

    @Test func weakImportsRuntimeSupportAnnotations() throws {
        let file = makeProto2FileDescriptorProto()
        let (_, annotations) = try generate(
            fileProto: file,
            pairs: [("Visibility", "Public"), ("ExperimentalWeakImports", "true")]
        )

        // Struct declaration + weak runtime extension + extension properties block + Extensions enum block
        let msgAnnotations = annotations.filter { $0.text == "TestPkg_SampleMessage" && $0.path == [4, 0] }
        #expect(msgAnnotations.count >= 2)

        // Enum declaration + weak runtime extension
        let enumAnnotations = annotations.filter { $0.text == "TestPkg_TopEnum" && $0.path == [5, 0] }
        #expect(enumAnnotations.count == 2)

        // Nested message & enum weak runtime extensions annotate only the trailing identifier.
        #expect(annotations.filter { $0.text == "Nested" && $0.path == [4, 0, 3, 0] }.count == 2)
        #expect(annotations.filter { $0.text == "NestedEnum" && $0.path == [4, 0, 4, 0] }.count == 2)
        #expect(!annotations.contains(where: { $0.text.contains(".") }))
    }

    @Test func multibyteUTF8CommentsPreserveByteOffsets() throws {
        var file = makeProto2FileDescriptorProto()

        var loc1 = Google_Protobuf_SourceCodeInfo.Location()
        loc1.path = [4, 0]
        loc1.leadingComments = " 🚀 café 日本語 message comment\n"

        var loc2 = Google_Protobuf_SourceCodeInfo.Location()
        loc2.path = [4, 0, 2, 0]
        loc2.leadingComments = " ✨ naïve field comment — résumé\n"

        var loc3 = Google_Protobuf_SourceCodeInfo.Location()
        loc3.path = [5, 0]
        loc3.leadingComments = " 🌐 enum comment αβγ\n"

        file.sourceCodeInfo.location = [loc1, loc2, loc3]

        let (output, annotations) = try generate(fileProto: file)
        #expect(output.contains("🚀 café 日本語"))
        #expect(output.contains("✨ naïve field comment"))

        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "TestPkg_SampleMessage",
                    sourceFile: "test_annotations.proto",
                    path: [4, 0],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "title",
                    sourceFile: "test_annotations.proto",
                    path: [4, 0, 2, 0],
                    semantic: nil
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "clearTitle",
                    sourceFile: "test_annotations.proto",
                    path: [4, 0, 2, 0],
                    semantic: .set
                )
            )
        )
        #expect(
            annotations.contains(
                ExtractedAnnotation(
                    text: "TestPkg_TopEnum",
                    sourceFile: "test_annotations.proto",
                    path: [5, 0],
                    semantic: nil
                )
            )
        )
    }

    private func makeComprehensiveProto2FileDescriptorProto() throws -> Google_Protobuf_FileDescriptorProto {
        try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "comprehensive_annotations.proto"
                package: "test_pkg"
                syntax: "proto2"
                enum_type {
                  name: "TopEnum"
                  options { allow_alias: true }
                  value { name: "TOP_ENUM_ZERO" number: 0 }
                  value { name: "TOP_ENUM_CLASS" number: 1 }
                  value { name: "TOP_ENUM_CLASS_ALIAS" number: 1 }
                }
                message_type {
                  name: "SampleMessage"
                  field { name: "title" number: 1 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "title" }
                  field { name: "default" number: 2 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "default" }
                  field { name: "tags" number: 3 label: LABEL_REPEATED type: TYPE_STRING json_name: "tags" }
                  field { name: "attributes" number: 4 label: LABEL_REPEATED type: TYPE_MESSAGE type_name: ".test_pkg.SampleMessage.AttributesEntry" json_name: "attributes" }
                  field { name: "mygroup" number: 5 label: LABEL_OPTIONAL type: TYPE_GROUP type_name: ".test_pkg.SampleMessage.MyGroup" json_name: "mygroup" }
                  field { name: "code" number: 6 label: LABEL_OPTIONAL type: TYPE_INT32 oneof_index: 0 json_name: "code" }
                  field { name: "class" number: 7 label: LABEL_OPTIONAL type: TYPE_STRING oneof_index: 0 json_name: "class" }
                  oneof_decl { name: "payload" }
                  nested_type {
                    name: "Nested"
                    field { name: "label" number: 1 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "label" }
                    extension_range { start: 100 end: 200 }
                    extension { name: "nested_ext" extendee: ".test_pkg.SampleMessage.Nested" number: 100 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "nestedExt" }
                    extension { name: "class" extendee: ".test_pkg.SampleMessage" number: 102 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "class" }
                  }
                  nested_type {
                    name: "AttributesEntry"
                    options { map_entry: true }
                    field { name: "key" number: 1 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "key" }
                    field { name: "value" number: 2 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "value" }
                  }
                  nested_type {
                    name: "MyGroup"
                    field { name: "flag" number: 1 label: LABEL_OPTIONAL type: TYPE_BOOL json_name: "flag" }
                  }
                  enum_type {
                    name: "NestedEnum"
                    value { name: "NESTED_ENUM_ZERO" number: 0 }
                  }
                  extension_range { start: 100 end: 200 }
                  extension { name: "scoped_flag" extendee: ".test_pkg.SampleMessage" number: 101 label: LABEL_OPTIONAL type: TYPE_BOOL json_name: "scopedFlag" }
                  extension { name: "scoped_items" extendee: ".test_pkg.SampleMessage" number: 103 label: LABEL_REPEATED type: TYPE_STRING json_name: "scopedItems" }
                }
                extension { name: "file_tag" extendee: ".test_pkg.SampleMessage" number: 100 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "fileTag" }
                """
        )
    }

    private func decodeGeneratedCodeInfoTrailer(
        from content: String,
        linePrefix: String
    ) throws -> (sourceBody: String, info: Google_Protobuf_GeneratedCodeInfo, chunks: [String]) {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        try #require(lines.last == "")
        let nonFinalLines = Array(lines.dropLast())

        var trailerStart = nonFinalLines.count
        while trailerStart > 0 && nonFinalLines[trailerStart - 1].hasPrefix(linePrefix) {
            trailerStart -= 1
        }
        try #require(trailerStart < nonFinalLines.count, "Expected trailing GeneratedCodeInfo comment block")
        try #require(trailerStart > 0 && nonFinalLines[trailerStart - 1].isEmpty, "Expected blank line before trailer")

        let sourceBody = nonFinalLines[..<(trailerStart - 1)].joined(separator: "\n") + "\n"
        let chunks = nonFinalLines[trailerStart...].map { String($0.dropFirst(linePrefix.count)) }
        let base64 = chunks.joined()
        let data = try #require(Data(base64Encoded: base64))
        let info = try Google_Protobuf_GeneratedCodeInfo(serializedBytes: data)
        return (sourceBody, info, chunks)
    }

    @Test func pluginInlineGeneratedCodeInfoOffByDefault() throws {
        let file = try makeComprehensiveProto2FileDescriptorProto()
        var request = Google_Protobuf_Compiler_CodeGeneratorRequest()
        request.fileToGenerate = [file.name]
        request.protoFile = [file]

        let response = generateCode(request: request, generator: SwiftGeneratorPlugin())
        #expect(!response.hasError)
        #expect(response.file.count == 1)
        let generated = try #require(response.file.first?.content)
        #expect(!generated.contains("GeneratedCodeInfo"))
    }

    @Test(arguments: [
        "GeneratedCodeInfoCommentPrefix=google.protobuf.GeneratedCodeInfo:",
        "GeneratedCodeInfoCommentPrefix=// google.protobuf.GeneratedCodeInfo:",
    ])
    func pluginInlineGeneratedCodeInfoEndToEnd(parameter: String) throws {
        let file = try makeComprehensiveProto2FileDescriptorProto()

        var baselineRequest = Google_Protobuf_Compiler_CodeGeneratorRequest()
        baselineRequest.fileToGenerate = [file.name]
        baselineRequest.protoFile = [file]
        let baselineResponse = generateCode(request: baselineRequest, generator: SwiftGeneratorPlugin())
        #expect(!baselineResponse.hasError)
        let baselineContent = try #require(baselineResponse.file.first?.content)

        var annotatedRequest = Google_Protobuf_Compiler_CodeGeneratorRequest()
        annotatedRequest.fileToGenerate = [file.name]
        annotatedRequest.protoFile = [file]
        annotatedRequest.parameter = parameter
        let response = generateCode(request: annotatedRequest, generator: SwiftGeneratorPlugin())
        #expect(!response.hasError)
        #expect(response.file.count == 1)

        let content = try #require(response.file.first?.content)
        let expectedLinePrefix = "// google.protobuf.GeneratedCodeInfo: "
        let (sourceBody, info, chunks) = try decodeGeneratedCodeInfoTrailer(
            from: content,
            linePrefix: expectedLinePrefix
        )

        // Enabling inline metadata must not alter the generated Swift code body.
        #expect(sourceBody == baselineContent)

        // Base64 payload is wrapped at 76 characters per line.
        #expect(!chunks.isEmpty)
        for chunk in chunks.dropLast() {
            #expect(chunk.count == 76)
        }
        if let lastChunk = chunks.last {
            #expect((1...76).contains(lastChunk.count))
        }

        let bodyUTF8 = Array(sourceBody.utf8)
        let annotations = try info.annotation.map { annotation -> ExtractedAnnotation in
            let begin = Int(annotation.begin)
            let end = Int(annotation.end)
            try #require(begin >= 0 && begin < end && end <= bodyUTF8.count)
            let text = String(decoding: bodyUTF8[begin..<end], as: UTF8.self)
            return ExtractedAnnotation(
                text: text,
                sourceFile: annotation.sourceFile,
                path: annotation.path,
                semantic: annotation.hasSemantic ? annotation.semantic : nil
            )
        }

        // Every annotation must point to a single simple identifier token (never "Outer.Inner").
        #expect(!annotations.isEmpty)
        #expect(!annotations.contains(where: { $0.text.contains(".") }))

        func expectPresent(
            text: String,
            path: [Int32],
            semantic: Google_Protobuf_GeneratedCodeInfo.Annotation.Semantic? = nil,
            count: Int? = nil,
            sourceLocation: SourceLocation = #_sourceLocation
        ) {
            let expected = ExtractedAnnotation(
                text: text,
                sourceFile: "comprehensive_annotations.proto",
                path: path,
                semantic: semantic
            )
            let matching = annotations.filter { $0 == expected }
            if let count {
                #expect(matching.count == count, sourceLocation: sourceLocation)
            } else {
                #expect(!matching.isEmpty, sourceLocation: sourceLocation)
            }
        }

        // Enum [5, 0]: decl + runtime extension, normal case, backticked case, alias (semantic: nil)
        expectPresent(text: "TestPkg_TopEnum", path: [5, 0], count: 2)
        expectPresent(text: "zero", path: [5, 0, 2, 0], count: 1)
        expectPresent(text: "`class`", path: [5, 0, 2, 1], count: 1)
        expectPresent(text: "classAlias", path: [5, 0, 2, 2], semantic: nil, count: 1)

        // Top-level message [4, 0]: struct + extension properties + scoped Extensions + runtime extension
        expectPresent(text: "TestPkg_SampleMessage", path: [4, 0], count: 4)

        // Optional field [4, 0, 2, 0]
        expectPresent(text: "title", path: [4, 0, 2, 0], count: 1)
        expectPresent(text: "hasTitle", path: [4, 0, 2, 0], count: 1)
        expectPresent(text: "clearTitle", path: [4, 0, 2, 0], semantic: .set, count: 1)

        // Backticked optional field [4, 0, 2, 1]
        expectPresent(text: "`default`", path: [4, 0, 2, 1], count: 1)
        expectPresent(text: "hasDefault", path: [4, 0, 2, 1], count: 1)
        expectPresent(text: "clearDefault", path: [4, 0, 2, 1], semantic: .set, count: 1)

        // Repeated field [4, 0, 2, 2] & Map field [4, 0, 2, 3]
        expectPresent(text: "tags", path: [4, 0, 2, 2], count: 1)
        expectPresent(text: "attributes", path: [4, 0, 2, 3], count: 1)
        #expect(annotations.filter { $0.path == [4, 0, 3, 1] }.isEmpty)  // synthetic map entry omitted

        // Group field [4, 0, 2, 4] and group message [4, 0, 3, 2] (struct + runtime extension -> "MyGroup")
        expectPresent(text: "myGroup", path: [4, 0, 2, 4], count: 1)
        expectPresent(text: "hasMyGroup", path: [4, 0, 2, 4], count: 1)
        expectPresent(text: "clearMyGroup", path: [4, 0, 2, 4], semantic: .set, count: 1)
        expectPresent(text: "MyGroup", path: [4, 0, 3, 2], count: 2)
        expectPresent(text: "flag", path: [4, 0, 3, 2, 2, 0], count: 1)
        expectPresent(text: "hasFlag", path: [4, 0, 3, 2, 2, 0], count: 1)
        expectPresent(text: "clearFlag", path: [4, 0, 3, 2, 2, 0], semantic: .set, count: 1)

        // Oneof [4, 0, 8, 0] and members [4, 0, 2, 5], [4, 0, 2, 6] (including backticked `class`)
        expectPresent(text: "OneOf_Payload", path: [4, 0, 8, 0], count: 1)
        expectPresent(text: "payload", path: [4, 0, 8, 0], count: 1)
        expectPresent(text: "code", path: [4, 0, 2, 5], count: 2)
        expectPresent(text: "`class`", path: [4, 0, 2, 6], count: 2)

        // Nested message [4, 0, 3, 0]: struct + extension properties + scoped Extensions + runtime extension -> all
        // "Nested"
        expectPresent(text: "Nested", path: [4, 0, 3, 0], count: 4)
        expectPresent(text: "label", path: [4, 0, 3, 0, 2, 0], count: 1)
        expectPresent(text: "hasLabel", path: [4, 0, 3, 0, 2, 0], count: 1)
        expectPresent(text: "clearLabel", path: [4, 0, 3, 0, 2, 0], semantic: .set, count: 1)

        // Nested enum [4, 0, 4, 0]: enum + runtime extension -> both "NestedEnum"
        expectPresent(text: "NestedEnum", path: [4, 0, 4, 0], count: 2)
        expectPresent(text: "zero", path: [4, 0, 4, 0, 2, 0], count: 1)

        // Nested-scoped extension extending Nested [4, 0, 3, 0, 6, 0]
        expectPresent(text: "TestPkg_SampleMessage_Nested_nestedExt", path: [4, 0, 3, 0, 6, 0], count: 1)
        expectPresent(text: "hasTestPkg_SampleMessage_Nested_nestedExt", path: [4, 0, 3, 0, 6, 0], count: 1)
        expectPresent(
            text: "clearTestPkg_SampleMessage_Nested_nestedExt",
            path: [4, 0, 3, 0, 6, 0],
            semantic: .set,
            count: 1
        )
        expectPresent(text: "nested_ext", path: [4, 0, 3, 0, 6, 0], count: 1)

        // Backticked nested-scoped extension extending SampleMessage [4, 0, 3, 0, 6, 1]
        expectPresent(text: "TestPkg_SampleMessage_Nested_class", path: [4, 0, 3, 0, 6, 1], count: 1)
        expectPresent(text: "hasTestPkg_SampleMessage_Nested_class", path: [4, 0, 3, 0, 6, 1], count: 1)
        expectPresent(
            text: "clearTestPkg_SampleMessage_Nested_class",
            path: [4, 0, 3, 0, 6, 1],
            semantic: .set,
            count: 1
        )
        expectPresent(text: "`class`", path: [4, 0, 3, 0, 6, 1], count: 1)

        // Message-scoped singular extension [4, 0, 6, 0] and repeated extension [4, 0, 6, 1]
        expectPresent(text: "TestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0], count: 1)
        expectPresent(text: "hasTestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0], count: 1)
        expectPresent(text: "clearTestPkg_SampleMessage_scopedFlag", path: [4, 0, 6, 0], semantic: .set, count: 1)
        expectPresent(text: "scoped_flag", path: [4, 0, 6, 0], count: 1)
        expectPresent(text: "TestPkg_SampleMessage_scopedItems", path: [4, 0, 6, 1], count: 1)
        expectPresent(text: "scoped_items", path: [4, 0, 6, 1], count: 1)
        #expect(annotations.filter { $0.path == [4, 0, 6, 1] }.count == 2)  // no has*/clear* for repeated extension

        // Top-level file extension [7, 0]
        expectPresent(text: "TestPkg_fileTag", path: [7, 0], count: 1)
        expectPresent(text: "hasTestPkg_fileTag", path: [7, 0], count: 1)
        expectPresent(text: "clearTestPkg_fileTag", path: [7, 0], semantic: .set, count: 1)
        expectPresent(text: "TestPkg_Extensions_file_tag", path: [7, 0], count: 1)
    }

    @Test func pluginInlineGeneratedCodeInfoPrefixNormalizationMatches() throws {
        let file = try makeComprehensiveProto2FileDescriptorProto()

        var withoutSlashes = Google_Protobuf_Compiler_CodeGeneratorRequest()
        withoutSlashes.fileToGenerate = [file.name]
        withoutSlashes.protoFile = [file]
        withoutSlashes.parameter = "GeneratedCodeInfoCommentPrefix=google.protobuf.GeneratedCodeInfo:"

        var withSlashes = Google_Protobuf_Compiler_CodeGeneratorRequest()
        withSlashes.fileToGenerate = [file.name]
        withSlashes.protoFile = [file]
        withSlashes.parameter = "GeneratedCodeInfoCommentPrefix=// google.protobuf.GeneratedCodeInfo:"

        let r1 = generateCode(request: withoutSlashes, generator: SwiftGeneratorPlugin())
        let r2 = generateCode(request: withSlashes, generator: SwiftGeneratorPlugin())
        #expect(!r1.hasError)
        #expect(!r2.hasError)
        #expect(r1.file.first?.content == r2.file.first?.content)
    }

    @Test func pluginInlineGeneratedCodeInfoEmptyProtoEmitsNoTrailer() throws {
        var emptyFile = Google_Protobuf_FileDescriptorProto()
        emptyFile.name = "empty.proto"
        emptyFile.syntax = "proto3"

        var request = Google_Protobuf_Compiler_CodeGeneratorRequest()
        request.fileToGenerate = [emptyFile.name]
        request.protoFile = [emptyFile]
        request.parameter = "GeneratedCodeInfoCommentPrefix=google.protobuf.GeneratedCodeInfo:"

        let response = generateCode(request: request, generator: SwiftGeneratorPlugin())
        #expect(!response.hasError)
        #expect(response.file.count == 1)
        let content = try #require(response.file.first?.content)
        #expect(content.contains("// This file contained no messages, enums, or extensions."))
        #expect(!content.contains("google.protobuf.GeneratedCodeInfo:"))
    }

    @Test func pluginInlineGeneratedCodeInfoSkipsSchemaFile() throws {
        let file = makeProto2FileDescriptorProto()

        var request = Google_Protobuf_Compiler_CodeGeneratorRequest()
        request.fileToGenerate = [file.name]
        request.protoFile = [file]
        request.parameter =
            "Visibility=Public,ExperimentalWeakImports=true,GeneratedCodeInfoCommentPrefix=google.protobuf.GeneratedCodeInfo:"

        let response = generateCode(request: request, generator: SwiftGeneratorPlugin())
        #expect(!response.hasError)
        #expect(response.file.count == 2)

        let pbFile = try #require(response.file.first(where: { $0.name.hasSuffix(".pb.swift") }))
        let schemaFile = try #require(response.file.first(where: { $0.name.hasSuffix(".pbschema.swift") }))

        let (pbSourceBody, info, _) = try decodeGeneratedCodeInfoTrailer(
            from: pbFile.content,
            linePrefix: "// google.protobuf.GeneratedCodeInfo: "
        )
        #expect(!info.annotation.isEmpty)
        let pbBodyUTF8 = Array(pbSourceBody.utf8)
        for annotation in info.annotation {
            let begin = Int(annotation.begin)
            let end = Int(annotation.end)
            try #require(begin >= 0 && begin < end && end <= pbBodyUTF8.count)
            let text = String(decoding: pbBodyUTF8[begin..<end], as: UTF8.self)
            #expect(!text.contains("."))
        }
        #expect(!schemaFile.content.contains("google.protobuf.GeneratedCodeInfo:"))
    }

    @Test func pluginInlineGeneratedCodeInfoCrossModuleExtension() throws {
        let otherFile = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "other.proto"
                package: "other_pkg"
                syntax: "proto2"
                message_type {
                  name: "OtherOuter"
                  nested_type {
                    name: "OtherInner"
                    extension_range { start: 100 end: 200 }
                  }
                }
                """
        )
        let extFile = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "ext.proto"
                package: "ext_pkg"
                syntax: "proto2"
                dependency: "other.proto"
                extension {
                  name: "cross_ext"
                  extendee: ".other_pkg.OtherOuter.OtherInner"
                  number: 100
                  label: LABEL_OPTIONAL
                  type: TYPE_STRING
                  json_name: "crossExt"
                }
                """
        )

        let mappingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-protobuf-annotations-test-\(UUID().uuidString).asciipb")
        try """
        mapping {
          module_name: "OtherModule"
          proto_file_path: "other.proto"
        }
        """.write(to: mappingURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: mappingURL) }

        var request = Google_Protobuf_Compiler_CodeGeneratorRequest()
        request.fileToGenerate = [extFile.name]
        request.protoFile = [otherFile, extFile]
        request.parameter =
            "ProtoPathModuleMappings=\(mappingURL.path),GeneratedCodeInfoCommentPrefix=google.protobuf.GeneratedCodeInfo:"

        let response = generateCode(request: request, generator: SwiftGeneratorPlugin())
        #expect(!response.hasError)
        let content = try #require(response.file.first?.content)
        #expect(content.contains("nonisolated extension OtherModule.OtherPkg_OtherOuter.OtherInner {"))

        let (sourceBody, info, _) = try decodeGeneratedCodeInfoTrailer(
            from: content,
            linePrefix: "// google.protobuf.GeneratedCodeInfo: "
        )
        let bodyUTF8 = Array(sourceBody.utf8)
        let extracted = try info.annotation.map { annotation -> ExtractedAnnotation in
            let begin = Int(annotation.begin)
            let end = Int(annotation.end)
            try #require(begin >= 0 && begin < end && end <= bodyUTF8.count)
            return ExtractedAnnotation(
                text: String(decoding: bodyUTF8[begin..<end], as: UTF8.self),
                sourceFile: annotation.sourceFile,
                path: annotation.path,
                semantic: annotation.hasSemantic ? annotation.semantic : nil
            )
        }

        #expect(!extracted.contains(where: { $0.text.contains(".") }))
        #expect(
            extracted.contains(
                ExtractedAnnotation(
                    text: "OtherInner",
                    sourceFile: "other.proto",
                    path: [4, 0, 3, 0],
                    semantic: nil
                )
            )
        )
        #expect(
            extracted.contains(
                ExtractedAnnotation(
                    text: "ExtPkg_crossExt",
                    sourceFile: "ext.proto",
                    path: [7, 0],
                    semantic: nil
                )
            )
        )
        #expect(
            extracted.contains(
                ExtractedAnnotation(
                    text: "clearExtPkg_crossExt",
                    sourceFile: "ext.proto",
                    path: [7, 0],
                    semantic: .set
                )
            )
        )
    }

    @Test func pluginInlineGeneratedCodeInfoInvalidParameterReturnsError() throws {
        let file = makeProto2FileDescriptorProto()
        for parameter in [
            "GeneratedCodeInfoCommentPrefix=",
            "GeneratedCodeInfoCommentPrefix=bad\nprefix",
            "GeneratedCodeInfoCommentPrefix=bad\rprefix",
        ] {
            var request = Google_Protobuf_Compiler_CodeGeneratorRequest()
            request.fileToGenerate = [file.name]
            request.protoFile = [file]
            request.parameter = parameter

            let response = generateCode(request: request, generator: SwiftGeneratorPlugin())
            #expect(response.hasError)
            #expect(response.file.isEmpty)
        }
    }
}
