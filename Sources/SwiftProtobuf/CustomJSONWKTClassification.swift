// Sources/SwiftProtobuf/CustomJSONWKTClassification.swift - Custom JSON classification
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Classification of well-known types based on custom JSON encodings.
///
// -----------------------------------------------------------------------------

/// Classifies a subset of the well-known types based on the nature of their custom JSON encodings.
package enum CustomJSONWKTClassification {
    case notWellKnown
    case any
    case boolValue
    case bytesValue
    case doubleValue
    case duration
    case fieldMask
    case floatValue
    case int32Value
    case int64Value
    case listValue
    case nullValue
    case stringValue
    case `struct`
    case uint32Value
    case uint64Value
    case timestamp
    case value

    var hasNonEmptyNullRepresentation: Bool {
        switch self {
        case .nullValue, .value: return true
        default: return false
        }
    }

    /// Classifies the message represented by the given schema.
    package init(messageSchema: MessageSchema) {
        guard messageSchema.isGoogleProtobufPackage else {
            self = .notWellKnown
            return
        }
        if messageSchema.isGoogleProtobufAny {
            self = .any
            return
        }
        guard let suffix = messageSchema.messageName.consumePrefix("google.protobuf."),
            let firstByte = suffix.buffer.first
        else {
            self = .notWellKnown
            return
        }
        switch firstByte {
        case UInt8(ascii: "B"):
            if suffix.utf8CodeUnitsEqual("BoolValue" as StaticString) {
                self = .boolValue
            } else if suffix.utf8CodeUnitsEqual("BytesValue" as StaticString) {
                self = .bytesValue
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "D"):
            if suffix.utf8CodeUnitsEqual("DoubleValue" as StaticString) {
                self = .doubleValue
            } else if suffix.utf8CodeUnitsEqual("Duration" as StaticString) {
                self = .duration
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "F"):
            if suffix.utf8CodeUnitsEqual("FieldMask" as StaticString) {
                self = .fieldMask
            } else if suffix.utf8CodeUnitsEqual("FloatValue" as StaticString) {
                self = .floatValue
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "I"):
            if suffix.utf8CodeUnitsEqual("Int32Value" as StaticString) {
                self = .int32Value
            } else if suffix.utf8CodeUnitsEqual("Int64Value" as StaticString) {
                self = .int64Value
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "L"):
            self = suffix.utf8CodeUnitsEqual("ListValue" as StaticString) ? .listValue : .notWellKnown
        case UInt8(ascii: "S"):
            if suffix.utf8CodeUnitsEqual("StringValue" as StaticString) {
                self = .stringValue
            } else if suffix.utf8CodeUnitsEqual("Struct" as StaticString) {
                self = .struct
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "T"):
            self = suffix.utf8CodeUnitsEqual("Timestamp" as StaticString) ? .timestamp : .notWellKnown
        case UInt8(ascii: "U"):
            if suffix.utf8CodeUnitsEqual("UInt32Value" as StaticString) {
                self = .uint32Value
            } else if suffix.utf8CodeUnitsEqual("UInt64Value" as StaticString) {
                self = .uint64Value
            } else {
                self = .notWellKnown
            }
        case UInt8(ascii: "V"):
            self = suffix.utf8CodeUnitsEqual("Value" as StaticString) ? .value : .notWellKnown
        default:
            self = .notWellKnown
        }
    }

    /// Classifies the enum represented by the given schema.
    package init(enumSchema: EnumSchema) {
        self = enumSchema.isGoogleProtobufNullValue ? .nullValue : .notWellKnown
    }
}
