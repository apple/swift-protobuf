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

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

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
