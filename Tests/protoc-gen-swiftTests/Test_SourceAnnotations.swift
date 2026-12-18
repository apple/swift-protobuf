// Tests/protoc-gen-swiftTests/Test_SourceAnnotations.swift - Test protoc-gen-swift SourceAnnotations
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

        // Nested message [4, 0, 3, 0] and nested field [4, 0, 3, 0, 2, 0]
        expectPresent(text: "Nested", path: [4, 0, 3, 0])
        expectPresent(text: "TestPkg_SampleMessage.Nested", path: [4, 0, 3, 0])
        expectPresent(text: "label", path: [4, 0, 3, 0, 2, 0])
        expectPresent(text: "hasLabel", path: [4, 0, 3, 0, 2, 0])
        expectPresent(text: "clearLabel", path: [4, 0, 3, 0, 2, 0], semantic: .set)

        // Nested enum [4, 0, 4, 0] and nested enum value [4, 0, 4, 0, 2, 0]
        expectPresent(text: "NestedEnum", path: [4, 0, 4, 0])
        expectPresent(text: "TestPkg_SampleMessage.NestedEnum", path: [4, 0, 4, 0])
        expectPresent(text: "nestedZero", path: [4, 0, 4, 0, 2, 0])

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
}
