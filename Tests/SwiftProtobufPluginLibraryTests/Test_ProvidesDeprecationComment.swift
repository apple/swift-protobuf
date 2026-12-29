// Tests/SwiftProtobufPluginLibraryTests/Test_ProvidesDeprecationComment.swift - Test ProvidesDeprecationComment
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

@Suite struct Test_ProvidesDeprecationComment {
    private func makeFileDescriptor(fileDeprecated: Bool) throws -> FileDescriptor {
        let fileProto = Google_Protobuf_FileDescriptorProto.with {
            $0.name = "test.proto"
            $0.syntax = "proto2"
            if fileDeprecated {
                $0.options.deprecated = true
            }
            $0.messageType = [
                Google_Protobuf_DescriptorProto.with {
                    $0.name = "NormalMessage"
                    $0.field = [
                        Google_Protobuf_FieldDescriptorProto.with {
                            $0.name = "normal_field"
                            $0.number = 1
                            $0.label = .optional
                            $0.type = .int32
                            $0.jsonName = "normalField"
                        },
                        Google_Protobuf_FieldDescriptorProto.with {
                            $0.name = "deprecated_field"
                            $0.number = 2
                            $0.label = .optional
                            $0.type = .int32
                            $0.jsonName = "deprecatedField"
                            $0.options.deprecated = true
                        },
                    ]
                },
                Google_Protobuf_DescriptorProto.with {
                    $0.name = "DeprecatedMessage"
                    $0.options.deprecated = true
                },
            ]
            $0.enumType = [
                Google_Protobuf_EnumDescriptorProto.with {
                    $0.name = "NormalEnum"
                    $0.value = [
                        Google_Protobuf_EnumValueDescriptorProto.with {
                            $0.name = "NORMAL_VALUE"
                            $0.number = 0
                        },
                        Google_Protobuf_EnumValueDescriptorProto.with {
                            $0.name = "DEPRECATED_VALUE"
                            $0.number = 1
                            $0.options.deprecated = true
                        },
                    ]
                },
                Google_Protobuf_EnumDescriptorProto.with {
                    $0.name = "DeprecatedEnum"
                    $0.options.deprecated = true
                    $0.value = [
                        Google_Protobuf_EnumValueDescriptorProto.with {
                            $0.name = "DEPRECATED_ENUM_VALUE"
                            $0.number = 0
                        }
                    ]
                },
            ]
            $0.extension = [
                Google_Protobuf_FieldDescriptorProto.with {
                    $0.name = "normal_ext"
                    $0.number = 100
                    $0.label = .optional
                    $0.type = .int32
                    $0.jsonName = "normalExt"
                    $0.extendee = ".NormalMessage"
                },
                Google_Protobuf_FieldDescriptorProto.with {
                    $0.name = "deprecated_ext"
                    $0.number = 101
                    $0.label = .optional
                    $0.type = .int32
                    $0.jsonName = "deprecatedExt"
                    $0.extendee = ".NormalMessage"
                    $0.options.deprecated = true
                },
            ]
            $0.service = [
                Google_Protobuf_ServiceDescriptorProto.with {
                    $0.name = "NormalService"
                    $0.method = [
                        Google_Protobuf_MethodDescriptorProto.with {
                            $0.name = "NormalMethod"
                            $0.inputType = ".NormalMessage"
                            $0.outputType = ".NormalMessage"
                        },
                        Google_Protobuf_MethodDescriptorProto.with {
                            $0.name = "DeprecatedMethod"
                            $0.inputType = ".NormalMessage"
                            $0.outputType = ".NormalMessage"
                            $0.options.deprecated = true
                        },
                    ]
                },
                Google_Protobuf_ServiceDescriptorProto.with {
                    $0.name = "DeprecatedService"
                    $0.options.deprecated = true
                    $0.method = [
                        Google_Protobuf_MethodDescriptorProto.with {
                            $0.name = "DeprecatedServiceMethod"
                            $0.inputType = ".NormalMessage"
                            $0.outputType = ".NormalMessage"
                        }
                    ]
                },
            ]
        }

        let descriptorSet = DescriptorSet(protos: [fileProto])
        return try #require(descriptorSet.fileDescriptor(named: "test.proto"))
    }

    @Test func enumValueDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalEnum = try #require(normalFile.enums.first { $0.name == "NormalEnum" })
        let normalValue = try #require(normalEnum.values.first { $0.name == "NORMAL_VALUE" })
        let deprecatedValue = try #require(normalEnum.values.first { $0.name == "DEPRECATED_VALUE" })

        #expect(normalValue.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedValue.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This enum value was marked as deprecated in the .proto file.\n"
        )
        #expect(
            deprecatedValue.deprecationComment(commentPrefix: "//")
                == "// NOTE: This enum value was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let enumInDeprecatedFile = try #require(deprecatedFile.enums.first { $0.name == "NormalEnum" })
        let normalValueInDeprecatedFile = try #require(
            enumInDeprecatedFile.values.first { $0.name == "NORMAL_VALUE" }
        )
        let deprecatedValueInDeprecatedFile = try #require(
            enumInDeprecatedFile.values.first { $0.name == "DEPRECATED_VALUE" }
        )

        #expect(normalValueInDeprecatedFile.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedValueInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This enum value was marked as deprecated in the .proto file.\n"
        )
    }

    @Test func methodDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalService = try #require(normalFile.services.first { $0.name == "NormalService" })
        let normalMethod = try #require(normalService.methods.first { $0.name == "NormalMethod" })
        let deprecatedMethod = try #require(normalService.methods.first { $0.name == "DeprecatedMethod" })

        #expect(normalMethod.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedMethod.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This method was marked as deprecated in the .proto file.\n"
        )
        #expect(
            deprecatedMethod.deprecationComment(commentPrefix: "//")
                == "// NOTE: This method was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let serviceInDeprecatedFile = try #require(deprecatedFile.services.first { $0.name == "NormalService" })
        let normalMethodInDeprecatedFile = try #require(
            serviceInDeprecatedFile.methods.first { $0.name == "NormalMethod" }
        )
        let deprecatedMethodInDeprecatedFile = try #require(
            serviceInDeprecatedFile.methods.first { $0.name == "DeprecatedMethod" }
        )

        #expect(normalMethodInDeprecatedFile.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedMethodInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This method was marked as deprecated in the .proto file.\n"
        )
    }

    @Test func messageDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalMessage = try #require(normalFile.messages.first { $0.name == "NormalMessage" })
        let deprecatedMessage = try #require(normalFile.messages.first { $0.name == "DeprecatedMessage" })

        #expect(normalMessage.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedMessage.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This message was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let normalMessageInDeprecatedFile = try #require(
            deprecatedFile.messages.first { $0.name == "NormalMessage" }
        )
        let deprecatedMessageInDeprecatedFile = try #require(
            deprecatedFile.messages.first { $0.name == "DeprecatedMessage" }
        )

        #expect(
            normalMessageInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: The whole .proto file that defined this message was marked as deprecated.\n"
        )
        #expect(
            normalMessageInDeprecatedFile.deprecationComment(commentPrefix: "//")
                == "// NOTE: The whole .proto file that defined this message was marked as deprecated.\n"
        )
        #expect(
            deprecatedMessageInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This message was marked as deprecated in the .proto file.\n"
        )
    }

    @Test func enumDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalEnum = try #require(normalFile.enums.first { $0.name == "NormalEnum" })
        let deprecatedEnum = try #require(normalFile.enums.first { $0.name == "DeprecatedEnum" })

        #expect(normalEnum.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedEnum.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This enum was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let normalEnumInDeprecatedFile = try #require(deprecatedFile.enums.first { $0.name == "NormalEnum" })
        let deprecatedEnumInDeprecatedFile = try #require(
            deprecatedFile.enums.first { $0.name == "DeprecatedEnum" }
        )

        #expect(
            normalEnumInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: The whole .proto file that defined this enum was marked as deprecated.\n"
        )
        #expect(
            deprecatedEnumInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This enum was marked as deprecated in the .proto file.\n"
        )
    }

    @Test func serviceDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalService = try #require(normalFile.services.first { $0.name == "NormalService" })
        let deprecatedService = try #require(normalFile.services.first { $0.name == "DeprecatedService" })

        #expect(normalService.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedService.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This service was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let normalServiceInDeprecatedFile = try #require(
            deprecatedFile.services.first { $0.name == "NormalService" }
        )
        let deprecatedServiceInDeprecatedFile = try #require(
            deprecatedFile.services.first { $0.name == "DeprecatedService" }
        )

        #expect(
            normalServiceInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: The whole .proto file that defined this service was marked as deprecated.\n"
        )
        #expect(
            deprecatedServiceInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This service was marked as deprecated in the .proto file.\n"
        )
    }

    @Test func fieldDeprecationComment() throws {
        let normalFile = try makeFileDescriptor(fileDeprecated: false)
        let normalMessage = try #require(normalFile.messages.first { $0.name == "NormalMessage" })
        let normalField = try #require(normalMessage.fields.first { $0.name == "normal_field" })
        let deprecatedField = try #require(normalMessage.fields.first { $0.name == "deprecated_field" })
        let normalExt = try #require(normalFile.extensions.first { $0.name == "normal_ext" })
        let deprecatedExt = try #require(normalFile.extensions.first { $0.name == "deprecated_ext" })

        #expect(normalField.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedField.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This field was marked as deprecated in the .proto file.\n"
        )
        #expect(normalExt.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedExt.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This extension field was marked as deprecated in the .proto file.\n"
        )

        let deprecatedFile = try makeFileDescriptor(fileDeprecated: true)
        let messageInDeprecatedFile = try #require(deprecatedFile.messages.first { $0.name == "NormalMessage" })
        let normalFieldInDeprecatedFile = try #require(
            messageInDeprecatedFile.fields.first { $0.name == "normal_field" }
        )
        let deprecatedFieldInDeprecatedFile = try #require(
            messageInDeprecatedFile.fields.first { $0.name == "deprecated_field" }
        )
        let normalExtInDeprecatedFile = try #require(
            deprecatedFile.extensions.first { $0.name == "normal_ext" }
        )
        let deprecatedExtInDeprecatedFile = try #require(
            deprecatedFile.extensions.first { $0.name == "deprecated_ext" }
        )

        #expect(normalFieldInDeprecatedFile.deprecationComment(commentPrefix: "///") == "")
        #expect(
            deprecatedFieldInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This field was marked as deprecated in the .proto file.\n"
        )
        #expect(
            normalExtInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: The whole .proto file that defined this extension field was marked as deprecated.\n"
        )
        #expect(
            deprecatedExtInDeprecatedFile.deprecationComment(commentPrefix: "///")
                == "/// NOTE: This extension field was marked as deprecated in the .proto file.\n"
        )
    }
}
