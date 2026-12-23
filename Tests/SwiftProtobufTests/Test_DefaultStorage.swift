// Tests/SwiftProtobufTests/Test_DefaultStorage.swift - Tests for shared default message storage
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that empty generated messages share their schema's immutable default storage and allocate unique storage on
/// first mutation or decoding.
///
// -----------------------------------------------------------------------------

import Dispatch
import Foundation
import Testing
import XCTest

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

#if !REMOVE_DEPRECATED_APIS
private struct FoundationOnlyContiguousBytes: ContiguousBytes {
    let bytes: [UInt8]

    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try bytes.withUnsafeBytes(body)
    }
}
#endif

@Suite struct Test_DefaultStorage {
    @Test func emptyMessagesShareSchemaDefaultStorage() {
        let a = SwiftProtoTesting_TestAllTypes()
        let b = SwiftProtoTesting_TestAllTypes()
        let storageA = a._protobuf_messageStorage(accessToken: MessageStorageToken())
        let storageB = b._protobuf_messageStorage(accessToken: MessageStorageToken())
        #expect(ObjectIdentifier(storageA) == ObjectIdentifier(storageB))
        #expect(
            ObjectIdentifier(storageA)
                == ObjectIdentifier(SwiftProtoTesting_TestAllTypes.messageSchema.defaultStorage)
        )
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)

        // Reading an unset submessage returns the submessage schema's shared default storage.
        let unsetNested1 = a.optionalNestedMessage
        let unsetNested2 = b.optionalNestedMessage
        let nestedStorage1 = unsetNested1._protobuf_messageStorage(accessToken: MessageStorageToken())
        let nestedStorage2 = unsetNested2._protobuf_messageStorage(accessToken: MessageStorageToken())
        #expect(ObjectIdentifier(nestedStorage1) == ObjectIdentifier(nestedStorage2))
        #expect(
            ObjectIdentifier(nestedStorage1)
                == ObjectIdentifier(SwiftProtoTesting_TestAllTypes.NestedMessage.messageSchema.defaultStorage)
        )
    }

    @Test func firstMutationIsolatesFromDefaultStorage() {
        var mutated = SwiftProtoTesting_TestAllTypes()
        mutated.optionalInt32 = 42
        mutated.optionalString = "hello"
        mutated.optionalNestedMessage.bb = 7

        let fresh = SwiftProtoTesting_TestAllTypes()
        let mutatedStorage = mutated._protobuf_messageStorage(accessToken: MessageStorageToken())
        let freshStorage = fresh._protobuf_messageStorage(accessToken: MessageStorageToken())
        #expect(ObjectIdentifier(mutatedStorage) != ObjectIdentifier(freshStorage))
        #expect(!fresh.hasOptionalInt32)
        #expect(fresh.optionalInt32 == 0)
        #expect(fresh.optionalString.isEmpty)
        #expect(!fresh.hasOptionalNestedMessage)
        #expect(fresh.optionalNestedMessage.bb == 0)
    }

    @Test func decodingDoesNotMutateDefaultStorage() throws {
        var source = SwiftProtoTesting_TestAllTypes()
        source.optionalInt32 = 123
        source.optionalString = "decoded"
        source.optionalNestedMessage.bb = 9
        source.repeatedNestedMessage = [.with { $0.bb = 10 }]

        let binaryBytes: [UInt8] = try source.serializedBytes()
        let fromBinary = try SwiftProtoTesting_TestAllTypes(serializedBytes: binaryBytes)
        #expect(fromBinary == source)

        let emptyFromBinary = try SwiftProtoTesting_TestAllTypes(serializedBytes: [UInt8]())
        #expect(
            ObjectIdentifier(emptyFromBinary._protobuf_messageStorage(accessToken: MessageStorageToken()))
                == ObjectIdentifier(SwiftProtoTesting_TestAllTypes.messageSchema.defaultStorage)
        )

        let json = try source.jsonString()
        let fromJSON = try SwiftProtoTesting_TestAllTypes(jsonString: json)
        #expect(fromJSON == source)

        let jsonArray = try SwiftProtoTesting_TestAllTypes.jsonString(from: [source, source])
        let fromJSONArray = try SwiftProtoTesting_TestAllTypes.array(fromJSONString: jsonArray)
        #expect(fromJSONArray == [source, source])

        let text = source.textFormatString()
        let fromText = try SwiftProtoTesting_TestAllTypes(textFormatString: text)
        #expect(fromText == source)

        let emptyFromText = try SwiftProtoTesting_TestAllTypes(textFormatString: "")
        #expect(emptyFromText == SwiftProtoTesting_TestAllTypes())

        // Default storage remains untouched and empty.
        let fresh = SwiftProtoTesting_TestAllTypes()
        #expect(fresh == SwiftProtoTesting_TestAllTypes())
        #expect(!fresh.hasOptionalInt32)
        #expect(fresh.optionalString.isEmpty)
        #expect(!fresh.hasOptionalNestedMessage)
        #expect(fresh.repeatedNestedMessage.isEmpty)
    }

    @Test func concurrentDefaultStorageInitialization() {
        let schema = SwiftProtoTesting_TestAllTypes.messageSchema
        let iterations = 200
        let expected = UInt(bitPattern: Unmanaged.passUnretained(schema.defaultStorage).toOpaque())
        DispatchQueue.concurrentPerform(iterations: iterations) { _ in
            let observed = UInt(bitPattern: Unmanaged.passUnretained(schema.defaultStorage).toOpaque())
            #expect(observed == expected)
        }
    }
}

final class Test_DeprecatedBinaryInits: XCTestCase {
    @available(*, deprecated)
    func testDeprecatedBinaryInitsUseNewInstancePath() throws {
        let defaultAllTypes = ObjectIdentifier(SwiftProtoTesting_TestAllTypes.messageSchema.defaultStorage)
        let defaultRequired = ObjectIdentifier(SwiftProtoTesting_TestRequired.messageSchema.defaultStorage)

        let source = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt32 = 123
            $0.optionalString = "decoded"
        }
        let sourceBytes: [UInt8] = try source.serializedBytes()
        let sourceData = Data(sourceBytes)

        var extSource = SwiftProtoTesting_TestAllExtensions()
        extSource.SwiftProtoTesting_optionalInt32Extension = 42
        let extBytes: [UInt8] = try extSource.serializedBytes()
        let extData = Data(extBytes)

        var partialRequired = SwiftProtoTesting_TestRequired()
        partialRequired.a = 1
        var partialEncodeOptions = BinaryEncodingOptions()
        partialEncodeOptions.allowPartial = true
        let partialRequiredBytes: [UInt8] = try partialRequired.serializedBytes(options: partialEncodeOptions)
        let partialRequiredData = Data(partialRequiredBytes)

        let fullRequired = SwiftProtoTesting_TestRequired.with {
            $0.a = 1
            $0.b = 2
            $0.c = 3
        }
        let fullRequiredBytes: [UInt8] = try fullRequired.serializedBytes()
        let fullRequiredData = Data(fullRequiredBytes)

        var allowPartialOptions = BinaryDecodingOptions()
        allowPartialOptions.allowPartial = true

        var discardUnknownOptions = BinaryDecodingOptions()
        discardUnknownOptions.discardUnknownFields = true
        let unknownBytes: [UInt8] = [16, 1]
        let unknownData = Data(unknownBytes)

        // 1. SwiftProtobufContiguousBytes init(serializedBytes:extensions:partial:options:)
        do {
            for partial in [false, true] {
                let empty = try SwiftProtoTesting_TestAllTypes(serializedBytes: [UInt8](), partial: partial)
                XCTAssertEqual(
                    ObjectIdentifier(empty._protobuf_messageStorage(accessToken: MessageStorageToken())),
                    defaultAllTypes
                )
            }
            XCTAssertEqual(try SwiftProtoTesting_TestAllTypes(serializedBytes: sourceBytes, partial: false), source)
            XCTAssertEqual(
                try SwiftProtoTesting_TestAllExtensions(
                    serializedBytes: extBytes,
                    extensions: SwiftProtoTesting_Unittest_Extensions,
                    partial: false
                ),
                extSource
            )
            XCTAssertTrue(
                try SwiftProtoTesting_TestEmptyMessage(
                    serializedBytes: unknownBytes,
                    partial: false,
                    options: discardUnknownOptions
                ).unknownFields.data.isEmpty
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(
                    serializedBytes: [UInt8](),
                    partial: false,
                    options: allowPartialOptions
                )
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            let emptyPartial = try SwiftProtoTesting_TestRequired(serializedBytes: [UInt8](), partial: true)
            XCTAssertEqual(
                ObjectIdentifier(emptyPartial._protobuf_messageStorage(accessToken: MessageStorageToken())),
                defaultRequired
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(serializedBytes: partialRequiredBytes, partial: false)
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            XCTAssertEqual(
                try SwiftProtoTesting_TestRequired(serializedBytes: partialRequiredBytes, partial: true),
                partialRequired
            )
            XCTAssertEqual(
                try SwiftProtoTesting_TestRequired(serializedBytes: fullRequiredBytes, partial: false),
                fullRequired
            )
        }

        // 2. RawSpan init(serializedBytes:extensions:partial:options:)
        if #available(macOS 10.14.4, iOS 12.2, watchOS 5.2, tvOS 12.2, visionOS 1.0, *) {
            for partial in [false, true] {
                let emptyRawSpan = RawSpan()
                let empty = try SwiftProtoTesting_TestAllTypes(serializedBytes: emptyRawSpan, partial: partial)
                XCTAssertEqual(
                    ObjectIdentifier(empty._protobuf_messageStorage(accessToken: MessageStorageToken())),
                    defaultAllTypes
                )
            }
            let sourceRawSpan: RawSpan = sourceData.bytes
            let decodedSource = try SwiftProtoTesting_TestAllTypes(serializedBytes: sourceRawSpan, partial: false)
            XCTAssertEqual(decodedSource, source)

            let extRawSpan: RawSpan = extData.bytes
            let decodedExt = try SwiftProtoTesting_TestAllExtensions(
                serializedBytes: extRawSpan,
                extensions: SwiftProtoTesting_Unittest_Extensions,
                partial: false
            )
            XCTAssertEqual(decodedExt, extSource)

            let unknownRawSpan: RawSpan = unknownData.bytes
            let decodedUnknown = try SwiftProtoTesting_TestEmptyMessage(
                serializedBytes: unknownRawSpan,
                partial: false,
                options: discardUnknownOptions
            )
            XCTAssertTrue(decodedUnknown.unknownFields.data.isEmpty)

            do {
                let emptyRawSpan = RawSpan()
                _ = try SwiftProtoTesting_TestRequired(
                    serializedBytes: emptyRawSpan,
                    partial: false,
                    options: allowPartialOptions
                )
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }

            let emptyPartialRawSpan = RawSpan()
            let emptyPartial = try SwiftProtoTesting_TestRequired(serializedBytes: emptyPartialRawSpan, partial: true)
            XCTAssertEqual(
                ObjectIdentifier(emptyPartial._protobuf_messageStorage(accessToken: MessageStorageToken())),
                defaultRequired
            )

            do {
                let partialRequiredRawSpan: RawSpan = partialRequiredData.bytes
                _ = try SwiftProtoTesting_TestRequired(serializedBytes: partialRequiredRawSpan, partial: false)
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }

            let partialRequiredRawSpan: RawSpan = partialRequiredData.bytes
            let decodedPartial = try SwiftProtoTesting_TestRequired(
                serializedBytes: partialRequiredRawSpan,
                partial: true
            )
            XCTAssertEqual(decodedPartial, partialRequired)

            let fullRequiredRawSpan: RawSpan = fullRequiredData.bytes
            let decodedFull = try SwiftProtoTesting_TestRequired(
                serializedBytes: fullRequiredRawSpan,
                partial: false
            )
            XCTAssertEqual(decodedFull, fullRequired)
        }

        #if !REMOVE_DEPRECATED_APIS
        // 3. Data init(serializedData:extensions:partial:options:)
        do {
            for partial in [false, true] {
                let empty = try SwiftProtoTesting_TestAllTypes(serializedData: Data(), partial: partial)
                XCTAssertEqual(
                    ObjectIdentifier(empty._protobuf_messageStorage(accessToken: MessageStorageToken())),
                    defaultAllTypes
                )
            }
            XCTAssertEqual(try SwiftProtoTesting_TestAllTypes(serializedData: sourceData), source)
            XCTAssertEqual(
                try SwiftProtoTesting_TestAllExtensions(
                    serializedData: extData,
                    extensions: SwiftProtoTesting_Unittest_Extensions
                ),
                extSource
            )
            XCTAssertTrue(
                try SwiftProtoTesting_TestEmptyMessage(
                    serializedData: unknownData,
                    options: discardUnknownOptions
                ).unknownFields.data.isEmpty
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(
                    serializedData: Data(),
                    partial: false,
                    options: allowPartialOptions
                )
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            let emptyPartial = try SwiftProtoTesting_TestRequired(serializedData: Data(), partial: true)
            XCTAssertEqual(
                ObjectIdentifier(emptyPartial._protobuf_messageStorage(accessToken: MessageStorageToken())),
                defaultRequired
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(serializedData: partialRequiredData)
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            XCTAssertEqual(
                try SwiftProtoTesting_TestRequired(serializedData: partialRequiredData, partial: true),
                partialRequired
            )
            XCTAssertEqual(try SwiftProtoTesting_TestRequired(serializedData: fullRequiredData), fullRequired)
        }

        let emptyFoundation = FoundationOnlyContiguousBytes(bytes: [])
        let sourceFoundation = FoundationOnlyContiguousBytes(bytes: sourceBytes)
        let extFoundation = FoundationOnlyContiguousBytes(bytes: extBytes)
        let partialRequiredFoundation = FoundationOnlyContiguousBytes(bytes: partialRequiredBytes)
        let fullRequiredFoundation = FoundationOnlyContiguousBytes(bytes: fullRequiredBytes)
        let unknownFoundation = FoundationOnlyContiguousBytes(bytes: unknownBytes)

        // 4. Foundation.ContiguousBytes init(contiguousBytes:extensions:partial:options:)
        do {
            for partial in [false, true] {
                let empty = try SwiftProtoTesting_TestAllTypes(contiguousBytes: emptyFoundation, partial: partial)
                XCTAssertEqual(
                    ObjectIdentifier(empty._protobuf_messageStorage(accessToken: MessageStorageToken())),
                    defaultAllTypes
                )
            }
            XCTAssertEqual(try SwiftProtoTesting_TestAllTypes(contiguousBytes: sourceFoundation), source)
            XCTAssertEqual(
                try SwiftProtoTesting_TestAllExtensions(
                    contiguousBytes: extFoundation,
                    extensions: SwiftProtoTesting_Unittest_Extensions
                ),
                extSource
            )
            XCTAssertTrue(
                try SwiftProtoTesting_TestEmptyMessage(
                    contiguousBytes: unknownFoundation,
                    options: discardUnknownOptions
                ).unknownFields.data.isEmpty
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(
                    contiguousBytes: emptyFoundation,
                    partial: false,
                    options: allowPartialOptions
                )
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            let emptyPartial = try SwiftProtoTesting_TestRequired(contiguousBytes: emptyFoundation, partial: true)
            XCTAssertEqual(
                ObjectIdentifier(emptyPartial._protobuf_messageStorage(accessToken: MessageStorageToken())),
                defaultRequired
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(contiguousBytes: partialRequiredFoundation)
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            XCTAssertEqual(
                try SwiftProtoTesting_TestRequired(contiguousBytes: partialRequiredFoundation, partial: true),
                partialRequired
            )
            XCTAssertEqual(try SwiftProtoTesting_TestRequired(contiguousBytes: fullRequiredFoundation), fullRequired)
        }

        // 5. Foundation.ContiguousBytes init(serializedBytes:extensions:partial:options:)
        do {
            for partial in [false, true] {
                let empty = try SwiftProtoTesting_TestAllTypes(serializedBytes: emptyFoundation, partial: partial)
                XCTAssertEqual(
                    ObjectIdentifier(empty._protobuf_messageStorage(accessToken: MessageStorageToken())),
                    defaultAllTypes
                )
            }
            XCTAssertEqual(try SwiftProtoTesting_TestAllTypes(serializedBytes: sourceFoundation), source)
            XCTAssertEqual(
                try SwiftProtoTesting_TestAllExtensions(
                    serializedBytes: extFoundation,
                    extensions: SwiftProtoTesting_Unittest_Extensions
                ),
                extSource
            )
            XCTAssertTrue(
                try SwiftProtoTesting_TestEmptyMessage(
                    serializedBytes: unknownFoundation,
                    options: discardUnknownOptions
                ).unknownFields.data.isEmpty
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(
                    serializedBytes: emptyFoundation,
                    partial: false,
                    options: allowPartialOptions
                )
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            let emptyPartial = try SwiftProtoTesting_TestRequired(serializedBytes: emptyFoundation, partial: true)
            XCTAssertEqual(
                ObjectIdentifier(emptyPartial._protobuf_messageStorage(accessToken: MessageStorageToken())),
                defaultRequired
            )
            do {
                _ = try SwiftProtoTesting_TestRequired(serializedBytes: partialRequiredFoundation)
                XCTFail("Expected BinaryDecodingError.missingRequiredFields")
            } catch BinaryDecodingError.missingRequiredFields {
            }
            XCTAssertEqual(
                try SwiftProtoTesting_TestRequired(serializedBytes: partialRequiredFoundation, partial: true),
                partialRequired
            )
            XCTAssertEqual(try SwiftProtoTesting_TestRequired(serializedBytes: fullRequiredFoundation), fullRequired)
        }
        #endif  // !REMOVE_DEPRECATED_APIS
    }
}
