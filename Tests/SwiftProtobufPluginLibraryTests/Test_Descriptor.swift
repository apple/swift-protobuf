// Tests/SwiftProtobufPluginLibraryTests/Test_Descriptor.swift - Test Descriptor.swift
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary
import XCTest

final class Test_Descriptor: XCTestCase {

    func testParsing() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)

        let descriptorSet = DescriptorSet(proto: fileSet)
        XCTAssertEqual(descriptorSet.files.count, 7)
        // descriptor.proto documents the protoc will order the files based on the import
        // from plugin on descriptor.
        XCTAssertEqual(descriptorSet.files[0].name, "pluginlib_descriptor_test_import.proto")
        XCTAssertEqual(descriptorSet.files[1].name, "pluginlib_descriptor_test.proto")
        XCTAssertEqual(descriptorSet.files[2].name, "pluginlib_descriptor_test2.proto")
        XCTAssertEqual(descriptorSet.files[3].name, "pluginlib_descriptor_delimited.proto")
        XCTAssertEqual(descriptorSet.files[4].name, "unittest_delimited_import.proto")
        XCTAssertEqual(descriptorSet.files[5].name, "unittest_delimited.proto")
        XCTAssertEqual(descriptorSet.files[6].name, "swift_protobuf_module_mappings.proto")

        let importFileDescriptor = descriptorSet.files[0]

        XCTAssertEqual(importFileDescriptor.messages.count, 2)
        XCTAssertEqual(importFileDescriptor.messages[0].fullName, "swift_descriptor_test.import.Version")
        XCTAssertNil(importFileDescriptor.messages[0].containingType)
        XCTAssertEqual(importFileDescriptor.messages[0].messages.count, 0)
        XCTAssertEqual(importFileDescriptor.enums.count, 0)
        XCTAssertEqual(importFileDescriptor.extensions.count, 0)

        XCTAssertEqual(importFileDescriptor.messages[1].fullName, "swift_descriptor_test.import.ExtendableOne")
        XCTAssertNil(importFileDescriptor.messages[1].containingType)
        XCTAssertEqual(importFileDescriptor.messages[1].messages.count, 1)

        XCTAssertEqual(
            importFileDescriptor.messages[1].messages[0].fullName,
            "swift_descriptor_test.import.ExtendableOne.ExtendableTwo"
        )
        XCTAssertEqual(importFileDescriptor.messages[1].messages[0].messages.count, 0)

        let testFileDesciptor = descriptorSet.files[1]

        XCTAssertEqual(testFileDesciptor.enums.count, 1)
        XCTAssertEqual(testFileDesciptor.enums[0].fullName, "swift_descriptor_test.TopLevelEnum")
        XCTAssertNil(testFileDesciptor.enums[0].containingType)

        XCTAssertEqual(testFileDesciptor.messages[0].enums.count, 1)
        XCTAssertEqual(testFileDesciptor.messages[0].enums[0].fullName, "swift_descriptor_test.TopLevelMessage.SubEnum")
        XCTAssertTrue(testFileDesciptor.messages[0].enums[0].containingType === testFileDesciptor.messages[0])

        XCTAssertEqual(testFileDesciptor.messages[0].oneofs.count, 1)
        XCTAssertEqual(testFileDesciptor.messages[0].oneofs[0].name, "o")
        XCTAssertEqual(testFileDesciptor.messages[1].oneofs.count, 0)

        XCTAssertEqual(testFileDesciptor.extensions.count, 1)
        XCTAssertEqual(testFileDesciptor.extensions[0].name, "ext_str")
        XCTAssertEqual(testFileDesciptor.messages[3].extensions.count, 2)
        XCTAssertEqual(testFileDesciptor.messages[3].extensions[0].name, "ext_enum")
        XCTAssertEqual(testFileDesciptor.messages[3].extensions[1].name, "ext_msg")

        XCTAssertEqual(testFileDesciptor.services.count, 1)
        XCTAssertEqual(testFileDesciptor.services[0].fullName, "swift_descriptor_test.SomeService")
        XCTAssertEqual(testFileDesciptor.services[0].methods.count, 2)
        XCTAssertEqual(testFileDesciptor.services[0].methods[0].name, "Foo")
        XCTAssertEqual(testFileDesciptor.services[0].methods[1].name, "Bar")
    }

    func testLookup() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)

        let descriptorSet = DescriptorSet(proto: fileSet)

        XCTAssertTrue(
            descriptorSet.fileDescriptor(named: "pluginlib_descriptor_test_import.proto") === descriptorSet.files[0]
        )

        XCTAssertTrue(
            descriptorSet.descriptor(named: "swift_descriptor_test.import.Version")
                === descriptorSet.files[0].messages[0]
        )
        XCTAssertTrue(
            descriptorSet.descriptor(named: "swift_descriptor_test.TopLevelMessage")
                === descriptorSet.files[1].messages[0]
        )
        XCTAssertTrue(
            descriptorSet.descriptor(named: "swift_descriptor_test.TopLevelMessage.SubMessage")
                === descriptorSet.files[1].messages[0].messages[0]
        )

        XCTAssertTrue(
            descriptorSet.enumDescriptor(named: "swift_descriptor_test.TopLevelEnum")
                === descriptorSet.files[1].enums[0]
        )
        XCTAssertTrue(
            descriptorSet.enumDescriptor(named: "swift_descriptor_test.TopLevelMessage.SubEnum")
                === descriptorSet.files[1].messages[0].enums[0]
        )

        XCTAssertTrue(
            descriptorSet.serviceDescriptor(named: "swift_descriptor_test.SomeService")
                === descriptorSet.files[1].services[0]
        )

        let testFile = descriptorSet.files[1]
        let topLevelMsg = testFile.messages[0]
        let topLevelEnum = testFile.enums[0]
        let subEnum = topLevelMsg.enums[0]
        let service = testFile.services[0]

        // FileDescriptor lookups
        XCTAssertTrue(testFile.message(named: "TopLevelMessage") === topLevelMsg)
        XCTAssertNil(testFile.message(named: "SubMessage"))
        XCTAssertNil(testFile.message(named: "DoesNotExist"))
        XCTAssertTrue(testFile.enumType(named: "TopLevelEnum") === topLevelEnum)
        XCTAssertNil(testFile.enumType(named: "SubEnum"))
        XCTAssertTrue(testFile.enumValue(named: "VALUE_ONE") === topLevelEnum.values[1])
        XCTAssertNil(testFile.enumValue(named: "SUB_VALUE_0"))
        XCTAssertTrue(testFile.service(named: "SomeService") === service)
        XCTAssertNil(testFile.service(named: "DoesNotExist"))
        XCTAssertTrue(testFile.extensionField(named: "ext_str") === testFile.extensions[0])
        XCTAssertNil(testFile.extensionField(named: "ext_enum"))

        // Descriptor lookups
        XCTAssertTrue(topLevelMsg.field(named: "field1") === topLevelMsg.fields[0])
        XCTAssertTrue(topLevelMsg.field(named: "field6") === topLevelMsg.fields[5])
        XCTAssertNil(topLevelMsg.field(named: "does_not_exist"))
        XCTAssertTrue(topLevelMsg.field(numbered: 1) === topLevelMsg.fields[0])
        XCTAssertTrue(topLevelMsg.field(numbered: 6) === topLevelMsg.fields[5])
        XCTAssertNil(topLevelMsg.field(numbered: 999))
        XCTAssertTrue(topLevelMsg.oneof(named: "o") === topLevelMsg.oneofs[0])
        XCTAssertNil(topLevelMsg.oneof(named: "does_not_exist"))
        XCTAssertTrue(topLevelMsg.message(named: "SubMessage") === topLevelMsg.messages[0])
        XCTAssertNil(topLevelMsg.message(named: "TopLevelMessage"))
        XCTAssertTrue(topLevelMsg.enumType(named: "SubEnum") === subEnum)
        XCTAssertNil(topLevelMsg.enumType(named: "TopLevelEnum"))
        XCTAssertTrue(topLevelMsg.enumValue(named: "SUB_VALUE_2") === subEnum.values[2])
        XCTAssertNil(topLevelMsg.enumValue(named: "VALUE_ZERO"))

        let scoperMsg = testFile.messages[3]
        XCTAssertTrue(scoperMsg.extensionField(named: "ext_enum") === scoperMsg.extensions[0])
        XCTAssertTrue(scoperMsg.extensionField(named: "ext_msg") === scoperMsg.extensions[1])
        XCTAssertNil(scoperMsg.extensionField(named: "ext_str"))

        // EnumDescriptor lookups (including allow_alias first-defined behavior)
        XCTAssertTrue(topLevelEnum.value(named: "VALUE_ZERO") === topLevelEnum.values[0])
        XCTAssertTrue(topLevelEnum.value(named: "VALUE_TWO") === topLevelEnum.values[2])
        XCTAssertNil(topLevelEnum.value(named: "DOES_NOT_EXIST"))
        XCTAssertTrue(topLevelEnum.value(numbered: 0) === topLevelEnum.values[0])
        XCTAssertTrue(topLevelEnum.value(numbered: 2) === topLevelEnum.values[2])
        XCTAssertNil(topLevelEnum.value(numbered: 99))

        let aliasFileProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "alias_enum.proto"
                syntax: "proto3"
                enum_type {
                  name: "AliasedEnum"
                  value { name: "ZERO" number: 0 }
                  value { name: "PRIMARY_ONE" number: 1 }
                  value { name: "ALIAS_ONE" number: 1 }
                  options { allow_alias: true }
                }
                """
        )
        let aliasSet = DescriptorSet(protos: [aliasFileProto])
        let aliasedEnum = try XCTUnwrap(aliasSet.enumDescriptor(named: "AliasedEnum"))
        XCTAssertTrue(aliasedEnum.value(named: "PRIMARY_ONE") === aliasedEnum.values[1])
        XCTAssertTrue(aliasedEnum.value(named: "ALIAS_ONE") === aliasedEnum.values[2])
        XCTAssertTrue(aliasedEnum.value(numbered: 1) === aliasedEnum.values[1])

        // ServiceDescriptor lookups
        XCTAssertTrue(service.method(named: "Foo") === service.methods[0])
        XCTAssertTrue(service.method(named: "Bar") === service.methods[1])
        XCTAssertNil(service.method(named: "Baz"))
    }

    func testParents() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)

        let descriptorSet = DescriptorSet(proto: fileSet)

        let importVersion = descriptorSet.descriptor(named: "swift_descriptor_test.import.Version")!
        XCTAssertTrue(importVersion.containingType == nil)

        let importExtendOne = descriptorSet.descriptor(named: "swift_descriptor_test.import.ExtendableOne")!
        let importExtendTwo = descriptorSet.descriptor(
            named: "swift_descriptor_test.import.ExtendableOne.ExtendableTwo"
        )!
        XCTAssertTrue(importExtendTwo.containingType === importExtendOne)

        let testDescriptor = descriptorSet.descriptor(named: "swift_descriptor_test.TopLevelMessage")!
        let testEnum = descriptorSet.enumDescriptor(named: "swift_descriptor_test.TopLevelMessage.SubEnum")!
        XCTAssertTrue(testEnum.containingType === testDescriptor)

        let serviceDescProto = descriptorSet.serviceDescriptor(named: "swift_descriptor_test.SomeService")!
        let fooMethod = serviceDescProto.methods[0]
        XCTAssertTrue(fooMethod.service === serviceDescProto)
        let barMethod = serviceDescProto.methods[1]
        XCTAssertTrue(barMethod.service === serviceDescProto)

        let importFile = descriptorSet.files[0]
        let testFile = descriptorSet.files[1]

        XCTAssertTrue(importVersion.file === importFile)

        XCTAssertTrue(importExtendOne.file === importFile)
        XCTAssertTrue(importExtendTwo.file === importFile)

        XCTAssertTrue(testDescriptor.file === testFile)
        XCTAssertTrue(testEnum.file === testFile)
        XCTAssertTrue(serviceDescProto.file === testFile)
    }

    func testFields() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)

        let descriptorSet = DescriptorSet(proto: fileSet)

        let topLevelEnum = descriptorSet.enumDescriptor(named: "swift_descriptor_test.TopLevelEnum")!
        let topLevelMessage = descriptorSet.descriptor(named: "swift_descriptor_test.TopLevelMessage")!
        let subEnum = topLevelMessage.enums[0]
        let subMessage = topLevelMessage.messages[0]
        let topLevelMessage2 = descriptorSet.descriptor(named: "swift_descriptor_test.TopLevelMessage2")!

        XCTAssertEqual(topLevelMessage.fields.count, 6)
        XCTAssertEqual(topLevelMessage.fields[0].name, "field1")
        XCTAssertEqual(topLevelMessage.fields[1].name, "field2")
        XCTAssertEqual(topLevelMessage.fields[2].name, "field3")
        XCTAssertEqual(topLevelMessage.fields[3].name, "field4")
        XCTAssertEqual(topLevelMessage.fields[4].name, "field5")
        XCTAssertEqual(topLevelMessage.fields[5].name, "field6")
        XCTAssertTrue(topLevelMessage.fields[2].enumType === topLevelEnum)
        XCTAssertTrue(topLevelMessage.fields[3].enumType === subEnum)
        XCTAssertTrue(topLevelMessage.fields[4].messageType === subMessage)
        XCTAssertTrue(topLevelMessage.fields[5].messageType === topLevelMessage2)

        let oneof = topLevelMessage.oneofs[0]
        XCTAssertTrue(oneof.containingType === topLevelMessage)
        XCTAssertEqual(oneof.fields.count, 4)
        XCTAssertTrue(oneof.fields[0] === topLevelMessage.fields[2])
        XCTAssertTrue(oneof.fields[1] === topLevelMessage.fields[3])
        XCTAssertTrue(oneof.fields[2] === topLevelMessage.fields[4])
        XCTAssertTrue(oneof.fields[3] === topLevelMessage.fields[5])
        XCTAssertNil(topLevelMessage.fields[0].indexInOneof)
        XCTAssertNil(topLevelMessage.fields[1].indexInOneof)
        XCTAssertEqual(topLevelMessage.fields[2].indexInOneof, 0)
        XCTAssertEqual(topLevelMessage.fields[3].indexInOneof, 1)
        XCTAssertEqual(topLevelMessage.fields[4].indexInOneof, 2)
        XCTAssertEqual(topLevelMessage.fields[5].indexInOneof, 3)

        XCTAssertEqual(topLevelMessage2.fields.count, 2)
        XCTAssertEqual(topLevelMessage2.fields[0].name, "left")
        XCTAssertEqual(topLevelMessage2.fields[1].name, "right")
        XCTAssertTrue(topLevelMessage2.fields[0].messageType === topLevelMessage)
        XCTAssertTrue(topLevelMessage2.fields[1].messageType === topLevelMessage2)

        let externalRefs = descriptorSet.descriptor(named: "swift_descriptor_test.ExternalRefs")!
        let extendOne = descriptorSet.descriptor(named: "swift_descriptor_test.import.ExtendableOne")!
        let testImportVersion = descriptorSet.descriptor(named: "swift_descriptor_test.import.Version")!

        XCTAssertEqual(externalRefs.fields.count, 2)
        XCTAssertEqual(externalRefs.fields[0].name, "one")
        XCTAssertEqual(externalRefs.fields[1].name, "ver")
        XCTAssertTrue(externalRefs.fields[0].messageType === extendOne)
        XCTAssertTrue(externalRefs.fields[1].messageType === testImportVersion)

        // Proto2 Presence

        let proto2ForPresence = descriptorSet.descriptor(named: "swift_descriptor_test.Proto2MessageForPresence")!

        XCTAssertEqual(proto2ForPresence.fields.count, 16)
        XCTAssertEqual(proto2ForPresence.fields[0].name, "req_str_field")
        XCTAssertEqual(proto2ForPresence.fields[1].name, "req_int32_field")
        XCTAssertEqual(proto2ForPresence.fields[2].name, "req_enum_field")
        XCTAssertEqual(proto2ForPresence.fields[3].name, "req_message_field")
        XCTAssertEqual(proto2ForPresence.fields[4].name, "opt_str_field")
        XCTAssertEqual(proto2ForPresence.fields[5].name, "opt_int32_field")
        XCTAssertEqual(proto2ForPresence.fields[6].name, "opt_enum_field")
        XCTAssertEqual(proto2ForPresence.fields[7].name, "opt_message_field")
        XCTAssertEqual(proto2ForPresence.fields[8].name, "repeat_str_field")
        XCTAssertEqual(proto2ForPresence.fields[9].name, "repeat_int32_field")
        XCTAssertEqual(proto2ForPresence.fields[10].name, "repeat_enum_field")
        XCTAssertEqual(proto2ForPresence.fields[11].name, "repeat_message_field")
        XCTAssertEqual(proto2ForPresence.fields[12].name, "oneof_str_field")
        XCTAssertEqual(proto2ForPresence.fields[13].name, "oneof_int32_field")
        XCTAssertEqual(proto2ForPresence.fields[14].name, "oneof_enum_field")
        XCTAssertEqual(proto2ForPresence.fields[15].name, "oneof_message_field")

        XCTAssertFalse(proto2ForPresence.fields[0]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[1]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[2]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[3]._hasOptionalKeyword)
        XCTAssertTrue(proto2ForPresence.fields[4]._hasOptionalKeyword)
        XCTAssertTrue(proto2ForPresence.fields[5]._hasOptionalKeyword)
        XCTAssertTrue(proto2ForPresence.fields[6]._hasOptionalKeyword)
        XCTAssertTrue(proto2ForPresence.fields[7]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[8]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[9]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[10]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[11]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[12]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[13]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[14]._hasOptionalKeyword)
        XCTAssertFalse(proto2ForPresence.fields[15]._hasOptionalKeyword)

        XCTAssertTrue(proto2ForPresence.fields[0].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[1].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[2].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[3].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[4].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[5].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[6].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[7].hasPresence)
        XCTAssertFalse(proto2ForPresence.fields[8].hasPresence)
        XCTAssertFalse(proto2ForPresence.fields[9].hasPresence)
        XCTAssertFalse(proto2ForPresence.fields[10].hasPresence)
        XCTAssertFalse(proto2ForPresence.fields[11].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[12].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[13].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[14].hasPresence)
        XCTAssertTrue(proto2ForPresence.fields[15].hasPresence)

        // No synthetic oneof in proto2 syntax, so the lists should be the same.
        XCTAssertEqual(proto2ForPresence.oneofs.count, proto2ForPresence.realOneofs.count)
        for (i, o) in proto2ForPresence.realOneofs.enumerated() {
            XCTAssert(o === proto2ForPresence.oneofs[i])
        }
        for i in 0..<12 {
            XCTAssertNil(proto2ForPresence.fields[i].indexInOneof)
        }
        XCTAssertEqual(proto2ForPresence.fields[12].indexInOneof, 0)
        XCTAssertEqual(proto2ForPresence.fields[13].indexInOneof, 1)
        XCTAssertEqual(proto2ForPresence.fields[14].indexInOneof, 2)
        XCTAssertEqual(proto2ForPresence.fields[15].indexInOneof, 3)

        // Proto3 Presence

        let proto3ForPresence = descriptorSet.descriptor(named: "swift_descriptor_test.Proto3MessageForPresence")!
        XCTAssertEqual(proto3ForPresence.fields.count, 16)
        XCTAssertEqual(proto3ForPresence.fields[0].name, "str_field")
        XCTAssertEqual(proto3ForPresence.fields[1].name, "int32_field")
        XCTAssertEqual(proto3ForPresence.fields[2].name, "enum_field")
        XCTAssertEqual(proto3ForPresence.fields[3].name, "message_field")
        XCTAssertEqual(proto3ForPresence.fields[4].name, "opt_str_field")
        XCTAssertEqual(proto3ForPresence.fields[5].name, "opt_int32_field")
        XCTAssertEqual(proto3ForPresence.fields[6].name, "opt_enum_field")
        XCTAssertEqual(proto3ForPresence.fields[7].name, "opt_message_field")
        XCTAssertEqual(proto3ForPresence.fields[8].name, "repeat_str_field")
        XCTAssertEqual(proto3ForPresence.fields[9].name, "repeat_int32_field")
        XCTAssertEqual(proto3ForPresence.fields[10].name, "repeat_enum_field")
        XCTAssertEqual(proto3ForPresence.fields[11].name, "repeat_message_field")
        XCTAssertEqual(proto3ForPresence.fields[12].name, "oneof_str_field")
        XCTAssertEqual(proto3ForPresence.fields[13].name, "oneof_int32_field")
        XCTAssertEqual(proto3ForPresence.fields[14].name, "oneof_enum_field")
        XCTAssertEqual(proto3ForPresence.fields[15].name, "oneof_message_field")

        XCTAssertFalse(proto3ForPresence.fields[0]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[1]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[2]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[3]._hasOptionalKeyword)
        XCTAssertTrue(proto3ForPresence.fields[4]._hasOptionalKeyword)
        XCTAssertTrue(proto3ForPresence.fields[5]._hasOptionalKeyword)
        XCTAssertTrue(proto3ForPresence.fields[6]._hasOptionalKeyword)
        XCTAssertTrue(proto3ForPresence.fields[7]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[8]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[9]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[10]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[11]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[12]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[13]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[14]._hasOptionalKeyword)
        XCTAssertFalse(proto3ForPresence.fields[15]._hasOptionalKeyword)

        XCTAssertFalse(proto3ForPresence.fields[0].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[1].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[2].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[3].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[4].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[5].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[6].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[7].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[8].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[9].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[10].hasPresence)
        XCTAssertFalse(proto3ForPresence.fields[11].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[12].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[13].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[14].hasPresence)
        XCTAssertTrue(proto3ForPresence.fields[15].hasPresence)

        // Synthetic oneof in proto3 syntax for the 'optional' fields, so
        // the lists should NOTE be the same, `realOneofs` one should be a
        // prefix of `oneofs`.
        XCTAssertTrue(proto3ForPresence.oneofs.count > proto3ForPresence.realOneofs.count)
        for (i, o) in proto2ForPresence.realOneofs.enumerated() {
            XCTAssert(o === proto2ForPresence.oneofs[i])
        }
        for i in [0, 1, 2, 3, 8, 9, 10, 11] {
            XCTAssertNil(proto3ForPresence.fields[i].indexInOneof)
        }
        // Synthetic oneofs for proto3 optional fields each contain a single field at index 0.
        for i in 4...7 {
            XCTAssertEqual(proto3ForPresence.fields[i].indexInOneof, 0)
        }
        XCTAssertEqual(proto3ForPresence.fields[12].indexInOneof, 0)
        XCTAssertEqual(proto3ForPresence.fields[13].indexInOneof, 1)
        XCTAssertEqual(proto3ForPresence.fields[14].indexInOneof, 2)
        XCTAssertEqual(proto3ForPresence.fields[15].indexInOneof, 3)
    }

    func testExtensions() throws {
        // Extensions are a little different in how they have extensionScope and
        // containingType, so they are split out to be a clear test of their behaviors.

        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)

        let descriptorSet = DescriptorSet(proto: fileSet)

        let extendOne = descriptorSet.descriptor(named: "swift_descriptor_test.import.ExtendableOne")!
        let extendTwo = descriptorSet.descriptor(named: "swift_descriptor_test.import.ExtendableOne.ExtendableTwo")!

        let descriptorTestFile = descriptorSet.files[1]

        let topLevelExt = descriptorTestFile.extensions[0]
        XCTAssertNil(topLevelExt.extensionScope)
        XCTAssertTrue(topLevelExt.containingType === extendOne)

        let extScoper = descriptorSet.descriptor(named: "swift_descriptor_test.ScoperForExt")!
        let nestedExt1 = descriptorTestFile.messages[3].extensions[0]
        let nestedExt2 = descriptorTestFile.messages[3].extensions[1]
        XCTAssertTrue(nestedExt1.extensionScope === extScoper)
        XCTAssertTrue(nestedExt1.containingType === extendTwo)
        XCTAssertTrue(nestedExt2.extensionScope === extScoper)
        XCTAssertTrue(nestedExt2.containingType === extendTwo)

        XCTAssertTrue(nestedExt1.enumType === descriptorTestFile.enums[0])
        XCTAssertTrue(nestedExt2.messageType === descriptorTestFile.messages[1])

        XCTAssertTrue(topLevelExt.file === descriptorTestFile)
        XCTAssertTrue(nestedExt1.file === descriptorTestFile)
        XCTAssertTrue(nestedExt2.file === descriptorTestFile)
        XCTAssertNil(topLevelExt.indexInOneof)
        XCTAssertNil(nestedExt1.indexInOneof)
        XCTAssertNil(nestedExt2.indexInOneof)
    }

    func testExtensionAndReservedContainment() throws {
        let rangeTestProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "range_helpers.proto"
                package: "range.test"
                syntax: "proto2"
                message_type {
                  name: "RangeMessage"
                  extension_range {
                    start: 100
                    end: 200
                  }
                  extension_range {
                    start: 300
                    end: 301
                  }
                  reserved_range {
                    start: 10
                    end: 20
                  }
                  reserved_range {
                    start: 50
                    end: 51
                  }
                  reserved_name: "reserved_foo"
                  reserved_name: "reserved_bar"
                }
                enum_type {
                  name: "RangeEnum"
                  value {
                    name: "RANGE_ENUM_ZERO"
                    number: 0
                  }
                  reserved_range {
                    start: -5
                    end: -1
                  }
                  reserved_range {
                    start: 10
                    end: 20
                  }
                  reserved_range {
                    start: 42
                    end: 42
                  }
                  reserved_name: "OLD_VALUE"
                }
                """
        )
        let set = DescriptorSet(protos: [rangeTestProto])
        let msg = try XCTUnwrap(set.descriptor(named: "range.test.RangeMessage"))
        let enm = try XCTUnwrap(set.enumDescriptor(named: "range.test.RangeEnum"))

        // Descriptor extension ranges (half-open: start..<end)
        XCTAssertFalse(msg.isExtensionNumber(99))
        XCTAssertNil(msg.extensionRange(containing: 99))
        XCTAssertTrue(msg.isExtensionNumber(100))
        XCTAssertTrue(msg.extensionRange(containing: 100) === msg.messageExtensionRanges[0])
        XCTAssertTrue(msg.isExtensionNumber(199))
        XCTAssertTrue(msg.extensionRange(containing: 199) === msg.messageExtensionRanges[0])
        XCTAssertFalse(msg.isExtensionNumber(200))
        XCTAssertNil(msg.extensionRange(containing: 200))
        XCTAssertTrue(msg.isExtensionNumber(300))
        XCTAssertTrue(msg.extensionRange(containing: 300) === msg.messageExtensionRanges[1])
        XCTAssertFalse(msg.isExtensionNumber(301))

        // Descriptor reserved ranges (half-open: start..<end) & reserved names
        XCTAssertFalse(msg.isReservedNumber(9))
        XCTAssertNil(msg.reservedRange(containing: 9))
        XCTAssertTrue(msg.isReservedNumber(10))
        XCTAssertEqual(msg.reservedRange(containing: 10), 10..<20)
        XCTAssertTrue(msg.isReservedNumber(19))
        XCTAssertEqual(msg.reservedRange(containing: 19), 10..<20)
        XCTAssertFalse(msg.isReservedNumber(20))
        XCTAssertNil(msg.reservedRange(containing: 20))
        XCTAssertTrue(msg.isReservedNumber(50))
        XCTAssertEqual(msg.reservedRange(containing: 50), 50..<51)
        XCTAssertFalse(msg.isReservedNumber(51))

        XCTAssertTrue(msg.isReservedName("reserved_foo"))
        XCTAssertTrue(msg.isReservedName("reserved_bar"))
        XCTAssertFalse(msg.isReservedName("other_field"))

        // EnumDescriptor reserved ranges (closed: start...end) & reserved names
        XCTAssertFalse(enm.isReservedNumber(-6))
        XCTAssertNil(enm.reservedRange(containing: -6))
        XCTAssertTrue(enm.isReservedNumber(-5))
        XCTAssertEqual(enm.reservedRange(containing: -5), -5...(-1))
        XCTAssertTrue(enm.isReservedNumber(-1))
        XCTAssertEqual(enm.reservedRange(containing: -1), -5...(-1))
        XCTAssertFalse(enm.isReservedNumber(0))
        XCTAssertTrue(enm.isReservedNumber(10))
        XCTAssertEqual(enm.reservedRange(containing: 10), 10...20)
        XCTAssertTrue(enm.isReservedNumber(20))
        XCTAssertEqual(enm.reservedRange(containing: 20), 10...20)
        XCTAssertFalse(enm.isReservedNumber(21))
        XCTAssertTrue(enm.isReservedNumber(42))
        XCTAssertEqual(enm.reservedRange(containing: 42), 42...42)

        XCTAssertTrue(enm.isReservedName("OLD_VALUE"))
        XCTAssertFalse(enm.isReservedName("RANGE_ENUM_ZERO"))
    }

    func testDelimited() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(
            descriptorSet.descriptor(named: SwiftDescriptorTest_EditionsMessageForDelimited.protoMessageName)
        )

        XCTAssertEqual(try XCTUnwrap(msg.field(named: "scalar_field")).type, .int32)
        XCTAssertEqual(try XCTUnwrap(msg.field(named: "map_field")).type, .message)
        XCTAssertEqual(try XCTUnwrap(msg.field(named: "message_map_field")).type, .message)
        XCTAssertEqual(try XCTUnwrap(msg.field(named: "delimited_field")).type, .group)
        XCTAssertEqual(try XCTUnwrap(msg.field(named: "length_prefixed_field")).type, .message)
    }

    func testIsGroupLike_GroupLikeDelimited() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(descriptorSet.descriptor(named: EditionsUnittest_TestDelimited.protoMessageName))
        let file = try XCTUnwrap(msg.file)

        XCTAssertTrue(try XCTUnwrap(msg.field(named: "grouplike")).isGroupLike)
        XCTAssertTrue(try XCTUnwrap(file.extensionField(named: "grouplikefilescope")).isGroupLike)
    }

    func testIsGroupLike_GroupLikeNotDelimited() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(descriptorSet.descriptor(named: EditionsUnittest_TestDelimited.protoMessageName))
        let file = try XCTUnwrap(msg.file)

        XCTAssertFalse(try XCTUnwrap(msg.field(named: "lengthprefixed")).isGroupLike)
        XCTAssertFalse(try XCTUnwrap(file.extensionField(named: "lengthprefixed")).isGroupLike)
    }

    func testIsGroupLike_GroupLikeMismatchedName() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(descriptorSet.descriptor(named: EditionsUnittest_TestDelimited.protoMessageName))
        let file = try XCTUnwrap(msg.file)

        XCTAssertFalse(try XCTUnwrap(msg.field(named: "notgrouplike")).isGroupLike)
        XCTAssertFalse(try XCTUnwrap(file.extensionField(named: "not_group_like_scope")).isGroupLike)
    }

    func testIsGroupLike_GroupLikeMismatchedScope() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(descriptorSet.descriptor(named: EditionsUnittest_TestDelimited.protoMessageName))
        let file = try XCTUnwrap(msg.file)

        XCTAssertFalse(try XCTUnwrap(msg.field(named: "notgrouplikescope")).isGroupLike)
        XCTAssertFalse(try XCTUnwrap(file.extensionField(named: "grouplike")).isGroupLike)
    }

    func testIsGroupLike_GroupLikeMismatchedFile() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let msg = try XCTUnwrap(descriptorSet.descriptor(named: EditionsUnittest_TestDelimited.protoMessageName))
        let file = try XCTUnwrap(msg.file)

        XCTAssertFalse(try XCTUnwrap(msg.field(named: "messageimport")).isGroupLike)
        XCTAssertFalse(try XCTUnwrap(file.extensionField(named: "messageimport")).isGroupLike)
    }

    func testExtractProto_Options() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)

        let fileDescriptor = descriptorSet.fileDescriptor(named: "pluginlib_descriptor_test.proto")!

        // NOTE: There should be a full tests for ExtractProto that validates all the sub descriptor
        // protos. But for now, given the function's implementation, just test that the options are
        // honored correctly.

        // Default:
        // - includeSourceCodeInfo = false
        // - headerOnly = false
        do {
            let extract = fileDescriptor.extractProto()
            XCTAssertFalse(extract.hasSourceCodeInfo, "Included SourceCodeInfo?")
            XCTAssertFalse(extract.messageType.isEmpty, "Missing messages?")
            XCTAssertFalse(extract.enumType.isEmpty, "Missing enums?")
            XCTAssertFalse(extract.extension.isEmpty, "Missing extensions?")
            XCTAssertFalse(extract.service.isEmpty, "Missing services?")
        }

        var options = ExtractProtoOptions()
        options.includeSourceCodeInfo = true
        // - includeSourceCodeInfo = true
        // - headerOnly = false
        do {
            let extract = fileDescriptor.extractProto(options: options)
            XCTAssertTrue(extract.hasSourceCodeInfo, "Missing SourceCodeInfo?")
            XCTAssertFalse(extract.messageType.isEmpty, "Missing messages?")
            XCTAssertFalse(extract.enumType.isEmpty, "Missing enums?")
            XCTAssertFalse(extract.extension.isEmpty, "Missing extensions?")
            XCTAssertFalse(extract.service.isEmpty, "Missing services?")
        }

        options.headerOnly = true
        // - includeSourceCodeInfo = true
        // - headerOnly = true
        do {
            let extract = fileDescriptor.extractProto(options: options)
            XCTAssertTrue(extract.hasSourceCodeInfo, "Missing SourceCodeInfo?")
            XCTAssertTrue(extract.messageType.isEmpty, "Incuded messages?")
            XCTAssertTrue(extract.enumType.isEmpty, "Incuded enums?")
            XCTAssertTrue(extract.extension.isEmpty, "Missing extensions?")
            XCTAssertTrue(extract.service.isEmpty, "Missing services?")
        }

        options.includeSourceCodeInfo = false
        // - includeSourceCodeInfo = false
        // - headerOnly = true
        do {
            let extract = fileDescriptor.extractProto(options: options)
            XCTAssertFalse(extract.hasSourceCodeInfo, "Included SourceCodeInfo?")
            XCTAssertTrue(extract.messageType.isEmpty, "Incuded messages?")
            XCTAssertTrue(extract.enumType.isEmpty, "Incuded enums?")
            XCTAssertTrue(extract.extension.isEmpty, "Missing extensions?")
            XCTAssertTrue(extract.service.isEmpty, "Missing services?")
        }

        // Verify that dependency, publicDependency, weakDependency, and optionDependency
        // are preserved by default and cleared when headerOnly is true.
        let depProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "dep.proto"
                edition: EDITION_2024
                """
        )
        let mainProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "main.proto"
                edition: EDITION_2024
                dependency: "dep.proto"
                public_dependency: 0
                weak_dependency: 0
                option_dependency: "opt.proto"
                """
        )
        let depSet = DescriptorSet(protos: [depProto, mainProto])
        let depFile = try XCTUnwrap(depSet.fileDescriptor(named: "dep.proto"))
        let mainFile = try XCTUnwrap(depSet.fileDescriptor(named: "main.proto"))

        XCTAssertTrue(depFile.optionDependencies.isEmpty)
        XCTAssertEqual(mainFile.optionDependencies, ["opt.proto"])

        let fullExtract = mainFile.extractProto()
        XCTAssertEqual(fullExtract.dependency, ["dep.proto"])
        XCTAssertEqual(fullExtract.publicDependency, [0])
        XCTAssertEqual(fullExtract.weakDependency, [0])
        XCTAssertEqual(fullExtract.optionDependency, ["opt.proto"])

        var headerOnlyOptions = ExtractProtoOptions()
        headerOnlyOptions.headerOnly = true
        let headerExtract = mainFile.extractProto(options: headerOnlyOptions)
        XCTAssertTrue(headerExtract.dependency.isEmpty)
        XCTAssertTrue(headerExtract.publicDependency.isEmpty)
        XCTAssertTrue(headerExtract.weakDependency.isEmpty)
        XCTAssertTrue(headerExtract.optionDependency.isEmpty)

        // Verify non-file descriptor extractProto() and Descriptor.extractProto(options:).
        let msgProtoFile = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "extract_nonfile.proto"
                package: "extract.test"
                edition: EDITION_2024
                message_type {
                  name: "RichMessage"
                  visibility: VISIBILITY_EXPORT
                  field {
                    name: "f1"
                    number: 1
                    label: LABEL_OPTIONAL
                    type: TYPE_INT32
                    oneof_index: 0
                    json_name: "f1"
                  }
                  extension {
                    name: "nested_ext"
                    extendee: ".extract.test.RichMessage"
                    number: 100
                    label: LABEL_OPTIONAL
                    type: TYPE_STRING
                    json_name: "nestedExt"
                  }
                  nested_type {
                    name: "NestedMsg"
                  }
                  enum_type {
                    name: "NestedEnum"
                    value {
                      name: "NESTED_ZERO"
                      number: 0
                    }
                  }
                  extension_range {
                    start: 100
                    end: 200
                  }
                  oneof_decl {
                    name: "choice"
                  }
                  options {
                    deprecated: true
                  }
                  reserved_range {
                    start: 50
                    end: 60
                  }
                  reserved_name: "old_field"
                }
                service {
                  name: "RichService"
                  method {
                    name: "Call"
                    input_type: ".extract.test.RichMessage"
                    output_type: ".extract.test.RichMessage"
                  }
                }
                """
        )
        let richSet = DescriptorSet(protos: [msgProtoFile])
        let richMsg = try XCTUnwrap(richSet.descriptor(named: "extract.test.RichMessage"))

        let fullMsgProto = richMsg.extractProto()
        XCTAssertEqual(fullMsgProto.name, "RichMessage")
        XCTAssertEqual(fullMsgProto.visibility, .visibilityExport)
        XCTAssertTrue(fullMsgProto.options.deprecated)
        XCTAssertEqual(fullMsgProto.reservedRange.count, 1)
        XCTAssertEqual(fullMsgProto.reservedName, ["old_field"])
        XCTAssertEqual(fullMsgProto.field.count, 1)
        XCTAssertEqual(fullMsgProto.extension.count, 1)
        XCTAssertEqual(fullMsgProto.nestedType.count, 1)
        XCTAssertEqual(fullMsgProto.enumType.count, 1)
        XCTAssertEqual(fullMsgProto.extensionRange.count, 1)
        XCTAssertEqual(fullMsgProto.oneofDecl.count, 1)

        let headerMsgProto = richMsg.extractProto(options: headerOnlyOptions)
        XCTAssertEqual(headerMsgProto.name, "RichMessage")
        XCTAssertEqual(headerMsgProto.visibility, .visibilityExport)
        XCTAssertTrue(headerMsgProto.options.deprecated)
        XCTAssertEqual(headerMsgProto.reservedRange.count, 1)
        XCTAssertEqual(headerMsgProto.reservedName, ["old_field"])
        XCTAssertTrue(headerMsgProto.field.isEmpty)
        XCTAssertTrue(headerMsgProto.extension.isEmpty)
        XCTAssertTrue(headerMsgProto.nestedType.isEmpty)
        XCTAssertTrue(headerMsgProto.enumType.isEmpty)
        XCTAssertTrue(headerMsgProto.extensionRange.isEmpty)
        XCTAssertTrue(headerMsgProto.oneofDecl.isEmpty)

        let extRange = try XCTUnwrap(richMsg.messageExtensionRanges.first)
        XCTAssertEqual(extRange.extractProto(), fullMsgProto.extensionRange[0])

        let fieldDesc = try XCTUnwrap(richMsg.fields.first)
        XCTAssertEqual(fieldDesc.extractProto(), fullMsgProto.field[0])

        let oneofDesc = try XCTUnwrap(richMsg.oneofs.first)
        XCTAssertEqual(oneofDesc.extractProto(), fullMsgProto.oneofDecl[0])

        let enumDesc = try XCTUnwrap(richMsg.enums.first)
        XCTAssertEqual(enumDesc.extractProto(), fullMsgProto.enumType[0])

        let enumValDesc = try XCTUnwrap(enumDesc.values.first)
        XCTAssertEqual(enumValDesc.extractProto(), fullMsgProto.enumType[0].value[0])

        let serviceDesc = try XCTUnwrap(richSet.serviceDescriptor(named: "extract.test.RichService"))
        XCTAssertEqual(serviceDesc.extractProto(), msgProtoFile.service[0])

        let methodDesc = try XCTUnwrap(serviceDesc.methods.first)
        XCTAssertEqual(methodDesc.extractProto(), msgProtoFile.service[0].method[0])

        // Verify full round-trip equality against all protoc-generated FileDescriptorProtos.
        var includeSourceInfoOptions = ExtractProtoOptions()
        includeSourceInfoOptions.includeSourceCodeInfo = true
        for (rawFileProto, fileDesc) in zip(fileSet.file, descriptorSet.files) {
            XCTAssertEqual(fileDesc.extractProto(options: includeSourceInfoOptions), rawFileProto)
        }
    }

    @available(*, deprecated)
    func testDeprecatedProtoMatchesExtractProto() throws {
        let fileSet = try Google_Protobuf_FileDescriptorSet(serializedBytes: fileDescriptorSetBytes)
        let descriptorSet = DescriptorSet(proto: fileSet)
        let fileDesc = try XCTUnwrap(descriptorSet.fileDescriptor(named: "pluginlib_descriptor_test.proto"))
        XCTAssertEqual(fileDesc.proto, fileDesc.extractProto())

        let msgDesc = try XCTUnwrap(fileDesc.message(named: "TopLevelMessage"))
        XCTAssertEqual(msgDesc.proto, msgDesc.extractProto())

        let enumDesc = try XCTUnwrap(fileDesc.enumType(named: "TopLevelEnum"))
        XCTAssertEqual(enumDesc.proto, enumDesc.extractProto())

        let enumValDesc = try XCTUnwrap(enumDesc.values.first)
        XCTAssertEqual(enumValDesc.proto, enumValDesc.extractProto())

        let oneofDesc = try XCTUnwrap(msgDesc.oneofs.first)
        XCTAssertEqual(oneofDesc.proto, oneofDesc.extractProto())

        let fieldDesc = try XCTUnwrap(msgDesc.fields.first)
        XCTAssertEqual(fieldDesc.proto, fieldDesc.extractProto())

        let serviceDesc = try XCTUnwrap(fileDesc.services.first)
        XCTAssertEqual(serviceDesc.proto, serviceDesc.extractProto())

        let methodDesc = try XCTUnwrap(serviceDesc.methods.first)
        XCTAssertEqual(methodDesc.proto, methodDesc.extractProto())
    }

    func testSymbolVisibility() throws {
        // 1. STRICT default symbol visibility:
        //    - local message with `reserved 1 to max` is an enum namespace message,
        //      and its `export enum` is a namespaced enum (while a `local` or unset
        //      nested enum is not).
        //    - exported message, message without `1 to max` reserved range, and nested
        //      message are not enum namespace messages.
        let strictProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "strict.proto"
                package: "vis.test"
                edition: EDITION_2024
                options {
                  features {
                    default_symbol_visibility: STRICT
                  }
                }
                message_type {
                  name: "EnumNamespaceMessage"
                  visibility: VISIBILITY_LOCAL
                  reserved_range {
                    start: 1
                    end: 536870912
                  }
                  enum_type {
                    name: "ExportedEnum"
                    visibility: VISIBILITY_EXPORT
                    value { name: "FOO" number: 0 }
                  }
                  enum_type {
                    name: "UnsetEnum"
                    value { name: "BAR" number: 0 }
                  }
                  enum_type {
                    name: "LocalEnum"
                    visibility: VISIBILITY_LOCAL
                    value { name: "BAZ" number: 0 }
                  }
                  nested_type {
                    name: "NestedNamespaceCandidate"
                    visibility: VISIBILITY_LOCAL
                    reserved_range {
                      start: 1
                      end: 536870912
                    }
                  }
                }
                message_type {
                  name: "ExportedMessageWithReservedMax"
                  visibility: VISIBILITY_EXPORT
                  reserved_range {
                    start: 1
                    end: 536870912
                  }
                  enum_type {
                    name: "ExportedEnum"
                    visibility: VISIBILITY_EXPORT
                    value { name: "FOO" number: 0 }
                  }
                }
                message_type {
                  name: "LocalMessagePartialReserved"
                  visibility: VISIBILITY_LOCAL
                  reserved_range {
                    start: 1
                    end: 10
                  }
                  enum_type {
                    name: "ExportedEnum"
                    visibility: VISIBILITY_EXPORT
                    value { name: "FOO" number: 0 }
                  }
                }
                message_type {
                  name: "LocalMessageNoReserved"
                  visibility: VISIBILITY_LOCAL
                }
                enum_type {
                  name: "TopLevelEnum"
                  visibility: VISIBILITY_EXPORT
                  value { name: "TOP" number: 0 }
                }
                """
        )

        // 2. LOCAL_ALL default symbol visibility:
        //    - top-level message with unset visibility defaults to local, so with
        //      `reserved 1 to max` it is an enum namespace message.
        let localAllProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "local_all.proto"
                package: "vis.local_all"
                edition: EDITION_2024
                options {
                  features {
                    default_symbol_visibility: LOCAL_ALL
                  }
                }
                message_type {
                  name: "ImplicitLocalNamespaceMessage"
                  reserved_range {
                    start: 1
                    end: 536870912
                  }
                  enum_type {
                    name: "ExportedEnum"
                    visibility: VISIBILITY_EXPORT
                    value { name: "FOO" number: 0 }
                  }
                }
                """
        )

        // 3. Default Edition 2024 (EXPORT_TOP_LEVEL):
        //    - top-level message with unset visibility defaults to export (so NOT an
        //      enum namespace message), whereas an explicitly `local` message with
        //      `reserved 1 to max` IS an enum namespace message, and its nested enum
        //      with unset visibility is considered a namespaced enum (matching C++
        //      SymbolCheckerTest.IsNamespacedEnumExplicitlyLocalParent).
        let exportTopLevelProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "export_top_level.proto"
                package: "vis.export_top"
                edition: EDITION_2024
                message_type {
                  name: "ExplicitLocalNamespaceMessage"
                  visibility: VISIBILITY_LOCAL
                  reserved_range {
                    start: 1
                    end: 536870912
                  }
                  enum_type {
                    name: "UnsetNestedEnum"
                    value { name: "FOO" number: 0 }
                  }
                }
                message_type {
                  name: "UnsetTopLevelMessage"
                  reserved_range {
                    start: 1
                    end: 536870912
                  }
                }
                """
        )

        let set = DescriptorSet(protos: [strictProto, localAllProto, exportTopLevelProto])

        let namespaceMsg = try XCTUnwrap(set.descriptor(named: "vis.test.EnumNamespaceMessage"))
        XCTAssertEqual(namespaceMsg.visibility, .visibilityLocal)
        XCTAssertTrue(namespaceMsg.isEnumNamespaceMessage)

        let exportedEnum = try XCTUnwrap(set.enumDescriptor(named: "vis.test.EnumNamespaceMessage.ExportedEnum"))
        XCTAssertEqual(exportedEnum.visibility, .visibilityExport)
        XCTAssertTrue(exportedEnum.isNamespacedEnum)

        let unsetEnum = try XCTUnwrap(set.enumDescriptor(named: "vis.test.EnumNamespaceMessage.UnsetEnum"))
        XCTAssertEqual(unsetEnum.visibility, .visibilityUnset)
        XCTAssertFalse(unsetEnum.isNamespacedEnum)

        let localEnum = try XCTUnwrap(set.enumDescriptor(named: "vis.test.EnumNamespaceMessage.LocalEnum"))
        XCTAssertEqual(localEnum.visibility, .visibilityLocal)
        XCTAssertFalse(localEnum.isNamespacedEnum)

        let nestedCandidate = try XCTUnwrap(
            set.descriptor(named: "vis.test.EnumNamespaceMessage.NestedNamespaceCandidate")
        )
        XCTAssertFalse(nestedCandidate.isEnumNamespaceMessage)

        let exportedMsg = try XCTUnwrap(set.descriptor(named: "vis.test.ExportedMessageWithReservedMax"))
        XCTAssertEqual(exportedMsg.visibility, .visibilityExport)
        XCTAssertFalse(exportedMsg.isEnumNamespaceMessage)
        let enumInExportedMsg = try XCTUnwrap(
            set.enumDescriptor(named: "vis.test.ExportedMessageWithReservedMax.ExportedEnum")
        )
        XCTAssertFalse(enumInExportedMsg.isNamespacedEnum)

        let partialReservedMsg = try XCTUnwrap(set.descriptor(named: "vis.test.LocalMessagePartialReserved"))
        XCTAssertFalse(partialReservedMsg.isEnumNamespaceMessage)
        let enumInPartialMsg = try XCTUnwrap(
            set.enumDescriptor(named: "vis.test.LocalMessagePartialReserved.ExportedEnum")
        )
        XCTAssertFalse(enumInPartialMsg.isNamespacedEnum)

        let noReservedMsg = try XCTUnwrap(set.descriptor(named: "vis.test.LocalMessageNoReserved"))
        XCTAssertFalse(noReservedMsg.isEnumNamespaceMessage)

        let topLevelEnum = try XCTUnwrap(set.enumDescriptor(named: "vis.test.TopLevelEnum"))
        XCTAssertEqual(topLevelEnum.visibility, .visibilityExport)
        XCTAssertFalse(topLevelEnum.isNamespacedEnum)

        let implicitLocalMsg = try XCTUnwrap(set.descriptor(named: "vis.local_all.ImplicitLocalNamespaceMessage"))
        XCTAssertEqual(implicitLocalMsg.visibility, .visibilityUnset)
        XCTAssertTrue(implicitLocalMsg.isEnumNamespaceMessage)
        let localAllExportedEnum = try XCTUnwrap(
            set.enumDescriptor(named: "vis.local_all.ImplicitLocalNamespaceMessage.ExportedEnum")
        )
        XCTAssertTrue(localAllExportedEnum.isNamespacedEnum)

        let explicitLocalMsg = try XCTUnwrap(set.descriptor(named: "vis.export_top.ExplicitLocalNamespaceMessage"))
        XCTAssertEqual(explicitLocalMsg.visibility, .visibilityLocal)
        XCTAssertTrue(explicitLocalMsg.isEnumNamespaceMessage)
        let unsetNestedEnum = try XCTUnwrap(
            set.enumDescriptor(named: "vis.export_top.ExplicitLocalNamespaceMessage.UnsetNestedEnum")
        )
        XCTAssertEqual(unsetNestedEnum.visibility, .visibilityUnset)
        XCTAssertTrue(unsetNestedEnum.isNamespacedEnum)

        let unsetTopLevelMsg = try XCTUnwrap(set.descriptor(named: "vis.export_top.UnsetTopLevelMessage"))
        XCTAssertEqual(unsetTopLevelMsg.visibility, .visibilityUnset)
        XCTAssertFalse(unsetTopLevelMsg.isEnumNamespaceMessage)
    }

    func testPublicImportClosure_NoPublicImports() throws {
        let set = DescriptorSet(protos: [
            makeFileProto("dep.proto"),
            makeFileProto("main.proto", imports: ["dep.proto"]),
        ])
        for name in ["dep.proto", "main.proto"] {
            let file = try XCTUnwrap(set.fileDescriptor(named: name))
            let closure = file.publicImportClosure()
            XCTAssertEqual(closure.count, 1)
            XCTAssertTrue(closure[0] === file)
        }
    }

    func testPublicImportClosure_OnlyFollowsPublicImports() throws {
        let set = DescriptorSet(protos: [
            makeFileProto("reexported.proto"),
            makeFileProto("plain.proto", publicImports: ["reexported.proto"]),
            makeFileProto("weak.proto", publicImports: ["reexported.proto"]),
            makeFileProto(
                "main.proto",
                imports: ["plain.proto"],
                weakImports: ["weak.proto"],
                optionImports: ["option.proto"]
            ),
        ])
        let main = try XCTUnwrap(set.fileDescriptor(named: "main.proto"))
        XCTAssertEqual(main.publicImportClosure().map(\.name), ["main.proto"])

        let plain = try XCTUnwrap(set.fileDescriptor(named: "plain.proto"))
        XCTAssertEqual(plain.publicImportClosure().map(\.name), ["reexported.proto", "plain.proto"])
    }

    func testPublicImportClosure_Chain() throws {
        let set = DescriptorSet(protos: [
            makeFileProto("c.proto"),
            makeFileProto("b.proto", publicImports: ["c.proto"]),
            makeFileProto("a.proto", publicImports: ["b.proto"]),
        ])
        let a = try XCTUnwrap(set.fileDescriptor(named: "a.proto"))
        let closure = a.publicImportClosure()
        XCTAssertEqual(closure.map(\.name), ["c.proto", "b.proto", "a.proto"])
        XCTAssertTrue(closure.last === a)

        let b = try XCTUnwrap(set.fileDescriptor(named: "b.proto"))
        XCTAssertEqual(b.publicImportClosure().map(\.name), ["c.proto", "b.proto"])
    }

    func testPublicImportClosure_DeclarationOrder() throws {
        // `public_dependency` lists indices into `dependency`; the closure follows
        // the `public_dependency` order, skipping the plain import in between.
        let mainProto = try Google_Protobuf_FileDescriptorProto(
            textFormatString: """
                name: "main.proto"
                dependency: ["first.proto", "plain.proto", "second.proto", "third.proto"]
                public_dependency: [3, 0, 2]
                """
        )
        let set = DescriptorSet(protos: [
            makeFileProto("first.proto"),
            makeFileProto("hidden.proto"),
            makeFileProto("plain.proto", publicImports: ["hidden.proto"]),
            makeFileProto("second.proto"),
            makeFileProto("third.proto"),
            mainProto,
        ])
        let main = try XCTUnwrap(set.fileDescriptor(named: "main.proto"))
        XCTAssertEqual(
            main.publicImportClosure().map(\.name),
            ["third.proto", "first.proto", "second.proto", "main.proto"]
        )
    }

    func testPublicImportClosure_Diamond() throws {
        // a -> (b, c), b -> (d, e), c -> d, d -> e: every file appears once, and each
        // file comes after all of its public dependencies.
        let set = DescriptorSet(protos: [
            makeFileProto("e.proto"),
            makeFileProto("d.proto", publicImports: ["e.proto"]),
            makeFileProto("c.proto", publicImports: ["d.proto"]),
            makeFileProto("b.proto", publicImports: ["d.proto", "e.proto"]),
            makeFileProto("a.proto", publicImports: ["b.proto", "c.proto"]),
        ])
        let a = try XCTUnwrap(set.fileDescriptor(named: "a.proto"))
        XCTAssertEqual(
            a.publicImportClosure().map(\.name),
            ["e.proto", "d.proto", "b.proto", "c.proto", "a.proto"]
        )

        let c = try XCTUnwrap(set.fileDescriptor(named: "c.proto"))
        XCTAssertEqual(c.publicImportClosure().map(\.name), ["e.proto", "d.proto", "c.proto"])
    }

    private func makeFileProto(
        _ name: String,
        publicImports: [String] = [],
        imports: [String] = [],
        weakImports: [String] = [],
        optionImports: [String] = []
    ) -> Google_Protobuf_FileDescriptorProto {
        var proto = Google_Protobuf_FileDescriptorProto()
        proto.name = name
        proto.dependency = publicImports + imports + weakImports
        proto.publicDependency = publicImports.indices.map { Int32($0) }
        let weakStart = publicImports.count + imports.count
        proto.weakDependency = weakImports.indices.map { Int32(weakStart + $0) }
        proto.optionDependency = optionImports
        return proto
    }
}
