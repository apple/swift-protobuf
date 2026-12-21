// Tests/SwiftProtobufTests/Test_AnyRegistryAndWKT.swift - Tests for WKT classification and Any registry
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests cached well-known-type schema flags, `CustomJSONWKTClassification`,
/// and `Google_Protobuf_Any` registry lookup and re-registration behavior.
///
// -----------------------------------------------------------------------------

import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

@Suite struct Test_AnyRegistryAndWKT {
    @Test func cachedSchemaFlagsAndWKTClassification() {
        #expect(!SwiftProtoTesting_TestAllTypes.messageSchema.isGoogleProtobufPackage)
        #expect(!SwiftProtoTesting_TestAllTypes.messageSchema.isGoogleProtobufAny)
        #expect(
            CustomJSONWKTClassification(messageSchema: SwiftProtoTesting_TestAllTypes.messageSchema) == .notWellKnown
        )

        #expect(Google_Protobuf_Any.messageSchema.isGoogleProtobufPackage)
        #expect(Google_Protobuf_Any.messageSchema.isGoogleProtobufAny)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Any.messageSchema) == .any)

        #expect(Google_Protobuf_Empty.messageSchema.isGoogleProtobufPackage)
        #expect(!Google_Protobuf_Empty.messageSchema.isGoogleProtobufAny)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Empty.messageSchema) == .notWellKnown)

        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_BoolValue.messageSchema) == .boolValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_BytesValue.messageSchema) == .bytesValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_DoubleValue.messageSchema) == .doubleValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Duration.messageSchema) == .duration)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_FieldMask.messageSchema) == .fieldMask)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_FloatValue.messageSchema) == .floatValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Int32Value.messageSchema) == .int32Value)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Int64Value.messageSchema) == .int64Value)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_ListValue.messageSchema) == .listValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_StringValue.messageSchema) == .stringValue)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Struct.messageSchema) == .struct)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Timestamp.messageSchema) == .timestamp)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_UInt32Value.messageSchema) == .uint32Value)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_UInt64Value.messageSchema) == .uint64Value)
        #expect(CustomJSONWKTClassification(messageSchema: Google_Protobuf_Value.messageSchema) == .value)

        #expect(Google_Protobuf_NullValue.enumSchema.isGoogleProtobufNullValue)
        #expect(CustomJSONWKTClassification(enumSchema: Google_Protobuf_NullValue.enumSchema) == .nullValue)
        #expect(!SwiftProtoTesting_TestAllTypes.NestedEnum.enumSchema.isGoogleProtobufNullValue)
        #expect(
            CustomJSONWKTClassification(enumSchema: SwiftProtoTesting_TestAllTypes.NestedEnum.enumSchema)
                == .notWellKnown
        )
    }

    @Test func anyRegistryLookupAndReregistration() {
        #expect(Google_Protobuf_Any.register(messageType: Google_Protobuf_Timestamp.self))
        #expect(
            Google_Protobuf_Any.messageSchema(forTypeURL: "type.googleapis.com/google.protobuf.Timestamp")
                === Google_Protobuf_Timestamp.messageSchema
        )
        #expect(
            Google_Protobuf_Any.messageSchema(forTypeURL: "type.googleapis.com/nonexistent.Message") == nil
        )
    }
}
