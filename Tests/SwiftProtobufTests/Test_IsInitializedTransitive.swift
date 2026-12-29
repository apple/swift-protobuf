// Tests/SwiftProtobufTests/Test_IsInitializedTransitive.swift - Tests for transitive required-field checks
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests `MessageSchema.hasNoTransitiveRequiredFields`, multi-byte `isMessageInitializedShallow`, and recursive
/// initialization checks across submessages, repeated messages, maps, and extensions.
///
// -----------------------------------------------------------------------------

import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

// 0-field schema with stableSize = 2, requiredCount = 0, bit 20 (0x40 in byte 9) set.
private let noTransitiveRequiredSchemaString: StaticString =
    "\0\u{2}\0\0\0\0\0\0\0@\0\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0A"

// 0-field schema with stableSize = 2, requiredCount = 10 (1 full byte + 2 remaining bits).
private let tenRequiredFieldsSchemaString: StaticString =
    "\0\u{2}\0\0\0\0\0\u{a}\0\0\u{a}\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0B"

// Schema with stableSize = 10 (8B trivial prefix + 2B has-bits at offset 8), requiredCount = 10.
private let offsetTenRequiredFieldsSchemaString: StaticString =
    "\0\u{a}\0\0\0\0\0\u{a}\0\0\u{a}\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0C"

@Suite struct Test_IsInitializedTransitive {
    @Test func schemaBit20AndRequiredCountMasking() {
        let fastSchema = MessageSchema(
            schema: noTransitiveRequiredSchemaString,
            reflection: "  ",
            invokeWitness: { _ in }
        )
        #expect(fastSchema.hasNoTransitiveRequiredFields)
        #expect(fastSchema.requiredCount == 0)

        let storage = MessageStorage.create(schema: fastSchema)
        #expect(withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })
        #expect(withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedRecursive })
    }

    @Test func shallowInitializationMultiByteLoop() {
        let schema = MessageSchema(
            schema: tenRequiredFieldsSchemaString,
            reflection: "  ",
            invokeWitness: { _ in }
        )
        #expect(!schema.hasNoTransitiveRequiredFields)
        #expect(schema.requiredCount == 10)

        let storage = MessageStorage.create(schema: schema)
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Set all 8 bits in the first byte; still missing bits 8 and 9.
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0xff), toByteOffset: 0, as: UInt8.self)
        }
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Set bit 8 only; still missing bit 9.
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0x01), toByteOffset: 1, as: UInt8.self)
        }
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Set bits 8 and 9 (plus an unrelated higher bit in byte 1).
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0x83), toByteOffset: 1, as: UInt8.self)
        }
        #expect(withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Clear one bit in the first byte -> must fail.
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0xef), toByteOffset: 0, as: UInt8.self)
        }
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })
    }

    @Test func shallowInitializationRespectsHasBitsOffset() {
        let schema = MessageSchema(
            schema: offsetTenRequiredFieldsSchemaString,
            reflection: "  ",
            invokeWitness: { _ in }
        )
        #expect(schema.hasBitsOffset == 8)
        #expect(schema.requiredCount == 10)

        let storage = MessageStorage.create(schema: schema)
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Writing 0xff to bytes 0..1 (where a 64-bit scalar lives) must not satisfy required has-bits.
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0xff), toByteOffset: 0, as: UInt8.self)
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0xff), toByteOffset: 1, as: UInt8.self)
        }
        #expect(!withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })

        // Setting the required has-bits at `hasBitsOffset` (bytes 8 and 9) marks the message initialized.
        storage.withUnsafeMutablePointerToElements {
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0xff), toByteOffset: 8, as: UInt8.self)
            UnsafeMutableRawPointer($0).storeBytes(of: UInt8(0x03), toByteOffset: 9, as: UInt8.self)
        }
        #expect(withExtendedLifetime(storage) { storage.makeStorageView().isMessageInitializedShallow })
    }

    @Test func requiredFieldsInSubmessagesMapsAndExtensions() {
        let incomplete = SwiftProtoTesting_TestRequired.with { $0.a = 1 }
        let complete = SwiftProtoTesting_TestRequired.with {
            $0.a = 1
            $0.b = 2
            $0.c = 3
        }
        #expect(!incomplete.isInitialized)
        #expect(complete.isInitialized)

        // Singular and repeated submessage fields.
        var foreign = SwiftProtoTesting_TestRequiredForeign()
        #expect(foreign.isInitialized)
        foreign.optionalMessage = incomplete
        #expect(!foreign.isInitialized)
        foreign.optionalMessage = complete
        #expect(foreign.isInitialized)
        foreign.repeatedMessage = [complete, incomplete]
        #expect(!foreign.isInitialized)
        foreign.repeatedMessage[1] = complete
        #expect(foreign.isInitialized)

        // Map values with required fields.
        var reqMap = SwiftProtoTesting_TestRequiredMessageMap()
        #expect(reqMap.isInitialized)
        reqMap.mapField[1] = incomplete
        #expect(!reqMap.isInitialized)
        reqMap.mapField[1] = complete
        #expect(reqMap.isInitialized)

        // Extensible message with no regular fields still checks extension submessages.
        var extMsg = SwiftProtoTesting_TestAllExtensions()
        #expect(extMsg.isInitialized)
        extMsg.SwiftProtoTesting_TestRequired_single = incomplete
        #expect(!extMsg.isInitialized)
        extMsg.SwiftProtoTesting_TestRequired_single = complete
        #expect(extMsg.isInitialized)
        extMsg.SwiftProtoTesting_TestRequired_multi = [complete, incomplete]
        #expect(!extMsg.isInitialized)
        extMsg.SwiftProtoTesting_TestRequired_multi[1] = complete
        #expect(extMsg.isInitialized)
    }
}
