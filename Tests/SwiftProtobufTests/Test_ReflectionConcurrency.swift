// Tests/SwiftProtobufTests/Test_ReflectionConcurrency.swift - Concurrent reflection lookups
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that concurrent JSON and text-format round trips work safely on
/// generated schemas, that warmed lookups run without acquiring
/// `ReflectionTable.decompressionLock`, and that `ReflectionTable.Storage`
/// instances are freed when no longer referenced.
///
/// Fresh-schema first-touch decompression and schema deallocation tests live in
/// `Tests/protoc-gen-swiftTests/Test_ReflectionConcurrency.swift`, where schema
/// and compressed reflection buffers are generated programmatically via
/// `MessageSchemaCalculator`, `EnumSchemaCalculator`, and
/// `ReflectionTableCalculator`.
///
// -----------------------------------------------------------------------------

import SwiftProtobuf
import Testing

/// The number of concurrent tasks used by each test.
private let taskCount = 32

/// Runs `body` in `taskCount` concurrent tasks and returns whether every call returned true.
private func allConcurrently(_ body: @escaping @Sendable () -> Bool) async -> Bool {
    await withTaskGroup(of: Bool.self) { group in
        for _ in 0..<taskCount {
            group.addTask { body() }
        }
        var allPassed = true
        for await passed in group {
            allPassed = allPassed && passed
        }
        return allPassed
    }
}

@Suite struct Test_ReflectionConcurrency {
    @Test func concurrentJSONAndTextFormatRoundTrips() async throws {
        let message = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt32 = 1
            $0.optionalNestedEnum = .bar
            $0.repeatedNestedEnum = [.foo, .baz]
        }
        let mapMessage = SwiftProtoTesting_TestMap.with {
            $0.mapInt32Enum = [1: .baz, 2: .foo]
            $0.mapStringString = ["a": "b"]
        }

        let json = try message.jsonString()
        let text = message.textFormatString()
        let mapJSON = try mapMessage.jsonString()
        let mapText = mapMessage.textFormatString()

        let passed = await allConcurrently {
            (0..<50).allSatisfy { _ in
                do {
                    let decodedJSON = try SwiftProtoTesting_TestAllTypes(jsonString: json)
                    let decodedText = try SwiftProtoTesting_TestAllTypes(textFormatString: text)
                    let decodedMapJSON = try SwiftProtoTesting_TestMap(jsonString: mapJSON)
                    let decodedMapText = try SwiftProtoTesting_TestMap(textFormatString: mapText)
                    let encodedJSON = try message.jsonString()
                    guard
                        decodedJSON == message && decodedText == message
                            && decodedMapJSON == mapMessage && decodedMapText == mapMessage
                            && encodedJSON == json && mapMessage.textFormatString() == mapText
                    else {
                        return false
                    }
                    #if FieldMaskUtilities
                    guard
                        SwiftProtoTesting_TestAllTypes.isPathValid("optional_nested_enum")
                            && !SwiftProtoTesting_TestAllTypes.isPathValid("no_such_field")
                    else {
                        return false
                    }
                    #endif
                    return true
                } catch {
                    return false
                }
            }
        }
        #expect(passed)
    }

    #if !(arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded))
    #if canImport(Darwin) || canImport(Synchronization)
    @Test func warmedGeneratedLookupsDoNotAcquireDecompressionLock() {
        let messageSchema = SwiftProtoTesting_TestAllTypes.messageSchema
        let enumSchema = SwiftProtoTesting_TestAllTypes.NestedEnum.enumSchema

        // Warm both schemas before acquiring the non-recursive decompression lock.
        #expect(messageSchema.jsonName(forFieldNumber: 1)?.utf8CodeUnitsEqual("optionalInt32") == true)
        #expect(enumSchema.textName(forEnumCase: 1)?.utf8CodeUnitsEqual("FOO") == true)

        // Holding `decompressionLock` on this thread guarantees that any re-acquisition traps on
        // Darwin (`os_unfair_lock`) and Linux debug (`PTHREAD_MUTEX_ERRORCHECK`).
        ReflectionTable.withDecompressionLockHeld {
            #expect(messageSchema.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("optional_int32") == true)
            #expect(messageSchema.jsonName(forFieldNumber: 1)?.utf8CodeUnitsEqual("optionalInt32") == true)
            #expect(enumSchema.textName(forEnumCase: 1)?.utf8CodeUnitsEqual("FOO") == true)
            #expect(enumSchema.jsonName(forEnumCase: 2)?.utf8CodeUnitsEqual("BAR") == true)
            let owned = messageSchema.reflectionTable
            #expect(owned.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("optional_int32") == true)
            #expect(ReflectionTable.mapEntry.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("key") == true)
            #expect(ReflectionTable.mapEntry.textName(forFieldNumber: 2)?.utf8CodeUnitsEqual("value") == true)
        }
    }
    #endif
    #endif

    @Test func reflectionTableStorageIsFreed() {
        weak var weakStorage: ReflectionTable.Storage?
        do {
            let table = ReflectionTable(fieldCount: 2, data: Array(ReflectionTable.mapEntry.storage!.bytes))
            weakStorage = table.storage
            #expect(table.textName(forFieldNumber: 2)?.utf8CodeUnitsEqual("value") == true)
            #expect(table.fieldNumber(forTextName: "key") == 1)
        }
        #expect(weakStorage == nil)

        // Empty storage (0-byte tail allocation) must also initialize and deallocate cleanly.
        weak var weakEmptyStorage: ReflectionTable.Storage?
        do {
            let empty = ReflectionTable(fieldCount: 0, data: [])
            weakEmptyStorage = empty.storage
            #expect(empty.storage?.bytes.isEmpty == true)
        }
        #expect(weakEmptyStorage == nil)
    }
}
