// Tests/protoc-gen-swiftTests/Test_ReflectionConcurrency.swift - Concurrent reflection lookups
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests that concurrent first-touch decompression and lookups on freshly constructed `MessageSchema` and `EnumSchema`
/// instances are thread-safe, that warmed lookups run without acquiring `ReflectionTable.decompressionLock`, that
/// owning tables outlive short-lived schemas, and that tables owned by short-lived schemas are freed when no longer
/// referenced.
///
/// Schema and compressed reflection buffers are generated programmatically using `MessageSchemaCalculator`,
/// `EnumSchemaCalculator`, and `ReflectionTableCalculator` so they stay in sync with encoding changes.
///
// -----------------------------------------------------------------------------

import SwiftProtobuf
import SwiftProtobufPluginLibrary
import Testing
import protoc_gen_swift

/// A minimal `FieldGenerator` providing layout and reflection metadata for concurrency tests.
private final class ConcurrencyTestField: FieldGenerator {
    let number: Int
    let protoName: String
    let textName: String
    let jsonName: String
    var presence: FieldPresence = .hasBit(index: 0, byteOffset: 0)
    var storageOffsetOrIndex = 0

    init(number: Int, name: String, jsonName: String? = nil, textName: String? = nil) {
        self.number = number
        self.protoName = name
        self.jsonName = jsonName ?? name
        self.textName = textName ?? name
    }

    var isRequired: Bool { false }
    var hasPresence: Bool { true }
    var rawFieldType: RawFieldType { .int32 }
    var submessageOrEnumReference: SubmessageOrEnumReference? { nil }
    var fieldMode: FieldMode { .init(rawValue: 0) }
    var stableStride: Int { 4 }
    var oneofIndex: Int? { nil }
    var needsIsInitializedGeneration: Bool { false }
    func generateInterface(printer: inout SourcePrinter) {}
}

/// Owns a heap-allocated copy of encoded bytes at a stable address for the duration of async tests.
private final class PinnedBuffer: @unchecked Sendable {
    let buffer: UnsafeRawBufferPointer

    init(_ bytes: [UInt8]) {
        let raw = UnsafeMutableRawBufferPointer.allocate(byteCount: max(1, bytes.count), alignment: 1)
        bytes.withUnsafeBytes { raw.copyMemory(from: $0) }
        self.buffer = UnsafeRawBufferPointer(start: raw.baseAddress, count: bytes.count)
    }

    deinit {
        buffer.deallocate()
    }
}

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

private struct MessageFixture: Sendable {
    let schemaBytes: PinnedBuffer
    let compressedReflection: PinnedBuffer

    init() throws {
        let fields = [
            ConcurrencyTestField(number: 1, name: "d"),
            ConcurrencyTestField(number: 2, name: "foo_bar", jsonName: "fooBar"),
        ]
        let schemaCalc = try MessageSchemaCalculator(
            fullyQualifiedName: "swift_proto_testing.concurrency.TestMessage",
            fieldsSortedByNumber: fields
        )
        let reflectionCalc = ReflectionTableCalculator(
            fields: fields,
            reservedRanges: [42..<43],
            reservedNames: ["legacy_field"]
        )
        self.schemaBytes = PinnedBuffer(schemaCalc.schemaBytes)
        self.compressedReflection = PinnedBuffer(Compression.compress(reflectionCalc.uncompressedData()))
    }

    func makeSchema() -> MessageSchema {
        MessageSchema(schemaBuffer: schemaBytes.buffer, compressedReflection: compressedReflection.buffer)
    }

    static func withFixture(_ body: (Self) throws -> Void) throws {
        let fixture = try Self()
        defer { withExtendedLifetime(fixture) {} }
        try body(fixture)
    }

    static func withAsyncFixture(_ body: (Self) async throws -> Void) async throws {
        let fixture = try Self()
        defer { withExtendedLifetime(fixture) {} }
        try await body(fixture)
    }
}

private struct EnumFixture: Sendable {
    let schemaBytes: PinnedBuffer
    let compressedReflection: PinnedBuffer

    init() throws {
        let cases = [
            ConcurrencyTestField(number: 7, name: "CONCURRENCY_FOO"),
            ConcurrencyTestField(number: 8, name: "CONCURRENCY_BAR"),
            ConcurrencyTestField(number: 9, name: "CONCURRENCY_BAZ"),
        ]
        let schemaCalc = try EnumSchemaCalculator(
            fullyQualifiedName: "swift_proto_testing.concurrency.TestEnum",
            isClosed: true,
            rawValues: [7, 8, 9]
        )
        let reflectionCalc = ReflectionTableCalculator(
            fields: cases,
            reservedRanges: [],
            reservedNames: []
        )
        self.schemaBytes = PinnedBuffer(schemaCalc.schemaBytes)
        self.compressedReflection = PinnedBuffer(Compression.compress(reflectionCalc.uncompressedData()))
    }

    func makeSchema() -> EnumSchema {
        EnumSchema(schemaBuffer: schemaBytes.buffer, compressedReflection: compressedReflection.buffer)
    }

    static func withFixture(_ body: (Self) throws -> Void) throws {
        let fixture = try Self()
        defer { withExtendedLifetime(fixture) {} }
        try body(fixture)
    }

    static func withAsyncFixture(_ body: (Self) async throws -> Void) async throws {
        let fixture = try Self()
        defer { withExtendedLifetime(fixture) {} }
        try await body(fixture)
    }
}

private func lookUpMessageNames(in schema: MessageSchema) -> Bool {
    schema.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("d") == true
        && schema.jsonName(forFieldNumber: 1)?.utf8CodeUnitsEqual("d") == true
        && schema.textName(forFieldNumber: 2)?.utf8CodeUnitsEqual("foo_bar") == true
        && schema.jsonName(forFieldNumber: 2)?.utf8CodeUnitsEqual("fooBar") == true
        && schema.textName(forFieldNumber: 3) == nil
        && schema.fieldNumber(forTextName: "d") == 1
        && schema.fieldNumber(forJSONName: "d") == 1
        && schema.fieldNumber(forTextName: "foo_bar") == 2
        && schema.fieldNumber(forJSONName: "fooBar") == 2
        && schema.fieldNumber(forTextName: "e") == nil
        && !schema.isFieldNameReserved("d")
        && schema.isFieldNameReserved("legacy_field")
        && !schema.isFieldNumberReserved(1)
        && schema.isFieldNumberReserved(42)
}

private func lookUpEnumNames(in schema: EnumSchema) -> Bool {
    schema.textName(forEnumCase: 7)?.utf8CodeUnitsEqual("CONCURRENCY_FOO") == true
        && schema.jsonName(forEnumCase: 8)?.utf8CodeUnitsEqual("CONCURRENCY_BAR") == true
        && schema.textName(forEnumCase: 10) == nil
        && schema.enumCase(forTextName: "CONCURRENCY_BAZ") == 9
        && schema.enumCase(forJSONName: "CONCURRENCY_FOO") == 7
        && schema.enumCase(forTextName: "CONCURRENCY_QUX") == nil
}

@Suite struct Test_ReflectionConcurrency {
    @Test func concurrentFirstLookupsInNewMessageSchemas() async throws {
        try await MessageFixture.withAsyncFixture { fixture in
            for _ in 0..<20 {
                let schema = fixture.makeSchema()
                let passed = await allConcurrently {
                    (0..<100).allSatisfy { _ in lookUpMessageNames(in: schema) }
                }
                #expect(passed)
            }
        }
    }

    @Test func concurrentFirstLookupsInNewEnumSchemas() async throws {
        try await EnumFixture.withAsyncFixture { fixture in
            for _ in 0..<20 {
                let schema = fixture.makeSchema()
                let passed = await allConcurrently {
                    (0..<100).allSatisfy { _ in lookUpEnumNames(in: schema) }
                }
                #expect(passed)
            }
        }
    }

    #if !(arch(wasm32) && compiler(>=6.1) && !_runtime(_multithreaded))
    #if canImport(Darwin) || canImport(Synchronization)
    @Test func warmedDynamicLookupsDoNotAcquireDecompressionLock() throws {
        try MessageFixture.withFixture { messageFixture in
            try EnumFixture.withFixture { enumFixture in
                let messageSchema = messageFixture.makeSchema()
                let enumSchema = enumFixture.makeSchema()

                // Warm both schemas before acquiring the non-recursive decompression lock.
                #expect(lookUpMessageNames(in: messageSchema))
                #expect(lookUpEnumNames(in: enumSchema))

                // Holding `decompressionLock` on this thread guarantees that any re-acquisition traps on
                // Darwin (`os_unfair_lock`) and Linux debug (`PTHREAD_MUTEX_ERRORCHECK`).
                ReflectionTable.withDecompressionLockHeld {
                    #expect(lookUpMessageNames(in: messageSchema))
                    #expect(lookUpEnumNames(in: enumSchema))
                    let owned = messageSchema.reflectionTable
                    #expect(owned.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("d") == true)
                    #expect(owned.jsonName(forFieldNumber: 2)?.utf8CodeUnitsEqual("fooBar") == true)
                }
            }
        }
    }
    #endif
    #endif

    @Test func messageSchemaAndReflectionTableAreFreed() async throws {
        try await MessageFixture.withAsyncFixture { fixture in
            weak var weakSchema: MessageSchema?
            weak var weakStorage: ReflectionTable.Storage?
            do {
                let schema = fixture.makeSchema()
                weakSchema = schema
                let passed = await allConcurrently { lookUpMessageNames(in: schema) }
                #expect(passed)
                weakStorage = schema.reflectionTable.storage
                #expect(weakStorage != nil)
            }
            #expect(weakSchema == nil)
            #expect(weakStorage == nil)
        }
    }

    @Test func owningReflectionTableOutlivesSchema() throws {
        try MessageFixture.withFixture { fixture in
            weak var weakSchema: MessageSchema?
            weak var weakStorage: ReflectionTable.Storage?
            do {
                let table: ReflectionTable
                do {
                    let schema = fixture.makeSchema()
                    weakSchema = schema
                    // Warm the atomic cache before fetching the owning table.
                    #expect(lookUpMessageNames(in: schema))
                    table = schema.reflectionTable
                    weakStorage = table.storage
                }
                #expect(weakSchema == nil)
                #expect(weakStorage != nil)
                #expect(table.storage != nil)
                #expect(table.textName(forFieldNumber: 1)?.utf8CodeUnitsEqual("d") == true)
                #expect(table.jsonName(forFieldNumber: 2)?.utf8CodeUnitsEqual("fooBar") == true)
                #expect(table.fieldNumber(forTextName: "d") == 1)
            }
            #expect(weakStorage == nil)
        }
    }

    @Test func enumSchemaIsFreed() async throws {
        try await EnumFixture.withAsyncFixture { fixture in
            weak var weakSchema: EnumSchema?
            do {
                let schema = fixture.makeSchema()
                weakSchema = schema
                let passed = await allConcurrently { lookUpEnumNames(in: schema) }
                #expect(passed)
            }
            #expect(weakSchema == nil)
        }
    }

    @Test func enumSchemaFromBufferHandlesEmptyReflectionLookups() throws {
        let schemaCalc = try EnumSchemaCalculator(
            fullyQualifiedName: "swift_proto_testing.concurrency.EmptyEnum",
            isClosed: true,
            rawValues: [7, 8, 9]
        )
        schemaCalc.schemaBytes.withUnsafeBytes { buffer in
            let schema = EnumSchema(schemaBuffer: buffer)
            #expect(schema.textName(forEnumCase: 7) == nil)
            #expect(schema.jsonName(forEnumCase: 7) == nil)
            #expect(schema.enumCase(forTextName: "CONCURRENCY_FOO") == nil)
            #expect(schema.enumCase(forJSONName: "CONCURRENCY_FOO") == nil)
        }
    }
}
