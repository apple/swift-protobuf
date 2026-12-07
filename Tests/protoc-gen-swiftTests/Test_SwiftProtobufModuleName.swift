// Tests/protoc-gen-swiftTests/Test_SwiftProtobufModuleName.swift - Test the SwiftProtobufModuleName option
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

private struct ModuleNameParameter: CodeGeneratorParameter {
    let parameter: String = ""
    let parsedPairs: [(key: String, value: String)]
}

/// A file with a message, a nested message, enums, map fields, a oneof, and an extension.
private let customModuleFileText = """
    name: "custom_module.proto"
    package: "pkg"
    syntax: "proto2"
    message_type {
      name: "Outer"
      field { name: "nested" number: 1 label: LABEL_OPTIONAL type: TYPE_MESSAGE type_name: ".pkg.Outer.Nested" json_name: "nested" }
      field { name: "kind" number: 2 label: LABEL_OPTIONAL type: TYPE_ENUM type_name: ".pkg.Outer.Kind" json_name: "kind" }
      field { name: "by_name" number: 3 label: LABEL_REPEATED type: TYPE_MESSAGE type_name: ".pkg.Outer.ByNameEntry" json_name: "byName" }
      field { name: "by_id" number: 4 label: LABEL_REPEATED type: TYPE_MESSAGE type_name: ".pkg.Outer.ByIdEntry" json_name: "byId" }
      field { name: "text" number: 5 label: LABEL_OPTIONAL type: TYPE_STRING oneof_index: 0 json_name: "text" }
      field { name: "inner" number: 6 label: LABEL_OPTIONAL type: TYPE_MESSAGE type_name: ".pkg.Outer.Nested" oneof_index: 0 json_name: "inner" }
      nested_type {
        name: "Nested"
        field { name: "value" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "value" }
      }
      nested_type {
        name: "ByNameEntry"
        field { name: "key" number: 1 label: LABEL_OPTIONAL type: TYPE_STRING json_name: "key" }
        field { name: "value" number: 2 label: LABEL_OPTIONAL type: TYPE_MESSAGE type_name: ".pkg.Outer.Nested" json_name: "value" }
        options { map_entry: true }
      }
      nested_type {
        name: "ByIdEntry"
        field { name: "key" number: 1 label: LABEL_OPTIONAL type: TYPE_INT32 json_name: "key" }
        field { name: "value" number: 2 label: LABEL_OPTIONAL type: TYPE_ENUM type_name: ".pkg.Outer.Kind" json_name: "value" }
        options { map_entry: true }
      }
      enum_type {
        name: "Kind"
        value { name: "KIND_ZERO" number: 0 }
        value { name: "KIND_ONE" number: 1 }
      }
      oneof_decl { name: "choice" }
      extension_range { start: 100 end: 200 }
    }
    enum_type {
      name: "TopLevel"
      value { name: "TOP_LEVEL_ZERO" number: 0 }
    }
    extension { name: "ext_value" number: 100 label: LABEL_OPTIONAL type: TYPE_INT32 extendee: ".pkg.Outer" json_name: "extValue" }
    """

/// Returns the generated `.pb.swift` source (and the `.pbschema.swift` source when weak imports
/// are enabled) for `customModuleFileText` using `SwiftProtobufModuleName=CustomProtobuf`.
private func generateWithCustomModuleName(weakImports: Bool) throws -> [String] {
    let fileProto = try Google_Protobuf_FileDescriptorProto(textFormatString: customModuleFileText)
    let descriptorSet = DescriptorSet(protos: [fileProto])
    let file = try #require(descriptorSet.fileDescriptor(named: "custom_module.proto"))

    var pairs = [(key: "SwiftProtobufModuleName", value: "CustomProtobuf")]
    if weakImports {
        pairs.append((key: "ExperimentalWeakImports", value: "true"))
    }
    let options = try GeneratorOptions(parameter: ModuleNameParameter(parsedPairs: pairs))
    let generator = FileGenerator(fileDescriptor: file, generatorOptions: options)

    var printer = CodePrinter(addNewlines: true)
    var errorString: String? = nil
    generator.generateOutputFile(printer: &printer, errorString: &errorString)
    #expect(errorString == nil)
    var outputs = [printer.content]

    if weakImports {
        var schemaPrinter = CodePrinter(addNewlines: true)
        try generator.generateOutputSchemaFile(printer: &schemaPrinter)
        outputs.append(schemaPrinter.content)
    }
    return outputs
}

@Test(arguments: [false, true])
func `generated code uses the custom SwiftProtobuf module name`(weakImports: Bool) throws {
    let outputs = try generateWithCustomModuleName(weakImports: weakImports)
    #expect(outputs.count == (weakImports ? 2 : 1))
    for output in outputs {
        #expect(output.contains("import CustomProtobuf"))
        #expect(output.contains("CustomProtobuf.MessageSchema"))
        #expect(!output.contains("SwiftProtobuf."))

        // Comments may mention the library by name, but code must never refer to it directly.
        let codeLinesNamingSwiftProtobuf = output.split(separator: "\n").filter { line in
            !line.drop(while: { $0 == " " }).hasPrefix("//") && line.contains("SwiftProtobuf")
        }
        #expect(codeLinesNamingSwiftProtobuf.isEmpty, "\(codeLinesNamingSwiftProtobuf.joined(separator: "\n"))")
    }

    let pbSwift = outputs[0]
    #expect(pbSwift.contains("CustomProtobuf.MessageStorage"))
    #expect(pbSwift.contains("CustomProtobuf.MessageStorageToken"))
    #expect(pbSwift.contains("CustomProtobuf.SimpleExtensionMap"))
    if !weakImports {
        #expect(pbSwift.contains("CustomProtobuf.MessageWitnesses<Self>.perform"))
        #expect(pbSwift.contains("CustomProtobuf.EnumWitnesses<Self>.perform"))
        #expect(pbSwift.contains("CustomProtobuf.SubmessageOrEnumToken"))
        #expect(pbSwift.contains("forMapEntryWithKeyType: CustomProtobuf.ProtobufMapStringField.self"))
        #expect(pbSwift.contains("forMapEntryWithKeyType: CustomProtobuf.ProtobufMapInt32Field.self"))
    }
}
