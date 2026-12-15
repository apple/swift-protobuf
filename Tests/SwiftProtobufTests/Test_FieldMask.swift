// Tests/SwiftProtobufTests/Test_FieldMask.swift - Exercise well-known FieldMask type
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// The FieldMask type is a new standard message type in proto3.  It has a
/// specialized JSON coding.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_FieldMask: XCTestCase, PBTestHelpers {
    typealias MessageTestType = Google_Protobuf_FieldMask

    func testJSON() {
        assertJSONEncode("\"foo\"") { (o: inout MessageTestType) in
            o.paths = ["foo"]
        }
        assertJSONEncode("\"foo,fooBar,foo.bar.baz\"") { (o: inout MessageTestType) in
            o.paths = ["foo", "foo_bar", "foo.bar.baz"]
        }
        // assertJSONEncode doesn't want an empty object, hand roll it.
        let msg = MessageTestType.with { (o: inout MessageTestType) in
            o.paths = []
        }
        XCTAssertEqual(try msg.jsonString(), "\"\"")
        assertJSONDecodeSucceeds("\"foo\"") { $0.paths == ["foo"] }
        assertJSONDecodeSucceeds("\"\"") { $0.paths == [] }
        assertJSONDecodeFails("foo")
        assertJSONDecodeFails("\"foo,\"")
        assertJSONDecodeFails("\"foo\",\"bar\"")
        assertJSONDecodeFails("\",foo\"")
        assertJSONDecodeFails("\"foo,,bar\"")
        assertJSONDecodeFails("\"foo,bar")
        assertJSONDecodeFails("foo,bar\"")
        assertJSONDecodeFails("\"H̱ܻ̻ܻ̻ܶܶAܻD\"")  // Reject non-ASCII
        assertJSONDecodeFails("abc_def")  // Reject underscores
        // Reject characters outside [A-Za-z0-9.] in a path segment, matching the
        // upstream parser ("unexpected character in FieldMask").
        assertJSONDecodeFails("\"foo-bar\"")
        assertJSONDecodeFails("\"foo/bar\"")
        assertJSONDecodeFails("\"foo!bar\"")
        assertJSONDecodeFails("\"foo~bar\"")
        assertJSONDecodeFails("\"foo@bar\"")
        assertJSONDecodeFails("\"foo bar\"")
        assertJSONDecodeFails("\"foo(bar)\"")
        assertJSONDecodeFails("\"(foo.bar)\"")
        assertJSONDecodeFails("\"foo(\"")
        assertJSONDecodeFails("\"foo)\"")
    }

    func testProtobuf() {
        assertEncode([10, 3, 102, 111, 111]) { (o: inout MessageTestType) in
            o.paths = ["foo"]
        }
    }

    func testDebugDescription() {
        var m = Google_Protobuf_FieldMask()
        m.paths = ["foo", "bar"]
        assertDebugDescriptionSuffix(".Google_Protobuf_FieldMask:\npaths: \"foo\"\npaths: \"bar\"\n", m)
    }

    #if FieldMaskUtilities

    func testConvenienceInits() {
        var m = Google_Protobuf_FieldMask()
        m.paths = ["foo", "bar"]

        let m1 = Google_Protobuf_FieldMask(protoPaths: "foo", "bar")
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["foo", "bar"])

        var other = Google_Protobuf_FieldMask()
        other.paths = ["foo", "bar", "baz"]

        XCTAssertEqual(m, m1)
        XCTAssertEqual(m, m2)
        XCTAssertEqual(m1, m2)

        XCTAssertNotEqual(m, other)
        XCTAssertNotEqual(m1, other)
        XCTAssertNotEqual(m2, other)

        let j1 = Google_Protobuf_FieldMask(jsonPaths: "foo", "barBaz", "foo.barBaz")
        XCTAssertEqual(j1, Google_Protobuf_FieldMask(protoPaths: "foo", "bar_baz", "foo.bar_baz"))

        let jEmpty = Google_Protobuf_FieldMask.init(jsonPaths:)()
        XCTAssertEqual(jEmpty, Google_Protobuf_FieldMask())

        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo_bar"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo(bar)"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "(foo.bar)"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo("))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo)"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo-bar"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo,bar"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: ""))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo", "bar_baz"))
        XCTAssertNil(Google_Protobuf_FieldMask(jsonPaths: "foo_bar", "baz"))
    }

    // Make sure field mask works correctly when stored in a field
    func testJSON_field() throws {
        do {
            let valid = try SwiftProtoTesting_Test3_TestAllTypesProto3(
                jsonString: "{\"optionalFieldMask\": \"foo,barBaz\"}"
            )
            XCTAssertEqual(valid.optionalFieldMask, Google_Protobuf_FieldMask(protoPaths: "foo", "bar_baz"))
        } catch {
            XCTFail("Should have decoded correctly")
        }

        // https://github.com/protocolbuffers/protobuf/issues/4734 resulted in a new conformance
        // test to confirm an empty string works.
        do {
            let valid = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalFieldMask\": \"\"}")
            XCTAssertEqual(valid.optionalFieldMask, Google_Protobuf_FieldMask())
        } catch {
            XCTFail("Should have decoded correctly")
        }

        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: "{\"optionalFieldMask\": \"foo,bar_bar\"}")
        )
    }

    func testSerializationFailure() {
        // If the proto fieldname can't be converted to a JSON field name,
        // then JSON serialization should fail. This includes a path holding the
        // ',' separator, which otherwise round-trips into two separate paths.
        let cases = [
            "foo_3_bar",
            "foo__bar",
            "fooBar",
            "☹️",
            "ȟìĳ",
            "foo,bar",
            "foo-bar",
            "foo/bar",
            "foo(bar)",
            "(foo.bar)",
            "foo(",
            "foo)",
            "",
        ]
        for c in cases {
            let m = Google_Protobuf_FieldMask(protoPaths: c)
            XCTAssertThrowsError(try m.jsonString())
        }
        // An empty path element alongside valid paths must also fail to serialize.
        let mixedEmpty = Google_Protobuf_FieldMask(protoPaths: "foo", "")
        XCTAssertThrowsError(try mixedEmpty.jsonString())
    }

    // Checks merge functionality for field masks.
    func testMergeFieldsOfMessage() throws {
        var message = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt32 = 1
            model.optionalNestedMessage = .with { nested in
                nested.bb = 2
            }
        }

        let secondMessage = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt32 = 2
            model.optionalNestedMessage = .with { nested in
                nested.bb = 3
            }
        }

        // Checks nested message merge
        try message.merge(from: secondMessage, fieldMask: .init(protoPaths: "optional_nested_message.bb"))
        XCTAssertEqual(message.optionalInt32, 1)
        XCTAssertEqual(message.optionalNestedMessage.bb, 3)

        // Checks primitive type merge
        try message.merge(from: secondMessage, fieldMask: .init(protoPaths: "optional_int32"))
        XCTAssertEqual(message.optionalInt32, 2)
        XCTAssertEqual(message.optionalNestedMessage.bb, 3)
    }

    // A singular message field named directly by the mask should not be
    // cleared when the source does not set it. The default merge behavior
    // skips an unset singular message field, leaving the destination intact.
    func testMergeUnsetMessageFieldOfMessage() throws {
        var message = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt32 = 1
            model.optionalNestedMessage = .with { nested in
                nested.bb = 2
            }
        }

        let secondMessage = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt32 = 5
        }

        // The mask covers the message field, but the source leaves it unset,
        // so the destination keeps its existing value.
        try message.merge(
            from: secondMessage,
            fieldMask: .init(protoPaths: "optional_int32", "optional_nested_message")
        )
        XCTAssertEqual(message.optionalInt32, 5)
        XCTAssertTrue(message.hasOptionalNestedMessage)
        XCTAssertEqual(message.optionalNestedMessage.bb, 2)

        // When the source does set the message field, it merges into the
        // destination value.
        let thirdMessage = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalNestedMessage = .with { nested in
                nested.bb = 7
            }
        }
        try message.merge(from: thirdMessage, fieldMask: .init(protoPaths: "optional_nested_message"))
        XCTAssertEqual(message.optionalNestedMessage.bb, 7)
    }

    // Mirrors C++ FieldMaskUtilTest.MergeMessage MergeOptions checks.
    func testMergeMessageFieldOptions() throws {
        var nestedSrc = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.payload.optionalInt32 = 1234
        }
        var nestedDst = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.payload.optionalInt64 = 4321
        }
        var options = Google_Protobuf_FieldMask.MergeOptions()

        // Message fields are merged by default, preserving destination-only fields.
        let childPayloadMask = Google_Protobuf_FieldMask(protoPaths: "child.payload")
        try nestedDst.merge(from: nestedSrc, fieldMask: childPayloadMask, mergeOption: options)
        XCTAssertEqual(nestedDst.child.payload.optionalInt32, 1234)
        XCTAssertEqual(nestedDst.child.payload.optionalInt64, 4321)
        XCTAssertTrue(nestedDst.child.payload.hasOptionalInt64)

        // Setting replaceMessageFields replaces the destination submessage instead.
        options.replaceMessageFields = true
        try nestedDst.merge(from: nestedSrc, fieldMask: childPayloadMask, mergeOption: options)
        XCTAssertEqual(nestedDst.child.payload.optionalInt32, 1234)
        XCTAssertEqual(nestedDst.child.payload.optionalInt64, 0)
        XCTAssertFalse(nestedDst.child.payload.hasOptionalInt64)

        // By default, message fields missing in source are not cleared in destination.
        let payloadMask = Google_Protobuf_FieldMask(protoPaths: "payload")
        options.replaceMessageFields = false
        nestedDst.payload = .with { $0.optionalInt64 = 4321 }
        XCTAssertTrue(nestedDst.hasPayload)
        try nestedDst.merge(from: nestedSrc, fieldMask: payloadMask, mergeOption: options)
        XCTAssertTrue(nestedDst.hasPayload)
        XCTAssertEqual(nestedDst.payload.optionalInt64, 4321)

        // Unset message fields in source are cleared when replaceMessageFields is true.
        options.replaceMessageFields = true
        nestedDst = SwiftProtoTesting_NestedTestAllTypes()
        nestedDst.payload = .with { $0.optionalInt64 = 4321 }
        try nestedDst.merge(from: nestedSrc, fieldMask: payloadMask, mergeOption: options)
        XCTAssertFalse(nestedDst.hasPayload)

        // A present empty source submessage preserves destination fields by default,
        // and replaces with a present empty submessage when replaceMessageFields is true.
        let emptyPayloadSrc = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.payload = SwiftProtoTesting_TestAllTypes()
        }
        nestedDst = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.payload.optionalInt64 = 4321
        }
        options.replaceMessageFields = false
        try nestedDst.merge(from: emptyPayloadSrc, fieldMask: payloadMask, mergeOption: options)
        XCTAssertTrue(nestedDst.hasPayload)
        XCTAssertEqual(nestedDst.payload.optionalInt64, 4321)

        options.replaceMessageFields = true
        try nestedDst.merge(from: emptyPayloadSrc, fieldMask: payloadMask, mergeOption: options)
        XCTAssertTrue(nestedDst.hasPayload)
        XCTAssertFalse(nestedDst.payload.hasOptionalInt64)
        XCTAssertEqual(nestedDst.payload.optionalInt64, 0)

        // Explicit repeated field paths append by default (even with replaceMessageFields)
        // and replace when replaceRepeatedFields is true.
        nestedSrc.payload.repeatedInt32 = [1234]
        nestedDst = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.payload.repeatedInt32 = [5678]
        }
        let repeatedMask = Google_Protobuf_FieldMask(protoPaths: "payload.repeated_int32")
        try nestedDst.merge(from: nestedSrc, fieldMask: repeatedMask, mergeOption: options)
        XCTAssertEqual(nestedDst.payload.repeatedInt32, [5678, 1234])

        options.replaceRepeatedFields = true
        try nestedDst.merge(from: nestedSrc, fieldMask: repeatedMask, mergeOption: options)
        XCTAssertEqual(nestedDst.payload.repeatedInt32, [1234])
    }

    // Inner repeated and map fields inside a masked leaf submessage follow
    // protobuf MergeFrom semantics (appending repeated fields and merging maps)
    // unless replaceMessageFields replaces the whole submessage.
    func testMergeLeafMessageInnerRepeatedAndMapFields() throws {
        let src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 20
                $0.repeatedInt32 = [3, 4]
                $0.mapInt32String = [2: "src", 3: "c"]
            }
        }
        let initialDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt64 = 10
                $0.repeatedInt32 = [1, 2]
                $0.mapInt32String = [1: "a", 2: "dst"]
            }
        }
        let mask = Google_Protobuf_FieldMask(protoPaths: "singular_message")

        var defaultDst = initialDst
        try defaultDst.merge(from: src, fieldMask: mask)
        XCTAssertEqual(defaultDst.singularMessage.singularInt32, 20)
        XCTAssertEqual(defaultDst.singularMessage.singularInt64, 10)
        XCTAssertEqual(defaultDst.singularMessage.repeatedInt32, [1, 2, 3, 4])
        XCTAssertEqual(defaultDst.singularMessage.mapInt32String, [1: "a", 2: "src", 3: "c"])

        // replaceRepeatedFields does not override MergeFrom on inner fields of
        // an unmasked leaf submessage (matching C++ FieldMaskUtil::MergeMessageTo).
        var replaceRepeatedDst = initialDst
        var replaceRepeatedOptions = Google_Protobuf_FieldMask.MergeOptions()
        replaceRepeatedOptions.replaceRepeatedFields = true
        try replaceRepeatedDst.merge(
            from: src,
            fieldMask: mask,
            mergeOption: replaceRepeatedOptions
        )
        XCTAssertEqual(replaceRepeatedDst.singularMessage.singularInt32, 20)
        XCTAssertEqual(replaceRepeatedDst.singularMessage.singularInt64, 10)
        XCTAssertEqual(replaceRepeatedDst.singularMessage.repeatedInt32, [1, 2, 3, 4])
        XCTAssertEqual(replaceRepeatedDst.singularMessage.mapInt32String, [1: "a", 2: "src", 3: "c"])

        // replaceMessageFields replaces the entire leaf submessage.
        var replaceMessageDst = initialDst
        var replaceMessageOptions = Google_Protobuf_FieldMask.MergeOptions()
        replaceMessageOptions.replaceMessageFields = true
        try replaceMessageDst.merge(
            from: src,
            fieldMask: mask,
            mergeOption: replaceMessageOptions
        )
        XCTAssertEqual(replaceMessageDst.singularMessage.singularInt32, 20)
        XCTAssertFalse(replaceMessageDst.singularMessage.hasSingularInt64)
        XCTAssertEqual(replaceMessageDst.singularMessage.repeatedInt32, [3, 4])
        XCTAssertEqual(replaceMessageDst.singularMessage.mapInt32String, [2: "src", 3: "c"])
    }

    // Decoded extensions on leaf submessages (and nested submessages / MessageSets)
    // must remain decoded extensions rather than turning into unknown fields.
    func testMergeLeafMessagePreservesDecodedExtensions() throws {
        let src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 2
                $0.SwiftProtoTesting_Fuzz_singularInt64Ext = 3
                $0.SwiftProtoTesting_Fuzz_repeatedInt32Ext = [20]
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                    $0.singularInt32 = 200
                    $0.SwiftProtoTesting_Fuzz_singularStringExt = "nested"
                }
                $0.mapInt32Message[1] = .with {
                    $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 99
                }
                $0.singularMessageSet = .with {
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension.anInt32 = 42
                }
            }
        }
        let initialDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 1
                $0.SwiftProtoTesting_Fuzz_singularStringExt = "dst"
                $0.SwiftProtoTesting_Fuzz_repeatedInt32Ext = [10]
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                    $0.singularInt64 = 100
                }
                $0.singularMessageSet = .with {
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension.aString = "dst"
                }
            }
        }
        let mask = Google_Protobuf_FieldMask(protoPaths: "singular_message")

        var mergedDst = initialDst
        try mergedDst.merge(from: src, fieldMask: mask)
        let mergedSub = mergedDst.singularMessage
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_singularInt32Ext, 2)
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_singularInt64Ext, 3)
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_singularStringExt, "dst")
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_repeatedInt32Ext, [10, 20])
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt64, 100)
        XCTAssertEqual(mergedSub.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 200)
        XCTAssertEqual(
            mergedSub.SwiftProtoTesting_Fuzz_singularMessageExt.SwiftProtoTesting_Fuzz_singularStringExt,
            "nested"
        )
        XCTAssertEqual(mergedSub.mapInt32Message[1]?.SwiftProtoTesting_Fuzz_singularInt32Ext, 99)
        XCTAssertEqual(
            mergedSub.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension
                .aString,
            "dst"
        )
        XCTAssertEqual(
            mergedSub.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension
                .anInt32,
            42
        )
        XCTAssertTrue(mergedSub.unknownFields.data.isEmpty)
        XCTAssertTrue(mergedSub.SwiftProtoTesting_Fuzz_singularMessageExt.unknownFields.data.isEmpty)
        XCTAssertTrue(mergedSub.mapInt32Message[1]?.unknownFields.data.isEmpty ?? false)
        XCTAssertTrue(mergedSub.singularMessageSet.unknownFields.data.isEmpty)

        var replacedDst = initialDst
        var replaceOptions = Google_Protobuf_FieldMask.MergeOptions()
        replaceOptions.replaceMessageFields = true
        try replacedDst.merge(from: src, fieldMask: mask, mergeOption: replaceOptions)
        let replacedSub = replacedDst.singularMessage
        XCTAssertEqual(replacedSub.SwiftProtoTesting_Fuzz_singularInt32Ext, 2)
        XCTAssertEqual(replacedSub.SwiftProtoTesting_Fuzz_singularInt64Ext, 3)
        XCTAssertFalse(replacedSub.hasSwiftProtoTesting_Fuzz_singularStringExt)
        XCTAssertEqual(replacedSub.SwiftProtoTesting_Fuzz_repeatedInt32Ext, [20])
        XCTAssertFalse(replacedSub.SwiftProtoTesting_Fuzz_singularMessageExt.hasSingularInt64)
        XCTAssertEqual(replacedSub.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 200)
        XCTAssertEqual(
            replacedSub.SwiftProtoTesting_Fuzz_singularMessageExt.SwiftProtoTesting_Fuzz_singularStringExt,
            "nested"
        )
        XCTAssertFalse(
            replacedSub.singularMessageSet.hasSwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension
        )
        XCTAssertEqual(
            replacedSub.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension
                .anInt32,
            42
        )
    }

    // replaceMessageFields must clear oneof message and group branches when
    // unset in source without clearing unrelated oneof branches or sibling data.
    func testMergeReplaceMessageFieldsClearsOneofMessagesAndGroups() throws {
        var replaceOptions = Google_Protobuf_FieldMask.MergeOptions()
        replaceOptions.replaceMessageFields = true

        // Google_Protobuf_Value oneof struct_value / list_value.
        let emptyValue = Google_Protobuf_Value()
        var structVal = Google_Protobuf_Value(
            structValue: Google_Protobuf_Struct(fields: ["k": Google_Protobuf_Value(stringValue: "v")])
        )
        let structMask = Google_Protobuf_FieldMask(protoPaths: "struct_value")
        try structVal.merge(from: emptyValue, fieldMask: structMask)
        if case .structValue? = structVal.kind {
            // Preserved by default when unset in source.
        } else {
            XCTFail("Expected structValue to be preserved by default, got \(String(describing: structVal.kind))")
        }
        try structVal.merge(from: emptyValue, fieldMask: structMask, mergeOption: replaceOptions)
        XCTAssertNil(structVal.kind)

        // Unrelated active oneof branch is not cleared.
        var stringVal = Google_Protobuf_Value(stringValue: "keep")
        try stringVal.merge(from: emptyValue, fieldMask: structMask, mergeOption: replaceOptions)
        XCTAssertEqual(stringVal.kind, .stringValue("keep"))

        // Top-level oneof message and oneof group on Fuzz_Message preserve sibling
        // fields, extensions, and unknownFields when cleared.
        let unknownBytes = Data([0x98, 0x3E, 0x01])  // field 995 varint = 1
        let emptyFuzz = SwiftProtoTesting_Fuzz_Message()
        var msgWithOneof = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 7
            $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 11
            $0.o = .oneofMessage(.with { $0.singularInt64 = 99 })
        }
        msgWithOneof.unknownFields.append(protobufData: unknownBytes)

        try msgWithOneof.merge(
            from: emptyFuzz,
            fieldMask: .init(protoPaths: "oneof_message"),
            mergeOption: replaceOptions
        )
        XCTAssertNil(msgWithOneof.o)
        XCTAssertEqual(msgWithOneof.singularInt32, 7)
        XCTAssertEqual(msgWithOneof.SwiftProtoTesting_Fuzz_singularInt32Ext, 11)
        XCTAssertEqual(msgWithOneof.unknownFields.data, unknownBytes)

        // Same-case oneof_message merges by default and replaces when requested.
        var sameBranchDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.o = .oneofMessage(.with { $0.singularInt64 = 10 })
        }
        let sameBranchSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.o = .oneofMessage(.with { $0.singularInt32 = 20 })
        }
        try sameBranchDst.merge(from: sameBranchSrc, fieldMask: .init(protoPaths: "oneof_message"))
        XCTAssertEqual(sameBranchDst.oneofMessage.singularInt64, 10)
        XCTAssertEqual(sameBranchDst.oneofMessage.singularInt32, 20)
        try sameBranchDst.merge(
            from: sameBranchSrc,
            fieldMask: .init(protoPaths: "oneof_message"),
            mergeOption: replaceOptions
        )
        XCTAssertFalse(sameBranchDst.oneofMessage.hasSingularInt64)
        XCTAssertEqual(sameBranchDst.oneofMessage.singularInt32, 20)

        // Unrelated active oneof branch on Fuzz_Message is untouched.
        var intOneofDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.o = .oneofInt32(77)
        }
        try intOneofDst.merge(
            from: emptyFuzz,
            fieldMask: .init(protoPaths: "oneof_message"),
            mergeOption: replaceOptions
        )
        XCTAssertEqual(intOneofDst.o, .oneofInt32(77))

        // Nested oneof message and oneof group clearing inside singular_message.
        var nestedOneofDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 5
                $0.o = .oneofMessage(.with { $0.singularInt32 = 1 })
            }
        }
        try nestedOneofDst.merge(
            from: emptyFuzz,
            fieldMask: .init(protoPaths: "singular_message.oneof_message"),
            mergeOption: replaceOptions
        )
        XCTAssertEqual(nestedOneofDst.singularMessage.singularInt32, 5)
        XCTAssertNil(nestedOneofDst.singularMessage.o)

        var nestedGroupDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 6
                $0.o = .oneofGroup(.with { $0.groupField = 3 })
            }
        }
        try nestedGroupDst.merge(
            from: emptyFuzz,
            fieldMask: .init(protoPaths: "singular_message.OneofGroup"),
            mergeOption: replaceOptions
        )
        XCTAssertEqual(nestedGroupDst.singularMessage.singularInt32, 6)
        XCTAssertNil(nestedGroupDst.singularMessage.o)
    }

    // A masked oneof scalar or enum field that is unset in the source must
    // clear that case in the destination under the default merge options,
    // matching C++ FieldMaskUtil::MergeMessageTo.
    func testMergeClearsOneofScalarAndEnumFieldsUnsetInSource() throws {
        let emptyValue = Google_Protobuf_Value()
        let valueCases: [(Google_Protobuf_Value.OneOf_Kind, String)] = [
            (.nullValue(.nullValue), "null_value"),
            (.numberValue(1.5), "number_value"),
            (.numberValue(0), "number_value"),
            (.stringValue("s"), "string_value"),
            (.stringValue(""), "string_value"),
            (.boolValue(true), "bool_value"),
            (.boolValue(false), "bool_value"),
        ]
        for (kind, path) in valueCases {
            var dst = Google_Protobuf_Value()
            dst.kind = kind
            try dst.merge(from: emptyValue, fieldMask: .init(protoPaths: path))
            XCTAssertNil(dst.kind, "\(path) was not cleared from \(kind)")
        }

        let unknownBytes = Data([0x98, 0x3E, 0x01])  // field 995 varint = 1
        let emptyFuzz = SwiftProtoTesting_Fuzz_Message()
        let fuzzCases: [(SwiftProtoTesting_Fuzz_Message.OneOf_O, String)] = [
            (.oneofInt32(1), "oneof_int32"),
            (.oneofInt32(0), "oneof_int32"),
            (.oneofInt64(2), "oneof_int64"),
            (.oneofUint32(3), "oneof_uint32"),
            (.oneofUint64(4), "oneof_uint64"),
            (.oneofSint32(-5), "oneof_sint32"),
            (.oneofSint64(-6), "oneof_sint64"),
            (.oneofFixed32(7), "oneof_fixed32"),
            (.oneofFixed64(8), "oneof_fixed64"),
            (.oneofSfixed32(-9), "oneof_sfixed32"),
            (.oneofSfixed64(-10), "oneof_sfixed64"),
            (.oneofFloat(1.25), "oneof_float"),
            (.oneofDouble(2.5), "oneof_double"),
            (.oneofBool(false), "oneof_bool"),
            (.oneofString(""), "oneof_string"),
            (.oneofBytes(Data([1])), "oneof_bytes"),
            (.oneofEnum(.one), "oneof_enum"),
            (.oneofEnum(.zero), "oneof_enum"),
        ]
        for (oneof, path) in fuzzCases {
            var dst = SwiftProtoTesting_Fuzz_Message.with {
                $0.singularInt32 = 7
                $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 11
                $0.o = oneof
            }
            dst.unknownFields.append(protobufData: unknownBytes)
            try dst.merge(from: emptyFuzz, fieldMask: .init(protoPaths: path))
            XCTAssertNil(dst.o, "\(path) was not cleared from \(oneof)")
            XCTAssertEqual(dst.singularInt32, 7)
            XCTAssertEqual(dst.SwiftProtoTesting_Fuzz_singularInt32Ext, 11)
            XCTAssertEqual(dst.unknownFields.data, unknownBytes)
        }

        // A different case set in the source does not keep the masked case.
        var otherCaseDst = SwiftProtoTesting_Fuzz_Message.with { $0.o = .oneofInt32(5) }
        let otherCaseSrc = SwiftProtoTesting_Fuzz_Message.with { $0.o = .oneofString("src") }
        try otherCaseDst.merge(from: otherCaseSrc, fieldMask: .init(protoPaths: "oneof_int32"))
        XCTAssertNil(otherCaseDst.o)

        // A case set in the source still replaces the destination case.
        var copiedDst = SwiftProtoTesting_Fuzz_Message.with { $0.o = .oneofInt32(5) }
        try copiedDst.merge(from: otherCaseSrc, fieldMask: .init(protoPaths: "oneof_string"))
        XCTAssertEqual(copiedDst.o, .oneofString("src"))
    }

    // Clearing a masked oneof scalar or enum field must not clear a different
    // active case of the same oneof.
    func testMergeKeepsUnrelatedOneofScalarCase() throws {
        var replaceOptions = Google_Protobuf_FieldMask.MergeOptions()
        replaceOptions.replaceMessageFields = true
        for options in [Google_Protobuf_FieldMask.MergeOptions(), replaceOptions] {
            var stringVal = Google_Protobuf_Value(stringValue: "keep")
            try stringVal.merge(
                from: Google_Protobuf_Value(),
                fieldMask: .init(protoPaths: "number_value"),
                mergeOption: options
            )
            XCTAssertEqual(stringVal.kind, .stringValue("keep"))

            var intDst = SwiftProtoTesting_Fuzz_Message.with { $0.o = .oneofInt32(77) }
            try intDst.merge(
                from: SwiftProtoTesting_Fuzz_Message(),
                fieldMask: .init(protoPaths: "oneof_enum"),
                mergeOption: options
            )
            XCTAssertEqual(intDst.o, .oneofInt32(77))
        }
    }

    // Oneof scalar and enum cases inside a submessage are cleared whether or not
    // the source has that submessage.
    func testMergeClearsNestedOneofScalarAndEnumFields() throws {
        let srcWithSub = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with { $0.singularInt64 = 9 }
        }
        let srcWithoutSub = SwiftProtoTesting_Fuzz_Message()
        let cases: [(SwiftProtoTesting_Fuzz_Message.OneOf_O, String)] = [
            (.oneofInt32(3), "singular_message.oneof_int32"),
            (.oneofEnum(.two), "singular_message.oneof_enum"),
        ]
        for (oneof, path) in cases {
            for src in [srcWithSub, srcWithoutSub] {
                var dst = SwiftProtoTesting_Fuzz_Message.with {
                    $0.singularMessage = .with {
                        $0.singularInt32 = 5
                        $0.o = oneof
                    }
                }
                try dst.merge(from: src, fieldMask: .init(protoPaths: path))
                XCTAssertNil(dst.singularMessage.o, "\(path) was not cleared from \(oneof)")
                XCTAssertEqual(dst.singularMessage.singularInt32, 5)
                XCTAssertFalse(dst.singularMessage.hasSingularInt64)
            }
        }
    }

    // Explicit-presence optional scalars and enums outside a oneof keep their
    // existing merge behavior.
    func testMergeOptionalScalarAndEnumFieldsOutsideOneof() throws {
        let emptyFuzz = SwiftProtoTesting_Fuzz_Message()
        let mask = Google_Protobuf_FieldMask(protoPaths: "singular_int32", "singular_enum")

        var setDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 5
            $0.singularEnum = .two
            $0.singularString = "keep"
            $0.o = .oneofInt32(1)
        }
        try setDst.merge(from: emptyFuzz, fieldMask: mask)
        XCTAssertFalse(setDst.hasSingularInt32)
        XCTAssertFalse(setDst.hasSingularEnum)
        XCTAssertEqual(setDst.singularString, "keep")
        XCTAssertEqual(setDst.o, .oneofInt32(1))

        let unsetOriginal = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularString = "keep"
            $0.o = .oneofInt32(1)
        }
        var unsetDst = unsetOriginal
        try unsetDst.merge(from: emptyFuzz, fieldMask: mask)
        XCTAssertEqual(unsetDst, unsetOriginal)

        let src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 0
            $0.singularEnum = .zero
        }
        try unsetDst.merge(from: src, fieldMask: mask)
        XCTAssertTrue(unsetDst.hasSingularInt32)
        XCTAssertEqual(unsetDst.singularInt32, 0)
        XCTAssertTrue(unsetDst.hasSingularEnum)
        XCTAssertEqual(unsetDst.singularEnum, .zero)
        XCTAssertEqual(unsetDst.o, .oneofInt32(1))
    }

    // Non-canonical masks with duplicate or parent-covered child paths must not
    // duplicate repeated or unknown fields during merge or trim.
    func testMergeAndTrimDeduplicateOverlappingPaths() throws {
        let srcUnknown = Data([0x98, 0x3E, 0x02])  // field 995 varint = 2
        let dstUnknown = Data([0x98, 0x3E, 0x01])  // field 995 varint = 1
        var src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.repeatedInt32 = [2, 3]
            }
        }
        src.singularMessage.unknownFields.append(protobufData: srcUnknown)

        let overlappingMasks = [
            Google_Protobuf_FieldMask(protoPaths: ["singular_message", "singular_message"]),
            Google_Protobuf_FieldMask(protoPaths: ["singular_message.repeated_int32", "singular_message"]),
            Google_Protobuf_FieldMask(protoPaths: ["singular_message", "singular_message.repeated_int32"]),
        ]
        for mask in overlappingMasks {
            var dst = SwiftProtoTesting_Fuzz_Message.with {
                $0.singularMessage = .with {
                    $0.repeatedInt32 = [1]
                }
            }
            dst.singularMessage.unknownFields.append(protobufData: dstUnknown)
            try dst.merge(from: src, fieldMask: mask)
            XCTAssertEqual(dst.singularMessage.repeatedInt32, [1, 2, 3])
            XCTAssertEqual(dst.singularMessage.unknownFields.data, dstUnknown + srcUnknown)
        }

        var trimmed = src
        trimmed.singularInt32 = 99
        let changed = trimmed.trim(
            keeping: .init(protoPaths: ["singular_message.repeated_int32", "singular_message"])
        )
        XCTAssertTrue(changed)
        XCTAssertFalse(trimmed.hasSingularInt32)
        XCTAssertEqual(trimmed.singularMessage.repeatedInt32, [2, 3])
        XCTAssertEqual(trimmed.singularMessage.unknownFields.data, srcUnknown)

        let secondChanged = trimmed.trim(
            keeping: .init(protoPaths: ["singular_message.repeated_int32", "singular_message"])
        )
        XCTAssertFalse(secondChanged)
        XCTAssertEqual(trimmed.singularMessage.repeatedInt32, [2, 3])
        XCTAssertEqual(trimmed.singularMessage.unknownFields.data, srcUnknown)
    }

    // Leaf message merge must preserve unknown fields directly without invoking
    // binary decoding depth limits on deeply nested unknown groups.
    func testMergeLeafMessagePreservesDeepUnknownGroups() throws {
        var deepUnknownGroup = Data()
        // 110 nested unknown groups on field 999 (start-group tag 0xBB 0x3E, end-group 0xBC 0x3E).
        for _ in 0..<110 {
            deepUnknownGroup.append(contentsOf: [0xBB, 0x3E])
        }
        for _ in 0..<110 {
            deepUnknownGroup.append(contentsOf: [0xBC, 0x3E])
        }
        var src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 42
            }
        }
        src.singularMessage.unknownFields.append(protobufData: deepUnknownGroup)

        var dst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt64 = 7
            }
        }
        try dst.merge(from: src, fieldMask: .init(protoPaths: "singular_message"))
        XCTAssertEqual(dst.singularMessage.singularInt32, 42)
        XCTAssertEqual(dst.singularMessage.singularInt64, 7)
        XCTAssertEqual(dst.singularMessage.unknownFields.data, deepUnknownGroup)
    }

    // Merging leaf submessages must preserve remaining binary decode depth
    // budgets recorded on Google_Protobuf_Any fields.
    func testMergeLeafMessagePreservesAnyBinaryDepthBudget() throws {
        let deepInner = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalNestedMessage.corecursive.optionalInt32 = 77
        }
        let outerOriginal = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(message: deepInner)
        }
        let wireBytes: Data = try outerOriginal.serializedBytes()
        var tightOptions = BinaryDecodingOptions()
        // Outer -> optionalNestedMessage (3) -> corecursive (2) -> optionalAny (1).
        tightOptions.messageDepthLimit = 4
        let src = try SwiftProtoTesting_Test3_TestAllTypesProto3(
            serializedBytes: wireBytes,
            options: tightOptions
        )

        // Precondition: unpacking fails with messageDepthLimit due to budget 1.
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: src.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }

        let mask = Google_Protobuf_FieldMask(protoPaths: "optional_nested_message")

        // Merging into a destination without optionalAny preserves the budget.
        var dstWithoutAny = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalInt32 = 1
        }
        try dstWithoutAny.merge(from: src, fieldMask: mask)
        XCTAssertEqual(dstWithoutAny.optionalNestedMessage.corecursive.optionalInt32, 1)
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: dstWithoutAny.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }

        // Merging into a destination that already has optionalAny also preserves src's budget.
        var dstWithAny = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(
                message: Google_Protobuf_Int32Value(1)
            )
        }
        try dstWithAny.merge(from: src, fieldMask: mask)
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: dstWithAny.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }

        // A type_url-only merge onto a tight-budget binary Any keeps its budget.
        let typeURLOnlySrc = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny.typeURL =
                "type.googleapis.com/\(SwiftProtoTesting_Test3_TestAllTypesProto3.protoMessageName)"
        }
        try dstWithAny.merge(from: typeURLOnlySrc, fieldMask: mask)
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: dstWithAny.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }
    }

    // Decoded extensions on one submessage must not cause unknown fields with
    // the same field number on sibling/child submessages to be decoded.
    func testMergeLeafMessageDoesNotPromoteUnknownFieldsToExtensions() throws {
        // Field 1014 (SwiftProtoTesting_Fuzz_singularStringExt) wire type 2 with invalid UTF-8.
        let invalidUTF8ExtBytes = Data([0xB2, 0x3F, 0x02, 0xFF, 0xFE])
        var childWithUnknown = SwiftProtoTesting_Fuzz_Message()
        childWithUnknown.unknownFields.append(protobufData: invalidUTF8ExtBytes)

        let src = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.SwiftProtoTesting_Fuzz_singularStringExt = "parent"
                $0.singularMessage = childWithUnknown
                $0.mapInt32Message[1] = .with {
                    $0.SwiftProtoTesting_Fuzz_singularStringExt = "valid"
                }
                $0.mapInt32Message[2] = childWithUnknown
            }
        }
        var dst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt64 = 10
            }
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: "singular_message"))
        XCTAssertEqual(dst.singularMessage.singularInt64, 10)
        XCTAssertEqual(dst.singularMessage.SwiftProtoTesting_Fuzz_singularStringExt, "parent")
        XCTAssertFalse(dst.singularMessage.singularMessage.hasSwiftProtoTesting_Fuzz_singularStringExt)
        XCTAssertEqual(dst.singularMessage.singularMessage.unknownFields.data, invalidUTF8ExtBytes)
        XCTAssertEqual(dst.singularMessage.mapInt32Message[1]?.SwiftProtoTesting_Fuzz_singularStringExt, "valid")
        XCTAssertEqual(dst.singularMessage.mapInt32Message[2]?.unknownFields.data, invalidUTF8ExtBytes)
    }

    // Merging a Google_Protobuf_Any with a different type_url and empty value
    // onto a destination holding a .message Any must materialize the existing
    // value bytes so type_url and storage state never disagree.
    func testMergeLeafAnyCrossTypeEmptySourceValue() throws {
        let originalInner = SwiftProtoTesting_TestAllTypes.with { $0.optionalInt32 = 42 }
        let expectedBytes: Data = try originalInner.serializedBytes()

        var dst = try SwiftProtoTesting_Fuzz_Message.with {
            $0.wktAny = try Google_Protobuf_Any(message: originalInner)
            $0.singularMessage.wktAny = try Google_Protobuf_Any(message: originalInner)
        }
        let src = try SwiftProtoTesting_Fuzz_Message.with {
            $0.wktAny = try Google_Protobuf_Any(message: Google_Protobuf_Empty())
            $0.singularMessage.wktAny = try Google_Protobuf_Any(message: Google_Protobuf_Empty())
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: ["wkt_any", "singular_message"]))

        for mergedAny in [dst.wktAny, dst.singularMessage.wktAny] {
            XCTAssertEqual(mergedAny.typeURL, "type.googleapis.com/google.protobuf.Empty")
            XCTAssertEqual(mergedAny.value, expectedBytes)
            let text = mergedAny.textFormatString()
            XCTAssertFalse(text.contains("optional_int32"), "Unexpected stale message text format: \(text)")
        }
    }

    // Deeply nested .message Google_Protobuf_Any chains inside leaf submessages
    // must merge without exponential serialization blowup.
    func testMergeLeafMessageWithDeeplyNestedMessageAnyChain() throws {
        var nested = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(7))
        for _ in 0..<20 {
            nested = try Google_Protobuf_Any(message: nested)
        }
        let src = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny = nested
            $0.optionalNestedMessage.corecursive.repeatedAny = [nested]
        }
        var dst = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalInt32 = 99
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(
                message: Google_Protobuf_Int32Value(1)
            )
        }

        try dst.merge(from: src, fieldMask: .init(protoPaths: "optional_nested_message"))
        XCTAssertEqual(dst.optionalNestedMessage.corecursive.optionalInt32, 99)
        XCTAssertEqual(dst.optionalNestedMessage.corecursive.repeatedAny.count, 1)

        var current = dst.optionalNestedMessage.corecursive.optionalAny
        for _ in 0..<20 {
            current = try Google_Protobuf_Any(unpackingAny: current)
        }
        let leaf = try Google_Protobuf_Int32Value(unpackingAny: current)
        XCTAssertEqual(leaf.value, 7)
    }

    // Large dotted FieldMask paths (e.g. untrusted inputs with tens of thousands
    // of components) must be canonicalized and rejected in linear time/memory
    // without quadratic prefix expansion.
    func testMergeLargeDottedFieldMaskPaths() throws {
        let src = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalString = "kept"
            $0.optionalNestedMessage.bb = 42
        }
        var dst = SwiftProtoTesting_TestAllTypes()

        let mask = Google_Protobuf_FieldMask(protoPaths: [
            String(repeating: ".", count: 100_000),
            String(repeating: "a.", count: 50_000),
            String(repeating: "a.", count: 50_000) + "a",
            "optional_int32." + String(repeating: "a.", count: 50_000),
            "optional_int32." + String(repeating: "a.", count: 10_000) + "a",
            "optional_nested_message." + String(repeating: "a.", count: 10_000) + "a",
            "optional_nested_message",
            "optional_string",
        ])

        try dst.merge(from: src, fieldMask: mask)
        XCTAssertEqual(dst.optionalString, "kept")
        XCTAssertEqual(dst.optionalNestedMessage.bb, 42)
        XCTAssertFalse(dst.hasOptionalInt32)
    }

    // Deeply nested FieldMask paths through recursive message fields must run
    // iteratively without stack overflow across validation, merge, and trim.
    func testDeepRecursiveFieldMaskPaths() throws {
        let depth = 50_000
        let nestedPrefix = String(repeating: "child.", count: depth)
        let validNestedPath = nestedPrefix + "payload.optional_int32"
        let invalidNestedTail = nestedPrefix + "nonexistent"
        let invalidNestedPastScalar = validNestedPath + ".extra"

        XCTAssertTrue(SwiftProtoTesting_NestedTestAllTypes.isPathValid(validNestedPath))
        XCTAssertFalse(SwiftProtoTesting_NestedTestAllTypes.isPathValid(invalidNestedTail))
        XCTAssertFalse(SwiftProtoTesting_NestedTestAllTypes.isPathValid(invalidNestedPastScalar))

        let validNestedMask = Google_Protobuf_FieldMask(protoPaths: [validNestedPath])
        let invalidNestedMask = Google_Protobuf_FieldMask(protoPaths: [invalidNestedTail])
        XCTAssertTrue(validNestedMask.isValid(for: SwiftProtoTesting_NestedTestAllTypes.self))
        XCTAssertFalse(invalidNestedMask.isValid(for: SwiftProtoTesting_NestedTestAllTypes.self))

        var addedMask = Google_Protobuf_FieldMask()
        try addedMask.addPath(validNestedPath, of: SwiftProtoTesting_NestedTestAllTypes.self)
        XCTAssertEqual(addedMask.paths, [validNestedPath])
        XCTAssertThrowsError(
            try addedMask.addPath(invalidNestedTail, of: SwiftProtoTesting_NestedTestAllTypes.self)
        ) { error in
            XCTAssertEqual(error as? FieldMaskError, .invalidPath)
        }

        // Empty source & destination: merge and trim do not recurse or allocate
        // empty intermediate chains.
        let emptyNestedSrc = SwiftProtoTesting_NestedTestAllTypes()
        var emptyNestedDst = SwiftProtoTesting_NestedTestAllTypes()
        try emptyNestedDst.merge(from: emptyNestedSrc, fieldMask: validNestedMask)
        XCTAssertFalse(emptyNestedDst.hasChild)
        try emptyNestedDst.merge(from: emptyNestedSrc, fieldMask: invalidNestedMask)
        XCTAssertFalse(emptyNestedDst.hasChild)
        XCTAssertFalse(emptyNestedDst.trim(keeping: validNestedMask))
        XCTAssertFalse(emptyNestedDst.hasChild)

        // Shallow destination with empty source preserves untouched shallow
        // fields and stops once intermediate submessages are absent.
        var shallowDst = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.payload.optionalInt32 = 99
        }
        try shallowDst.merge(from: emptyNestedSrc, fieldMask: validNestedMask)
        XCTAssertEqual(shallowDst.child.payload.optionalInt32, 99)
        XCTAssertFalse(shallowDst.child.hasChild)

        // Trimming a shallow message with a deep mask strips non-matching
        // sibling fields while preserving the present intermediate container.
        XCTAssertTrue(shallowDst.trim(keeping: validNestedMask))
        XCTAssertTrue(shallowDst.hasChild)
        XCTAssertFalse(shallowDst.child.hasPayload)
        XCTAssertFalse(shallowDst.child.hasChild)

        // Shallow present empty source submessage materializes only up to the
        // source depth for valid paths and stays absent for invalid tails.
        let shallowEmptySrc = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child = SwiftProtoTesting_NestedTestAllTypes()
        }
        var validTailDst = SwiftProtoTesting_NestedTestAllTypes()
        try validTailDst.merge(from: shallowEmptySrc, fieldMask: validNestedMask)
        XCTAssertTrue(validTailDst.hasChild)
        XCTAssertFalse(validTailDst.child.hasChild)

        var invalidTailDst = SwiftProtoTesting_NestedTestAllTypes()
        try invalidTailDst.merge(from: shallowEmptySrc, fieldMask: invalidNestedMask)
        XCTAssertFalse(invalidTailDst.hasChild)

        // Self-recursive singular and oneof message paths.
        let fuzzPath = String(repeating: "singular_message.", count: depth) + "singular_int32"
        let fuzzOneofPath = String(repeating: "oneof_message.", count: depth) + "singular_int32"
        XCTAssertTrue(SwiftProtoTesting_Fuzz_Message.isPathValid(fuzzPath))
        XCTAssertTrue(SwiftProtoTesting_Fuzz_Message.isPathValid(fuzzOneofPath))
        var fuzzDst = SwiftProtoTesting_Fuzz_Message()
        try fuzzDst.merge(
            from: SwiftProtoTesting_Fuzz_Message(),
            fieldMask: .init(protoPaths: [fuzzPath, fuzzOneofPath])
        )
        XCTAssertFalse(fuzzDst.hasSingularMessage)
        XCTAssertNil(fuzzDst.o)

        // Mutually recursive proto3 message paths.
        let proto3Path = String(repeating: "optional_nested_message.corecursive.", count: depth / 2) + "optional_int32"
        let proto3Invalid = String(repeating: "optional_nested_message.corecursive.", count: depth / 2) + "nonexistent"
        XCTAssertTrue(SwiftProtoTesting_Test3_TestAllTypesProto3.isPathValid(proto3Path))
        XCTAssertFalse(SwiftProtoTesting_Test3_TestAllTypesProto3.isPathValid(proto3Invalid))
        var proto3Dst = SwiftProtoTesting_Test3_TestAllTypesProto3()
        try proto3Dst.merge(
            from: SwiftProtoTesting_Test3_TestAllTypesProto3(),
            fieldMask: .init(protoPaths: [proto3Path])
        )
        XCTAssertFalse(proto3Dst.hasOptionalNestedMessage)

        // Populated multi-level recursive messages exercise iterative
        // PathVisitor, zipper writeback, and leaf mergeMessage (including
        // overlapping singular message extensions).
        let populatedDepth = 150
        var deepSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 42
            $0.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32 = 7
        }
        var deepDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt64 = 100
            $0.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt64 = 9
        }
        for _ in 0..<populatedDepth {
            let nextSrc = deepSrc
            deepSrc = SwiftProtoTesting_Fuzz_Message.with { $0.singularMessage = nextSrc }
            let nextDst = deepDst
            deepDst = SwiftProtoTesting_Fuzz_Message.with { $0.singularMessage = nextDst }
        }
        let populatedLeafPath = String(repeating: "singular_message.", count: populatedDepth) + "singular_int32"
        var subPathMerged = deepDst
        try subPathMerged.merge(from: deepSrc, fieldMask: .init(protoPaths: [populatedLeafPath]))
        var leafCursor = subPathMerged
        for _ in 0..<populatedDepth {
            leafCursor = leafCursor.singularMessage
        }
        XCTAssertEqual(leafCursor.singularInt32, 42)
        XCTAssertEqual(leafCursor.singularInt64, 100)

        var fullLeafMerged = deepDst
        try fullLeafMerged.merge(from: deepSrc, fieldMask: .init(protoPaths: ["singular_message"]))
        var fullCursor = fullLeafMerged
        for _ in 0..<populatedDepth {
            fullCursor = fullCursor.singularMessage
        }
        XCTAssertEqual(fullCursor.singularInt32, 42)
        XCTAssertEqual(fullCursor.singularInt64, 100)
        XCTAssertEqual(fullCursor.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 7)
        XCTAssertEqual(fullCursor.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt64, 9)
    }

    // Absent intermediate submessages in both source and destination are not
    // materialized during merge or trim, and invalid sub-paths never create
    // intermediate containers.
    func testAbsentIntermediateSubmessagesNotMaterialized() throws {
        var dst = SwiftProtoTesting_TestAllTypes()
        try dst.merge(
            from: SwiftProtoTesting_TestAllTypes(),
            fieldMask: .init(protoPaths: "optional_nested_message.bb")
        )
        XCTAssertFalse(dst.hasOptionalNestedMessage)

        // An absent oneof message intermediate must not overwrite an active
        // unrelated oneof branch on destination.
        var oneofDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.o = .oneofInt32(77)
        }
        try oneofDst.merge(
            from: SwiftProtoTesting_Fuzz_Message(),
            fieldMask: .init(protoPaths: "oneof_message.singular_int32")
        )
        XCTAssertEqual(oneofDst.o, .oneofInt32(77))

        // Present empty source intermediate materializes only for valid paths.
        let presentEmptySrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = SwiftProtoTesting_Fuzz_Message()
        }
        var invalidSubDst = SwiftProtoTesting_Fuzz_Message()
        try invalidSubDst.merge(
            from: presentEmptySrc,
            fieldMask: .init(protoPaths: "singular_message.nonexistent")
        )
        XCTAssertFalse(invalidSubDst.hasSingularMessage)

        var validSubDst = SwiftProtoTesting_Fuzz_Message()
        try validSubDst.merge(
            from: presentEmptySrc,
            fieldMask: .init(protoPaths: "singular_message.singular_int32")
        )
        XCTAssertTrue(validSubDst.hasSingularMessage)

        // Invalid nested sub-path under a present Any does not materialize Any.
        let presentAnySrc = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalAny = Google_Protobuf_Any()
        }
        var invalidAnyDst = SwiftProtoTesting_Test3_TestAllTypesProto3()
        try invalidAnyDst.merge(
            from: presentAnySrc,
            fieldMask: .init(protoPaths: "optional_any.type_url.extra")
        )
        XCTAssertFalse(invalidAnyDst.hasOptionalAny)

        // Trimming an empty message creates no submessages and reports false
        // (matching C++ FieldMaskUtilTest.TrimMessage).
        var emptyMsg = SwiftProtoTesting_TestAllTypes()
        XCTAssertFalse(
            emptyMsg.trim(
                keeping: .init(protoPaths: ["optional_int32", "optional_bytes", "optional_nested_message.bb"])
            )
        )
        XCTAssertFalse(emptyMsg.hasOptionalInt32)
        XCTAssertFalse(emptyMsg.hasOptionalBytes)
        XCTAssertFalse(emptyMsg.hasOptionalNestedMessage)

        // Trimming preserves an active oneof branch even when another oneof
        // message branch's sub-path is also in the mask.
        var oneofTrimMsg = SwiftProtoTesting_TestAllTypes.with {
            $0.oneofUint32 = 11
        }
        XCTAssertFalse(
            oneofTrimMsg.trim(
                keeping: .init(protoPaths: ["oneof_uint32", "oneof_nested_message.bb"])
            )
        )
        XCTAssertEqual(oneofTrimMsg.oneofUint32, 11)
    }

    func testIterativeMergeAndTrimEdgeCases() throws {
        // 1. Interleaved multi-case oneof masks are order-independent.
        let oneofMsgSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.oneofMessage = .with {
                $0.singularInt32 = 11
                $0.singularInt64 = 22
            }
        }
        let oneofGroupSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.oneofGroup = .with { $0.groupField = 7 }
        }
        let maskOrderA = Google_Protobuf_FieldMask(protoPaths: [
            "oneof_message.singular_int32",
            "OneofGroup.group_field",
            "oneof_message.singular_int64",
        ])
        let maskOrderB = Google_Protobuf_FieldMask(protoPaths: [
            "OneofGroup.group_field",
            "oneof_message.singular_int32",
            "oneof_message.singular_int64",
        ])
        for mask in [maskOrderA, maskOrderB] {
            var dstFromGroup = oneofGroupSrc
            try dstFromGroup.merge(from: oneofMsgSrc, fieldMask: mask)
            XCTAssertEqual(dstFromGroup.o, .oneofMessage(oneofMsgSrc.oneofMessage))

            var dstFromMsg = oneofMsgSrc
            try dstFromMsg.merge(from: oneofGroupSrc, fieldMask: mask)
            XCTAssertEqual(dstFromMsg.o, .oneofGroup(oneofGroupSrc.oneofGroup))
        }

        // 2. Multiple overlapping regular, message/group/Any, nested, and
        // MessageSet extensions on the same parent message.
        let anyExt = MessageExtension<
            OptionalMessageExtensionField<Google_Protobuf_Any>,
            SwiftProtoTesting_Fuzz_Message
        >(_protobuf_fieldNumber: 1999, fieldName: "any_ext")
        let unknownBytes = Data([0xF8, 0x06, 0x01])  // field 111, varint 1

        let extSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularMessage = .with { $0.singularInt32 = 20 }
                $0.SwiftProtoTesting_Fuzz_repeatedInt32Ext = [3, 4]
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                    $0.singularInt32 = 200
                    $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                        $0.singularInt32 = 2000
                    }
                }
                $0.SwiftProtoTesting_Fuzz_singularGroupExt = .with {
                    $0.groupField = 33
                }
                $0.setExtensionValue(
                    ext: anyExt,
                    value: Google_Protobuf_Any.with {
                        $0.typeURL = "type.googleapis.com/src"
                    }
                )
                $0.singularMessageSet = .with {
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension = .with {
                        $0.aString = "merged"
                    }
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension =
                        SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2()
                }
            }
        }
        var extDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularMessage = .with { $0.singularInt64 = 10 }
                $0.SwiftProtoTesting_Fuzz_repeatedInt32Ext = [1, 2]
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                    $0.singularInt64 = 100
                    $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                        $0.singularInt64 = 1000
                    }
                }
                $0.SwiftProtoTesting_Fuzz_singularGroupExt = .with {
                    $0.unknownFields.append(protobufData: unknownBytes)
                }
                $0.setExtensionValue(
                    ext: anyExt,
                    value: Google_Protobuf_Any.with {
                        $0.typeURL = "type.googleapis.com/dst"
                        $0.value = Data([1, 2])
                    }
                )
                $0.singularMessageSet = .with {
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension = .with {
                        $0.unknownFields.append(protobufData: unknownBytes)
                    }
                    $0.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension = .with {
                        $0.anInt32 = 55
                    }
                }
            }
        }
        try extDst.merge(from: extSrc, fieldMask: .init(protoPaths: "singular_message"))
        let mergedExtParent = extDst.singularMessage
        XCTAssertEqual(mergedExtParent.singularMessage.singularInt32, 20)
        XCTAssertEqual(mergedExtParent.singularMessage.singularInt64, 10)
        XCTAssertEqual(mergedExtParent.SwiftProtoTesting_Fuzz_repeatedInt32Ext, [1, 2, 3, 4])
        XCTAssertEqual(mergedExtParent.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 200)
        XCTAssertEqual(mergedExtParent.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt64, 100)
        XCTAssertEqual(
            mergedExtParent.SwiftProtoTesting_Fuzz_singularMessageExt.SwiftProtoTesting_Fuzz_singularMessageExt
                .singularInt32,
            2000
        )
        XCTAssertEqual(
            mergedExtParent.SwiftProtoTesting_Fuzz_singularMessageExt.SwiftProtoTesting_Fuzz_singularMessageExt
                .singularInt64,
            1000
        )
        XCTAssertEqual(mergedExtParent.SwiftProtoTesting_Fuzz_singularGroupExt.groupField, 33)
        XCTAssertEqual(mergedExtParent.SwiftProtoTesting_Fuzz_singularGroupExt.unknownFields.data, unknownBytes)
        let mergedAnyExt = mergedExtParent.getExtensionValue(ext: anyExt)
        XCTAssertEqual(mergedAnyExt?.typeURL, "type.googleapis.com/src")
        XCTAssertEqual(mergedAnyExt?.value, Data([1, 2]))
        XCTAssertEqual(
            mergedExtParent.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension
                .aString,
            "merged"
        )
        XCTAssertEqual(
            mergedExtParent.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension1_messageSetExtension
                .unknownFields.data,
            unknownBytes
        )
        XCTAssertEqual(
            mergedExtParent.singularMessageSet.SwiftProtoTesting_Fuzz_AMessageSetMessageExtension2_messageSetExtension
                .anInt32,
            55
        )

        // 3. Mixed valid and invalid subtrees under a created ancestor, and
        // clearing a deep leaf when dst is populated and src is empty.
        let mixedSrc = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.child = SwiftProtoTesting_NestedTestAllTypes()
        }
        var mixedDst = SwiftProtoTesting_NestedTestAllTypes()
        try mixedDst.merge(
            from: mixedSrc,
            fieldMask: .init(protoPaths: ["child.child.nonexistent", "child.payload.optional_int32"])
        )
        XCTAssertTrue(mixedDst.hasChild)
        XCTAssertFalse(mixedDst.child.hasChild)
        XCTAssertFalse(mixedDst.child.hasPayload)

        var deepClearDst = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.child.payload.optionalInt32 = 99
            $0.child.child.payload.optionalInt64 = 88
        }
        try deepClearDst.merge(
            from: SwiftProtoTesting_NestedTestAllTypes(),
            fieldMask: .init(protoPaths: ["child.child.payload.optional_int32"])
        )
        XCTAssertFalse(deepClearDst.child.child.payload.hasOptionalInt32)
        XCTAssertEqual(deepClearDst.child.child.payload.optionalInt64, 88)

        // 4. Root Google_Protobuf_Any.trim and absent vs. present-empty intermediate Any.
        var rootAny = Google_Protobuf_Any.with {
            $0.typeURL = "type.googleapis.com/foo"
            $0.value = Data([1, 2, 3])
        }
        XCTAssertTrue(rootAny.trim(keeping: .init(protoPaths: ["type_url"])))
        XCTAssertEqual(rootAny.typeURL, "type.googleapis.com/foo")
        XCTAssertEqual(rootAny.value, Data())
        XCTAssertFalse(rootAny.trim(keeping: .init(protoPaths: ["type_url"])))

        var absentAnyDst = SwiftProtoTesting_Test3_TestAllTypesProto3()
        try absentAnyDst.merge(
            from: SwiftProtoTesting_Test3_TestAllTypesProto3(),
            fieldMask: .init(protoPaths: "optional_any.type_url")
        )
        XCTAssertFalse(absentAnyDst.hasOptionalAny)

        var presentEmptyAnyDst = SwiftProtoTesting_Test3_TestAllTypesProto3()
        try presentEmptyAnyDst.merge(
            from: SwiftProtoTesting_Test3_TestAllTypesProto3.with { $0.optionalAny = Google_Protobuf_Any() },
            fieldMask: .init(protoPaths: "optional_any.type_url")
        )
        XCTAssertTrue(presentEmptyAnyDst.hasOptionalAny)

        // 5. Self-merge with nested messages, repeated fields, extensions,
        // unknown fields, and Google_Protobuf_Any.
        var selfMsg = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.singularInt32 = 5
                $0.repeatedInt32 = [1, 2]
                $0.SwiftProtoTesting_Fuzz_repeatedInt32Ext = [10]
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with {
                    $0.singularInt32 = 7
                    $0.repeatedInt32 = [20]
                }
                $0.unknownFields.append(protobufData: unknownBytes)
            }
        }
        try selfMsg.merge(from: selfMsg, fieldMask: .init(protoPaths: ["singular_message"]))
        XCTAssertEqual(selfMsg.singularMessage.singularInt32, 5)
        XCTAssertEqual(selfMsg.singularMessage.repeatedInt32, [1, 2, 1, 2])
        XCTAssertEqual(selfMsg.singularMessage.SwiftProtoTesting_Fuzz_repeatedInt32Ext, [10, 10])
        XCTAssertEqual(selfMsg.singularMessage.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 7)
        XCTAssertEqual(selfMsg.singularMessage.SwiftProtoTesting_Fuzz_singularMessageExt.repeatedInt32, [20, 20])
        XCTAssertEqual(selfMsg.singularMessage.unknownFields.data, unknownBytes + unknownBytes)

        var selfAny = Google_Protobuf_Any.with {
            $0.typeURL = "type.googleapis.com/self"
            $0.value = Data([9, 8])
        }
        try selfAny.merge(from: selfAny, fieldMask: .init(protoPaths: ["type_url", "value"]))
        XCTAssertEqual(selfAny.typeURL, "type.googleapis.com/self")
        XCTAssertEqual(selfAny.value, Data([9, 8]))

        // 6. Flat multi-field validation and large invalid fan-out under a valid prefix.
        let flatMask = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int32", "optional_int64", "optional_uint32", "optional_string",
            "optional_bytes", "optional_nested_message", "repeated_int32",
        ])
        XCTAssertTrue(flatMask.isValid(for: SwiftProtoTesting_TestAllTypes.self))
        let invalidFanout = (0..<1_000).map { "child.nonexistent_\($0)" }
        var fanoutDst = SwiftProtoTesting_NestedTestAllTypes()
        try fanoutDst.merge(
            from: SwiftProtoTesting_NestedTestAllTypes.with { $0.child = SwiftProtoTesting_NestedTestAllTypes() },
            fieldMask: .init(protoPaths: invalidFanout)
        )
        XCTAssertFalse(fanoutDst.hasChild)

        // 7. One-sided extensions (src-only and dst-only) and atomic typeMismatch rollback.
        let oneSidedSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.SwiftProtoTesting_Fuzz_singularInt64Ext = 44
                $0.SwiftProtoTesting_Fuzz_singularMessageExt = .with { $0.singularInt32 = 88 }
            }
        }
        var oneSidedDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularMessage = .with {
                $0.SwiftProtoTesting_Fuzz_singularInt32Ext = 11
            }
        }
        try oneSidedDst.merge(from: oneSidedSrc, fieldMask: .init(protoPaths: ["singular_message"]))
        XCTAssertEqual(oneSidedDst.singularMessage.SwiftProtoTesting_Fuzz_singularInt32Ext, 11)
        XCTAssertEqual(oneSidedDst.singularMessage.SwiftProtoTesting_Fuzz_singularInt64Ext, 44)
        XCTAssertEqual(oneSidedDst.singularMessage.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32, 88)

        let intConflictExt = MessageExtension<
            OptionalExtensionField<ProtobufInt32>,
            SwiftProtoTesting_Fuzz_Message
        >(_protobuf_fieldNumber: 1998, fieldName: "int_conflict_ext")
        let stringConflictExt = MessageExtension<
            OptionalExtensionField<ProtobufString>,
            SwiftProtoTesting_Fuzz_Message
        >(_protobuf_fieldNumber: 1998, fieldName: "string_conflict_ext")
        let conflictSrc = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 2
            $0.singularMessage = .with {
                $0.setExtensionValue(ext: stringConflictExt, value: "mismatch")
            }
        }
        var conflictDst = SwiftProtoTesting_Fuzz_Message.with {
            $0.singularInt32 = 1
            $0.singularMessage = .with {
                $0.setExtensionValue(ext: intConflictExt, value: 99)
            }
        }
        let originalConflictDst = conflictDst
        XCTAssertThrowsError(
            try conflictDst.merge(
                from: conflictSrc,
                fieldMask: .init(protoPaths: ["singular_int32", "singular_message"])
            )
        ) { error in
            XCTAssertEqual(error as? PathDecodingError, .typeMismatch)
        }
        XCTAssertEqual(conflictDst, originalConflictDst)

        // 8. Multi-level createdAncestorCount >= 2 invalid vs. valid deep tail pruning.
        let twoLevelEmptySrc = SwiftProtoTesting_NestedTestAllTypes.with {
            $0.child.child = SwiftProtoTesting_NestedTestAllTypes()
        }
        var twoLevelInvalidDst = SwiftProtoTesting_NestedTestAllTypes()
        try twoLevelInvalidDst.merge(
            from: twoLevelEmptySrc,
            fieldMask: .init(protoPaths: ["child.child.child.nonexistent"])
        )
        XCTAssertFalse(twoLevelInvalidDst.hasChild)

        var twoLevelValidDst = SwiftProtoTesting_NestedTestAllTypes()
        try twoLevelValidDst.merge(
            from: twoLevelEmptySrc,
            fieldMask: .init(protoPaths: ["child.child.child.payload.optional_int32"])
        )
        XCTAssertTrue(twoLevelValidDst.hasChild)
        XCTAssertTrue(twoLevelValidDst.child.hasChild)
        XCTAssertFalse(twoLevelValidDst.child.child.hasChild)

        // 9. Exact UTF-8 field name matching: U+212A (KELVIN SIGN) must never
        // collide with ASCII "K" in FieldMaskPathTree or PathStepKey caches.
        XCTAssertTrue(KelvinFieldMaskTestMessage.isPathValid("K.K.foo"))
        XCTAssertFalse(KelvinFieldMaskTestMessage.isPathValid("K.\u{212A}.foo"))
        XCTAssertFalse(KelvinFieldMaskTestMessage.isPathValid("\u{212A}.foo"))

        let kelvinAfterValid = Google_Protobuf_FieldMask(protoPaths: ["K.foo", "\u{212A}.foo"])
        let kelvinBeforeValid = Google_Protobuf_FieldMask(protoPaths: ["\u{212A}.foo", "K.foo"])
        XCTAssertFalse(kelvinAfterValid.isValid(for: KelvinFieldMaskTestMessage.self))
        XCTAssertFalse(kelvinBeforeValid.isValid(for: KelvinFieldMaskTestMessage.self))

        var kelvinTrim = KelvinFieldMaskTestMessage.with {
            $0.k.foo = 1
            $0.k.bar = 2
        }
        XCTAssertFalse(kelvinTrim.trim(keeping: kelvinAfterValid))
        XCTAssertEqual(kelvinTrim.k.bar, 2)

        let kelvinSrc = KelvinFieldMaskTestMessage.with {
            $0.k.k.foo = 10
            $0.k.k.bar = 20
            $0.k.other = 30
        }
        // Invalid "K.\u{212A}" must not promote "K.K.foo" to a full "K.K" merge.
        var noEscalationDst = KelvinFieldMaskTestMessage()
        try noEscalationDst.merge(
            from: kelvinSrc,
            fieldMask: .init(protoPaths: ["K.K.foo", "K.\u{212A}"])
        )
        XCTAssertEqual(noEscalationDst.k.k.foo, 10)
        XCTAssertEqual(noEscalationDst.k.k.bar, 0)

        // Invalid "K.\u{212A}" before valid "K.K.foo" or "K.K" must not drop the valid path.
        var noDropSubDst = KelvinFieldMaskTestMessage()
        try noDropSubDst.merge(
            from: kelvinSrc,
            fieldMask: .init(protoPaths: ["K.\u{212A}", "K.K.foo"])
        )
        XCTAssertEqual(noDropSubDst.k.k.foo, 10)
        XCTAssertEqual(noDropSubDst.k.k.bar, 0)

        var noDropFullDst = KelvinFieldMaskTestMessage()
        try noDropFullDst.merge(
            from: kelvinSrc,
            fieldMask: .init(protoPaths: ["K.\u{212A}", "K.K"])
        )
        XCTAssertEqual(noDropFullDst.k.k.foo, 10)
        XCTAssertEqual(noDropFullDst.k.k.bar, 20)

        // `.multiple` child dictionary must keep "K.\u{212A}" distinct from "K.K" / "K.K.foo"
        // alongside sibling "K.other" (neither dropping "K.K" nor escalating "K.K.foo").
        var multiKelvinDropDst = KelvinFieldMaskTestMessage()
        try multiKelvinDropDst.merge(
            from: kelvinSrc,
            fieldMask: .init(protoPaths: ["K.\u{212A}", "K.other", "K.K"])
        )
        XCTAssertEqual(multiKelvinDropDst.k.other, 30)
        XCTAssertEqual(multiKelvinDropDst.k.k.foo, 10)
        XCTAssertEqual(multiKelvinDropDst.k.k.bar, 20)

        var multiKelvinEscalateDst = KelvinFieldMaskTestMessage()
        try multiKelvinEscalateDst.merge(
            from: kelvinSrc,
            fieldMask: .init(protoPaths: ["K.other", "K.K.foo", "K.\u{212A}"])
        )
        XCTAssertEqual(multiKelvinEscalateDst.k.other, 30)
        XCTAssertEqual(multiKelvinEscalateDst.k.k.foo, 10)
        XCTAssertEqual(multiKelvinEscalateDst.k.k.bar, 0)

        // `hasAnyValidPath` must not materialize an ancestor when a deeper invalid
        // U+212A segment follows a valid "K" segment that populated `validationCache`.
        let kelvinEmptyChildSrc = KelvinFieldMaskTestMessage.with {
            $0.k = KelvinFieldMaskTestMessage()
        }
        var kelvinAbsentDst = KelvinFieldMaskTestMessage()
        try kelvinAbsentDst.merge(
            from: kelvinEmptyChildSrc,
            fieldMask: .init(protoPaths: ["K.K.K.\u{212A}.foo"])
        )
        XCTAssertFalse(kelvinAbsentDst.hasK)
    }

    // Sub-path merges on Google_Protobuf_Any ("type_url" and "value", nested or
    // top-level) must keep AnyMessageStorage invariants intact and preserve
    // decoded binary depth budgets.
    func testMergeAnySubPathsPreserveStorageInvariants() throws {
        let originalInner = SwiftProtoTesting_TestAllTypes.with { $0.optionalInt32 = 42 }
        let expectedBytes: Data = try originalInner.serializedBytes()

        // Changing or clearing type_url on a .message destination must materialize
        // the payload to .binary so type_url and state never disagree or resurrect
        // the old type URL.
        var dstNested = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalAny = try Google_Protobuf_Any(message: originalInner)
        }
        let srcChangedType = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalAny.typeURL = "type.googleapis.com/google.protobuf.Empty"
        }
        try dstNested.merge(
            from: srcChangedType,
            fieldMask: .init(protoPaths: "optional_any.type_url")
        )
        XCTAssertEqual(dstNested.optionalAny.typeURL, "type.googleapis.com/google.protobuf.Empty")
        XCTAssertEqual(dstNested.optionalAny.value, expectedBytes)
        XCTAssertFalse(dstNested.optionalAny.textFormatString().contains("optional_int32"))

        // Clearing type_url to "" on a .message destination must not resurrect the
        // old type URL in text or JSON output.
        var dstTopAny = try Google_Protobuf_Any(message: originalInner)
        let emptyAny = Google_Protobuf_Any()
        try dstTopAny.merge(from: emptyAny, fieldMask: .init(protoPaths: "type_url"))
        XCTAssertEqual(dstTopAny.typeURL, "")
        XCTAssertEqual(dstTopAny.value, expectedBytes)
        XCTAssertFalse(dstTopAny.textFormatString().contains(SwiftProtoTesting_TestAllTypes.protoMessageName))

        // Invalid sub-paths under Google_Protobuf_Any are rejected cleanly.
        XCTAssertTrue(Google_Protobuf_Any.isPathValid("type_url"))
        XCTAssertTrue(Google_Protobuf_Any.isPathValid("value"))
        XCTAssertFalse(Google_Protobuf_Any.isPathValid("unknown"))
        XCTAssertFalse(Google_Protobuf_Any.isPathValid("type_url.extra"))
        XCTAssertFalse(Google_Protobuf_Any.isPathValid("value.extra"))

        // Merging "value" (alone or alongside "type_url") from a binary-decoded Any
        // must preserve its decoded recursion budget.
        let deepInner = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalInt32 = 123
        }
        let outerOriginal = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(message: deepInner)
        }
        let wireBytes: Data = try outerOriginal.serializedBytes()
        var tightOptions = BinaryDecodingOptions()
        // Outer -> optionalNestedMessage (3) -> corecursive (2) -> optionalAny (1).
        tightOptions.messageDepthLimit = 4
        let tightSrc = try SwiftProtoTesting_Test3_TestAllTypesProto3(
            serializedBytes: wireBytes,
            options: tightOptions
        )

        // Nested "value" sub-path preserves budget.
        var dstValueOnly = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny.typeURL =
                "type.googleapis.com/\(SwiftProtoTesting_Test3_TestAllTypesProto3.protoMessageName)"
        }
        try dstValueOnly.merge(
            from: tightSrc,
            fieldMask: .init(protoPaths: "optional_nested_message.corecursive.optional_any.value")
        )
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: dstValueOnly.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }

        // Nested ["type_url", "value"] preserves budget regardless of mask order.
        var dstBothSubPaths = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(
                message: Google_Protobuf_Int32Value(1)
            )
        }
        try dstBothSubPaths.merge(
            from: tightSrc,
            fieldMask: .init(protoPaths: [
                "optional_nested_message.corecursive.optional_any.type_url",
                "optional_nested_message.corecursive.optional_any.value",
            ])
        )
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(
                unpackingAny: dstBothSubPaths.optionalNestedMessage.corecursive.optionalAny
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }

        // Top-level Google_Protobuf_Any sub-path merge preserves budget on both
        // value write and subsequent type_url update.
        var dstRootAny = Google_Protobuf_Any()
        try dstRootAny.merge(
            from: tightSrc.optionalNestedMessage.corecursive.optionalAny,
            fieldMask: .init(protoPaths: ["type_url", "value"])
        )
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(unpackingAny: dstRootAny)
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }
        let sameTypeOnly = Google_Protobuf_Any.with {
            $0.typeURL = "type.googleapis.com/\(SwiftProtoTesting_Test3_TestAllTypesProto3.protoMessageName)"
        }
        var dstRootBinary = tightSrc.optionalNestedMessage.corecursive.optionalAny
        dstRootBinary.typeURL = "type.googleapis.com/example.Other"
        try dstRootBinary.merge(from: sameTypeOnly, fieldMask: .init(protoPaths: "type_url"))
        XCTAssertThrowsError(
            try SwiftProtoTesting_Test3_TestAllTypesProto3(unpackingAny: dstRootBinary)
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .messageDepthLimit)
        }
    }

    // Deferred JSON-decoded Any payloads with unregistered types must survive
    // leaf merges when no transcoding is needed and propagate
    // BinaryEncodingError.anyTranscodeFailure when merging onto a non-empty Any.
    func testMergeLeafMessageWithDeferredJSONAny() throws {
        let json = """
            {
              "optionalInt32": 999,
              "optionalNestedMessage": {
                "corecursive": {
                  "optionalAny": {
                    "@type": "type.googleapis.com/example.UnregisteredType",
                    "foo": 1
                  },
                  "repeatedAny": [
                    {
                      "@type": "type.googleapis.com/example.UnregisteredType",
                      "bar": 2
                    }
                  ]
                }
              },
              "optionalAny": {
                "@type": "type.googleapis.com/example.UnregisteredType",
                "baz": 3
              }
            }
            """
        let src = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: json)
        let mask = Google_Protobuf_FieldMask(protoPaths: "optional_nested_message")

        // Destination lacks optionalAny: deferred .contentJSON is preserved cleanly.
        var dstEmptyAny = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalNestedMessage.corecursive.optionalInt32 = 10
        }
        try dstEmptyAny.merge(from: src, fieldMask: mask)
        XCTAssertEqual(dstEmptyAny.optionalNestedMessage.corecursive.optionalInt32, 10)
        XCTAssertEqual(
            dstEmptyAny.optionalNestedMessage.corecursive.optionalAny.typeURL,
            "type.googleapis.com/example.UnregisteredType"
        )
        XCTAssertEqual(dstEmptyAny.optionalNestedMessage.corecursive.repeatedAny.count, 1)
        let encoded = try dstEmptyAny.jsonString()
        XCTAssertTrue(encoded.contains("\"foo\":1"))
        XCTAssertTrue(encoded.contains("\"bar\":2"))

        // Destination already has a non-empty optionalAny: transcoding failure must
        // propagate instead of being swallowed, and destination must stay intact
        // even when earlier paths in a multi-path mask already mutated the working copy.
        var dstNonEmptyAny = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalInt32 = 1
            $0.optionalNestedMessage.corecursive.optionalInt32 = 10
            $0.optionalNestedMessage.corecursive.optionalAny = try Google_Protobuf_Any(
                message: Google_Protobuf_Int32Value(5)
            )
        }
        let snapshot = dstNonEmptyAny
        let multiPathMask = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int32",
            "optional_nested_message",
        ])
        XCTAssertThrowsError(try dstNonEmptyAny.merge(from: src, fieldMask: multiPathMask)) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }
        XCTAssertEqual(dstNonEmptyAny, snapshot)
        XCTAssertEqual(dstNonEmptyAny.optionalInt32, 1)

        // Sub-path optional_any.type_url avoids transcoding source while materializing
        // a .message destination; optional_any.value propagates source transcode error.
        let intVal = Google_Protobuf_Int32Value(42)
        let intValBytes: Data = try intVal.serializedBytes()
        var dstSubPath = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalAny = try Google_Protobuf_Any(message: intVal)
        }
        try dstSubPath.merge(from: src, fieldMask: .init(protoPaths: "optional_any.type_url"))
        XCTAssertEqual(dstSubPath.optionalAny.typeURL, "type.googleapis.com/example.UnregisteredType")
        XCTAssertEqual(dstSubPath.optionalAny.value, intValBytes)
        XCTAssertThrowsError(
            try dstSubPath.merge(from: src, fieldMask: .init(protoPaths: "optional_any.value"))
        ) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }

        // Changing type_url on a destination holding unregistered .contentJSON fails
        // atomically without committing earlier paths in the mask.
        var dstUnregisteredJSON = src
        dstUnregisteredJSON.optionalInt32 = 7
        let dstUnregisteredSnapshot = dstUnregisteredJSON
        let validSrc = try SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalInt32 = 88
            $0.optionalAny = try Google_Protobuf_Any(message: Google_Protobuf_Int32Value(9))
        }
        XCTAssertThrowsError(
            try dstUnregisteredJSON.merge(
                from: validSrc,
                fieldMask: .init(protoPaths: ["optional_int32", "optional_any.type_url"])
            )
        ) { error in
            XCTAssertEqual(error as? BinaryEncodingError, .anyTranscodeFailure)
        }
        XCTAssertEqual(dstUnregisteredJSON, dstUnregisteredSnapshot)
        XCTAssertEqual(dstUnregisteredJSON.optionalInt32, 7)

        // Overwriting both type_url and value on a destination holding unregistered
        // .contentJSON succeeds without attempting to transcode the discarded JSON.
        try dstUnregisteredJSON.merge(
            from: validSrc,
            fieldMask: .init(protoPaths: ["optional_any.type_url", "optional_any.value"])
        )
        XCTAssertEqual(dstUnregisteredJSON.optionalAny.typeURL, validSrc.optionalAny.typeURL)
        XCTAssertEqual(
            try Google_Protobuf_Int32Value(unpackingAny: dstUnregisteredJSON.optionalAny).value,
            9
        )

        // Changing type_url on a destination holding registered .contentJSON
        // materializes its binary payload under the new type_url.
        let registeredJSON = """
            {
              "optionalAny": {
                "@type": "type.googleapis.com/google.protobuf.Int32Value",
                "value": 42
              }
            }
            """
        var dstRegisteredJSON = try SwiftProtoTesting_Test3_TestAllTypesProto3(jsonString: registeredJSON)
        let newTypeOnly = SwiftProtoTesting_Test3_TestAllTypesProto3.with {
            $0.optionalAny.typeURL = "type.googleapis.com/google.protobuf.Empty"
        }
        try dstRegisteredJSON.merge(
            from: newTypeOnly,
            fieldMask: .init(protoPaths: "optional_any.type_url")
        )
        XCTAssertEqual(dstRegisteredJSON.optionalAny.typeURL, "type.googleapis.com/google.protobuf.Empty")
        XCTAssertEqual(dstRegisteredJSON.optionalAny.value, intValBytes)
    }

    // Reproduces the report in issue #1875: merging with a mask that covers
    // every field should not drop fields of the destination that the source
    // leaves unset. Singular primitives still follow the default of copying
    // the source value (its default when unset), while the message field is
    // preserved.
    func testMergeAllFieldsKeepsUnsetSourceFields() throws {
        var message = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt64 = 1
            model.optionalString = "blah"
            model.repeatedInt32 = [3, 4]
            model.optionalNestedMessage = .with { nested in
                nested.bb = 9
            }
        }

        let secondMessage = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt64 = 2
        }

        let fieldMask = Google_Protobuf_FieldMask(allFieldsOf: SwiftProtoTesting_TestAllTypes.self)
        try message.merge(from: secondMessage, fieldMask: fieldMask)

        XCTAssertEqual(message.optionalInt64, 2)
        XCTAssertEqual(message.repeatedInt32, [3, 4])
        XCTAssertTrue(message.hasOptionalNestedMessage)
        XCTAssertEqual(message.optionalNestedMessage.bb, 9)
    }

    // Checks merge functionality for repeated field masks.
    func testMergeRepeatedFieldsOfMessage() throws {
        var message = SwiftProtoTesting_TestAllTypes.with { model in
            model.repeatedInt32 = [1, 2]
        }

        let secondMessage = SwiftProtoTesting_TestAllTypes.with { model in
            model.repeatedInt32 = [3, 4]
        }

        let fieldMask = Google_Protobuf_FieldMask(protoPaths: ["repeated_int32"])

        // Checks without replacing repeated fields
        try message.merge(from: secondMessage, fieldMask: fieldMask)
        XCTAssertEqual(message.repeatedInt32, [1, 2, 3, 4])

        // Checks with replacing repeated fields
        var options = Google_Protobuf_FieldMask.MergeOptions()
        options.replaceRepeatedFields = true
        try message.merge(from: secondMessage, fieldMask: fieldMask, mergeOption: options)
        XCTAssertEqual(message.repeatedInt32, [3, 4])
    }

    // Checks merge functionality for map field masks.
    func testMergeMapFieldsOfMessage() throws {
        var message = SwiftProtoTesting_Fuzz_Message.with { model in
            model.mapInt32String = [1: "a", 2: "c"]
        }

        let secondMessage = SwiftProtoTesting_Fuzz_Message.with { model in
            model.mapInt32String = [2: "b"]
        }

        let fieldMask = Google_Protobuf_FieldMask(protoPaths: ["map_int32_string"])

        // Checks without replacing repeated fields
        try message.merge(from: secondMessage, fieldMask: fieldMask)
        XCTAssertEqual(message.mapInt32String, [1: "a", 2: "b"])

        // Checks with replacing repeated fields
        var options = Google_Protobuf_FieldMask.MergeOptions()
        options.replaceRepeatedFields = true
        try message.merge(from: secondMessage, fieldMask: fieldMask, mergeOption: options)
        XCTAssertEqual(message.mapInt32String, [2: "b"])
    }

    // Checks trim functionality for field masks.
    func testTrimFieldsOfMessage() throws {
        var message = SwiftProtoTesting_TestAllTypes.with { model in
            model.optionalInt32 = 1
            model.optionalNestedMessage = .with { nested in
                nested.bb = 2
            }
        }

        // Checks trim to be successful.
        let r1 = message.trim(keeping: .init(protoPaths: "optional_nested_message.bb"))
        XCTAssertTrue(r1)
        XCTAssertEqual(message.optionalInt32, 0)
        XCTAssertEqual(message.optionalNestedMessage.bb, 2)

        // Checks trim should do nothing with an empty fieldMask.
        let r2 = message.trim(keeping: .init())
        XCTAssertFalse(r2)

        // Checks trim should return false if nothing has been changed.
        let r3 = message.trim(keeping: .init(protoPaths: "optional_nested_message.bb"))
        XCTAssertFalse(r3)

        // Checks trim to be unsuccessful with an invalid fieldMask.
        let r4 = message.trim(keeping: .init(protoPaths: "invalid_path"))
        XCTAssertFalse(r4)
    }

    // Checks trim functionality for field masks when applies on a extensible message.
    func testTrimFieldsOfMessageWithExtension() throws {
        var message = SwiftProtoTesting_Fuzz_Message()
        message.singularInt32 = 1
        message.SwiftProtoTesting_Fuzz_singularInt32Ext = 1
        let mask = Google_Protobuf_FieldMask(protoPaths: ["singular_string"])

        // Checks trim should retain extensions while removes other fields.
        let r1 = message.trim(keeping: mask)
        XCTAssertTrue(r1)
        XCTAssertEqual(message.SwiftProtoTesting_Fuzz_singularInt32Ext, .init(1))
        XCTAssertEqual(message.singularInt32, .init(0))

        // Checks trim should do nothing (fields are already removed) and still retain extension fields.
        let r2 = message.trim(keeping: mask)
        XCTAssertFalse(r2)
        XCTAssertEqual(message.SwiftProtoTesting_Fuzz_singularInt32Ext, .init(1))
    }

    // Checks `isPathValid` func
    // 1. Valid primitive path.
    // 2, 3. Valid nested path. (for message and group)
    // 4. Invalid primitive path.
    // 5, 6. Invalid nested path.
    // 7, 8. Invalid path after map and repeated.
    // 9. Invalid path after group.
    func testIsPathValid() {
        XCTAssertTrue(SwiftProtoTesting_TestAllTypes.isPathValid("optional_int32"))
        XCTAssertTrue(SwiftProtoTesting_TestAllTypes.isPathValid("optional_nested_message.bb"))
        XCTAssertTrue(SwiftProtoTesting_Fuzz_Message.isPathValid("SingularGroup.group_field"))
        XCTAssertFalse(SwiftProtoTesting_TestAllTypes.isPathValid("optional_int"))
        XCTAssertFalse(SwiftProtoTesting_TestAllTypes.isPathValid("optional_nested_message.bc"))
        XCTAssertFalse(SwiftProtoTesting_TestAllTypes.isPathValid("optional_nested_message.bb.a"))
        XCTAssertFalse(SwiftProtoTesting_TestAllTypes.isPathValid("repeatedInt32.a"))
        XCTAssertFalse(SwiftProtoTesting_Fuzz_Message.isPathValid("map_bool_int32.a"))
        XCTAssertFalse(SwiftProtoTesting_Fuzz_Message.isPathValid("SingularGroup.a"))
    }

    // Checks `isValid` func of FieldMask.
    // 1. Empty field mask is always valid.
    // 2, 3. Valid field masks.
    // 4, 5. Invalid field masks.
    func testIsFieldMaskValid() {
        let m1 = Google_Protobuf_FieldMask()
        let m2 = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int32",
            "optional_nested_message.bb",
        ])
        let m3 = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int32",
            "optional_nested_message",
        ])
        let m4 = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int32",
            "optional_nested_message.bc",
        ])
        let m5 = Google_Protobuf_FieldMask(protoPaths: [
            "optional_int",
            "optional_nested_message.bb",
        ])
        XCTAssertTrue(m1.isValid(for: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertTrue(m2.isValid(for: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertTrue(m3.isValid(for: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(m4.isValid(for: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertFalse(m5.isValid(for: SwiftProtoTesting_TestAllTypes.self))
    }

    // Checks canonincal form of field mask.
    // 1. Sub-message with parent in the paths should be excluded.
    // 2. Canonincal form should be sorted.
    // 3. More nested levels of paths with duplicates.
    // 4. Two siblings with their parent should be excluded.
    func testCanonicalFieldMask() {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["a.b", "a", "b"])
        XCTAssertEqual(m1.canonical.paths, ["a", "b"])
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["b", "a"])
        XCTAssertEqual(m2.canonical.paths, ["a", "b"])
        let m3 = Google_Protobuf_FieldMask(protoPaths: ["c", "a.b.c", "a.b", "a.b", "a.b.c.d"])
        XCTAssertEqual(m3.canonical.paths, ["a.b", "c"])
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["a.c", "a", "a.b"])
        XCTAssertEqual(m4.canonical.paths, ["a"])
    }

    // Checks `addPath` func of fieldMask with:
    //  - Valid primitive path should be added.
    //  - Valid nested path should be added.
    //  - Invalid path should throw error.
    func testAddPathToFieldMask() throws {
        var mask = Google_Protobuf_FieldMask()
        XCTAssertNoThrow(try mask.addPath("optional_int32", of: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertEqual(mask.paths, ["optional_int32"])
        XCTAssertNoThrow(try mask.addPath("optional_nested_message.bb", of: SwiftProtoTesting_TestAllTypes.self))
        XCTAssertEqual(mask.paths, ["optional_int32", "optional_nested_message.bb"])
        XCTAssertThrowsError(try mask.addPath("optional_int", of: SwiftProtoTesting_TestAllTypes.self))
    }

    // Check `contains` func of fieldMask.
    // 1. Parent contains sub-message.
    // 2. Path contains itself.
    // 3. Sub-message does not contain its parent.
    // 4. Two different paths does not contain each other.
    // 5. Two different sub-paths does not contain each other.
    func testPathContainsInFieldMask() {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["a"])
        XCTAssertTrue(m1.contains("a.b"))
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["a"])
        XCTAssertTrue(m2.contains("a"))
        let m3 = Google_Protobuf_FieldMask(protoPaths: ["a.b"])
        XCTAssertFalse(m3.contains("a"))
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["a"])
        XCTAssertFalse(m4.contains("b"))
        let m5 = Google_Protobuf_FieldMask(protoPaths: ["a.b"])
        XCTAssertFalse(m5.contains("a.c"))
    }

    // Checks inits of fieldMask with:
    //  - All fields of a message type.
    //  - Particular field numbers of a message type.
    func testFieldPathMessageInits() throws {
        let m1 = Google_Protobuf_FieldMask(allFieldsOf: SwiftProtoTesting_TestAny.self)
        XCTAssertEqual(m1.paths.sorted(), ["any_value", "int32_value", "repeated_any_value", "text"])
        let m2 = try Google_Protobuf_FieldMask(fieldNumbers: [1, 2], of: SwiftProtoTesting_TestAny.self)
        XCTAssertEqual(m2.paths.sorted(), ["any_value", "int32_value"])
        XCTAssertThrowsError(try Google_Protobuf_FieldMask(fieldNumbers: [10], of: SwiftProtoTesting_TestAny.self))
    }

    // Checks that json names of paths should not be contained in mask field with allFieldsOf init.
    func testFieldMaskAllPathsWithUniqueName() {
        let mask = Google_Protobuf_FieldMask(allFieldsOf: SwiftProtoTesting_Fuzz_Message.self)
        // proto name is included
        XCTAssertTrue(mask.paths.contains("SingularGroup"))
        // json name is not included
        XCTAssertFalse(mask.paths.contains("singulargroup"))
    }

    // Checks `union` func of fieldMask.
    func testUnionFieldMasks() throws {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["b", "c"])
        XCTAssertEqual(m1.union(m2).paths, ["a", "b", "c"])

        let m3 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m3.union(m4).paths, ["a", "b", "c", "d"])

        let m5 = Google_Protobuf_FieldMask()
        let m6 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m5.union(m6).paths, ["c", "d"])

        let m7 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m8 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        XCTAssertEqual(m7.union(m8).paths, ["a", "b"])

        let m9 = Google_Protobuf_FieldMask(protoPaths: ["a", "a"])
        let m10 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        XCTAssertEqual(m9.union(m10).paths, ["a", "b"])
    }

    // Checks `intersect` func of fieldMask.
    func testIntersectFieldMasks() throws {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["b", "c"])
        XCTAssertEqual(m1.intersect(m2).paths, ["b"])

        let m3 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m3.intersect(m4).paths, [])

        let m5 = Google_Protobuf_FieldMask()
        let m6 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m5.intersect(m6).paths, [])

        let m7 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m8 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        XCTAssertEqual(m7.intersect(m8).paths, ["a", "b"])

        let m9 = Google_Protobuf_FieldMask(protoPaths: ["a", "a"])
        let m10 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        XCTAssertEqual(m9.intersect(m10).paths, ["a"])
    }

    // Checks `substract` func of fieldMask.
    func testSubtractFieldMasks() throws {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["b", "c"])
        XCTAssertEqual(m1.subtract(m2).paths, ["a"])

        let m3 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m3.subtract(m4).paths, ["a", "b"])

        let m5 = Google_Protobuf_FieldMask()
        let m6 = Google_Protobuf_FieldMask(protoPaths: ["c", "d"])
        XCTAssertEqual(m5.subtract(m6).paths, [])

        let m7 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        let m8 = Google_Protobuf_FieldMask(protoPaths: ["a", "b"])
        XCTAssertEqual(m7.subtract(m8).paths, [])

        let m9 = Google_Protobuf_FieldMask(protoPaths: ["a", "a"])
        let m10 = Google_Protobuf_FieldMask(protoPaths: ["b"])
        XCTAssertEqual(m9.subtract(m10).paths, ["a"])
    }

    // Checks `intersect` and `subtract` when one path covers another
    // ("a" covers "a.b", same as `contains`). Cases from upstream
    // field_mask_util_test.cc TestIntersect and TestSubtract.
    func testIntersectAndSubtractWithSubPaths() throws {
        let m1 = Google_Protobuf_FieldMask(protoPaths: ["foo.bar.baz", "quz"])
        let m2 = Google_Protobuf_FieldMask(protoPaths: ["foo.bar", "bar"])
        XCTAssertEqual(m1.intersect(m2).paths, ["foo.bar.baz"])
        XCTAssertEqual(m2.intersect(m1).paths, ["foo.bar.baz"])

        // Upstream regression test for b/72727550.
        let m3 = Google_Protobuf_FieldMask(protoPaths: ["optional_foreign_message.c"])
        let m4 = Google_Protobuf_FieldMask(protoPaths: ["optional_foreign_message", "optional_nested_message"])
        XCTAssertEqual(m3.subtract(m4).paths, [])

        let m5 = Google_Protobuf_FieldMask(protoPaths: ["optional_nested_message"])
        let m6 = Google_Protobuf_FieldMask(protoPaths: ["optional_nested_message.nonexist_field"])
        XCTAssertEqual(m5.subtract(m6).paths, ["optional_nested_message"])

        // Only whole path components count.
        let m7 = Google_Protobuf_FieldMask(protoPaths: ["ab", "a.b"])
        let m8 = Google_Protobuf_FieldMask(protoPaths: ["a"])
        XCTAssertEqual(m7.intersect(m8).paths, ["a.b"])
        XCTAssertEqual(m7.subtract(m8).paths, ["ab"])

        // A parent and its sub-path collapse to the parent, even when one
        // input isn't canonical (matches C++ FieldMaskUtil::Intersect).
        let m9 = Google_Protobuf_FieldMask(protoPaths: ["foo"])
        let m10 = Google_Protobuf_FieldMask(protoPaths: ["foo.bar", "foo"])
        XCTAssertEqual(m9.intersect(m10).paths, ["foo"])
        XCTAssertEqual(m10.intersect(m9).paths, ["foo"])

        // Removing a field from a mask has to remove its sub-paths too, or
        // merging with the result still writes into that field.
        let source = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt32 = 1
            $0.optionalForeignMessage.c = 2
        }
        let requested = Google_Protobuf_FieldMask(protoPaths: ["optional_int32", "optional_foreign_message.c"])
        let allowed = requested.subtract(.init(protoPaths: ["optional_foreign_message"]))
        XCTAssertEqual(allowed.paths, ["optional_int32"])
        var message = SwiftProtoTesting_TestAllTypes()
        try message.merge(from: source, fieldMask: allowed)
        XCTAssertEqual(message.optionalInt32, 1)
        XCTAssertFalse(message.hasOptionalForeignMessage)
    }

    // Deep dotted paths in `intersect` and `subtract` must run in linear time
    // and memory without quadratic prefix allocation, while preserving exact
    // dot-segment coverage including malformed dotted paths.
    func testIntersectAndSubtractDeepPaths() {
        let deepPath = String(repeating: "child.", count: 50_000) + "payload.optional_int32"
        let deepMask = Google_Protobuf_FieldMask(protoPaths: [deepPath])
        let rootMask = Google_Protobuf_FieldMask(protoPaths: ["child"])
        let otherMask = Google_Protobuf_FieldMask(protoPaths: ["payload"])

        XCTAssertEqual(deepMask.intersect(deepMask).paths, [deepPath])
        XCTAssertEqual(deepMask.intersect(rootMask).paths, [deepPath])
        XCTAssertEqual(rootMask.intersect(deepMask).paths, [deepPath])
        XCTAssertEqual(deepMask.intersect(otherMask).paths, [])

        XCTAssertEqual(deepMask.subtract(rootMask).paths, [])
        XCTAssertEqual(deepMask.subtract(deepMask).paths, [])
        XCTAssertEqual(deepMask.subtract(otherMask).paths, [deepPath])
        XCTAssertEqual(rootMask.subtract(deepMask).paths, ["child"])

        // Malformed dotted paths preserve exact segment-prefix coverage.
        let doubleDot = Google_Protobuf_FieldMask(protoPaths: ["a..b"])
        let parentA = Google_Protobuf_FieldMask(protoPaths: ["a"])
        let trailingDot = Google_Protobuf_FieldMask(protoPaths: ["a."])
        XCTAssertEqual(doubleDot.intersect(parentA).paths, ["a..b"])
        XCTAssertEqual(parentA.intersect(doubleDot).paths, ["a..b"])
        XCTAssertEqual(doubleDot.intersect(trailingDot).paths, ["a..b"])
        XCTAssertEqual(doubleDot.subtract(trailingDot).paths, [])

        let emptyPathMask = Google_Protobuf_FieldMask(protoPaths: [""])
        let leadingDot = Google_Protobuf_FieldMask(protoPaths: [".a"])
        XCTAssertEqual(leadingDot.intersect(emptyPathMask).paths, [".a"])
        XCTAssertEqual(leadingDot.subtract(emptyPathMask).paths, [])

        // Parent/child insertion ordering in both receiver and argument.
        let childThenParent = Google_Protobuf_FieldMask(protoPaths: ["a.b", "a"])
        let parentThenChild = Google_Protobuf_FieldMask(protoPaths: ["a", "a.b"])
        let childOnly = Google_Protobuf_FieldMask(protoPaths: ["a.b.c"])
        XCTAssertEqual(childThenParent.intersect(childOnly).paths, ["a.b.c"])
        XCTAssertEqual(parentThenChild.intersect(childOnly).paths, ["a.b.c"])
        XCTAssertEqual(childOnly.intersect(childThenParent).paths, ["a.b.c"])
        XCTAssertEqual(childOnly.intersect(parentThenChild).paths, ["a.b.c"])
        XCTAssertEqual(childOnly.subtract(childThenParent).paths, [])
        XCTAssertEqual(childOnly.subtract(parentThenChild).paths, [])

        // Trailing-dot, dot-only, and empty-mask subtraction edge cases.
        XCTAssertEqual(trailingDot.subtract(parentA).paths, [])
        XCTAssertEqual(parentA.subtract(trailingDot).paths, ["a"])
        XCTAssertEqual(trailingDot.intersect(parentA).paths, ["a."])
        let singleDot = Google_Protobuf_FieldMask(protoPaths: ["."])
        let twoDots = Google_Protobuf_FieldMask(protoPaths: [".."])
        XCTAssertEqual(singleDot.intersect(emptyPathMask).paths, ["."])
        XCTAssertEqual(twoDots.intersect(singleDot).paths, [".."])
        XCTAssertEqual(twoDots.subtract(singleDot).paths, [])
        XCTAssertEqual(
            Google_Protobuf_FieldMask(protoPaths: ["a", "b", "a"]).subtract(Google_Protobuf_FieldMask()).paths,
            ["a", "b"]
        )

        // Canonicalization, contains, and PathPrefixSet with shared deep prefixes,
        // combining marks after `.`, and NFC/NFD canonical equivalence.
        let deeperPath = deepPath + ".extra"
        XCTAssertEqual(
            Google_Protobuf_FieldMask(protoPaths: [deeperPath, deepPath]).canonical.paths,
            [deepPath]
        )
        XCTAssertTrue(deepMask.contains(deeperPath))
        XCTAssertFalse(parentA.contains("a.\u{0301}"))
        XCTAssertEqual(
            Google_Protobuf_FieldMask(protoPaths: ["a", "a.\u{0301}"]).canonical.paths,
            ["a", "a.\u{0301}"]
        )
        let combiningDotMask = Google_Protobuf_FieldMask(protoPaths: ["a.\u{0301}"])
        let combiningChildMask = Google_Protobuf_FieldMask(protoPaths: ["a.\u{0301}.b"])
        XCTAssertEqual(combiningDotMask.intersect(parentA).paths, [])
        XCTAssertEqual(combiningDotMask.subtract(parentA).paths, ["a.\u{0301}"])
        XCTAssertEqual(combiningChildMask.intersect(combiningDotMask).paths, ["a.\u{0301}.b"])
        XCTAssertEqual(combiningChildMask.subtract(combiningDotMask).paths, [])

        let nfcParent = Google_Protobuf_FieldMask(protoPaths: ["\u{00E9}"])
        let nfdChild = Google_Protobuf_FieldMask(protoPaths: ["e\u{0301}.b"])
        XCTAssertEqual(nfdChild.intersect(nfcParent).paths, ["e\u{0301}.b"])
        XCTAssertEqual(nfdChild.subtract(nfcParent).paths, [])
    }

    // Checks whether all field types could be merged.
    func testMergeAllFields() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message()
        let m2 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularInt32 = 1
            m.singularInt64 = 1
            m.singularUint32 = 1
            m.singularUint64 = 1
            m.singularSint32 = 1
            m.singularSint64 = 1
            m.singularFixed32 = 1
            m.singularFixed64 = 1
            m.singularSfixed32 = 1
            m.singularSfixed64 = 1
            m.singularFloat = 1
            m.singularDouble = 1
            m.singularBool = true
            m.singularString = "str"
            m.singularBytes = "str".data(using: .utf8) ?? .init()
            m.singularEnum = .two
            m.singularGroup = .with { $0.groupField = 1 }
            m.singularMessage = .with { $0.singularInt32 = 1 }
            m.repeatedInt32 = [1]
            m.repeatedInt64 = [1]
            m.repeatedUint32 = [1]
            m.repeatedUint64 = [1]
            m.repeatedSint32 = [1]
            m.repeatedSint64 = [1]
            m.repeatedFixed32 = [1]
            m.repeatedFixed64 = [1]
            m.repeatedSfixed32 = [1]
            m.repeatedSfixed64 = [1]
            m.repeatedFloat = [1]
            m.repeatedDouble = [1]
            m.repeatedBool = [true]
            m.repeatedString = ["str"]
            m.repeatedBytes = ["str".data(using: .utf8) ?? .init()]
            m.repeatedEnum = [.two]
            m.repeatedGroup = [.with { $0.groupField = 1 }]
            m.repeatedMessage = [.with { $0.singularInt32 = 1 }]
            m.o = .oneofInt32(1)
            m.repeatedPackedInt32 = [1]
            m.repeatedPackedInt64 = [1]
            m.repeatedPackedUint32 = [1]
            m.repeatedPackedUint64 = [1]
            m.repeatedPackedSint32 = [1]
            m.repeatedPackedSint64 = [1]
            m.repeatedPackedFixed32 = [1]
            m.repeatedPackedFixed64 = [1]
            m.repeatedPackedSfixed32 = [1]
            m.repeatedPackedSfixed64 = [1]
            m.repeatedPackedFloat = [1]
            m.repeatedPackedDouble = [1]
            m.repeatedPackedBool = [true]
            m.repeatedPackedEnum = [.two]
            m.mapInt32Int32 = [1: 1]
            m.mapInt32Int64 = [1: 1]
            m.mapInt32Uint32 = [1: 1]
            m.mapInt32Uint64 = [1: 1]
            m.mapInt32Sint32 = [1: 1]
            m.mapInt32Sint64 = [1: 1]
            m.mapInt32Fixed32 = [1: 1]
            m.mapInt32Fixed64 = [1: 1]
            m.mapInt32AnEnum = [1: .one]
            m.mapInt32Message = [1: .init()]
        }
        try m1.merge(from: m2, fieldMask: .init(allFieldsOf: SwiftProtoTesting_Fuzz_Message.self))
        XCTAssertEqual(m1.singularInt32, m2.singularInt32)
        XCTAssertEqual(m1.singularInt64, m2.singularInt64)
        XCTAssertEqual(m1.singularUint32, m2.singularUint32)
        XCTAssertEqual(m1.singularUint64, m2.singularUint64)
        XCTAssertEqual(m1.singularSint32, m2.singularSint32)
        XCTAssertEqual(m1.singularSint64, m2.singularSint64)
        XCTAssertEqual(m1.singularFixed32, m2.singularFixed32)
        XCTAssertEqual(m1.singularFixed64, m2.singularFixed64)
        XCTAssertEqual(m1.singularSfixed32, m2.singularSfixed32)
        XCTAssertEqual(m1.singularSfixed64, m2.singularSfixed64)
        XCTAssertEqual(m1.singularFloat, m2.singularFloat)
        XCTAssertEqual(m1.singularDouble, m2.singularDouble)
        XCTAssertEqual(m1.singularBool, m2.singularBool)
        XCTAssertEqual(m1.singularString, m2.singularString)
        XCTAssertEqual(m1.singularBytes, m2.singularBytes)
        XCTAssertEqual(m1.singularEnum, m2.singularEnum)
        XCTAssertEqual(m1.singularGroup, m2.singularGroup)
        XCTAssertEqual(m1.singularMessage, m2.singularMessage)
        XCTAssertEqual(m1.repeatedInt32, m2.repeatedInt32)
        XCTAssertEqual(m1.repeatedInt64, m2.repeatedInt64)
        XCTAssertEqual(m1.repeatedUint32, m2.repeatedUint32)
        XCTAssertEqual(m1.repeatedUint64, m2.repeatedUint64)
        XCTAssertEqual(m1.repeatedSint32, m2.repeatedSint32)
        XCTAssertEqual(m1.repeatedSint64, m2.repeatedSint64)
        XCTAssertEqual(m1.repeatedFixed32, m2.repeatedFixed32)
        XCTAssertEqual(m1.repeatedFixed64, m2.repeatedFixed64)
        XCTAssertEqual(m1.repeatedSfixed32, m2.repeatedSfixed32)
        XCTAssertEqual(m1.repeatedSfixed64, m2.repeatedSfixed64)
        XCTAssertEqual(m1.repeatedFloat, m2.repeatedFloat)
        XCTAssertEqual(m1.repeatedDouble, m2.repeatedDouble)
        XCTAssertEqual(m1.repeatedBool, m2.repeatedBool)
        XCTAssertEqual(m1.repeatedString, m2.repeatedString)
        XCTAssertEqual(m1.repeatedBytes, m2.repeatedBytes)
        XCTAssertEqual(m1.repeatedEnum, m2.repeatedEnum)
        XCTAssertEqual(m1.repeatedGroup, m2.repeatedGroup)
        XCTAssertEqual(m1.repeatedMessage, m2.repeatedMessage)
        XCTAssertEqual(m1.o, m2.o)
        XCTAssertEqual(m1.repeatedPackedInt32, m2.repeatedPackedInt32)
        XCTAssertEqual(m1.repeatedPackedInt64, m2.repeatedPackedInt64)
        XCTAssertEqual(m1.repeatedPackedUint32, m2.repeatedPackedUint32)
        XCTAssertEqual(m1.repeatedPackedUint64, m2.repeatedPackedUint64)
        XCTAssertEqual(m1.repeatedPackedSint32, m2.repeatedPackedSint32)
        XCTAssertEqual(m1.repeatedPackedSint64, m2.repeatedPackedSint64)
        XCTAssertEqual(m1.repeatedPackedFixed32, m2.repeatedPackedFixed32)
        XCTAssertEqual(m1.repeatedPackedFixed64, m2.repeatedPackedFixed64)
        XCTAssertEqual(m1.repeatedPackedSfixed32, m2.repeatedPackedSfixed32)
        XCTAssertEqual(m1.repeatedPackedSfixed64, m2.repeatedPackedSfixed64)
        XCTAssertEqual(m1.repeatedPackedFloat, m2.repeatedPackedFloat)
        XCTAssertEqual(m1.repeatedPackedDouble, m2.repeatedPackedDouble)
        XCTAssertEqual(m1.repeatedPackedBool, m2.repeatedPackedBool)
        XCTAssertEqual(m1.repeatedPackedEnum, m2.repeatedPackedEnum)
        XCTAssertEqual(m1.mapInt32Int32, m2.mapInt32Int32)
        XCTAssertEqual(m1.mapInt32Int64, m2.mapInt32Int64)
        XCTAssertEqual(m1.mapInt32Uint32, m2.mapInt32Uint32)
        XCTAssertEqual(m1.mapInt32Uint64, m2.mapInt32Uint64)
        XCTAssertEqual(m1.mapInt32Sint32, m2.mapInt32Sint32)
        XCTAssertEqual(m1.mapInt32Sint64, m2.mapInt32Sint64)
        XCTAssertEqual(m1.mapInt32Fixed32, m2.mapInt32Fixed32)
        XCTAssertEqual(m1.mapInt32Fixed64, m2.mapInt32Fixed64)
        XCTAssertEqual(m1.mapInt32AnEnum, m2.mapInt32AnEnum)
        XCTAssertEqual(m1.mapInt32Message, m2.mapInt32Message)
    }

    // Checks whether a group of fields could be merged without merging the others.
    func testMergeFieldsPartially() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message()
        let m2 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularInt32 = 1
            m.singularInt64 = 1
            m.singularUint32 = 1
            m.singularUint64 = 1
            m.singularSint32 = 1
            m.singularSint64 = 1
            m.singularFixed32 = 1
            m.singularFixed64 = 1
            m.singularSfixed32 = 1
            m.singularSfixed64 = 1
            m.singularFloat = 1
            m.singularDouble = 1
            m.singularBool = true
            m.singularString = "str"
            m.singularBytes = "str".data(using: .utf8) ?? .init()
            m.singularEnum = .two
            m.singularGroup = .with { $0.groupField = 1 }
            m.singularMessage = .with { $0.singularInt32 = 1 }
            m.repeatedInt32 = [1]
            m.repeatedInt64 = [1]
            m.repeatedUint32 = [1]
            m.repeatedUint64 = [1]
            m.repeatedSint32 = [1]
            m.repeatedSint64 = [1]
            m.repeatedFixed32 = [1]
            m.repeatedFixed64 = [1]
            m.repeatedSfixed32 = [1]
            m.repeatedSfixed64 = [1]
            m.repeatedFloat = [1]
            m.repeatedDouble = [1]
            m.repeatedBool = [true]
            m.repeatedString = ["str"]
            m.repeatedBytes = ["str".data(using: .utf8) ?? .init()]
            m.repeatedEnum = [.two]
            m.repeatedGroup = [.with { $0.groupField = 1 }]
            m.repeatedMessage = [.with { $0.singularInt32 = 1 }]
            m.o = .oneofInt32(1)
            m.repeatedPackedInt32 = [1]
            m.repeatedPackedInt64 = [1]
            m.repeatedPackedUint32 = [1]
            m.repeatedPackedUint64 = [1]
            m.repeatedPackedSint32 = [1]
            m.repeatedPackedSint64 = [1]
            m.repeatedPackedFixed32 = [1]
            m.repeatedPackedFixed64 = [1]
            m.repeatedPackedSfixed32 = [1]
            m.repeatedPackedSfixed64 = [1]
            m.repeatedPackedFloat = [1]
            m.repeatedPackedDouble = [1]
            m.repeatedPackedBool = [true]
            m.repeatedPackedEnum = [.two]
            m.mapInt32Int32 = [1: 1]
            m.mapInt32Int64 = [1: 1]
            m.mapInt32Uint32 = [1: 1]
            m.mapInt32Uint64 = [1: 1]
            m.mapInt32Sint32 = [1: 1]
            m.mapInt32Sint64 = [1: 1]
            m.mapInt32Fixed32 = [1: 1]
            m.mapInt32Fixed64 = [1: 1]
            m.mapInt32AnEnum = [1: .one]
            m.mapInt32Message = [1: .init()]
        }
        let mask = Google_Protobuf_FieldMask(protoPaths: [
            "singular_int32",
            "singular_int64",
            "singular_uint32",
            "singular_uint64",
            "singular_sint32",
            "singular_sint64",
            "singular_fixed32",
            "singular_fixed64",
            "singular_sfixed32",
            "singular_sfixed64",
        ])
        try m1.merge(from: m2, fieldMask: mask)
        XCTAssertEqual(m1.singularInt32, m2.singularInt32)
        XCTAssertEqual(m1.singularInt64, m2.singularInt64)
        XCTAssertEqual(m1.singularUint32, m2.singularUint32)
        XCTAssertEqual(m1.singularUint64, m2.singularUint64)
        XCTAssertEqual(m1.singularSint32, m2.singularSint32)
        XCTAssertEqual(m1.singularSint64, m2.singularSint64)
        XCTAssertEqual(m1.singularFixed32, m2.singularFixed32)
        XCTAssertEqual(m1.singularFixed64, m2.singularFixed64)
        XCTAssertEqual(m1.singularSfixed32, m2.singularSfixed32)
        XCTAssertEqual(m1.singularSfixed64, m2.singularSfixed64)
        XCTAssertNotEqual(m1.singularFloat, m2.singularFloat)
        XCTAssertNotEqual(m1.singularDouble, m2.singularDouble)
        XCTAssertNotEqual(m1.singularBool, m2.singularBool)
        XCTAssertNotEqual(m1.singularString, m2.singularString)
        XCTAssertNotEqual(m1.singularBytes, m2.singularBytes)
        XCTAssertNotEqual(m1.singularEnum, m2.singularEnum)
        XCTAssertNotEqual(m1.singularGroup, m2.singularGroup)
        XCTAssertNotEqual(m1.singularMessage, m2.singularMessage)
        XCTAssertNotEqual(m1.repeatedInt32, m2.repeatedInt32)
        XCTAssertNotEqual(m1.repeatedInt64, m2.repeatedInt64)
        XCTAssertNotEqual(m1.repeatedUint32, m2.repeatedUint32)
        XCTAssertNotEqual(m1.repeatedUint64, m2.repeatedUint64)
        XCTAssertNotEqual(m1.repeatedSint32, m2.repeatedSint32)
        XCTAssertNotEqual(m1.repeatedSint64, m2.repeatedSint64)
        XCTAssertNotEqual(m1.repeatedFixed32, m2.repeatedFixed32)
        XCTAssertNotEqual(m1.repeatedFixed64, m2.repeatedFixed64)
        XCTAssertNotEqual(m1.repeatedSfixed32, m2.repeatedSfixed32)
        XCTAssertNotEqual(m1.repeatedSfixed64, m2.repeatedSfixed64)
        XCTAssertNotEqual(m1.repeatedFloat, m2.repeatedFloat)
        XCTAssertNotEqual(m1.repeatedDouble, m2.repeatedDouble)
        XCTAssertNotEqual(m1.repeatedBool, m2.repeatedBool)
        XCTAssertNotEqual(m1.repeatedString, m2.repeatedString)
        XCTAssertNotEqual(m1.repeatedBytes, m2.repeatedBytes)
        XCTAssertNotEqual(m1.repeatedEnum, m2.repeatedEnum)
        XCTAssertNotEqual(m1.repeatedGroup, m2.repeatedGroup)
        XCTAssertNotEqual(m1.repeatedMessage, m2.repeatedMessage)
        XCTAssertNotEqual(m1.o, m2.o)
        XCTAssertNotEqual(m1.repeatedPackedInt32, m2.repeatedPackedInt32)
        XCTAssertNotEqual(m1.repeatedPackedInt64, m2.repeatedPackedInt64)
        XCTAssertNotEqual(m1.repeatedPackedUint32, m2.repeatedPackedUint32)
        XCTAssertNotEqual(m1.repeatedPackedUint64, m2.repeatedPackedUint64)
        XCTAssertNotEqual(m1.repeatedPackedSint32, m2.repeatedPackedSint32)
        XCTAssertNotEqual(m1.repeatedPackedSint64, m2.repeatedPackedSint64)
        XCTAssertNotEqual(m1.repeatedPackedFixed32, m2.repeatedPackedFixed32)
        XCTAssertNotEqual(m1.repeatedPackedFixed64, m2.repeatedPackedFixed64)
        XCTAssertNotEqual(m1.repeatedPackedSfixed32, m2.repeatedPackedSfixed32)
        XCTAssertNotEqual(m1.repeatedPackedSfixed64, m2.repeatedPackedSfixed64)
        XCTAssertNotEqual(m1.repeatedPackedFloat, m2.repeatedPackedFloat)
        XCTAssertNotEqual(m1.repeatedPackedDouble, m2.repeatedPackedDouble)
        XCTAssertNotEqual(m1.repeatedPackedBool, m2.repeatedPackedBool)
        XCTAssertNotEqual(m1.repeatedPackedEnum, m2.repeatedPackedEnum)
        XCTAssertNotEqual(m1.mapInt32Int32, m2.mapInt32Int32)
        XCTAssertNotEqual(m1.mapInt32Int64, m2.mapInt32Int64)
        XCTAssertNotEqual(m1.mapInt32Uint32, m2.mapInt32Uint32)
        XCTAssertNotEqual(m1.mapInt32Uint64, m2.mapInt32Uint64)
        XCTAssertNotEqual(m1.mapInt32Sint32, m2.mapInt32Sint32)
        XCTAssertNotEqual(m1.mapInt32Sint64, m2.mapInt32Sint64)
        XCTAssertNotEqual(m1.mapInt32Fixed32, m2.mapInt32Fixed32)
        XCTAssertNotEqual(m1.mapInt32Fixed64, m2.mapInt32Fixed64)
        XCTAssertNotEqual(m1.mapInt32AnEnum, m2.mapInt32AnEnum)
        XCTAssertNotEqual(m1.mapInt32Message, m2.mapInt32Message)
    }

    // Checks merge could be done for an optional path with nil value.
    func testMergeOptionalValue() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularInt32 = 1
        }
        let m2 = SwiftProtoTesting_Fuzz_Message()
        try m1.merge(from: m2, fieldMask: .init(protoPaths: ["singular_int32"]))
        XCTAssertEqual(m1.singularInt32, m2.singularInt32)
    }

    // Checks merge could be done for an optional path with default value.
    func testMergeDefaultValue() throws {
        var m1 = SwiftProtoTesting_TestAllTypes.with { m in
            m.defaultInt32 = 1
        }
        let m2 = SwiftProtoTesting_TestAllTypes()
        try m1.merge(from: m2, fieldMask: .init(protoPaths: ["default_int32"]))
        XCTAssertEqual(m1.defaultInt32, m2.defaultInt32)
    }

    // Checks merge could be done for non-optional paths.
    func testMergeNonOptionalValues() throws {
        var m1 = try SwiftProtoTesting_Proto3_TestAllTypes.with { m in
            m.optionalInt32 = 1
            m.optionalInt64 = 1
            m.optionalDouble = 1
            m.optionalFloat = 1
            m.optionalString = "str"
            m.optionalBool = true
            m.optionalBytes = try XCTUnwrap("str".data(using: .utf8))
            m.optionalUint32 = 1
            m.optionalUint64 = 1
            m.optionalSint32 = 1
            m.optionalSint64 = 1
            m.optionalFixed32 = 1
            m.optionalFixed64 = 1
            m.optionalSfixed32 = 1
            m.optionalSfixed64 = 1
            m.optionalNestedEnum = .bar
        }
        let m2 = SwiftProtoTesting_Proto3_TestAllTypes()
        try m1.merge(
            from: m2,
            fieldMask: .init(protoPaths: [
                "optional_int32",
                "optional_int64",
                "optional_double",
                "optional_float",
                "optional_string",
                "optional_bool",
                "optional_bytes",
                "optional_uint32",
                "optional_uint64",
                "optional_sint32",
                "optional_sint64",
                "optional_fixed32",
                "optional_fixed64",
                "optional_sfixed32",
                "optional_sfixed64",
                "optional_nested_enum",
            ])
        )
        XCTAssertEqual(m1.optionalInt32, m2.optionalInt32)
        XCTAssertEqual(m1.optionalInt64, m2.optionalInt64)
        XCTAssertEqual(m1.optionalDouble, m2.optionalDouble)
        XCTAssertEqual(m1.optionalFloat, m2.optionalFloat)
        XCTAssertEqual(m1.optionalString, m2.optionalString)
        XCTAssertEqual(m1.optionalBool, m2.optionalBool)
        XCTAssertEqual(m1.optionalBytes, m2.optionalBytes)
        XCTAssertEqual(m1.optionalUint32, m2.optionalUint32)
        XCTAssertEqual(m1.optionalUint64, m2.optionalUint64)
        XCTAssertEqual(m1.optionalSint32, m2.optionalSint32)
        XCTAssertEqual(m1.optionalSint64, m2.optionalSint64)
        XCTAssertEqual(m1.optionalFixed32, m2.optionalFixed32)
        XCTAssertEqual(m1.optionalFixed64, m2.optionalFixed64)
        XCTAssertEqual(m1.optionalSfixed32, m2.optionalSfixed32)
        XCTAssertEqual(m1.optionalSfixed64, m2.optionalSfixed64)
        XCTAssertEqual(m1.optionalNestedEnum, m2.optionalNestedEnum)
        XCTAssertEqual(m1.optionalSint32, m2.optionalSint32)
    }

    // Checks if merge works with nested proto messages
    func testMergeNestedMessages() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message()
        let m2 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularMessage = .with { _m in
                _m.singularMessage = .with { __m in
                    __m.singularInt32 = 1
                }
            }
        }
        let m3 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularMessage = .with { _m in
                _m.singularMessage = .with { __m in
                    __m.singularInt32 = 2
                }
            }
        }
        try m1.merge(from: m2, fieldMask: .init(protoPaths: ["singular_message.singular_message"]))
        XCTAssertEqual(m1.singularMessage.singularMessage.singularInt32, Int32(1))
        try m1.merge(from: m3, fieldMask: .init(protoPaths: ["singular_message.singular_message.singular_int32"]))
        XCTAssertEqual(m1.singularMessage.singularMessage.singularInt32, Int32(2))
    }

    // Checks merging nested path inside groups
    func testMergeNestedGroups() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message()
        let m2 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularGroup = .with { _m in
                _m.groupField = 1
            }
        }
        try m1.merge(from: m2, fieldMask: .init(protoPaths: ["SingularGroup.group_field"]))
        XCTAssertEqual(m1.singularGroup.groupField, m2.singularGroup.groupField)
    }

    // Checks that merging with json path should do nothing. Path should only be merged using proto names.
    func testMergeFieldWithJSONName() throws {
        var m1 = SwiftProtoTesting_Fuzz_Message()
        let m2 = SwiftProtoTesting_Fuzz_Message.with { m in
            m.singularGroup = .with { $0.groupField = 1 }
        }
        // should do nothing with json path (should not merge)
        try m1.merge(from: m2, fieldMask: .with({ $0.paths = ["singulargroup"] }))
        XCTAssertNotEqual(m1.singularGroup, m2.singularGroup)
        // should merge with proto path
        try m1.merge(from: m2, fieldMask: .with({ $0.paths = ["SingularGroup"] }))
        XCTAssertEqual(m1.singularGroup, m2.singularGroup)
        // should do nothing with json path (do not clear field)
        try m1.merge(from: m2, fieldMask: .with({ $0.paths = ["singulargroup"] }))
        XCTAssertEqual(m1.singularGroup, m2.singularGroup)
    }

    private struct KelvinFieldMaskTestMessage: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase,
        SwiftProtobuf._ProtoNameProviding, @unchecked Sendable
    {
        static let protoMessageName: String = "KelvinFieldMaskTestMessage"
        static let _protobuf_nameMap = SwiftProtobuf._NameMap(
            bytecode: "\0\u{1}K\0\u{1}foo\0\u{1}bar\0\u{1}other\0"
        )

        var unknownFields = SwiftProtobuf.UnknownStorage()

        private final class _StorageClass {
            var _k: KelvinFieldMaskTestMessage?
            var _foo: Int32 = 0
            var _bar: Int32 = 0
            var _other: Int32 = 0

            init() {}

            init(copying source: _StorageClass) {
                _k = source._k
                _foo = source._foo
                _bar = source._bar
                _other = source._other
            }
        }

        private var _storage = _StorageClass()

        private mutating func _uniqueStorage() -> _StorageClass {
            if !isKnownUniquelyReferenced(&_storage) {
                _storage = _StorageClass(copying: _storage)
            }
            return _storage
        }

        var k: KelvinFieldMaskTestMessage {
            get { _storage._k ?? KelvinFieldMaskTestMessage() }
            set { _uniqueStorage()._k = newValue }
        }
        var hasK: Bool { _storage._k != nil }

        var foo: Int32 {
            get { _storage._foo }
            set { _uniqueStorage()._foo = newValue }
        }

        var bar: Int32 {
            get { _storage._bar }
            set { _uniqueStorage()._bar = newValue }
        }

        var other: Int32 {
            get { _storage._other }
            set { _uniqueStorage()._other = newValue }
        }

        init() {}

        mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
            _ = _uniqueStorage()
            try withExtendedLifetime(_storage) { (_storage: _StorageClass) in
                while let fieldNumber = try decoder.nextFieldNumber() {
                    switch fieldNumber {
                    case 1: try decoder.decodeSingularMessageField(value: &_storage._k)
                    case 2: try decoder.decodeSingularInt32Field(value: &_storage._foo)
                    case 3: try decoder.decodeSingularInt32Field(value: &_storage._bar)
                    case 4: try decoder.decodeSingularInt32Field(value: &_storage._other)
                    default: break
                    }
                }
            }
        }

        func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
            try withExtendedLifetime(_storage) { (_storage: _StorageClass) in
                if let v = _storage._k {
                    try visitor.visitSingularMessageField(value: v, fieldNumber: 1)
                }
                if _storage._foo != 0 {
                    try visitor.visitSingularInt32Field(value: _storage._foo, fieldNumber: 2)
                }
                if _storage._bar != 0 {
                    try visitor.visitSingularInt32Field(value: _storage._bar, fieldNumber: 3)
                }
                if _storage._other != 0 {
                    try visitor.visitSingularInt32Field(value: _storage._other, fieldNumber: 4)
                }
            }
            try unknownFields.traverse(visitor: &visitor)
        }

        static func == (lhs: KelvinFieldMaskTestMessage, rhs: KelvinFieldMaskTestMessage) -> Bool {
            if lhs._storage !== rhs._storage {
                let storagesAreEqual: Bool = withExtendedLifetime((lhs._storage, rhs._storage)) {
                    (_args: (_StorageClass, _StorageClass)) in
                    let _storage = _args.0
                    let rhs_storage = _args.1
                    if _storage._k != rhs_storage._k { return false }
                    if _storage._foo != rhs_storage._foo { return false }
                    if _storage._bar != rhs_storage._bar { return false }
                    if _storage._other != rhs_storage._other { return false }
                    return true
                }
                if !storagesAreEqual {
                    return false
                }
            }
            return lhs.unknownFields == rhs.unknownFields
        }
    }

    #endif
}
