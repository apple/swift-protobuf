// Tests/SwiftProtobufTests/Test_JSON_Extensions.swift - Exercise proto2 extensions
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Test support for Proto2 extensions in JSON
///
// -----------------------------------------------------------------------------

import Foundation
@_spi(ForGeneratedCodeOnly) import SwiftProtobuf
import XCTest

final class Test_JSON_Extensions: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllExtensions
    var extensions = SwiftProtobuf.SimpleExtensionMap()

    override func setUp() {
        // Start with all the extensions from the unittest.proto file:
        extensions = SwiftProtoTesting_Unittest_Extensions
        // Append another file's worth:
        extensions.formUnion(SwiftProtoTesting_Extend_UnittestSwiftExtension_Extensions)
        extensions.formUnion(SwiftProtoTesting_UnittestSwiftJsonExtensions_Extensions)
        // Append an array of extensions
        extensions.insert(contentsOf: [
            SwiftProtoTesting_Extensions_RepeatedExtensionGroup,
            SwiftProtoTesting_Extensions_ExtensionGroup,
        ]
        )
    }

    func test_singularValueExtension_null() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.json_value_extension]\":null}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            // A `nil` literal creates a `Value` whose kind is `nullValue`.
            o.SwiftProtoTesting_jsonValueExtension = nil
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.json_value_extension]\":null}",
            extensions: extensions
        ) {
            $0.hasSwiftProtoTesting_jsonValueExtension
                && $0.SwiftProtoTesting_jsonValueExtension.kind == .nullValue(.nullValue)
        }

        // Decoding `null` into a `Value` creates a submessage, so it counts toward the depth limit.
        var options = JSONDecodingOptions()
        options.messageDepthLimit = 1
        assertJSONDecodeFails(
            "{\"[swift_proto_testing.json_value_extension]\":null}",
            extensions: extensions,
            options: options
        )
        options.messageDepthLimit = 2
        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.json_value_extension]\":null}",
            options: options,
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_jsonValueExtension.kind == .nullValue(.nullValue)
        }
    }

    func test_singularNullValueExtension_null() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.json_null_value_extension]\":null}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_jsonNullValueExtension = .nullValue
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.json_null_value_extension]\":null}",
            extensions: extensions
        ) {
            $0.hasSwiftProtoTesting_jsonNullValueExtension
                && $0.SwiftProtoTesting_jsonNullValueExtension == .nullValue
        }
    }

    func test_repeatedValueAndNullValueExtensions_null() throws {
        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.json_repeated_value_extension]\":[null]}",
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_jsonRepeatedValueExtension == [nil]
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.json_repeated_null_value_extension]\":[null]}",
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_jsonRepeatedNullValueExtension == [.nullValue]
        }
    }

    func test_singularNonWKTExtensions_nullClears() throws {
        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.optional_int32_extension]\":null}",
            extensions: extensions
        ) {
            !$0.hasSwiftProtoTesting_optionalInt32Extension
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.optional_nested_message_extension]\":null}",
            extensions: extensions
        ) {
            !$0.hasSwiftProtoTesting_optionalNestedMessageExtension
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.optional_nested_enum_extension]\":null}",
            extensions: extensions
        ) {
            !$0.hasSwiftProtoTesting_optionalNestedEnumExtension
        }
    }

    func test_optionalInt32Extension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.optional_int32_extension]\":17}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalInt32Extension = 17
        }

        assertJSONDecodeFails(
            "{\"[swift_proto_testing.UNKNOWN_EXTENSION]\":17}",
            extensions: extensions
        )
        assertJSONDecodeFails(
            "{\"[UNKNOWN_PACKAGE.optional_int32_extension]\":17}",
            extensions: extensions
        )
        assertJSONDecodeFails(
            "{\"[swift_proto_testing.optional_int32_extension\":17}",
            extensions: extensions
        )
        assertJSONDecodeFails(
            "{\"swift_proto_testing.optional_int32_extension]\":17}",
            extensions: extensions
        )
        assertJSONDecodeFails(
            "{\"[optional_int32_extension\":17}",
            extensions: extensions
        )
        assertJSONDecodeFails(
            "{\"swift_proto_testing.optional_int32_extension\":17}",
            extensions: extensions
        )

        /* TODO: Re-enable.
        assertJSONArrayEncode(
            "[{\"[swift_proto_testing.optional_int32_extension]\":17}]",
            extensions: extensions
        ) {
            (o: inout [MessageTestType]) in
            var o1 = MessageTestType()
            o1.SwiftProtoTesting_optionalInt32Extension = 17
            o.append(o1)
        }
        */
    }

    func test_optionalMessageExtension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.optional_nested_message_extension]\":{\"bb\":12}}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalNestedMessageExtension =
                SwiftProtoTesting_TestAllTypes.NestedMessage.with {
                    $0.bb = 12
                }
        }
    }

    func test_repeatedInt32Extension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.repeated_int32_extension]\":[1,2,3,17]}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_repeatedInt32Extension = [1, 2, 3, 17]
        }
    }

    func test_repeatedMessageExtension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.repeated_nested_message_extension]\":[{\"bb\":12},{}]}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_repeatedNestedMessageExtension =
                [
                    SwiftProtoTesting_TestAllTypes.NestedMessage.with { $0.bb = 12 },
                    SwiftProtoTesting_TestAllTypes.NestedMessage(),
                ]
        }
    }

    func test_optionalEnumExtension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.optional_nested_enum_extension]\":\"BAZ\"}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_optionalNestedEnumExtension = .baz
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.optional_nested_enum_extension]\":3}",
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_optionalNestedEnumExtension == .baz
        }

        assertJSONDecodeFails(
            "{\"[swift_proto_testing.optional_nested_enum_extension]\":\"UNKNOWN\"}",
            extensions: extensions
        )
    }

    func test_repeatedEnumExtension() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.repeated_nested_enum_extension]\":[\"FOO\",\"BAR\",\"NEG\"]}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_repeatedNestedEnumExtension = [.foo, .bar, .neg]
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.repeated_nested_enum_extension]\":[1,\"BAR\",-1]}",
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_repeatedNestedEnumExtension == [.foo, .bar, .neg]
        }

        assertJSONDecodeFails(
            "{\"[swift_proto_testing.repeated_nested_enum_extension]\":[\"FOO\",\"UNKNOWN\"]}",
            extensions: extensions
        )
    }

    func test_optionalStringExtensionWithDefault() throws {
        assertJSONEncode("{\"[swift_proto_testing.default_string_extension]\":\"hi\"}", extensions: extensions) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_defaultStringExtension = "hi"
        }

        assertJSONDecodeSucceeds("{}", extensions: extensions) {
            $0.SwiftProtoTesting_defaultStringExtension == "hello"
        }
    }

    /* TODO: Re-enable.
    func test_ArrayWithExtensions() throws {
        assertJSONArrayEncode(
            "["
                + "{\"[swift_proto_testing.optional_int32_extension]\":17},"
                + "{},"
                + "{\"[swift_proto_testing.optional_double_extension]\":1.23}"
                + "]",
            extensions: extensions
        ) {
            (o: inout [MessageTestType]) in
            let o1 = MessageTestType.with {
                $0.SwiftProtoTesting_optionalInt32Extension = 17
            }
            o.append(o1)
            o.append(MessageTestType())
            let o3 = MessageTestType.with {
                $0.SwiftProtoTesting_optionalDoubleExtension = 1.23
            }
            o.append(o3)
        }
    }
    */
}

final class Test_JSON_RecursiveNested_Extensions: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_Extend_Msg1
    let extensions = SwiftProtoTesting_Extend_UnittestSwiftExtension_Extensions

    func test_nestedMessage() throws {
        assertJSONEncode(
            "{\"[swift_proto_testing.extend.a_b]\":12}",
            extensions: extensions
        ) {
            (o: inout MessageTestType) in
            o.SwiftProtoTesting_Extend_aB = 12
        }

        assertJSONDecodeSucceeds(
            "{\"[swift_proto_testing.extend.m2]\":{\"[swift_proto_testing.extend.aB]\":23}}",
            extensions: extensions
        ) {
            $0.SwiftProtoTesting_Extend_m2.SwiftProtoTesting_Extend_aB == 23
        }
    }

}

/// A repeated `google.protobuf.ListValue` extension on `TestAllExtensions` (field 9001).
private let repeatedListValueExtension = ExtensionSchema(
    schema: "\0\u{29}\u{46}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{b}\u{16}\0my_repeated_list_value",
    extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
    submessageOrEnumResolver: { .message(Google_Protobuf_ListValue.messageSchema) }
)

/// A repeated `google.protobuf.Value` extension on `TestAllExtensions` (field 9002).
private let repeatedValueExtension = ExtensionSchema(
    schema: "\0\u{2a}\u{46}\0\0\u{48}\0\0\0\0\0\u{1}\0\u{b}\u{11}\0my_repeated_value",
    extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
    submessageOrEnumResolver: { .message(Google_Protobuf_Value.messageSchema) }
)

final class Test_JSON_RepeatedWKTExtensions: XCTestCase, PBTestHelpers {
    typealias MessageTestType = SwiftProtoTesting_TestAllExtensions
    let extensions: SimpleExtensionMap = [repeatedListValueExtension, repeatedValueExtension]

    func test_repeatedListValueExtension_nullElements() throws {
        for json in [#"{"[my_repeated_list_value]":[null]}"#, #"{"[my_repeated_list_value]":[[1],null]}"#] {
            XCTAssertThrowsError(try MessageTestType(jsonString: json, extensions: extensions), json) { error in
                XCTAssertEqual((error as? SwiftProtobufError)?.code, .jsonDecodingError, json)
            }
        }

        let decoded = try MessageTestType(jsonString: #"{"[my_repeated_list_value]":[[1],[]]}"#, extensions: extensions)
        XCTAssertEqual(try decoded.jsonString(), #"{"[my_repeated_list_value]":[[1.0],[]]}"#)

        // A top-level `null` still leaves the extension unset.
        let unset = try MessageTestType(jsonString: #"{"[my_repeated_list_value]":null}"#, extensions: extensions)
        XCTAssertEqual(try unset.jsonString(), "{}")
    }

    func test_repeatedValueExtension_nullElements() throws {
        let decoded = try MessageTestType(jsonString: #"{"[my_repeated_value]":[null,1]}"#, extensions: extensions)
        XCTAssertEqual(try decoded.jsonString(), #"{"[my_repeated_value]":[null,1.0]}"#)
    }
}
