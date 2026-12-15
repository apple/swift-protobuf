// Tests/SwiftProtobufTests/Test_Any.swift - Verify well-known Any type
//
// Copyright (c) 2014 - 2019 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Any is tricky.  Some of the more interesting cases:
/// * Transcoding protobuf to/from JSON with or without the schema being known
/// * Any fields that contain well-known or user-defined types
/// * Any fields that contain Any fields
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_Any: XCTestCase {

    func test_Any() throws {
        var content = SwiftProtoTesting_TestAllTypes()
        content.optionalInt32 = 7

        var m = SwiftProtoTesting_TestAny()
        m.int32Value = 12
        m.anyValue = try Google_Protobuf_Any(message: content)

        // The Any holding an object can be JSON serialized
        XCTAssertNotNil(try m.jsonString())

        let encoded: [UInt8] = try m.serializedBytes()
        XCTAssertEqual(
            encoded,
            [
                8, 12, 18, 58, 10, 52, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46, 99,
                111, 109, 47, 115, 119, 105, 102, 116, 95, 112, 114, 111, 116, 111, 95, 116, 101, 115, 116, 105, 110,
                103, 46, 84, 101, 115, 116, 65, 108, 108, 84, 121, 112, 101, 115, 18, 2, 8, 7,
            ]
        )
        let decoded = try SwiftProtoTesting_TestAny(serializedBytes: encoded)
        XCTAssertEqual(decoded.anyValue.typeURL, "type.googleapis.com/swift_proto_testing.TestAllTypes")
        XCTAssertEqual(decoded.anyValue.value, Data([8, 7]))
        XCTAssertEqual(decoded.int32Value, 12)
        XCTAssertNotNil(decoded.anyValue)
        let any = decoded.anyValue
        do {
            let extracted = try SwiftProtoTesting_TestAllTypes(unpackingAny: any)
            XCTAssertEqual(extracted.optionalInt32, 7)
        } catch {
            XCTFail("Failed to unpack \(any)")
        }

        XCTAssertThrowsError(try SwiftProtoTesting_TestEmptyMessage(unpackingAny: any))
        let recoded: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(encoded, recoded)
    }

    /// The typeURL prefix should be ignored for purposes of determining the actual type.
    /// The prefix is only used for dynamically loading type data from a remote server
    /// (There are currently no such servers, and no plans to build any.)
    ///
    /// This test verifies that we can decode an Any with a different prefix
    func test_Any_different_prefix() throws {
        let encoded: [UInt8] = [
            8, 12, 18, 42, 10, 36, 88, 47, 89, 47, 115, 119, 105, 102, 116, 95, 112, 114, 111, 116, 111, 95, 116, 101,
            115, 116, 105, 110, 103, 46, 84, 101, 115, 116, 65, 108, 108, 84, 121, 112, 101, 115, 18, 2, 8, 7,
        ]
        let decoded: SwiftProtoTesting_TestAny
        do {
            decoded = try SwiftProtoTesting_TestAny(serializedBytes: encoded)
        } catch {
            XCTFail("Failed to decode \(encoded): \(error)")
            return
        }
        XCTAssertEqual(decoded.anyValue.typeURL, "X/Y/swift_proto_testing.TestAllTypes")
        XCTAssertEqual(decoded.anyValue.value, Data([8, 7]))
        XCTAssertEqual(decoded.int32Value, 12)
        XCTAssertNotNil(decoded.anyValue)
        let any = decoded.anyValue
        do {
            let extracted = try SwiftProtoTesting_TestAllTypes(unpackingAny: any)
            XCTAssertEqual(extracted.optionalInt32, 7)
        } catch {
            XCTFail("Failed to unpack \(any)")
        }

        XCTAssertThrowsError(try SwiftProtoTesting_TestEmptyMessage(unpackingAny: any))
        let recoded: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(encoded, recoded)
    }

    /// The typeURL prefix should be ignored for purposes of determining the actual type.
    /// The prefix is only used for dynamically loading type data from a remote server
    /// (There are currently no such servers, and no plans to build any.)
    ///
    /// This test verifies that we can decode an Any with an empty prefix
    func test_Any_noprefix() throws {
        let encoded: [UInt8] = [
            8, 12, 18, 39, 10, 33, 47, 115, 119, 105, 102, 116, 95, 112, 114, 111, 116, 111, 95, 116, 101, 115, 116,
            105, 110, 103, 46, 84, 101, 115, 116, 65, 108, 108, 84, 121, 112, 101, 115, 18, 2, 8, 7,
        ]
        let decoded: SwiftProtoTesting_TestAny
        do {
            decoded = try SwiftProtoTesting_TestAny(serializedBytes: encoded)
        } catch {
            XCTFail("Failed to decode \(encoded): \(error)")
            return
        }
        XCTAssertEqual(decoded.anyValue.typeURL, "/swift_proto_testing.TestAllTypes")
        XCTAssertEqual(decoded.anyValue.value, Data([8, 7]))
        XCTAssertEqual(decoded.int32Value, 12)
        XCTAssertNotNil(decoded.anyValue)
        let any = decoded.anyValue
        do {
            let extracted = try SwiftProtoTesting_TestAllTypes(unpackingAny: any)
            XCTAssertEqual(extracted.optionalInt32, 7)
        } catch {
            XCTFail("Failed to unpack \(any)")
        }

        XCTAssertThrowsError(try SwiftProtoTesting_TestEmptyMessage(unpackingAny: any))
        let recoded: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(encoded, recoded)
    }

    /// Though Google discourages this, we should be able to match and decode an Any
    /// if the typeURL holds just the type name:
    func test_Any_shortesttype() throws {
        let encoded: [UInt8] = [
            8, 12, 18, 38, 10, 32, 115, 119, 105, 102, 116, 95, 112, 114, 111, 116, 111, 95, 116, 101, 115, 116, 105,
            110, 103, 46, 84, 101, 115, 116, 65, 108, 108, 84, 121, 112, 101, 115, 18, 2, 8, 7,
        ]
        let decoded: SwiftProtoTesting_TestAny
        do {
            decoded = try SwiftProtoTesting_TestAny(serializedBytes: encoded)
        } catch {
            XCTFail("Failed to decode \(encoded): \(error)")
            return
        }
        XCTAssertEqual(decoded.anyValue.typeURL, "swift_proto_testing.TestAllTypes")
        XCTAssertEqual(decoded.anyValue.value, Data([8, 7]))
        XCTAssertEqual(decoded.int32Value, 12)
        XCTAssertNotNil(decoded.anyValue)
        let any = decoded.anyValue
        do {
            let extracted = try SwiftProtoTesting_TestAllTypes(unpackingAny: any)
            XCTAssertEqual(extracted.optionalInt32, 7)
        } catch {
            XCTFail("Failed to unpack \(any)")
        }

        XCTAssertThrowsError(try SwiftProtoTesting_TestEmptyMessage(unpackingAny: any))
        let recoded: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(encoded, recoded)
    }

    func test_Any_UserMessage() throws {
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllTypes.self)
        var content = SwiftProtoTesting_TestAllTypes()
        content.optionalInt32 = 7

        var m = SwiftProtoTesting_TestAny()
        m.int32Value = 12
        m.anyValue = try Google_Protobuf_Any(message: content)

        let encoded = try m.jsonString()
        XCTAssertEqual(
            encoded,
            "{\"int32Value\":12,\"anyValue\":{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\",\"optionalInt32\":7}}"
        )
        do {
            let decoded = try SwiftProtoTesting_TestAny(jsonString: encoded)
            XCTAssertNotNil(decoded.anyValue)
            XCTAssertEqual(Data([8, 7]), decoded.anyValue.value)
            XCTAssertEqual(decoded.int32Value, 12)
            XCTAssertNotNil(decoded.anyValue)
            let any = decoded.anyValue
            do {
                let extracted = try SwiftProtoTesting_TestAllTypes(unpackingAny: any)
                XCTAssertEqual(extracted.optionalInt32, 7)
                XCTAssertThrowsError(try SwiftProtoTesting_TestEmptyMessage(unpackingAny: any))
            } catch {
                XCTFail("Failed to unpack \(any)")
            }
            let recoded = try decoded.jsonString()
            XCTAssertEqual(encoded, recoded)
            XCTAssertEqual(
                [
                    8, 12, 18, 58, 10, 52, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 115, 119, 105, 102, 116, 95, 112, 114, 111, 116, 111, 95, 116, 101, 115, 116, 105,
                    110, 103, 46, 84, 101, 115, 116, 65, 108, 108, 84, 121, 112, 101, 115, 18, 2, 8, 7,
                ],
                try decoded.serializedBytes()
            )
        } catch {
            XCTFail("Failed to decode \(encoded)")
        }
    }

    func test_Any_UnknownUserMessage_JSON() throws {
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllTypes.self)
        let start = "{\"int32Value\":12,\"anyValue\":{\"@type\":\"type.googleapis.com/UNKNOWN\",\"optionalInt32\":7}}"
        let decoded = try SwiftProtoTesting_TestAny(jsonString: start)

        // JSON-to-JSON transcoding succeeds
        let recoded = try decoded.jsonString()
        XCTAssertEqual(recoded, start)

        let anyValue = decoded.anyValue
        XCTAssertNotNil(anyValue)
        XCTAssertEqual(anyValue.typeURL, "type.googleapis.com/UNKNOWN")
        XCTAssertEqual(anyValue.value, Data())

        XCTAssertEqual(
            anyValue.textFormatString(),
            "type_url: \"type.googleapis.com/UNKNOWN\"\n#json: \"{\\\"optionalInt32\\\":7}\"\n"
        )

        // Verify:  JSON-to-protobuf transcoding should fail here
        // since the Any does not have type information
        XCTAssertThrowsError(try decoded.serializedBytes() as [UInt8])
    }

    func test_Any_UnknownUserMessage_JSONStringValidation() throws {
        // Valid escapes, surrogate pairs, and nested containers decode and re-encode cleanly.
        let validInputs: [String] = [
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"s\":\"\"}",
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"s\":\"plain string longer than inline capacity\"}",
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"s\":\"\\\"\\\\\\/\\b\\f\\n\\r\\t\"}",
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"s\":\"\\u0000\\u0041\\u00e9\\uffff\"}",
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"s\":\"\\ud83d\\ude00\\uD834\\uDD1E\"}",
            "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"nested\":{\"k\\n\":[\"a\\\"b\",\"\\u00e9\",\"\\ud83d\\ude00\",{\"inner\":\"ok\\t!\"}]}}",
        ]
        for json in validInputs {
            let decoded = try Google_Protobuf_Any(jsonString: json)
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, json, "Round-trip mismatch for \(json)")
        }

        // Malformed escapes, broken surrogates, and unescaped C0 controls are rejected
        // in top-level values, nested arrays, nested object values, and nested object keys.
        let invalidPayloads: [String] = [
            // Malformed escapes
            "\"bad\\qescape\"",
            "\"bad\\x41hex\"",
            "\"short\\u12\"",
            "\"nonhex\\u123g\"",
            "\"upper\\U0041\"",
            // Unpaired and misordered surrogates
            "\"\\ud800\"",
            "\"\\udc00\"",
            "\"\\ude00\\ud83d\"",
            "\"\\ud800\\u0041\"",
            "\"\\ud800\\ud800\"",
            "\"\\ud800\\u123\"",
            // Unescaped C0 control characters (including immediately after backslash)
            "\"a\u{00}b\"",
            "\"a\u{01}b\"",
            "\"a\u{09}b\"",
            "\"a\u{0a}b\"",
            "\"a\u{1f}b\"",
            "\"a\\\u{01}b\"",
            "\"a\\\u{00}b\"",
            "\"a\\\\\u{01}b\"",
            // Nested array and object values
            "[\"ok\",\"bad\\q\"]",
            "[\"ok\",\"\\ud800\"]",
            "{\"inner\":\"bad\\x41\"}",
            "{\"inner\":\"a\\\u{01}b\"}",
            // Nested object keys
            "{\"bad\\q\":1}",
            "{\"\\ude00\\ud83d\":1}",
            "{\"a\u{01}b\":1}",
            "{\"a\\\u{01}b\":1}",
        ]
        for payload in invalidPayloads {
            let json = "{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":\(payload)}"
            XCTAssertThrowsError(try Google_Protobuf_Any(jsonString: json), "Expected failure for \(json)") { error in
                guard case JSONDecodingError.malformedString = error else {
                    XCTFail("Expected JSONDecodingError.malformedString for \(json), got \(error)")
                    return
                }
            }
        }

        // Valid raw UTF-8 bytes succeed via jsonUTF8Bytes.
        let validUTF8Payloads: [[UInt8]] = [
            [0xC3, 0xA9],  // é
            [0xF0, 0x9F, 0x98, 0x80],  // 😀
        ]
        for payloadBytes in validUTF8Payloads {
            var bytes = Array("{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":\"".utf8)
            bytes.append(contentsOf: payloadBytes)
            bytes.append(contentsOf: "\"}".utf8)
            let decoded = try Google_Protobuf_Any(jsonUTF8Bytes: bytes)
            XCTAssertEqual(try decoded.jsonUTF8Bytes(), bytes)
        }

        // Invalid raw UTF-8 bytes (0xFF, truncated 0xC3, UTF-8 surrogate 0xED 0xA0 0x80,
        // and invalid UTF-8 alongside a valid escape) are rejected in values, nested arrays,
        // nested object values, and nested object keys.
        let invalidUTF8Sequences: [[UInt8]] = [
            [0xFF],
            [0xC3],
            [0xED, 0xA0, 0x80],
            [UInt8(ascii: "\\"), UInt8(ascii: "n"), 0xFF],
        ]
        let utf8Containers: [(prefix: String, suffix: String)] = [
            ("{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":\"", "\"}"),
            ("{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":[\"ok\",\"", "\"]}"),
            ("{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":{\"inner\":\"", "\"}}"),
            ("{\"@type\":\"type.googleapis.com/example.Unregistered\",\"v\":{\"", "\":1}}"),
        ]
        for badBytes in invalidUTF8Sequences {
            for container in utf8Containers {
                var bytes = Array(container.prefix.utf8)
                bytes.append(contentsOf: badBytes)
                bytes.append(contentsOf: container.suffix.utf8)
                XCTAssertThrowsError(try Google_Protobuf_Any(jsonUTF8Bytes: bytes)) { error in
                    guard case JSONDecodingError.malformedString = error else {
                        XCTFail("Expected JSONDecodingError.malformedString, got \(error)")
                        return
                    }
                }
            }
        }
    }

    func test_Any_UnknownUserMessage_protobuf() throws {
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllTypes.self)
        let start: [UInt8] = [
            8, 12, 18, 33, 10, 27, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46, 99, 111,
            109, 47, 85, 78, 75, 78, 79, 87, 78, 18, 2, 8, 7,
        ]

        let decoded = try SwiftProtoTesting_TestAny(serializedBytes: start)

        // Protobuf-to-protobuf transcoding succeeds
        let recoded: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(recoded, start)

        let anyValue = decoded.anyValue
        XCTAssertNotNil(anyValue)
        XCTAssertEqual(anyValue.typeURL, "type.googleapis.com/UNKNOWN")
        XCTAssertEqual(anyValue.value, Data([8, 7]))

        XCTAssertEqual(anyValue.textFormatString(), "type_url: \"type.googleapis.com/UNKNOWN\"\nvalue: \"\\b\\007\"\n")

        // Protobuf-to-JSON transcoding fails
        XCTAssertThrowsError(try decoded.jsonString())
    }

    func test_Any_Any() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Any\",\"value\":{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":1}}}"
        let decoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
        } catch {
            XCTFail("Failed to decode \(start)")
            return
        }
        XCTAssertNotNil(decoded.optionalAny)
        let outerAny = decoded.optionalAny
        do {
            let innerAny = try Google_Protobuf_Any(unpackingAny: outerAny)
            do {
                let value = try Google_Protobuf_Int32Value(unpackingAny: innerAny)
                XCTAssertEqual(value.value, 1)
            } catch {
                XCTFail("Failed to decode innerAny")
                return
            }
        } catch {
            XCTFail("Failed to unpack outerAny \(outerAny): \(error)")
            return
        }

        let protobuf: [UInt8]
        do {
            protobuf = try decoded.serializedBytes()
        } catch {
            XCTFail("Failed to serialize \(decoded)")
            return
        }
        XCTAssertEqual(
            protobuf,
            [
                138, 19, 95, 10, 39, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46, 99,
                111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 65, 110, 121,
                18, 52, 10, 46, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46, 99, 111,
                109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 73, 110, 116, 51,
                50, 86, 97, 108, 117, 101, 18, 2, 8, 1,
            ]
        )

        let redecoded: SwiftProtoTesting_Test3_TestAllTypesProto3
        do {
            redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
        } catch {
            XCTFail("Failed to decode \(protobuf)")
            return
        }

        let json: String
        do {
            json = try redecoded.jsonString()
        } catch {
            XCTFail("Failed to recode \(redecoded)")
            return
        }
        XCTAssertEqual(json, start)

        do {
            let recoded = try decoded.jsonString()
            XCTAssertEqual(recoded, start)
        } catch {
            XCTFail("Failed to recode \(start)")
        }
    }

    func test_Any_recursive() throws {
        func nestedAny(_ i: Int) throws -> Google_Protobuf_Any {
            guard i > 0 else { return Google_Protobuf_Any() }
            return try Google_Protobuf_Any(message: nestedAny(i - 1))
        }
        let any = try nestedAny(5)
        let encoded: [UInt8] = try any.serializedBytes()
        XCTAssertEqual(encoded.count, 214)
    }

    func test_Any_deeplyNestedTranscode() throws {
        // An Any holding a message (decoded from JSON or TextFormat, or built
        // with init(message:)) used to rebuild the value bytes of every nested
        // Any once per enclosing size/write pass, roughly 4x the work per
        // level, so these took far too long to serialize at this depth.
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAny.self)
        let depth = 20
        let int32URL = "type.googleapis.com/google.protobuf.Int32Value"
        let anyURL = "type.googleapis.com/google.protobuf.Any"
        let testAnyURL = "type.googleapis.com/swift_proto_testing.TestAny"

        // Expected encodings, built from Anys that already hold bytes.
        var anyChain = Google_Protobuf_Any()
        anyChain.typeURL = int32URL
        anyChain.value = try Google_Protobuf_Int32Value(1).serializedData()
        var testAnyChain = anyChain
        for _ in 0..<depth {
            var outer = Google_Protobuf_Any()
            outer.typeURL = anyURL
            outer.value = try anyChain.serializedData()
            anyChain = outer

            var msg = SwiftProtoTesting_TestAny()
            msg.int32Value = 7
            msg.anyValue = testAnyChain
            var outerTestAny = Google_Protobuf_Any()
            outerTestAny.typeURL = testAnyURL
            outerTestAny.value = try msg.serializedData()
            testAnyChain = outerTestAny
        }
        let expectedAnyChain: [UInt8] = try anyChain.serializedBytes()
        let expectedTestAnyChain: [UInt8] = try testAnyChain.serializedBytes()

        // Any directly inside Any, decoded from JSON and from TextFormat.
        var json = "{\"@type\":\"\(int32URL)\",\"value\":1}"
        var text = "[\(int32URL)] {value: 1}"
        for _ in 0..<depth {
            json = "{\"@type\":\"\(anyURL)\",\"value\":\(json)}"
            text = "[\(anyURL)] {\(text)}"
        }
        let fromJSON = try Google_Protobuf_Any(jsonString: json)
        XCTAssertEqual(try fromJSON.serializedBytes() as [UInt8], expectedAnyChain)
        XCTAssertEqual(fromJSON.value, anyChain.value)
        let fromText = try Google_Protobuf_Any(textFormatString: text)
        XCTAssertEqual(try fromText.serializedBytes() as [UInt8], expectedAnyChain)

        // Any inside a message field inside Any, built with init(message:) and
        // round-tripped through JSON.
        var fromMessage = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(1))
        for _ in 0..<depth {
            var msg = SwiftProtoTesting_TestAny()
            msg.int32Value = 7
            msg.anyValue = fromMessage
            fromMessage = try Google_Protobuf_Any(message: msg)
        }
        XCTAssertEqual(try fromMessage.serializedBytes() as [UInt8], expectedTestAnyChain)
        let fieldsFromJSON = try Google_Protobuf_Any(jsonString: fromMessage.jsonString())
        XCTAssertEqual(try fieldsFromJSON.serializedBytes() as [UInt8], expectedTestAnyChain)
        XCTAssertEqual(fieldsFromJSON.value, testAnyChain.value)
    }

    func test_Any_topLevel_nestedTranscodeFailure() throws {
        // A top-level Any whose nested Any can't be transcoded has to throw the
        // same way it does when that Any is a field on another message.
        // `preTraverse()` only checks one level of `.contentJSON` and nothing
        // for `.message`, so this relies on the binary encoders reaching the
        // nested Any themselves.
        let anyURL = "type.googleapis.com/google.protobuf.Any"
        let unknownJSON = "{\"@type\":\"type.googleapis.com/UNKNOWN\",\"optionalInt32\":7}"

        // Nested Any is `.contentJSON` with an unregistered type, under a
        // top-level Any in `.contentJSON` state.
        let fromJSON = try Google_Protobuf_Any(jsonString: "{\"@type\":\"\(anyURL)\",\"value\":\(unknownJSON)}")
        XCTAssertThrowsError(try fromJSON.serializedBytes() as [UInt8]) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }

        // Same nested Any, but the top-level Any is in `.message` state.
        let unknown = try Google_Protobuf_Any(jsonString: unknownJSON)
        let fromMessage = try Google_Protobuf_Any(message: unknown)
        XCTAssertThrowsError(try fromMessage.serializedBytes() as [UInt8]) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }

        // Nested two levels down, so the failing Any isn't the direct payload.
        var holder = SwiftProtoTesting_TestAny()
        holder.int32Value = 7
        holder.anyValue = unknown
        let fromMessageField = try Google_Protobuf_Any(message: holder)
        XCTAssertThrowsError(try fromMessageField.serializedBytes() as [UInt8]) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }

        // Which is how it already behaved for an Any on another message.
        XCTAssertThrowsError(try holder.serializedBytes() as [UInt8]) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }
    }

    func test_Any_Duration_JSON_roundtrip() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"value\":\"99.001s\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)

            XCTAssertNotNil(decoded.optionalAny)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_Duration(unpackingAny: anyField)
                XCTAssertEqual(unpacked.seconds, 99)
                XCTAssertEqual(unpacked.nanos, 1_000_000)
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_JSONUnpackWKTDepthLimit() throws {
        let json = "{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":[[[[1]]]]}"
        var options = JSONDecodingOptions()
        options.messageDepthLimit = 4
        let decodedAny = try Google_Protobuf_Any(jsonString: json, options: options)
        XCTAssertThrowsError(try Google_Protobuf_Value(unpackingAny: decodedAny)) { error in
            if case .messageDepthLimit? = error as? JSONDecodingError {
                // Expected
            } else {
                XCTFail("Expected JSONDecodingError.messageDepthLimit, got \(error)")
            }
        }
        XCTAssertThrowsError(try decodedAny.serializedBytes() as [UInt8]) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }
    }

    func test_Any_Duration_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"value\":\"99.001s\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 54, 10, 44, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 68,
                    117, 114, 97, 116, 105, 111, 110, 18, 6, 8, 99, 16, 192, 132, 61,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Failed to redecode \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Failed to decode \(start): \(e)")
        }
    }

    private func makeSerializedNestedAnyBytes(wrappers: Int, leafValue: Int32 = 7) throws -> [UInt8] {
        var currentBytes: [UInt8] = try Google_Protobuf_Int32Value(leafValue).serializedBytes()
        var currentTypeURL = "type.googleapis.com/google.protobuf.Int32Value"
        for _ in 0..<wrappers {
            var outer = Google_Protobuf_Any()
            outer.typeURL = currentTypeURL
            outer.value = Data(currentBytes)
            currentBytes = try outer.serializedBytes()
            currentTypeURL = "type.googleapis.com/google.protobuf.Any"
        }
        return currentBytes
    }

    func test_Any_JSONTranscodeDepthLimit() throws {
        // 99 Any wrappers + 1 inner Int32Value = 100 messages total (within default limit of 100).
        let bytesAtLimit = try makeSerializedNestedAnyBytes(wrappers: 99)
        let decodedAtLimit = try Google_Protobuf_Any(serializedBytes: bytesAtLimit)
        let jsonAtLimit = try decodedAtLimit.jsonString()
        XCTAssertTrue(jsonAtLimit.contains("\"value\":7"))
        let utf8AtLimit: [UInt8] = try decodedAtLimit.jsonUTF8Bytes()
        XCTAssertEqual(String(decoding: utf8AtLimit, as: UTF8.self), jsonAtLimit)

        // 100 Any wrappers + 1 inner Int32Value = 101 messages total (exceeds default limit of 100).
        let bytesOverLimit = try makeSerializedNestedAnyBytes(wrappers: 100)
        let decodedOverLimit = try Google_Protobuf_Any(serializedBytes: bytesOverLimit)
        XCTAssertThrowsError(try decodedOverLimit.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }
        XCTAssertThrowsError(try decodedOverLimit.jsonUTF8Bytes() as [UInt8]) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }

        // Deeply nested binary Any chain also fails cleanly with anyTranscodeFailure.
        let deepBytes = try makeSerializedNestedAnyBytes(wrappers: 500)
        let decodedDeep = try Google_Protobuf_Any(serializedBytes: deepBytes)
        XCTAssertThrowsError(try decodedDeep.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }

        // In-memory composition of .message Any wrappers also enforces the depth limit.
        var composed = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(7))
        for _ in 0..<98 {
            composed = try Google_Protobuf_Any(message: composed)
        }
        // 99 Any wrappers + 1 Int32Value = 100 messages total: succeeds.
        XCTAssertNoThrow(try composed.jsonString())
        // 100 Any wrappers + 1 Int32Value = 101 messages total: throws anyTranscodeFailure.
        let composedOverLimit = try Google_Protobuf_Any(message: composed)
        XCTAssertThrowsError(try composedOverLimit.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }

        // Sibling elements in a repeated message/Any field do not accumulate depth across elements.
        var repeatedHolder = SwiftProtoTesting_Test3_TestAllTypesProto3()
        let singleAny = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(1))
        repeatedHolder.repeatedAny = Array(repeating: singleAny, count: 150)
        XCTAssertNoThrow(try repeatedHolder.jsonString())

        // Remaining depth from incoming binary decode is carried into .binary and enforced
        // during JSON transcoding and unpacking (even if the inner Any is extracted to the top level).
        var limitedBinaryOpts = BinaryDecodingOptions()
        limitedBinaryOpts.messageDepthLimit = 5
        // 4 Any wrappers + 1 Int32Value = 5 messages total (fits within messageDepthLimit = 5).
        let bytesDepth5 = try makeSerializedNestedAnyBytes(wrappers: 4)
        let decodedDepth5 = try Google_Protobuf_Any(serializedBytes: bytesDepth5, options: limitedBinaryOpts)
        XCTAssertNoThrow(try decodedDepth5.jsonString())
        // 5 Any wrappers + 1 Int32Value = 6 messages total (exceeds messageDepthLimit = 5).
        let bytesDepth6 = try makeSerializedNestedAnyBytes(wrappers: 5)
        let decodedDepth6 = try Google_Protobuf_Any(serializedBytes: bytesDepth6, options: limitedBinaryOpts)
        XCTAssertThrowsError(try decodedDepth6.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }

        // Merging into a copied Google_Protobuf_Any with a tighter depth limit does not mutate
        // the original copy's depth budget, even when only unknown fields or empty bytes are decoded.
        let sharedOriginal = try Google_Protobuf_Any(serializedBytes: bytesDepth5)
        var copyWithUnknownOnly = sharedOriginal
        var tighterBinaryOpts = BinaryDecodingOptions()
        tighterBinaryOpts.messageDepthLimit = 3
        try copyWithUnknownOnly.merge(serializedBytes: [24, 1], options: tighterBinaryOpts)
        XCTAssertThrowsError(try copyWithUnknownOnly.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }
        XCTAssertNoThrow(try sharedOriginal.jsonString())

        var parentOriginal = SwiftProtoTesting_TestAny()
        parentOriginal.anyValue = sharedOriginal
        var parentCopyWithEmptyAny = parentOriginal
        var tighterParentOpts = BinaryDecodingOptions()
        tighterParentOpts.messageDepthLimit = 4
        // Field 2 (any_value) length-delimited with 0 bytes: [18, 0].
        try parentCopyWithEmptyAny.merge(serializedBytes: [18, 0] as [UInt8], options: tighterParentOpts)
        XCTAssertThrowsError(try parentCopyWithEmptyAny.anyValue.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }
        XCTAssertNoThrow(try parentOriginal.anyValue.jsonString())
        XCTAssertNoThrow(try sharedOriginal.jsonString())
    }

    func test_Any_binaryDefaultWKT_JSON() throws {
        // A default-valued well-known type serializes to empty bytes, but an Any holding
        // those bytes still has to write the type's default JSON as "value", the same as
        // an Any holding the message does.
        func check<M: Message & Equatable>(
            _ type: M.Type,
            _ expectedValue: String,
            file: StaticString = #filePath,
            line: UInt = #line
        ) throws {
            let typeURL = "type.googleapis.com/\(M.protoMessageName)"
            let expected = "{\"@type\":\"\(typeURL)\",\"value\":\(expectedValue)}"

            var any = Google_Protobuf_Any()
            any.typeURL = typeURL
            any.value = Data()
            XCTAssertEqual(try any.jsonString(), expected, file: file, line: line)
            XCTAssertEqual(try Google_Protobuf_Any(message: M()).jsonString(), expected, file: file, line: line)

            // Also when the Any came from binary data.
            let fromBinary = try Google_Protobuf_Any(serializedBytes: try any.serializedBytes() as [UInt8])
            XCTAssertEqual(try fromBinary.jsonString(), expected, file: file, line: line)

            // And it round trips.
            let decoded = try Google_Protobuf_Any(jsonString: expected)
            XCTAssertEqual(try M(unpackingAny: decoded), M(), file: file, line: line)
            XCTAssertEqual(try decoded.jsonString(), expected, file: file, line: line)
        }
        try check(Google_Protobuf_Int32Value.self, "0")
        try check(Google_Protobuf_Int64Value.self, "\"0\"")
        try check(Google_Protobuf_UInt32Value.self, "0")
        try check(Google_Protobuf_UInt64Value.self, "\"0\"")
        try check(Google_Protobuf_FloatValue.self, "0.0")
        try check(Google_Protobuf_DoubleValue.self, "0.0")
        try check(Google_Protobuf_BoolValue.self, "false")
        try check(Google_Protobuf_StringValue.self, "\"\"")
        try check(Google_Protobuf_BytesValue.self, "\"\"")
        try check(Google_Protobuf_Duration.self, "\"0s\"")
        try check(Google_Protobuf_Timestamp.self, "\"1970-01-01T00:00:00Z\"")
        try check(Google_Protobuf_FieldMask.self, "\"\"")
        try check(Google_Protobuf_Struct.self, "{}")
        try check(Google_Protobuf_ListValue.self, "[]")
        try check(Google_Protobuf_Any.self, "{}")

        // A Value with nothing set has no JSON form, so (like C++) an Any holding one leaves
        // out "value", whether it holds the bytes or the message. On its own it still fails.
        let emptyValueJSON = "{\"@type\":\"type.googleapis.com/google.protobuf.Value\"}"
        var emptyValue = Google_Protobuf_Any()
        emptyValue.typeURL = "type.googleapis.com/google.protobuf.Value"
        emptyValue.value = Data()
        XCTAssertEqual(try emptyValue.jsonString(), emptyValueJSON)
        let emptyValueFromBinary = try Google_Protobuf_Any(serializedBytes: try emptyValue.serializedBytes() as [UInt8])
        XCTAssertEqual(try emptyValueFromBinary.jsonString(), emptyValueJSON)
        XCTAssertEqual(try Google_Protobuf_Any(message: Google_Protobuf_Value()).jsonString(), emptyValueJSON)
        XCTAssertThrowsError(try Google_Protobuf_Value().jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .missingValue)
        }

        // Empty, regular messages, and unregistered types still only write the type URL.
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllTypes.self)
        for typeURL in [
            "type.googleapis.com/google.protobuf.Empty",
            "type.googleapis.com/swift_proto_testing.TestAllTypes",
            "type.googleapis.com/SomeUnregisteredMessage",
        ] {
            var any = Google_Protobuf_Any()
            any.typeURL = typeURL
            any.value = Data()
            XCTAssertEqual(try any.jsonString(), "{\"@type\":\"\(typeURL)\"}", typeURL)
        }
        XCTAssertEqual(
            try Google_Protobuf_Any(message: Google_Protobuf_Empty()).jsonString(),
            "{\"@type\":\"type.googleapis.com/google.protobuf.Empty\"}"
        )
    }

    func test_Any_binaryDefaultWKT_JSONDepthLimit() throws {
        // A default well-known type at the bottom of a chain of binary Anys counts toward
        // the depth limit the same way a non-default one does.
        func makeChain(leafTypeURL: String, wrappers: Int) throws -> Google_Protobuf_Any {
            var currentBytes: [UInt8] = []
            var currentTypeURL = leafTypeURL
            for _ in 0..<wrappers {
                var outer = Google_Protobuf_Any()
                outer.typeURL = currentTypeURL
                outer.value = Data(currentBytes)
                currentBytes = try outer.serializedBytes()
                currentTypeURL = "type.googleapis.com/google.protobuf.Any"
            }
            return try Google_Protobuf_Any(serializedBytes: currentBytes)
        }
        for (leafTypeURL, leafValue) in [
            ("type.googleapis.com/google.protobuf.Int32Value", "0"),
            ("type.googleapis.com/google.protobuf.Duration", "\"0s\""),
            ("type.googleapis.com/google.protobuf.Any", "{}"),
        ] {
            // 99 Any wrappers + 1 default WKT = 100 messages total: succeeds.
            let atLimit = try makeChain(leafTypeURL: leafTypeURL, wrappers: 99)
            XCTAssertTrue(
                try atLimit.jsonString().contains("{\"@type\":\"\(leafTypeURL)\",\"value\":\(leafValue)}"),
                leafTypeURL
            )
            // 100 Any wrappers + 1 default WKT = 101 messages total: throws anyTranscodeFailure.
            let overLimit = try makeChain(leafTypeURL: leafTypeURL, wrappers: 100)
            XCTAssertThrowsError(try overLimit.jsonString(), leafTypeURL) { error in
                XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
            }
        }
    }

    func test_Any_TextFormatTranscodeDepthLimit() throws {
        // 99 Any wrappers + 1 Int32Value = 100 messages total (99 verbose "[...]" blocks): all levels use verbose form.
        let bytesVerbose = try makeSerializedNestedAnyBytes(wrappers: 99)
        let decodedVerbose = try Google_Protobuf_Any(serializedBytes: bytesVerbose)
        let textVerbose = decodedVerbose.textFormatString()
        XCTAssertTrue(textVerbose.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        XCTAssertFalse(textVerbose.contains("type_url:"))
        let reparsedVerbose = try Google_Protobuf_Any(textFormatString: textVerbose)
        XCTAssertEqual(reparsedVerbose.textFormatString(), textVerbose)

        // Beyond the recursion budget, textFormatString() and debugDescription fall back to raw
        // type_url and value fields so output remains bounded and round-trips through TextFormatDecoder.
        let deepBytes = try makeSerializedNestedAnyBytes(wrappers: 500)
        let decodedDeep = try Google_Protobuf_Any(serializedBytes: deepBytes)
        let textDeep = decodedDeep.textFormatString()
        XCTAssertTrue(textDeep.contains("type_url: \"type.googleapis.com/google.protobuf.Any\""))
        XCTAssertFalse(textDeep.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        XCTAssertFalse(decodedDeep.debugDescription.isEmpty)
        let reparsedDeep = try Google_Protobuf_Any(textFormatString: textDeep)
        XCTAssertEqual(reparsedDeep.textFormatString(), textDeep)

        // In-memory .message composition beyond the recursion budget also falls back to raw fields.
        var composed = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(7))
        for _ in 0..<99 {
            composed = try Google_Protobuf_Any(message: composed)
        }
        let composedText = composed.textFormatString()
        XCTAssertTrue(composedText.contains("type_url: \"type.googleapis.com/google.protobuf.Int32Value\""))
        XCTAssertFalse(composedText.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        let reparsedComposed = try Google_Protobuf_Any(textFormatString: composedText)
        XCTAssertEqual(reparsedComposed.textFormatString(), composedText)

        // Decoding a single top-level TextFormat Any with raw `type_url` and `value` carrying a
        // deep binary Any chain succeeds at decode time and is bounded when re-encoded to JSON or TextFormat.
        let innerDeepBytes = try makeSerializedNestedAnyBytes(wrappers: 499)
        let escapedInnerBytes = innerDeepBytes.map { String(format: "\\%03o", $0) }.joined()
        let rawFieldTextInput =
            "type_url: \"type.googleapis.com/google.protobuf.Any\"\nvalue: \"\(escapedInnerBytes)\"\n"
        let decodedFromRawText = try Google_Protobuf_Any(textFormatString: rawFieldTextInput)
        XCTAssertThrowsError(try decodedFromRawText.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }
        let reencodedText = decodedFromRawText.textFormatString()
        XCTAssertTrue(reencodedText.contains("type_url: \"type.googleapis.com/google.protobuf.Any\""))
        XCTAssertFalse(reencodedText.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        let reparsedFromReencodedText = try Google_Protobuf_Any(textFormatString: reencodedText)
        XCTAssertEqual(reparsedFromReencodedText.textFormatString(), reencodedText)

        // Remaining depth from incoming TextFormat decode of raw `type_url`/`value` is carried into .binary.
        var limitedTextOpts = TextFormatDecodingOptions()
        limitedTextOpts.messageDepthLimit = 4
        let innerBytes3 = try makeSerializedNestedAnyBytes(wrappers: 2)
        let escapedBytes3 = innerBytes3.map { String(format: "\\%03o", $0) }.joined()
        let rawText3 = "type_url: \"type.googleapis.com/google.protobuf.Any\"\nvalue: \"\(escapedBytes3)\"\n"
        // 1 outer Any + 2 inner Any wrappers + 1 Int32Value = 4 messages total (fits within limit = 4).
        let decodedRaw3 = try Google_Protobuf_Any(textFormatString: rawText3, options: limitedTextOpts)
        XCTAssertNoThrow(try decodedRaw3.jsonString())
        XCTAssertTrue(decodedRaw3.textFormatString().contains("[type.googleapis.com/google.protobuf.Int32Value]"))

        let innerBytes4 = try makeSerializedNestedAnyBytes(wrappers: 3)
        let escapedBytes4 = innerBytes4.map { String(format: "\\%03o", $0) }.joined()
        let rawText4 = "type_url: \"type.googleapis.com/google.protobuf.Any\"\nvalue: \"\(escapedBytes4)\"\n"
        // 1 outer Any + 3 inner Any wrappers + 1 Int32Value = 5 messages total (exceeds limit = 4).
        let decodedRaw4 = try Google_Protobuf_Any(textFormatString: rawText4, options: limitedTextOpts)
        XCTAssertThrowsError(try decodedRaw4.jsonString()) { error in
            XCTAssertEqual(error as? JSONEncodingError, .anyTranscodeFailure)
        }
        XCTAssertFalse(decodedRaw4.textFormatString().contains("[type.googleapis.com/google.protobuf.Int32Value]"))

        // JSON-decoded WKT Any (.contentJSON) at the exact textFormatString recursion limit
        // (99 Any wrappers + 1 Int32Value = 100 messages total, effectiveBudget == 1) still uses
        // the verbose "[...]" form, and falls back to `#json:` at 100 Any wrappers + 1 Int32Value.
        let jsonWKTLeaf = "{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":7}"
        var composedWithJSONWKTLeaf = try Google_Protobuf_Any(jsonString: jsonWKTLeaf)
        for _ in 0..<98 {
            composedWithJSONWKTLeaf = try Google_Protobuf_Any(message: composedWithJSONWKTLeaf)
        }
        let textWithJSONWKTLeafAtLimit = composedWithJSONWKTLeaf.textFormatString()
        XCTAssertTrue(textWithJSONWKTLeafAtLimit.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        XCTAssertFalse(textWithJSONWKTLeafAtLimit.contains("#json:"))

        let composedWithJSONWKTLeafOverLimit = try Google_Protobuf_Any(message: composedWithJSONWKTLeaf)
        let textWithJSONWKTLeafOverLimit = composedWithJSONWKTLeafOverLimit.textFormatString()
        XCTAssertFalse(textWithJSONWKTLeafOverLimit.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        XCTAssertTrue(textWithJSONWKTLeafOverLimit.contains("#json:"))

        // A chain of 99 nested JSON-decoded Any wrappers around Int32Value (100 messages total)
        // also uses verbose form all the way down to the leaf WKT.
        var nestedJSONString = jsonWKTLeaf
        for _ in 0..<98 {
            nestedJSONString =
                "{\"@type\":\"type.googleapis.com/google.protobuf.Any\",\"value\":\(nestedJSONString)}"
        }
        let decodedNestedJSONAtLimit = try Google_Protobuf_Any(jsonString: nestedJSONString)
        let textNestedJSONAtLimit = decodedNestedJSONAtLimit.textFormatString()
        XCTAssertTrue(textNestedJSONAtLimit.contains("[type.googleapis.com/google.protobuf.Int32Value]"))
        XCTAssertFalse(textNestedJSONAtLimit.contains("#json:"))

        // Remaining depth from incoming JSON decode of a WKT Any is carried into .contentJSON:
        // 1 Any + 1 Int32Value = 2 messages total succeeds with messageDepthLimit = 2 and
        // falls back to `#json:` with messageDepthLimit = 1.
        var jsonOpts2 = JSONDecodingOptions()
        jsonOpts2.messageDepthLimit = 2
        let decodedJSONLimit2 = try Google_Protobuf_Any(jsonString: jsonWKTLeaf, options: jsonOpts2)
        XCTAssertTrue(
            decodedJSONLimit2.textFormatString().contains("[type.googleapis.com/google.protobuf.Int32Value]")
        )
        XCTAssertFalse(decodedJSONLimit2.textFormatString().contains("#json:"))

        var jsonOpts1 = JSONDecodingOptions()
        jsonOpts1.messageDepthLimit = 1
        let decodedJSONLimit1 = try Google_Protobuf_Any(jsonString: jsonWKTLeaf, options: jsonOpts1)
        XCTAssertFalse(
            decodedJSONLimit1.textFormatString().contains("[type.googleapis.com/google.protobuf.Int32Value]")
        )
        XCTAssertTrue(decodedJSONLimit1.textFormatString().contains("#json:"))
    }

    func test_Any_FieldMask_JSON_roundtrip() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.FieldMask\",\"value\":\"foo,bar.bazQuux\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            XCTAssertNotNil(decoded.optionalAny)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_FieldMask(unpackingAny: anyField)
                XCTAssertEqual(unpacked.paths, ["foo", "bar.baz_quux"])
            } catch {
                XCTFail("Failed to unpack anyField \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_FieldMask_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.FieldMask\",\"value\":\"foo,bar.bazQuux\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 68, 10, 45, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 70,
                    105, 101, 108, 100, 77, 97, 115, 107, 18, 19, 10, 3, 102, 111, 111, 10, 12, 98, 97, 114, 46, 98, 97,
                    122, 95, 113, 117, 117, 120,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Failed to redecode \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Failed to decode \(start): \(e)")
        }
    }

    func test_Any_Int32Value_JSON_roundtrip() throws {
        let start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":1}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            XCTAssertNotNil(decoded.optionalAny)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_Int32Value(unpackingAny: anyField)
                XCTAssertEqual(unpacked.value, 1)
            } catch {
                XCTFail("failed to unpack \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_Int32Value_transcode() throws {
        let start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":1}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 52, 10, 46, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 73,
                    110, 116, 51, 50, 86, 97, 108, 117, 101, 18, 2, 8, 1,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Failed to redecode \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Failed to decode \(start): \(e)")
        }
    }

    // TODO: Test remaining XxxValue types

    func test_Any_Struct_JSON_roundtrip() throws {
        let start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Struct\",\"value\":{\"foo\":1}}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            XCTAssertNotNil(decoded.optionalAny)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_Struct(unpackingAny: anyField)
                XCTAssertEqual(unpacked.fields["foo"], Google_Protobuf_Value(numberValue: 1))
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_Struct_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Struct\",\"value\":{\"foo\":1.0}}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 64, 10, 42, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 83,
                    116, 114, 117, 99, 116, 18, 18, 10, 16, 10, 3, 102, 111, 111, 18, 9, 17, 0, 0, 0, 0, 0, 0, 240, 63,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Redecode failed for \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Redecode failed for \(start): \(e)")
        }
    }

    func test_Any_Timestamp_JSON_roundtrip() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Timestamp\",\"value\":\"1970-01-01T00:00:01Z\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            XCTAssertNotNil(decoded.optionalAny)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_Timestamp(unpackingAny: anyField)
                XCTAssertEqual(unpacked.seconds, 1)
                XCTAssertEqual(unpacked.nanos, 0)
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_Timestamp_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Timestamp\",\"value\":\"1970-01-01T00:00:01.000000001Z\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 53, 10, 45, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 84,
                    105, 109, 101, 115, 116, 97, 109, 112, 18, 4, 8, 1, 16, 1,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Decode failed for \(start): \(e)")
            }
        } catch let e {
            XCTFail("Decode failed for \(start): \(e)")
        }
    }

    func test_Any_ListValue_JSON_roundtrip() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.ListValue\",\"value\":[\"foo\",1]}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let anyField = decoded.optionalAny
            do {
                let unpacked = try Google_Protobuf_ListValue(unpackingAny: anyField)
                XCTAssertEqual(
                    unpacked.values,
                    [Google_Protobuf_Value(stringValue: "foo"), Google_Protobuf_Value(numberValue: 1)]
                )
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded = try decoded.jsonString()
            XCTAssertEqual(encoded, start)
        } catch {
            XCTFail("Failed to decode \(start)")
        }
    }

    func test_Any_ListValue_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.ListValue\",\"value\":[1.0,\"abc\"]}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 67, 10, 45, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 76,
                    105, 115, 116, 86, 97, 108, 117, 101, 18, 18, 10, 9, 17, 0, 0, 0, 0, 0, 0, 240, 63, 10, 5, 26, 3,
                    97, 98, 99,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Redecode failed for \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Decode failed for \(start): \(e)")
        }
    }

    func test_Any_Value_struct_JSON_roundtrip() throws {
        // Value holding a JSON Struct
        let start1 = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":{\"foo\":1}}}"
        do {
            let decoded1 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start1)
            XCTAssertNotNil(decoded1.optionalAny)
            let anyField = decoded1.optionalAny
            XCTAssertThrowsError(try Google_Protobuf_Struct(unpackingAny: anyField))
            do {
                let unpacked = try Google_Protobuf_Value(unpackingAny: anyField)
                XCTAssertEqual(unpacked.structValue.fields["foo"], Google_Protobuf_Value(numberValue: 1))
            } catch {
                XCTFail("failed to unpack \(anyField)")
            }

            let encoded1 = try decoded1.jsonString()
            XCTAssertEqual(encoded1, start1)
        } catch {
            XCTFail("Failed to decode \(start1)")
        }
    }

    func test_Any_Value_struct_transcode() throws {
        let start =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":{\"foo\":1.0}}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 65, 10, 41, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 86,
                    97, 108, 117, 101, 18, 20, 42, 18, 10, 16, 10, 3, 102, 111, 111, 18, 9, 17, 0, 0, 0, 0, 0, 0, 240,
                    63,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch let e {
                XCTFail("Decode failed for \(protobuf): \(e)")
            }
        } catch let e {
            XCTFail("Decode failed for \(start): \(e)")
        }
    }

    func test_Any_Value_int_JSON_roundtrip() throws {
        // Value holding an Int
        let start2 = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":1}}"
        do {
            let decoded2 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start2)
            XCTAssertNotNil(decoded2.optionalAny)
            let anyField = decoded2.optionalAny
            XCTAssertThrowsError(try Google_Protobuf_Struct(unpackingAny: anyField))
            do {
                let unpacked = try Google_Protobuf_Value(unpackingAny: anyField)
                XCTAssertEqual(unpacked.numberValue, 1)
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded2 = try decoded2.jsonString()
            XCTAssertEqual(encoded2, start2)
        } catch let e {
            XCTFail("Failed to decode \(start2): \(e)")
        }
    }

    func test_Any_Value_int_transcode() throws {
        let start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":1.0}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 54, 10, 41, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 86,
                    97, 108, 117, 101, 18, 9, 17, 0, 0, 0, 0, 0, 0, 240, 63,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch {
                XCTFail("Redecode failed for \(protobuf)")
            }
        } catch {
            XCTFail("Decode failed for \(start)")
        }
    }

    func test_Any_Value_string_JSON_roundtrip() throws {
        // Value holding a String
        let start3 = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":\"abc\"}}"
        do {
            let decoded3 = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start3)
            let anyField = decoded3.optionalAny
            XCTAssertThrowsError(try Google_Protobuf_Struct(unpackingAny: anyField))
            do {
                let unpacked = try Google_Protobuf_Value(unpackingAny: anyField)
                XCTAssertEqual(unpacked.stringValue, "abc")
            } catch {
                XCTFail("Failed to unpack \(anyField)")
            }

            let encoded3 = try decoded3.jsonString()
            XCTAssertEqual(encoded3, start3)
        } catch {
            XCTFail("Failed to decode \(start3)")
        }
    }

    func test_Any_Value_string_transcode() throws {
        let start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Value\",\"value\":\"abc\"}}"
        do {
            let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
            let protobuf: [UInt8] = try decoded.serializedBytes()
            XCTAssertEqual(
                protobuf,
                [
                    138, 19, 50, 10, 41, 116, 121, 112, 101, 46, 103, 111, 111, 103, 108, 101, 97, 112, 105, 115, 46,
                    99, 111, 109, 47, 103, 111, 111, 103, 108, 101, 46, 112, 114, 111, 116, 111, 98, 117, 102, 46, 86,
                    97, 108, 117, 101, 18, 5, 26, 3, 97, 98, 99,
                ]
            )
            do {
                let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
                let json = try redecoded.jsonString()
                XCTAssertEqual(json, start)
            } catch {
                XCTFail("Redecode failed for \(protobuf)")
            }
        } catch {
            XCTFail("Decode failed for \(start)")
        }
    }

    func test_Any_OddTypeURL_FromValue() throws {
        var msg = SwiftProtoTesting_Test3_TestAllTypesProto3()
        msg.optionalAny.value = Data([0x1a, 0x03, 0x61, 0x62, 0x63])
        msg.optionalAny.typeURL = "Odd\nType\" prefix/google.protobuf.Value"
        let newJSON = try msg.jsonString()
        XCTAssertEqual(
            newJSON,
            "{\"optionalAny\":{\"@type\":\"Odd\\nType\\\" prefix/google.protobuf.Value\",\"value\":\"abc\"}}"
        )
    }

    func test_Any_OddTypeURL_FromMessage() throws {
        let valueMsg = Google_Protobuf_Value.with {
            $0.stringValue = "abc"
        }
        var msg = SwiftProtoTesting_Test3_TestAllTypesProto3()
        msg.optionalAny = try Google_Protobuf_Any(message: valueMsg, typePrefix: "Odd\nPrefix\"")
        let newJSON = try msg.jsonString()
        XCTAssertEqual(
            newJSON,
            "{\"optionalAny\":{\"@type\":\"Odd\\nPrefix\\\"/google.protobuf.Value\",\"value\":\"abc\"}}"
        )
    }

    func test_Any_OddTypeURL_TextFormat() throws {
        // The verbose text form writes the type URL unquoted inside "[...]", so a URL
        // that would end the name early must use the type_url/value fields instead.
        let url =
            "x/google.protobuf.Int32Value] {} } int32_value: 666 any_value { [type.googleapis.com/google.protobuf.Int32Value"
        let expected = "any_value {\n  type_url: \"\(url)\"\n  value: \"\\b\\007\"\n}\n"

        var msg = SwiftProtoTesting_TestAny()
        msg.anyValue.typeURL = url
        msg.anyValue.value = Data([8, 7])
        let fromBinary = try SwiftProtoTesting_TestAny(serializedBytes: try msg.serializedBytes() as [UInt8])
        XCTAssertEqual(fromBinary.textFormatString(), expected)
        let redecoded = try SwiftProtoTesting_TestAny(textFormatString: fromBinary.textFormatString())
        XCTAssertEqual(redecoded.int32Value, 0)
        XCTAssertEqual(redecoded, fromBinary)

        let fromJSON = try SwiftProtoTesting_TestAny(jsonString: "{\"anyValue\":{\"@type\":\"\(url)\",\"value\":7}}")
        let redecodedJSON = try SwiftProtoTesting_TestAny(textFormatString: fromJSON.textFormatString())
        XCTAssertEqual(redecodedJSON.int32Value, 0)
        XCTAssertEqual(redecodedJSON.anyValue.typeURL, url)

        var packed = SwiftProtoTesting_TestAny()
        packed.anyValue = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(7))
        packed.anyValue.typeURL = url
        XCTAssertEqual(packed.textFormatString(), expected)

        // URLs the parser accepts as written still use the verbose form.
        msg.anyValue.typeURL = "example.com/a%2Fb/google.protobuf.Int32Value"
        XCTAssertEqual(
            msg.textFormatString(),
            "any_value {\n  [example.com/a%2Fb/google.protobuf.Int32Value] {\n    value: 7\n  }\n}\n"
        )
        let reparsed = try SwiftProtoTesting_TestAny(textFormatString: msg.textFormatString())
        XCTAssertEqual(reparsed.anyValue.typeURL, msg.anyValue.typeURL)
    }

    func test_Any_JSON_Extensions() throws {
        var content = SwiftProtoTesting_TestAllExtensions()
        content.SwiftProtoTesting_optionalInt32Extension = 17

        var msg = SwiftProtoTesting_TestAny()
        msg.anyValue = try Google_Protobuf_Any(message: content)

        let json = try msg.jsonString()
        XCTAssertEqual(
            json,
            "{\"anyValue\":{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllExtensions\",\"[swift_proto_testing.optional_int32_extension]\":17}}"
        )

        // Decode the outer message without any extension knowledge
        let decoded = try SwiftProtoTesting_TestAny(jsonString: json)
        // Decoding the inner content fails without extension info
        XCTAssertThrowsError(try SwiftProtoTesting_TestAllExtensions(unpackingAny: decoded.anyValue))
        // Succeeds if you do provide extension info
        let decodedContent = try SwiftProtoTesting_TestAllExtensions(
            unpackingAny: decoded.anyValue,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        XCTAssertEqual(content, decodedContent)

        // Transcoding should fail without extension info
        XCTAssertThrowsError(try decoded.serializedBytes() as [UInt8])

        // Decode the outer message with extension information
        let decodedWithExtensions = try SwiftProtoTesting_TestAny(
            jsonString: json,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        // Still fails; the Any doesn't record extensions that were in effect when the outer Any was decoded
        XCTAssertThrowsError(try SwiftProtoTesting_TestAllExtensions(unpackingAny: decodedWithExtensions.anyValue))
        let decodedWithExtensionsContent = try SwiftProtoTesting_TestAllExtensions(
            unpackingAny: decodedWithExtensions.anyValue,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        XCTAssertEqual(content, decodedWithExtensionsContent)

        XCTAssertTrue(Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllExtensions.self))
        // Throws because the extensions can't be implicitly transcoded
        XCTAssertThrowsError(try decodedWithExtensions.serializedBytes() as [UInt8])
    }

    func test_Any_WKT_UnknownFields() throws {
        let testcases = [
            // unknown field before value
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"fred\":1,\"value\":\"99.001s\"}}",
            // unknown field after value
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"value\":\"99.001s\",\"fred\":1}}",
        ]
        for json in testcases {
            for ignoreUnknown in [false, true] {
                var options = JSONDecodingOptions()
                options.ignoreUnknownFields = ignoreUnknown
                // This may appear a little odd, since Any lazy parses, this will
                // always succeed because the Any isn't decoded until requested.
                let decoded = try! SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json, options: options)

                XCTAssertNotNil(decoded.optionalAny)
                let anyField = decoded.optionalAny
                do {
                    let unpacked = try Google_Protobuf_Duration(unpackingAny: anyField)
                    XCTAssertTrue(ignoreUnknown)  // Should have throw if not ignoring unknowns.
                    XCTAssertEqual(unpacked.seconds, 99)
                    XCTAssertEqual(unpacked.nanos, 1_000_000)
                } catch {
                    XCTAssertTrue(!ignoreUnknown)
                }

                // The extra field should still be there.
                let encoded = try decoded.jsonString()
                XCTAssertEqual(encoded, json)
            }
        }
    }

    func test_Any_WKT_OmittedValue() throws {
        func check<M: Message & Equatable>(
            _ type: M.Type,
            typeURL: String,
            file: StaticString = #filePath,
            line: UInt = #line
        ) throws {
            let json = "{\"@type\":\"\(typeURL)\"}"
            let decoded = try Google_Protobuf_Any(jsonString: json)
            XCTAssertEqual(try M(unpackingAny: decoded), M(), file: file, line: line)

            // Transcoding to binary must also work, producing an Any with no value.
            let bytes: [UInt8] = try decoded.serializedBytes()
            let redecoded = try Google_Protobuf_Any(serializedBytes: bytes)
            XCTAssertEqual(redecoded.typeURL, typeURL, file: file, line: line)
            XCTAssertTrue(redecoded.value.isEmpty, file: file, line: line)
            XCTAssertEqual(try M(unpackingAny: redecoded), M(), file: file, line: line)
        }

        try check(Google_Protobuf_Value.self, typeURL: "type.googleapis.com/google.protobuf.Value")
        try check(Google_Protobuf_Int32Value.self, typeURL: "type.googleapis.com/google.protobuf.Int32Value")
        try check(Google_Protobuf_Duration.self, typeURL: "type.googleapis.com/google.protobuf.Duration")
        try check(Google_Protobuf_Timestamp.self, typeURL: "type.googleapis.com/google.protobuf.Timestamp")
        try check(Google_Protobuf_Struct.self, typeURL: "type.googleapis.com/google.protobuf.Struct")
        try check(Google_Protobuf_ListValue.self, typeURL: "type.googleapis.com/google.protobuf.ListValue")
        try check(Google_Protobuf_FieldMask.self, typeURL: "type.googleapis.com/google.protobuf.FieldMask")
        try check(Google_Protobuf_Any.self, typeURL: "type.googleapis.com/google.protobuf.Any")

        // An empty Value is a Value with no kind set.
        let decodedValue = try Google_Protobuf_Any(
            jsonString: "{\"@type\":\"type.googleapis.com/google.protobuf.Value\"}"
        )
        XCTAssertNil(try Google_Protobuf_Value(unpackingAny: decodedValue).kind)
    }

    func test_Any_WKT_OmittedValueWithUnknownFields() throws {
        let testcases = [
            "{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"fred\":1}",
            "{\"fred\":1,\"@type\":\"type.googleapis.com/google.protobuf.Duration\"}",
        ]
        for json in testcases {
            for ignoreUnknown in [false, true] {
                var options = JSONDecodingOptions()
                options.ignoreUnknownFields = ignoreUnknown
                let decoded = try Google_Protobuf_Any(jsonString: json, options: options)
                if ignoreUnknown {
                    XCTAssertEqual(try Google_Protobuf_Duration(unpackingAny: decoded), Google_Protobuf_Duration())
                    let bytes: [UInt8] = try decoded.serializedBytes()
                    let redecoded = try Google_Protobuf_Any(serializedBytes: bytes)
                    XCTAssertEqual(redecoded.typeURL, "type.googleapis.com/google.protobuf.Duration")
                    XCTAssertTrue(redecoded.value.isEmpty)
                } else {
                    XCTAssertThrowsError(try Google_Protobuf_Duration(unpackingAny: decoded)) { error in
                        XCTAssertEqual(error as? AnyUnpackError, .malformedWellKnownTypeJSON, json)
                    }
                }
            }
        }
    }

    func test_Any_WKT_DuplicateValue() throws {
        let testcases = [
            "{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"value\":\"1s\",\"value\":\"2s\"}",
            "{\"@type\":\"type.googleapis.com/google.protobuf.Duration\",\"value\":\"1s\",\"fred\":1,\"value\":\"2s\"}",
        ]
        for json in testcases {
            for ignoreUnknown in [false, true] {
                var options = JSONDecodingOptions()
                options.ignoreUnknownFields = ignoreUnknown
                let decoded = try Google_Protobuf_Any(jsonString: json, options: options)
                XCTAssertThrowsError(try Google_Protobuf_Duration(unpackingAny: decoded)) { error in
                    XCTAssertEqual(error as? AnyUnpackError, .malformedWellKnownTypeJSON, json)
                }
            }
        }
    }

    func test_Any_WKT_OmittedValueDepthLimit() throws {
        let json = "{\"@type\":\"type.googleapis.com/google.protobuf.Duration\"}"
        var options = JSONDecodingOptions()
        options.messageDepthLimit = 1
        let decoded = try Google_Protobuf_Any(jsonString: json, options: options)
        XCTAssertThrowsError(try Google_Protobuf_Duration(unpackingAny: decoded)) { error in
            if case .messageDepthLimit? = error as? JSONDecodingError {
                // Expected
            } else {
                XCTFail("Expected JSONDecodingError.messageDepthLimit, got \(error)")
            }
        }
    }

    func test_Any_empty() throws {
        let start = "{\"optionalAny\":{}}"
        let decoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
        let protobuf: [UInt8] = try decoded.serializedBytes()
        XCTAssertEqual(protobuf, [138, 19, 0])
        let redecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(serializedBytes: protobuf)
        let retext = redecoded.textFormatString()
        XCTAssertEqual(retext, "optional_any {\n}\n")
        let reredecoded = try SwiftProtoTesting_Test3_TestAllTypesProto3(textFormatString: retext)
        let rejson = try reredecoded.jsonString()
        XCTAssertEqual(rejson, start)
    }

    func test_Any_typeURLValidations() throws {
        // Upstream most langauges end up validating the type_url during encoding as well
        // as during decoding. Basically to do things, they end up looking up the type
        // in their global registries to use reflection to do things. SwiftProtobuf doesn't
        // have a registry we can rely on being complete. So instead during encoding we
        // do the most basic of checks. These tests help ensure those checks are working as
        // expected.
        //
        // The inspiration for the tests and the errors comes from editing upstream's
        // json_test.cc and observing a few things:
        //
        // TEST_P(JsonTest, HackingTypeURLs) {
        //   google::protobuf::Any any;
        //   any.set_type_url("not_valid");
        //   // INVALID_ARGUMENT: @type must contain at least one / and a nonempty host; got: not_valid
        //   EXPECT_THAT(ToJson(any), StatusIs(absl::StatusCode::kInvalidArgument));
        //
        //   // This works because the message counts as empty
        //   any.set_type_url("type.googleapis.com/proto3.TestMessage");
        //   EXPECT_THAT(ToJson(any),
        //               IsOkAndHolds(R"({"@type":"type.googleapis.com/proto3.TestMessage"})"));
        //   INVALID_ARGUMENT: @type must contain at least one / and a nonempty host; got:
        //
        //   EXPECT_THAT(ToProto<google::protobuf::Any>(R"json(
        //     {
        //       "@type": ""
        //     }
        //   )json"),
        //               StatusIs(absl::StatusCode::kInvalidArgument));
        // }
        //
        // TEST_P(JsonTest, HackingValues) {
        //   google::protobuf::Any any;
        //   any.set_value("abc");
        //   std::string blob = any.SerializeAsString();
        //   EXPECT_FALSE(blob.empty());  // It didn't fail to serialize
        //   // INVALID_ARGUMENT: broken Any: missing type URL
        //   EXPECT_THAT(ToJson(any), StatusIs(absl::StatusCode::kInvalidArgument));
        //
        //   // INVALID_ARGUMENT: invalid JSON  in  google.protobuf.Any,  near 2:5 (offset 5):   in legacy   mode,   missing @type in Any  is  only  allowed for an   empty object
        //   EXPECT_THAT(ToProto<google::protobuf::Any>(R"json(
        //     {
        //       "value": "abc"
        //     }
        //   )json"),
        //               StatusIs(absl::StatusCode::kInvalidArgument));
        // }

        // ---- With a binary protobuf data in the backing store:

        do {
            // No payload, no type_url
            var any = Google_Protobuf_Any()
            any.value = Data()
            XCTAssertEqual(try any.jsonString(), "{}")
            // No payload, valid type_url
            any.typeURL = "type.googleapis.com/SomeMessage"
            XCTAssertEqual(
                try any.jsonString(),
                "{\"@type\":\"type.googleapis.com/SomeMessage\"}"
            )
            // No payload, invalid type url.
            any.typeURL = "not_valid"
            XCTAssertThrowsError(
                try any.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }

            // Has payload, no type_url
            any = Google_Protobuf_Any()
            any.value = Data([8, 1])  // SwiftProtoTesting_TestAllTypes.optionalInt32 = 1
            XCTAssertThrowsError(
                try any.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.emptyAnyTypeURL()
                    )
                )
            }
            // Has payload, valid type_url (gets lazy decoded)
            Google_Protobuf_Any.register(messageType: SwiftProtoTesting_TestAllTypes.self)
            any.typeURL = "type.googleapis.com/swift_proto_testing.TestAllTypes"
            XCTAssertEqual(
                try any.jsonString(),
                "{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\",\"optionalInt32\":1}"
            )
            // Has payload, invalid type url.
            any.typeURL = "not_valid"
            XCTAssertThrowsError(
                try any.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
        }

        // ---- With a message in the backing store:

        do {
            var content = SwiftProtoTesting_TestAllTypes()
            var anyEmpty = try Google_Protobuf_Any(message: content)
            content.optionalInt32 = 17
            var anyNonEmpty = try Google_Protobuf_Any(message: content)

            // Valid
            XCTAssertEqual(
                try anyEmpty.jsonString(),
                "{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\"}"
            )
            XCTAssertEqual(
                try anyNonEmpty.jsonString(),
                "{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\",\"optionalInt32\":17}"
            )
            // Blank type url, will get defaulted again.
            anyEmpty.typeURL = ""
            anyNonEmpty.typeURL = ""
            XCTAssertEqual(
                try anyEmpty.jsonString(),
                "{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\"}"
            )
            XCTAssertEqual(
                try anyNonEmpty.jsonString(),
                "{\"@type\":\"type.googleapis.com/swift_proto_testing.TestAllTypes\",\"optionalInt32\":17}"
            )
            // Invalid type url, will error
            anyEmpty.typeURL = "not_valid"
            anyNonEmpty.typeURL = "not_valid"
            XCTAssertThrowsError(
                try anyEmpty.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
            XCTAssertThrowsError(
                try anyNonEmpty.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
        }

        // ---- With json data in the backing store:

        do {
            // Empty, round trips.
            var json = "{}"
            var any = try Google_Protobuf_Any(jsonString: json)
            XCTAssertEqual(json, try any.jsonString())
            // Empty with valid type_url, round trips
            json = "{\"@type\":\"type.googleapis.com/SomeMessage\"}"
            any = try Google_Protobuf_Any(jsonString: json)
            XCTAssertEqual(json, try any.jsonString())
            // Empty with invalid type_url
            XCTAssertThrowsError(
                try Google_Protobuf_Any(jsonString: "{\"@type\":\"not_valid\"}")
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
            // Empty, override with valid type_url, round trips
            json = "{\"@type\":\"type.googleapis.com/SomeMessage\"}"
            any = try Google_Protobuf_Any(jsonString: json)
            any.typeURL = "type.googleapis.com/AnotherMessage"
            XCTAssertEqual("{\"@type\":\"type.googleapis.com/AnotherMessage\"}", try any.jsonString())
            // Empty, override with invalid type_url
            any = try Google_Protobuf_Any(jsonString: json)
            any.typeURL = "not_valid"
            XCTAssertThrowsError(
                try any.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
            // Field but no type_url won't even decode.
            XCTAssertThrowsError(
                try Google_Protobuf_Any(jsonString: "{\"value\":1}")
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.emptyAnyTypeURL()
                    )
                )
            }
            // Non empty and a type_url round trips.
            json = "{\"@type\":\"type.googleapis.com/SomeMessage\",\"value\":1}"
            any = try Google_Protobuf_Any(jsonString: json)
            XCTAssertEqual(json, try any.jsonString())
            // Non empty and override of the type_url still works
            any = try Google_Protobuf_Any(jsonString: json)
            any.typeURL = "type.googleapis.com/AnotherMessage"
            XCTAssertEqual("{\"@type\":\"type.googleapis.com/AnotherMessage\",\"value\":1}", try any.jsonString())
            // Non empty, override with invalid type_url
            any = try Google_Protobuf_Any(jsonString: json)
            any.typeURL = "not_valid"
            XCTAssertThrowsError(
                try any.jsonString()
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONEncoding.invalidAnyTypeURL(type_url: "not_valid")
                    )
                )
            }
        }

        // ---- These come from the upstream conformace tests:

        do {
            // AnyWktRepresentationWithEmptyTypeAndValue
            let emptyTypeAndValue = "{\"optional_any\":{\"@type\":\"\",\"value\":\"\"}}"
            XCTAssertThrowsError(
                try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: emptyTypeAndValue)
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.invalidAnyTypeURL(type_url: "")
                    )
                )
            }

            // AnyWktRepresentationWithBadType
            let notAType = "{\"optional_any\":{\"@type\":\"not_a_url\",\"value\":\"\"}}"
            XCTAssertThrowsError(
                try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: notAType)
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.invalidAnyTypeURL(type_url: "not_a_url")
                    )
                )
            }

            // ---- Variant of AnyWktRepresentationWithEmptyTypeAndValue above with no value.
            let emptyType = "{\"optional_any\":{\"@type\":\"\"}}"
            XCTAssertThrowsError(
                try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: emptyType)
            ) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.invalidAnyTypeURL(type_url: "")
                    )
                )
            }
        }
    }

    func test_Any_duplicateTypeURL() throws {
        // Upstream rejects a repeated @type ("repeated @type in Any"), regardless
        // of where it appears and whether the values match.
        let inputs: [(String, String, String)] = [
            (
                "{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"@type\":\"type.googleapis.com/google.protobuf.StringValue\",\"value\":\"x\"}",
                "type.googleapis.com/google.protobuf.Int32Value",
                "type.googleapis.com/google.protobuf.StringValue"
            ),
            (
                "{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"value\":1,\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\"}",
                "type.googleapis.com/google.protobuf.Int32Value",
                "type.googleapis.com/google.protobuf.Int32Value"
            ),
            (
                "{\"@type\":\"type.googleapis.com/SomeMessage\",\"\\u0040type\":\"type.googleapis.com/AnotherMessage\"}",
                "type.googleapis.com/SomeMessage",
                "type.googleapis.com/AnotherMessage"
            ),
        ]
        for (json, first, second) in inputs {
            XCTAssertThrowsError(try Google_Protobuf_Any(jsonString: json), json) { error in
                XCTAssertTrue(
                    self.isSwiftProtobufErrorEqual(
                        error as! SwiftProtobufError,
                        .JSONDecoding.duplicateAnyTypeURL(type_url: first, duplicate_type_url: second)
                    )
                )
            }
        }

        // Also when nested in a message.
        let nested =
            "{\"optionalAny\":{\"@type\":\"type.googleapis.com/google.protobuf.Int32Value\",\"@type\":\"type.googleapis.com/google.protobuf.StringValue\",\"value\":\"x\"}}"
        XCTAssertThrowsError(try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: nested)) { error in
            XCTAssertTrue(
                self.isSwiftProtobufErrorEqual(
                    error as! SwiftProtobufError,
                    .JSONDecoding.duplicateAnyTypeURL(
                        type_url: "type.googleapis.com/google.protobuf.Int32Value",
                        duplicate_type_url: "type.googleapis.com/google.protobuf.StringValue"
                    )
                )
            )
        }
    }

    func test_Any_nestedList() throws {
        var start = "{\"optionalAny\":{\"@type\":\"type.googleapis.com/Something\",\"x\":"
        for _ in 0...10000 {
            start.append("[")
        }
        XCTAssertThrowsError(
            // This should fail because the deeply-nested array is not closed
            // It should not crash from exhausting stack space
            try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
        )
        for _ in 0...10000 {
            start.append("]")
        }
        start.append("}}")
        // This should succeed because the deeply-nested array is properly closed
        // It should not crash from exhausting stack space and should
        // not fail due to recursion limits (because when skipping, those are
        // only applied to objects).
        _ = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: start)
    }

    func test_IsA() {
        var msg = Google_Protobuf_Any()

        msg.typeURL = "type.googleapis.com/swift_proto_testing.TestAllTypes"
        XCTAssertTrue(msg.isA(SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(msg.isA(Google_Protobuf_Empty.self))
        msg.typeURL = "random.site.org/swift_proto_testing.TestAllTypes"
        XCTAssertTrue(msg.isA(SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(msg.isA(Google_Protobuf_Empty.self))
        msg.typeURL = "/swift_proto_testing.TestAllTypes"
        XCTAssertTrue(msg.isA(SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(msg.isA(Google_Protobuf_Empty.self))
        msg.typeURL = "swift_proto_testing.TestAllTypes"
        XCTAssertTrue(msg.isA(SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(msg.isA(Google_Protobuf_Empty.self))

        msg.typeURL = ""
        XCTAssertFalse(msg.isA(SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(msg.isA(Google_Protobuf_Empty.self))
    }

    func test_Any_Registry() {
        // Registering the same type multiple times is ok.
        XCTAssertTrue(Google_Protobuf_Any.register(messageType: SwiftProtoTesting_Import_ImportMessage.self))
        XCTAssertTrue(Google_Protobuf_Any.register(messageType: SwiftProtoTesting_Import_ImportMessage.self))

        // Registering a different type with the same messageName will fail.
        XCTAssertFalse(Google_Protobuf_Any.register(messageType: ConflictingImportMessage.self))

        // Sanity check that the .proto files weren't changed, and they do have the same name.
        XCTAssertEqual(
            ConflictingImportMessage.protoMessageName,
            SwiftProtoTesting_Import_ImportMessage.protoMessageName
        )

        // Lookup
        XCTAssertTrue(
            Google_Protobuf_Any.messageType(forMessageName: SwiftProtoTesting_Import_ImportMessage.protoMessageName)
                == SwiftProtoTesting_Import_ImportMessage.self
        )
        XCTAssertNil(Google_Protobuf_Any.messageType(forMessageName: SwiftProtoTesting_TestMap.protoMessageName))

        // All the WKTs should be registered.
        let wkts: [any Message.Type] = [
            Google_Protobuf_Any.self,
            Google_Protobuf_BoolValue.self,
            Google_Protobuf_BytesValue.self,
            Google_Protobuf_DoubleValue.self,
            Google_Protobuf_Duration.self,
            Google_Protobuf_Empty.self,
            Google_Protobuf_FieldMask.self,
            Google_Protobuf_FloatValue.self,
            Google_Protobuf_Int32Value.self,
            Google_Protobuf_Int64Value.self,
            Google_Protobuf_ListValue.self,
            Google_Protobuf_StringValue.self,
            Google_Protobuf_Struct.self,
            Google_Protobuf_Timestamp.self,
            Google_Protobuf_UInt32Value.self,
            Google_Protobuf_UInt64Value.self,
            Google_Protobuf_Value.self,
        ]
        for t in wkts {
            XCTAssertTrue(
                Google_Protobuf_Any.messageType(forMessageName: t.protoMessageName) == t,
                "Looking up \(t.protoMessageName)"
            )
        }
    }
}

// Dummy message class to test registration conflicts, this is basically the
// generated code from SwiftProtoTesting_TestEmptyMessage.

struct ConflictingImportMessage:
    SwiftProtobuf.Message,
    SwiftProtobuf._MessageImplementationBase,
    SwiftProtobuf._ProtoNameProviding,
    Sendable
{
    static let protoMessageName: String = "swift_proto_testing.import.ImportMessage"

    var unknownFields = SwiftProtobuf.UnknownStorage()

    init() {}

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let _ = try decoder.nextFieldNumber() {
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        try unknownFields.traverse(visitor: &visitor)
    }

    static let _protobuf_nameMap: SwiftProtobuf._NameMap = SwiftProtobuf._NameMap()

    static func == (lhs: ConflictingImportMessage, rhs: ConflictingImportMessage) -> Bool {
        if lhs.unknownFields != rhs.unknownFields { return false }
        return true
    }
}
