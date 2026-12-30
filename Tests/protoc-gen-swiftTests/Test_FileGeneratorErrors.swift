// Tests/protoc-gen-swiftTests/Test_FileGeneratorErrors.swift - Tests for FileGenerator error handling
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

private struct EmptyParameter: CodeGeneratorParameter {
    let parameter: String = ""
    let parsedPairs: [(key: String, value: String)] = []
}

@Suite struct FileGeneratorErrorTests {
    private func generate(
        fileProto: Google_Protobuf_FileDescriptorProto
    ) throws -> (output: String, error: String?) {
        let descriptorSet = DescriptorSet(protos: [fileProto])
        let fileDescriptor = try #require(descriptorSet.fileDescriptor(named: fileProto.name))
        let options = try GeneratorOptions(parameter: EmptyParameter())
        let generator = FileGenerator(fileDescriptor: fileDescriptor, generatorOptions: options)
        var printer = SourcePrinter()
        var errorString: String? = nil
        generator.generateOutputFile(printer: &printer, errorString: &errorString)
        return (printer.content, errorString)
    }

    private func generate(protoTextFormat: String) throws -> (output: String, error: String?) {
        let fileProto = try Google_Protobuf_FileDescriptorProto(textFormatString: protoTextFormat)
        return try generate(fileProto: fileProto)
    }

    @Test func `first sibling message error is preserved and stops generation`() throws {
        let result = try generate(
            protoTextFormat: """
                name: "siblings.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "FirstBad"
                  field { name: "x" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "x" }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "SecondBad"
                  field { name: "y" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "y" }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "ValidAfter"
                  field { name: "z" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "z" }
                }
                """
        )

        #expect(result.error == "pkg.FirstBad has the option message_set_wire_format but it also has fields.")
        #expect(!result.output.contains("SecondBad"))
        #expect(!result.output.contains("ValidAfter"))
    }

    @Test func `first message error is not overwritten by a later extension generation error`() throws {
        var fileProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "msg_and_ext.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "FirstBad"
                  field { name: "x" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "x" }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "Target"
                  extension_range { start: 100 end: 200 }
                }
                """
        )
        var longExt = Google_Protobuf_FieldDescriptorProto()
        longExt.name = String(repeating: "e", count: 0x4000)
        longExt.jsonName = longExt.name
        longExt.number = 100
        longExt.label = .optional
        longExt.type = .int32
        longExt.extendee = ".pkg.Target"
        fileProto.extension = [longExt]

        let result = try generate(fileProto: fileProto)
        #expect(result.error == "pkg.FirstBad has the option message_set_wire_format but it also has fields.")
    }

    @Test func `nested message error is preserved and stops before later nested and sibling messages`() throws {
        let result = try generate(
            protoTextFormat: """
                name: "nested.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "Outer"
                  nested_type {
                    name: "FirstBadNested"
                    field { name: "a" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "a" }
                    options { message_set_wire_format: true }
                  }
                  nested_type {
                    name: "SecondBadNested"
                    field { name: "b" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "b" }
                    options { message_set_wire_format: true }
                  }
                  nested_type {
                    name: "ValidNested"
                    field { name: "c" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "c" }
                  }
                }
                message_type {
                  name: "SecondBadTop"
                  field { name: "d" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "d" }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "ValidTop"
                  field { name: "e" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "e" }
                }
                """
        )

        #expect(
            result.error == "pkg.Outer.FirstBadNested has the option message_set_wire_format but it also has fields."
        )
        #expect(!result.output.contains("Pkg_Outer"))
        #expect(!result.output.contains("SecondBadNested"))
        #expect(!result.output.contains("ValidNested"))
        #expect(!result.output.contains("SecondBadTop"))
        #expect(!result.output.contains("ValidTop"))
    }

    @Test func `message_set_wire_format rejects non-message extension`() throws {
        let result = try generate(
            protoTextFormat: """
                name: "msgset_non_msg_ext.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "MsgSet"
                  extension_range { start: 4 end: 536870912 }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "Holder"
                  extension {
                    name: "bad_ext"
                    number: 100
                    label: LABEL_OPTIONAL
                    type: TYPE_INT32
                    extendee: ".pkg.MsgSet"
                    json_name: "badExt"
                  }
                }
                message_type {
                  name: "LaterBad"
                  field { name: "x" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "x" }
                  options { message_set_wire_format: true }
                }
                """
        )

        #expect(
            result.error
                == "pkg.MsgSet has the option message_set_wire_format but pkg.Holder.bad_ext is a non message extension field."
        )
        #expect(!result.output.contains("LaterBad"))
    }

    @Test(arguments: ["LABEL_REQUIRED", "LABEL_REPEATED"])
    func `message_set_wire_format rejects required and repeated extensions`(label: String) throws {
        let result = try generate(
            protoTextFormat: """
                name: "msgset_bad_label_ext.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "MsgSet"
                  extension_range { start: 4 end: 536870912 }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "Holder"
                  extension {
                    name: "bad_ext"
                    number: 100
                    label: \(label)
                    type: TYPE_MESSAGE
                    type_name: ".pkg.Holder"
                    extendee: ".pkg.MsgSet"
                    json_name: "badExt"
                  }
                }
                message_type {
                  name: "LaterBad"
                  field { name: "x" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "x" }
                  options { message_set_wire_format: true }
                }
                """
        )

        #expect(
            result.error
                == "pkg.MsgSet has the option message_set_wire_format but pkg.Holder.bad_ext cannot be required nor repeated extension field."
        )
        #expect(!result.output.contains("LaterBad"))
    }

    @Test func `message_set_wire_format accepts valid optional message extension`() throws {
        let result = try generate(
            protoTextFormat: """
                name: "msgset_valid_ext.proto"
                package: "pkg"
                syntax: "proto2"
                message_type {
                  name: "MsgSet"
                  extension_range { start: 4 end: 536870912 }
                  options { message_set_wire_format: true }
                }
                message_type {
                  name: "Holder"
                  extension {
                    name: "good_ext"
                    number: 100
                    label: LABEL_OPTIONAL
                    type: TYPE_MESSAGE
                    type_name: ".pkg.Holder"
                    extendee: ".pkg.MsgSet"
                    json_name: "goodExt"
                  }
                }
                """
        )

        #expect(result.error == nil)
        #expect(result.output.contains("Pkg_MsgSet"))
        #expect(result.output.contains("Pkg_Holder"))
    }

    @Test func `invalid swift_prefix is rejected immediately`() throws {
        let result = try generate(
            protoTextFormat: """
                name: "bad_prefix.proto"
                package: "pkg"
                syntax: "proto2"
                options { swift_prefix: "123Invalid" }
                message_type {
                  name: "FirstBad"
                  field { name: "x" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "x" }
                  options { message_set_wire_format: true }
                }
                """
        )

        #expect(
            result.error == "bad_prefix.proto has an 'swift_prefix' that isn't a valid Swift identifier (123Invalid)."
        )
        #expect(result.output.isEmpty)
    }
}
