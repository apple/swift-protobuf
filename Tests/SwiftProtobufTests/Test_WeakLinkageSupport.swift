// Tests/SwiftProtobufTests/Test_WeakLinkageSupport.swift - Test dynamic symbol caching
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Test dynamic symbol resolution caching for weak imports.
///
// -----------------------------------------------------------------------------

import Foundation
import XCTest

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

final class Test_WeakLinkageSupport: XCTestCase {

    override func setUp() {
        super.setUp()
        DynamicSymbolCache.shared.resetForTesting()
    }

    override func tearDown() {
        DynamicSymbolCache.shared.resetForTesting()
        super.tearDown()
    }

    func testNegativeCaching() {
        let missingSymbol = "symbol_that_definitely_does_not_exist_\(UUID().uuidString)"
        nonisolated(unsafe) var providerCallCount = 0
        DynamicSymbolCache.shared.resetForTesting { _ in
            providerCallCount += 1
            return nil
        }
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 0)

        // First resolution: misses and caches nil
        let result1 = MessageSchema.resolveLazy(named: missingSymbol)
        XCTAssertNil(result1)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)

        // Second resolution: hits cache directly without calling provider
        let result2 = MessageSchema.resolveLazy(named: missingSymbol)
        XCTAssertNil(result2)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)

        // Enum resolution for the same symbol hits cache
        let result3 = EnumSchema.resolveLazy(named: missingSymbol)
        XCTAssertNil(result3)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)

        // Map witness resolution for the same symbol hits cache
        let result4 = MessageSchema.resolveLazyMapWitness(named: missingSymbol, keyKind: .int32)
        XCTAssertNil(result4)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)
        // Message/enum witness and reflection resolution for the same symbol hits cache
        let result5 = MessageSchema.resolveLazyWitness(named: "symbol_that_definitely_does_not_exist")
        XCTAssertNil(result5)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
        XCTAssertEqual(providerCallCount, 2)

        let result6 = EnumSchema.resolveLazyWitness(named: "symbol_that_definitely_does_not_exist")
        XCTAssertNil(result6)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
        XCTAssertEqual(providerCallCount, 2)

        #if canImport(Darwin)
        let result7 = _protobuf_resolveReflection(named: "symbol_that_definitely_does_not_exist")
        XCTAssertNil(result7)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
        XCTAssertEqual(providerCallCount, 2)
        #endif
    }

    func testPositiveCaching() {
        let messageThunk: MessageSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (MessageSchema?).self).pointee = Google_Protobuf_Empty.messageSchema
        }
        let enumThunk: EnumSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (EnumSchema?).self).pointee = Google_Protobuf_Syntax.enumSchema
        }
        #if canImport(Darwin)
        let reflectionThunk: MessageSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (StaticString?).self).pointee = "test_reflection_data"
        }
        #endif
        nonisolated(unsafe) var providerCallCount = 0
        DynamicSymbolCache.shared.resetForTesting { symbolName in
            providerCallCount += 1
            switch symbolName {
            case "test_weak_linkage_message_schema":
                return unsafeBitCast(messageThunk, to: UnsafeMutableRawPointer.self)
            case "test_weak_linkage_enum_schema":
                return unsafeBitCast(enumThunk, to: UnsafeMutableRawPointer.self)
            #if canImport(Darwin)
            case "test_weak_linkage_reflection":
                return unsafeBitCast(reflectionThunk, to: UnsafeMutableRawPointer.self)
            #endif
            default:
                return nil
            }
        }
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 0)

        let schema1 = MessageSchema.resolveLazy(named: "test_weak_linkage_message_schema")
        XCTAssertNotNil(schema1)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)

        // Subsequent resolution hits cache without calling provider
        let schema2 = MessageSchema.resolveLazy(named: "test_weak_linkage_message_schema")
        XCTAssertNotNil(schema2)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 1)
        XCTAssertEqual(providerCallCount, 1)

        let enumSchema1 = EnumSchema.resolveLazy(named: "test_weak_linkage_enum_schema")
        XCTAssertNotNil(enumSchema1)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
        XCTAssertEqual(providerCallCount, 2)

        let enumSchema2 = EnumSchema.resolveLazy(named: "test_weak_linkage_enum_schema")
        XCTAssertNotNil(enumSchema2)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
        XCTAssertEqual(providerCallCount, 2)

        #if canImport(Darwin)
        let reflection1 = _protobuf_resolveReflection(named: "test_weak_linkage_reflection")
        XCTAssertNotNil(reflection1)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 3)
        XCTAssertEqual(providerCallCount, 3)

        let reflection2 = _protobuf_resolveReflection(named: "test_weak_linkage_reflection")
        XCTAssertNotNil(reflection2)
        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 3)
        XCTAssertEqual(providerCallCount, 3)
        #endif
    }

    func testResolveGenerated() {
        let messageGetter: MessageSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (MessageSchema?).self).pointee = Google_Protobuf_Empty.messageSchema
        }
        let messageWitness: MessageSchema.DynamicLookupThunk = { _ in }
        let mapWitness: MessageSchema.DynamicMapWitnessThunk = { _, _ in }
        let resolvedMessageSchema = MessageSchema.resolveGenerated(
            getter: messageGetter,
            witnessThunk: messageWitness,
            mapWitnessThunk: mapWitness
        )
        XCTAssertTrue(resolvedMessageSchema === Google_Protobuf_Empty.messageSchema)

        let enumGetter: EnumSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (EnumSchema?).self).pointee = Google_Protobuf_Syntax.enumSchema
        }
        let enumWitness: EnumSchema.DynamicLookupThunk = { _ in }
        let enumMapWitness: EnumSchema.DynamicMapWitnessThunk = { _, _ in }
        let resolvedEnumSchema = EnumSchema.resolveGenerated(
            getter: enumGetter,
            witnessThunk: enumWitness,
            mapWitnessThunk: enumMapWitness
        )
        XCTAssertTrue(resolvedEnumSchema === Google_Protobuf_Syntax.enumSchema)
    }

    func testConcurrentAccess() {
        let iterations = 500
        let symbolA = "concurrent_symbol_a"
        let symbolB = "concurrent_symbol_b"

        DispatchQueue.concurrentPerform(iterations: iterations) { i in
            let symbol = (i % 2 == 0) ? symbolA : symbolB
            _ = MessageSchema.resolveLazy(named: symbol)
            _ = EnumSchema.resolveLazy(named: symbol)
            _ = MessageSchema.resolveLazyMapWitness(named: symbol, keyKind: .string)
        }

        XCTAssertEqual(DynamicSymbolCache.shared.countForTesting, 2)
    }

    func testPerMessageSchemaSubschemaCaching() {
        // Build a synthetic schema matching a message with two fields:
        //   field 1: singular message (submessageIndex = 1)
        //   field 2: singular enum (submessageIndex = 2)
        //   field 3: singular message (submessageIndex = 3, resolves to nil -> ImplicitWeakMessage)
        // swift-format-ignore: LineLength
        let schemaString: StaticString =
            "\0\u{8}\0\0\u{3}\0\0\0\0\0\u{3}\0\0\u{4}\0\0\0\0\0\0\0\0\u{2}\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\0\u{30}\0\0\u{1}\0\u{b}\u{2}\0\0\0\0\u{4}\0\0\u{1}\0\u{2}\0\u{e}\u{3}\0\0\0\0\u{1}\0\u{30}\u{2}\0\u{3}\0\u{b}\u{4}\0Test"
        let reflectionString: StaticString = "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0"

        let lock = NSLock()
        nonisolated(unsafe) var resolveCounts: [Int: Int] = [:]
        let schema = MessageSchema(
            schema: schemaString,
            reflection: reflectionString,
            witnessSymbol: "",
            submessageOrEnumResolver: { token in
                lock.lock()
                resolveCounts[token.index, default: 0] += 1
                lock.unlock()
                switch token.index {
                case 1: return .message(Google_Protobuf_Empty.messageSchema)
                case 2: return .enum(Google_Protobuf_Syntax.enumSchema)
                case 3: return nil
                default: return nil
                }
            }
        )

        // First resolution populates the per-schema cache; subsequent calls bypass the resolver.
        XCTAssertTrue(schema.submessageSchema(for: 1) === Google_Protobuf_Empty.messageSchema)
        XCTAssertTrue(schema.submessageSchema(for: 1) === Google_Protobuf_Empty.messageSchema)
        XCTAssertTrue(schema.enumSchema(for: 2) === Google_Protobuf_Syntax.enumSchema)
        XCTAssertTrue(schema.enumSchema(for: 2) === Google_Protobuf_Syntax.enumSchema)

        // Missing weak schemas cache the ImplicitWeakMessage fallback too.
        let fallback1 = schema.submessageSchema(for: 3)
        let fallback2 = schema.submessageSchema(for: 3)
        XCTAssertTrue(fallback1 === fallback2)

        lock.lock()
        XCTAssertEqual(resolveCounts[1], 1)
        XCTAssertEqual(resolveCounts[2], 1)
        XCTAssertEqual(resolveCounts[3], 1)
        lock.unlock()

        // Concurrent lookups remain consistent and do not re-invoke the resolver.
        DispatchQueue.concurrentPerform(iterations: 200) { i in
            switch i % 3 {
            case 0:
                XCTAssertTrue(schema.submessageSchema(for: 1) === Google_Protobuf_Empty.messageSchema)
            case 1:
                XCTAssertTrue(schema.enumSchema(for: 2) === Google_Protobuf_Syntax.enumSchema)
            default:
                XCTAssertTrue(schema.submessageSchema(for: 3) === fallback1)
            }
        }
        lock.lock()
        XCTAssertEqual(resolveCounts[1], 1)
        XCTAssertEqual(resolveCounts[2], 1)
        XCTAssertEqual(resolveCounts[3], 1)
        lock.unlock()
    }

    func testLazyMapEntryCapturesResolvedSchema() {
        let messageThunk: MessageSchema.DynamicLookupThunk = { out in
            out.assumingMemoryBound(to: (MessageSchema?).self).pointee = Google_Protobuf_Empty.messageSchema
        }
        let lock = NSLock()
        nonisolated(unsafe) var providerCallCount = 0
        DynamicSymbolCache.shared.resetForTesting { symbolName in
            lock.lock()
            providerCallCount += 1
            lock.unlock()
            if symbolName == "test_lazy_map_value_schema" {
                return unsafeBitCast(messageThunk, to: UnsafeMutableRawPointer.self)
            }
            return nil
        }

        // Minimal map entry schema with field 1 = int32 key, field 2 = message value (submessageIndex = 1).
        // swift-format-ignore: LineLength
        let mapSchemaString: StaticString =
            "\0\u{8}\0\u{40}\u{2}\0\0\0\0\0\u{2}\0\0\u{3}\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\u{4}\0\0\0\0\0\0\u{5}\u{2}\0\0\0\0\0\0\u{30}\u{1}\0\u{1}\0\u{b}\u{3}\0Map"

        let mapSchema = MessageSchema.forLazyMapEntry(
            schema: mapSchemaString,
            keyKind: .int32,
            mapWitnessNamed: "test_lazy_map_missing_witness",
            messageSchemaNamed: "test_lazy_map_value_schema"
        )
        XCTAssertNotNil(mapSchema)
        lock.lock()
        XCTAssertEqual(providerCallCount, 2)
        lock.unlock()

        // Reset the global cache after creating the map entry schema; lookups must still return the
        // captured value schema without hitting DynamicSymbolCache again.
        DynamicSymbolCache.shared.resetForTesting { _ in
            XCTFail("forLazyMapEntry should not re-query DynamicSymbolCache on lookup")
            return nil
        }
        XCTAssertTrue(mapSchema?.submessageSchema(for: 2) === Google_Protobuf_Empty.messageSchema)
        XCTAssertTrue(mapSchema?.submessageSchema(for: 2) === Google_Protobuf_Empty.messageSchema)
    }

    func testExtensionSchemaSubschemaCaching() {
        let extSchemaString: StaticString = "\0\u{64}\0\0\0\u{40}\0\0\0\0\0\0\0\u{b}\u{3}\0ext"
        let lock = NSLock()
        nonisolated(unsafe) var resolveCount = 0
        let ext = ExtensionSchema(
            schema: extSchemaString,
            extendedMessageResolver: { Google_Protobuf_Empty.messageSchema },
            submessageOrEnumResolver: {
                lock.lock()
                resolveCount += 1
                lock.unlock()
                return .message(Google_Protobuf_Empty.messageSchema)
            }
        )

        // Repeated and concurrent accesses invoke the resolver once.
        let resolved1 = ext.messageSchema
        let resolved2 = ext.messageSchema
        XCTAssertTrue(resolved1 === Google_Protobuf_Empty.messageSchema)
        XCTAssertTrue(resolved2 === Google_Protobuf_Empty.messageSchema)
        lock.lock()
        XCTAssertEqual(resolveCount, 1)
        lock.unlock()

        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            XCTAssertTrue(ext.messageSchema === Google_Protobuf_Empty.messageSchema)
        }
        lock.lock()
        XCTAssertEqual(resolveCount, 1)
        lock.unlock()
    }
}
