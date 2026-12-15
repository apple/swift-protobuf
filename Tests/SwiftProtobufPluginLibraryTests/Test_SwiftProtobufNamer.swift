// Tests/SwiftProtobufPluginLibraryTests/Test_SwiftProtobufNamer.swift - Test SwiftProtobufNamer.swift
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
import SwiftProtobufTestHelpers
import XCTest

final class Test_SwiftProtobufNamer: XCTestCase {

    func testEnumValueHandling_AliasNameMatches() throws {
        let txt = [
            "name: \"test.proto\"",
            "syntax: \"proto2\"",
            "enum_type {",
            "  name: \"TestEnum\"",
            "  options {",
            "     allow_alias: true",
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_FOO\"",
            "    number: 0",  // Primary
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_BAR\"",
            "    number: 1",
            "  }",
            "  value {",
            "    name: \"TESTENUM_FOO\"",
            "    number: 0",  // Alias
            "  }",
            "  value {",
            "    name: \"_FOO\"",
            "    number: 0",  // Alias
            "  }",
            "  value {",
            "    name: \"FOO\"",
            "    number: 0",  // Alias
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_ALIAS\"",
            "    number: 0",  // Alias (unique name)
            "  }",
            "}",
        ]

        let fileProto: Google_Protobuf_FileDescriptorProto
        do {
            fileProto = try Google_Protobuf_FileDescriptorProto(textFormatStrings: txt)
        } catch let e {
            XCTFail("Error: \(e)")
            return
        }

        let descriptorSet = DescriptorSet(protos: [fileProto])
        let namer =
            SwiftProtobufNamer(
                currentFile: descriptorSet.fileDescriptor(named: "test.proto")!,
                protoFileToModuleMappings: ProtoFileToModuleMappings()
            )

        let e = descriptorSet.enumDescriptor(named: "TestEnum")!
        let values = e.values
        XCTAssertEqual(values.count, 6)

        // Test relativeName(enumValue:)

        XCTAssertEqual(namer.relativeName(enumValue: values[0]), "foo")
        XCTAssertEqual(namer.relativeName(enumValue: values[1]), "bar")
        XCTAssertEqual(namer.relativeName(enumValue: values[2]), "foo")
        XCTAssertEqual(namer.relativeName(enumValue: values[3]), "foo")
        XCTAssertEqual(namer.relativeName(enumValue: values[4]), "foo")
        XCTAssertEqual(namer.relativeName(enumValue: values[5]), "alias")
    }

    func testEnumValueHandling_NameCollisions() {
        let txt = [
            "name: \"test.proto\"",
            "syntax: \"proto2\"",
            "enum_type {",
            "  name: \"TestEnum\"",
            "  value {",
            "    name: \"TEST_ENUM_FOO\"",
            "    number: 0",  // Collision
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_BAR\"",
            "    number: 1",
            "  }",
            "  value {",
            "    name: \"TESTENUM_FOO\"",
            "    number: 2",  // Collision
            "  }",
            "  value {",
            "    name: \"_FOO\"",
            "    number: -1",  // Collision - negative value
            "  }",
            "}",
        ]

        let fileProto: Google_Protobuf_FileDescriptorProto
        do {
            fileProto = try Google_Protobuf_FileDescriptorProto(textFormatStrings: txt)
        } catch let e {
            XCTFail("Error: \(e)")
            return
        }

        let descriptorSet = DescriptorSet(protos: [fileProto])
        let namer =
            SwiftProtobufNamer(
                currentFile: descriptorSet.fileDescriptor(named: "test.proto")!,
                protoFileToModuleMappings: ProtoFileToModuleMappings()
            )

        let e = descriptorSet.enumDescriptor(named: "TestEnum")!
        let values = e.values
        XCTAssertEqual(values.count, 4)

        // Test relativeName(enumValue:)

        XCTAssertEqual(namer.relativeName(enumValue: values[0]), "foo_0")
        XCTAssertEqual(namer.relativeName(enumValue: values[1]), "bar")
        XCTAssertEqual(namer.relativeName(enumValue: values[2]), "foo_2")
        XCTAssertEqual(namer.relativeName(enumValue: values[3]), "foo_n1")
    }

    func testEnumValueHandling_NameCollisionsAndAliasMatches() {
        let txt = [
            "name: \"test.proto\"",
            "syntax: \"proto2\"",
            "enum_type {",
            "  name: \"TestEnum\"",
            "  options {",
            "     allow_alias: true",
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_FOO\"",
            "    number: 0",  // Collision/Primary0
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_BAR\"",
            "    number: 1",
            "  }",
            "  value {",
            "    name: \"TESTENUM_FOO\"",
            "    number: 0",  // Alias 0
            "  }",
            "  value {",
            "    name: \"_FOO\"",
            "    number: 2",  // Collision/Primary2
            "  }",
            "  value {",
            "    name: \"FOO\"",
            "    number: 2",  // Alias 2
            "  }",
            "  value {",
            "    name: \"TEST_ENUM_ALIAS\"",
            "    number: 0",  // Alias 0 - Unique name
            "  }",
            "  value {",
            "    name: \"mumble\"",
            "    number: 1",  // Alias 1 - Collision with next alias
            "  }",
            "  value {",
            "    name: \"MUMBLE\"",
            "    number: 0",  // Alias 0 - Collision with previous alias
            "  }",
            "}",
        ]

        let fileProto: Google_Protobuf_FileDescriptorProto
        do {
            fileProto = try Google_Protobuf_FileDescriptorProto(textFormatStrings: txt)
        } catch let e {
            XCTFail("Error: \(e)")
            return
        }

        let descriptorSet = DescriptorSet(protos: [fileProto])
        let namer =
            SwiftProtobufNamer(
                currentFile: descriptorSet.fileDescriptor(named: "test.proto")!,
                protoFileToModuleMappings: ProtoFileToModuleMappings()
            )

        let e = descriptorSet.enumDescriptor(named: "TestEnum")!
        let values = e.values
        XCTAssertEqual(values.count, 8)

        // Test relativeName(enumValue:)

        XCTAssertEqual(namer.relativeName(enumValue: values[0]), "foo_0")
        XCTAssertEqual(namer.relativeName(enumValue: values[1]), "bar")
        XCTAssertEqual(namer.relativeName(enumValue: values[2]), "foo_0")
        XCTAssertEqual(namer.relativeName(enumValue: values[3]), "foo_2")
        XCTAssertEqual(namer.relativeName(enumValue: values[4]), "foo_2")
        XCTAssertEqual(namer.relativeName(enumValue: values[5]), "alias")
        XCTAssertEqual(namer.relativeName(enumValue: values[6]), "mumble_1")
        XCTAssertEqual(namer.relativeName(enumValue: values[7]), "mumble_0")
    }

    func testEnumValueHandling_UniqueAliasNameCollisions() {
        // Tests were the aliases collided in naming, but not with
        // the original.

        let txt = [
            "name: \"test.proto\"",
            "syntax: \"proto2\"",
            "enum_type {",
            "  name: \"AliasedEnum\"",
            "  options {",
            "     allow_alias: true",
            "  }",
            "  value {",
            "    name: \"ALIAS_FOO\"",
            "    number: 0",
            "  }",
            "  value {",
            "    name: \"ALIAS_BAR\"",
            "    number: 1",
            "  }",
            "  value {",
            "    name: \"ALIAS_BAZ\"",
            "    number: 2",
            "  }",
            "  value {",
            "    name: \"QUX\"",
            "    number: 2",  // short name merged with the next because they have the same value.
            "  }",
            "  value {",
            "    name: \"qux\"",
            "    number: 2",
            "  }",
            "  value {",
            "    name: \"bAz\"",
            "    number: 2",
            "  }",
            "}",
        ]

        let fileProto: Google_Protobuf_FileDescriptorProto
        do {
            fileProto = try Google_Protobuf_FileDescriptorProto(textFormatStrings: txt)
        } catch let e {
            XCTFail("Error: \(e)")
            return
        }

        let descriptorSet = DescriptorSet(protos: [fileProto])
        let namer =
            SwiftProtobufNamer(
                currentFile: descriptorSet.fileDescriptor(named: "test.proto")!,
                protoFileToModuleMappings: ProtoFileToModuleMappings()
            )

        let e = descriptorSet.enumDescriptor(named: "AliasedEnum")!
        let values = e.values
        XCTAssertEqual(values.count, 6)

        XCTAssertEqual(values[0].name, "ALIAS_FOO")
        XCTAssertEqual(values[1].name, "ALIAS_BAR")
        XCTAssertEqual(values[2].name, "ALIAS_BAZ")
        XCTAssertEqual(values[3].name, "QUX")
        XCTAssertEqual(values[4].name, "qux")
        XCTAssertEqual(values[5].name, "bAz")

        // Test relativeName(enumValue:)

        XCTAssertEqual(namer.relativeName(enumValue: values[0]), "aliasFoo")
        XCTAssertEqual(namer.relativeName(enumValue: values[1]), "aliasBar")
        XCTAssertEqual(namer.relativeName(enumValue: values[2]), "aliasBaz")
        XCTAssertEqual(namer.relativeName(enumValue: values[3]), "qux")
        XCTAssertEqual(namer.relativeName(enumValue: values[4]), "qux")
        XCTAssertEqual(namer.relativeName(enumValue: values[5]), "bAz")
    }

    private func makeNamer(
        fileName: String = "test.proto",
        textFormat: String
    ) throws -> (DescriptorSet, SwiftProtobufNamer) {
        let fileProto = try Google_Protobuf_FileDescriptorProto(textFormatString: textFormat)
        let descriptorSet = DescriptorSet(protos: [fileProto])
        let file = try XCTUnwrap(descriptorSet.fileDescriptor(named: fileName))
        let namer = SwiftProtobufNamer(currentFile: file, protoFileToModuleMappings: ProtoFileToModuleMappings())
        return (descriptorSet, namer)
    }

    private func enumValueNames(
        enumName: String = "TestEnum",
        allowAlias: Bool = false,
        values: [(String, Int32)]
    ) throws -> [String] {
        var lines = [
            "name: \"test.proto\"",
            "syntax: \"proto2\"",
            "enum_type {",
            "  name: \"\(enumName)\"",
        ]
        if allowAlias {
            lines.append("  options { allow_alias: true }")
        }
        for (name, number) in values {
            lines.append("  value { name: \"\(name)\" number: \(number) }")
        }
        lines.append("}")
        let (descriptorSet, namer) = try makeNamer(textFormat: lines.joined(separator: "\n"))
        let enumDescriptor = try XCTUnwrap(descriptorSet.enumDescriptor(named: enumName))
        return enumDescriptor.values.map { namer.relativeName(enumValue: $0) }
    }

    func testTopLevelContextualKeywordTypeNames() throws {
        let (messagesSet, messagesNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                message_type { name: "any" }
                message_type { name: "some" }
                message_type { name: "each" }
                message_type { name: "anyMessage" }
                message_type {
                  name: "Outer"
                  nested_type { name: "any" }
                  nested_type { name: "some" }
                  nested_type { name: "each" }
                }
                message_type {
                  name: "OuterEnums"
                  enum_type { name: "any" value { name: "A" number: 0 } }
                  enum_type { name: "some" value { name: "S" number: 0 } }
                  enum_type { name: "each" value { name: "E" number: 0 } }
                }
                """
        )
        for keyword in ["any", "some", "each"] {
            let topMsg = try XCTUnwrap(messagesSet.descriptor(named: keyword))
            XCTAssertEqual(messagesNamer.relativeName(message: topMsg), "\(keyword)Message")
            XCTAssertEqual(messagesNamer.fullName(message: topMsg), "\(keyword)Message")

            let nestedMsg = try XCTUnwrap(messagesSet.descriptor(named: "Outer.\(keyword)"))
            XCTAssertEqual(messagesNamer.relativeName(message: nestedMsg), keyword)
            XCTAssertEqual(messagesNamer.fullName(message: nestedMsg), "Outer.\(keyword)")

            let nestedEnum = try XCTUnwrap(messagesSet.enumDescriptor(named: "OuterEnums.\(keyword)"))
            XCTAssertEqual(messagesNamer.relativeName(enum: nestedEnum), keyword)
            XCTAssertEqual(messagesNamer.fullName(enum: nestedEnum), "OuterEnums.\(keyword)")
        }
        let anyMessage = try XCTUnwrap(messagesSet.descriptor(named: "anyMessage"))
        XCTAssertEqual(messagesNamer.relativeName(message: anyMessage), "anyMessageMessage")

        let (enumsSet, enumsNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                enum_type { name: "any" value { name: "A" number: 0 } }
                enum_type { name: "some" value { name: "S" number: 0 } }
                enum_type { name: "each" value { name: "E" number: 0 } }
                enum_type { name: "anyEnum" value { name: "AE" number: 0 } }
                """
        )
        for keyword in ["any", "some", "each"] {
            let topEnum = try XCTUnwrap(enumsSet.enumDescriptor(named: keyword))
            XCTAssertEqual(enumsNamer.relativeName(enum: topEnum), "\(keyword)Enum")
            XCTAssertEqual(enumsNamer.fullName(enum: topEnum), "\(keyword)Enum")
        }
        let anyEnum = try XCTUnwrap(enumsSet.enumDescriptor(named: "anyEnum"))
        XCTAssertEqual(enumsNamer.relativeName(enum: anyEnum), "anyEnumEnum")

        let (pkgMsgSet, pkgMsgNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                package: "pkg"
                syntax: "proto2"
                message_type { name: "any" }
                message_type { name: "some" }
                message_type { name: "each" }
                """
        )
        for keyword in ["any", "some", "each"] {
            let msg = try XCTUnwrap(pkgMsgSet.descriptor(named: "pkg.\(keyword)"))
            XCTAssertEqual(pkgMsgNamer.relativeName(message: msg), "Pkg_\(keyword)")
        }

        let (pkgEnumSet, pkgEnumNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                package: "pkg"
                syntax: "proto2"
                enum_type { name: "any" value { name: "A" number: 0 } }
                enum_type { name: "some" value { name: "S" number: 0 } }
                enum_type { name: "each" value { name: "E" number: 0 } }
                """
        )
        for keyword in ["any", "some", "each"] {
            let enumDescriptor = try XCTUnwrap(pkgEnumSet.enumDescriptor(named: "pkg.\(keyword)"))
            XCTAssertEqual(pkgEnumNamer.relativeName(enum: enumDescriptor), "Pkg_\(keyword)")
        }

        let (emptyPrefixSet, emptyPrefixNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                package: "pkg"
                syntax: "proto2"
                options { swift_prefix: "" }
                message_type { name: "any" }
                """
        )
        let emptyPrefixMsg = try XCTUnwrap(emptyPrefixSet.descriptor(named: "pkg.any"))
        XCTAssertEqual(emptyPrefixNamer.relativeName(message: emptyPrefixMsg), "anyMessage")
    }

    func testEnumValueHandling_Int32MinCollision() throws {
        let names = try enumValueNames(values: [
            ("FOO_BAR", 0),
            ("FooBar", Int32.min),
        ])
        XCTAssertEqual(names, ["fooBar_0", "fooBar_n2147483648"])
    }

    func testExtensionHasAndClearNamesStripBackticks() throws {
        let (reSet, reNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                options { swift_prefix: "re" }
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                extension {
                  name: "turn"
                  extendee: ".Extendee"
                  number: 1
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "turn"
                }
                """
        )
        let reExt = try XCTUnwrap(reSet.fileDescriptor(named: "test.proto")?.extensions.first)
        let reNames = reNamer.messagePropertyNames(extensionField: reExt)
        XCTAssertEqual(reNames.value, "`return`")
        XCTAssertEqual(reNames.has, "hasReturn")
        XCTAssertEqual(reNames.clear, "clearReturn")

        let (selfSet, selfNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                options { swift_prefix: "S" }
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                extension {
                  name: "elf"
                  extendee: ".Extendee"
                  number: 1
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "elf"
                }
                """
        )
        let selfExt = try XCTUnwrap(selfSet.fileDescriptor(named: "test.proto")?.extensions.first)
        let selfNames = selfNamer.messagePropertyNames(extensionField: selfExt)
        XCTAssertEqual(selfNames.value, "`Self`")
        XCTAssertEqual(selfNames.has, "hasSelf")
        XCTAssertEqual(selfNames.clear, "clearSelf")

        let (emptySet, emptyNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                options { swift_prefix: "" }
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                extension {
                  name: "return"
                  extendee: ".Extendee"
                  number: 1
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "return"
                }
                extension {
                  name: "has_foo"
                  extendee: ".Extendee"
                  number: 2
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "hasFoo"
                }
                """
        )
        let emptyExts = try XCTUnwrap(emptySet.fileDescriptor(named: "test.proto")?.extensions)
        let emptyReturn = emptyNamer.messagePropertyNames(extensionField: emptyExts[0])
        XCTAssertEqual(emptyReturn.value, "`return`")
        XCTAssertEqual(emptyReturn.has, "hasReturn")
        XCTAssertEqual(emptyReturn.clear, "clearReturn")

        let emptyHasFoo = emptyNamer.messagePropertyNames(extensionField: emptyExts[1])
        XCTAssertEqual(emptyHasFoo.value, "hasFoo_p")
        XCTAssertEqual(emptyHasFoo.has, "hasHasFoo_p")
        XCTAssertEqual(emptyHasFoo.clear, "clearHasFoo_p")

        // Prefixed reserved-word suffixes (`_p`) and unvalidated backticks in `swift_prefix`
        // (for direct callers outside `protoc-gen-swift`) remain intact without trapping.
        let (lowerSelfSet, lowerSelfNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                options { swift_prefix: "s" }
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                extension {
                  name: "elf"
                  extendee: ".Extendee"
                  number: 1
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "elf"
                }
                """
        )
        let lowerSelfExt = try XCTUnwrap(lowerSelfSet.fileDescriptor(named: "test.proto")?.extensions.first)
        let lowerSelfNames = lowerSelfNamer.messagePropertyNames(extensionField: lowerSelfExt)
        XCTAssertEqual(lowerSelfNames.value, "self_p")
        XCTAssertEqual(lowerSelfNames.has, "hasSelf_p")
        XCTAssertEqual(lowerSelfNames.clear, "clearSelf_p")

        let (quotedPrefixSet, quotedPrefixNamer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                options { swift_prefix: "`foo`" }
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                extension {
                  name: "bar"
                  extendee: ".Extendee"
                  number: 1
                  label: LABEL_OPTIONAL
                  type: TYPE_INT32
                  json_name: "bar"
                }
                """
        )
        let quotedPrefixExt = try XCTUnwrap(quotedPrefixSet.fileDescriptor(named: "test.proto")?.extensions.first)
        let quotedPrefixNames = quotedPrefixNamer.messagePropertyNames(extensionField: quotedPrefixExt)
        XCTAssertEqual(quotedPrefixNames.value, "`foo`bar")
        XCTAssertEqual(quotedPrefixNames.has, "has`foo`bar")
        XCTAssertEqual(quotedPrefixNames.clear, "clear`foo`bar")
    }

    func testEnumValueHandling_PostSanitizeAndPostSuffixCollisions() throws {
        // Post-sanitize collision: `RawValue` -> `rawValue_`, colliding with `RAW_VALUE_`.
        XCTAssertEqual(
            try enumValueNames(values: [("RawValue", 0), ("RAW_VALUE_", 1)]),
            ["rawValue__0", "rawValue__1"]
        )

        // Post-sanitize same-number aliases still collapse to one Swift case name.
        XCTAssertEqual(
            try enumValueNames(allowAlias: true, values: [("RawValue", 0), ("RAW_VALUE_", 0)]),
            ["rawValue_", "rawValue_"]
        )

        // Previously valid collisions on reserved enum case names preserve their single-underscore
        // suffixes and leave non-colliding siblings at `init_`.
        XCTAssertEqual(
            try enumValueNames(enumName: "E", values: [("E_INIT", 0), ("INIT", 1)]),
            ["init_0", "init_1"]
        )
        XCTAssertEqual(
            try enumValueNames(enumName: "E", values: [("E_INIT", 0), ("INIT", 1), ("INIT_", 2)]),
            ["init_0", "init_1", "init_"]
        )
        XCTAssertEqual(
            try enumValueNames(enumName: "E", values: [("INIT", 0), ("E_INIT_", 1), ("INIT_", 2)]),
            ["init_", "init__1", "init__2"]
        )
        XCTAssertEqual(
            try enumValueNames(enumName: "E", allowAlias: true, values: [("E_INIT", 0), ("INIT", 0), ("INIT_", 1)]),
            ["init__0", "init__0", "init__1"]
        )

        // Post-suffix collision preserves the non-colliding entry's natural name regardless of order.
        XCTAssertEqual(
            try enumValueNames(values: [("FOO_BAR", 0), ("FooBar", 1), ("FOO_BAR__1", 2)]),
            ["fooBar_0", "fooBar_1_", "fooBar_1"]
        )
        XCTAssertEqual(
            try enumValueNames(values: [("FOO_BAR__1", 2), ("FOO_BAR", 0), ("FooBar", 1)]),
            ["fooBar_1", "fooBar_0", "fooBar_1_"]
        )

        // Single underscore camel-cases to `fooBar1`, which does not collide with `fooBar_1`.
        XCTAssertEqual(
            try enumValueNames(values: [("FOO_BAR", 0), ("FooBar", 1), ("FOO_BAR_1", 2)]),
            ["fooBar_0", "fooBar_1", "fooBar1"]
        )

        // Chained post-suffix collision appends underscores until unique.
        XCTAssertEqual(
            try enumValueNames(values: [("FOO_BAR", 0), ("FooBar", 1), ("FOO_BAR__1", 2), ("FOO_BAR__1_", 3)]),
            ["fooBar_0", "fooBar_1__", "fooBar_1", "fooBar_1_"]
        )

        // Aliases sharing a number collapse even after post-suffix disambiguation.
        XCTAssertEqual(
            try enumValueNames(
                allowAlias: true,
                values: [("FOO_BAR", 0), ("FooBar", 1), ("foo_bar", 1), ("FOO_BAR__1", 2)]
            ),
            ["fooBar_0", "fooBar_1_", "fooBar_1_", "fooBar_1"]
        )
        XCTAssertEqual(
            try enumValueNames(
                allowAlias: true,
                values: [("FOO_BAR", 0), ("FooBar", 1), ("FOO_BAR__1", 1)]
            ),
            ["fooBar_0", "fooBar_1", "fooBar_1"]
        )

        // Quoted keyword collisions strip backticks before appending numeric suffixes.
        XCTAssertEqual(
            try enumValueNames(values: [("DEFAULT", 0), ("default", 1), ("DEFAULT__1", 2)]),
            ["default_0", "default_1_", "default_1"]
        )

        // All-underscore non-colliding case is not double-sanitized.
        XCTAssertEqual(try enumValueNames(values: [("_", 0)]), ["___"])
    }

    func testMessageScopedExtensionMetatypeNames() throws {
        let (descriptorSet, namer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                message_type {
                  name: "Extendee"
                  extension_range { start: 1 end: 100 }
                }
                message_type {
                  name: "Scope"
                  extension {
                    name: "Type"
                    extendee: ".Extendee"
                    number: 1
                    label: LABEL_OPTIONAL
                    type: TYPE_INT32
                    json_name: "Type"
                  }
                  extension {
                    name: "Protocol"
                    extendee: ".Extendee"
                    number: 2
                    label: LABEL_OPTIONAL
                    type: TYPE_INT32
                    json_name: "Protocol"
                  }
                }
                """
        )
        let scope = try XCTUnwrap(descriptorSet.descriptor(named: "Scope"))
        XCTAssertEqual(namer.relativeName(extensionField: scope.extensions[0]), "Type_")
        XCTAssertEqual(namer.fullName(extensionField: scope.extensions[0]), "Scope.Extensions.Type_")
        XCTAssertEqual(namer.relativeName(extensionField: scope.extensions[1]), "Protocol_")
        XCTAssertEqual(namer.fullName(extensionField: scope.extensions[1]), "Scope.Extensions.Protocol_")

        // `reservedEnumCases` remains unchanged.
        XCTAssertEqual(NamingUtils.sanitize(enumCaseName: "Type"), "Type")
        XCTAssertEqual(NamingUtils.sanitize(enumCaseName: "Protocol"), "Protocol")
    }

    func testPrecedencegroupKeyword() throws {
        XCTAssertTrue(swiftKeywordsUsedInDeclarations.contains("precedencegroup"))

        let (descriptorSet, namer) = try makeNamer(
            textFormat: """
                name: "test.proto"
                syntax: "proto2"
                message_type {
                  name: "Holder"
                  field {
                    name: "precedencegroup"
                    number: 1
                    label: LABEL_OPTIONAL
                    type: TYPE_INT32
                    json_name: "precedencegroup"
                  }
                  nested_type { name: "precedencegroup" }
                }
                enum_type {
                  name: "KeywordEnum"
                  value { name: "PRECEDENCEGROUP" number: 0 }
                }
                """
        )
        let holder = try XCTUnwrap(descriptorSet.descriptor(named: "Holder"))
        let fieldNames = namer.messagePropertyNames(field: holder.fields[0], prefixed: "", includeHasAndClear: true)
        XCTAssertEqual(fieldNames.name, "`precedencegroup`")
        XCTAssertEqual(fieldNames.has, "hasPrecedencegroup")
        XCTAssertEqual(fieldNames.clear, "clearPrecedencegroup")

        let nested = try XCTUnwrap(descriptorSet.descriptor(named: "Holder.precedencegroup"))
        XCTAssertEqual(namer.relativeName(message: nested), "precedencegroupMessage")

        let enumValue = try XCTUnwrap(descriptorSet.enumDescriptor(named: "KeywordEnum")?.values.first)
        XCTAssertEqual(namer.relativeName(enumValue: enumValue), "`precedencegroup`")
    }

    func testEnumValueHandling_EnumSchemaPostSanitizeCollision() throws {
        // Post-sanitize collision: `EnumSchema` -> `enumSchema_`, colliding with `ENUM_SCHEMA_`.
        XCTAssertEqual(
            try enumValueNames(values: [("EnumSchema", 0), ("ENUM_SCHEMA_", 1)]),
            ["enumSchema__0", "enumSchema__1"]
        )
        XCTAssertEqual(
            try enumValueNames(allowAlias: true, values: [("EnumSchema", 0), ("ENUM_SCHEMA_", 0)]),
            ["enumSchema_", "enumSchema_"]
        )
        // Same-candidate collision on `enumSchema` preserves single-underscore suffixes.
        XCTAssertEqual(
            try enumValueNames(values: [("ENUM_SCHEMA", 0), ("EnumSchema", 1), ("ENUM_SCHEMA_", 2)]),
            ["enumSchema_0", "enumSchema_1", "enumSchema_"]
        )
    }

}
