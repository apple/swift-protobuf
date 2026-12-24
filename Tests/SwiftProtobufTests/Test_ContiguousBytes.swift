// Tests/SwiftProtobufTests/Test_ContiguousBytes.swift - Tests for SwiftProtobufContiguousBytes hooks
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Unit tests verifying `SwiftProtobufContiguousBytes` zero-copy `malloc` buffer adoption, `Foundation.Data` adoption &
/// utilization floor, `[UInt8]` copying, and legacy/custom conformer interoperability.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@testable @_spi(ForGeneratedCodeOnly) import SwiftProtobuf

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(Bionic)
import Bionic
#elseif canImport(WASILibc)
import WASILibc
#elseif os(Windows)
import CRT
#endif

/// A legacy conformer implementing only the original five `SwiftProtobufContiguousBytes` requirements (relying on the
/// defaulted `init?(takingOwnershipOfMallocBuffer:startOffset:)`).
private struct LegacyContiguousBytes: SwiftProtobufContiguousBytes, Equatable {
    var storage: [UInt8]

    init(repeating byte: UInt8, count: Int) {
        self.storage = [UInt8](repeating: byte, count: count)
    }

    init<S: Sequence>(_ sequence: S) where S.Element == UInt8 {
        self.storage = Array(sequence)
    }

    var count: Int { storage.count }

    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try storage.withUnsafeBytes(body)
    }

    mutating func withUnsafeMutableBytes<R>(_ body: (UnsafeMutableRawBufferPointer) throws -> R) rethrows -> R {
        try storage.withUnsafeMutableBytes(body)
    }
}

/// Reference-counted holder for a `malloc`-allocated buffer that releases it via C `free` in `deinit`.
private final class AdoptedMallocStorage {
    let base: UnsafeMutableRawPointer?
    let capacity: Int
    let startOffset: Int

    init(base: UnsafeMutableRawPointer?, capacity: Int, startOffset: Int) {
        self.base = base
        self.capacity = capacity
        self.startOffset = startOffset
    }

    deinit {
        if let base {
            free(base)
        }
    }

    var payloadCount: Int { capacity - startOffset }
}

/// A custom conformer modeled after `NIOCore.ByteBuffer` that adopts `malloc`-allocated buffers zero-copy via
/// `init?(takingOwnershipOfMallocBuffer:startOffset:)` and frees them via C `free`.
private struct AdoptingContiguousBytes: SwiftProtobufContiguousBytes {
    private enum Backing {
        case copied([UInt8])
        case adopted(AdoptedMallocStorage)
    }

    private var backing: Backing
    let adoptedCapacity: Int?
    let adoptedStartOffset: Int?
    let usedSequenceInit: Bool

    var wasAdopted: Bool { adoptedCapacity != nil }

    init(repeating byte: UInt8, count: Int) {
        self.backing = .copied([UInt8](repeating: byte, count: count))
        self.adoptedCapacity = nil
        self.adoptedStartOffset = nil
        self.usedSequenceInit = false
    }

    init<S: Sequence>(_ sequence: S) where S.Element == UInt8 {
        self.backing = .copied(Array(sequence))
        self.adoptedCapacity = nil
        self.adoptedStartOffset = nil
        self.usedSequenceInit = true
    }

    init?(
        takingOwnershipOfMallocBuffer buffer: UnsafeMutableRawBufferPointer,
        startOffset: Int
    ) {
        guard startOffset >= 0 && startOffset <= buffer.count else {
            return nil
        }
        guard let base = buffer.baseAddress else {
            guard buffer.count == 0 else {
                return nil
            }
            self.backing = .copied([])
            self.adoptedCapacity = 0
            self.adoptedStartOffset = 0
            self.usedSequenceInit = false
            return
        }
        let storage = AdoptedMallocStorage(base: base, capacity: buffer.count, startOffset: startOffset)
        self.backing = .adopted(storage)
        self.adoptedCapacity = buffer.count
        self.adoptedStartOffset = startOffset
        self.usedSequenceInit = false
    }

    var count: Int {
        switch backing {
        case .copied(let array):
            return array.count
        case .adopted(let storage):
            return storage.payloadCount
        }
    }

    var bytesArray: [UInt8] {
        withUnsafeBytes { Array($0) }
    }

    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        switch backing {
        case .copied(let array):
            return try array.withUnsafeBytes(body)
        case .adopted(let storage):
            guard let base = storage.base, storage.payloadCount > 0 else {
                return try body(UnsafeRawBufferPointer(start: nil, count: 0))
            }
            return try body(UnsafeRawBufferPointer(start: base + storage.startOffset, count: storage.payloadCount))
        }
    }

    mutating func withUnsafeMutableBytes<R>(_ body: (UnsafeMutableRawBufferPointer) throws -> R) rethrows -> R {
        var copy = bytesArray
        let result = try copy.withUnsafeMutableBytes(body)
        self.backing = .copied(copy)
        return result
    }
}

private final class DecliningTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var _ownershipAttempts = 0
    private var _copyCalls = 0

    func reset() {
        lock.lock()
        _ownershipAttempts = 0
        _copyCalls = 0
        lock.unlock()
    }

    func recordOwnershipAttempt() {
        lock.lock()
        _ownershipAttempts += 1
        lock.unlock()
    }

    func recordCopyCall() {
        lock.lock()
        _copyCalls += 1
        lock.unlock()
    }

    var counts: (ownershipAttempts: Int, copyCalls: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (_ownershipAttempts, _copyCalls)
    }
}

/// A custom conformer that explicitly declines `malloc` buffer adoption (returning `nil`) and tracks invocations to
/// verify fallback to `init(_:)` without leaking or double-freeing.
private struct DecliningContiguousBytes: SwiftProtobufContiguousBytes {
    static let tracker = DecliningTracker()

    var storage: [UInt8]

    init(repeating byte: UInt8, count: Int) {
        Self.tracker.recordCopyCall()
        self.storage = [UInt8](repeating: byte, count: count)
    }

    init<S: Sequence>(_ sequence: S) where S.Element == UInt8 {
        Self.tracker.recordCopyCall()
        self.storage = Array(sequence)
    }

    init?(
        takingOwnershipOfMallocBuffer buffer: UnsafeMutableRawBufferPointer,
        startOffset: Int
    ) {
        Self.tracker.recordOwnershipAttempt()
        return nil
    }

    var count: Int { storage.count }

    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
        try storage.withUnsafeBytes(body)
    }

    mutating func withUnsafeMutableBytes<R>(_ body: (UnsafeMutableRawBufferPointer) throws -> R) rethrows -> R {
        try storage.withUnsafeMutableBytes(body)
    }
}

@Suite struct Test_ContiguousBytes {
    /// Builds a message whose serialized wire size is controlled cleanly across empty, inline, stack,
    /// below-utilization-floor spill, adopted spill, and multi-doubling spill regimes.
    private static func makeBytesMessage(payloadCount: Int) -> SwiftProtoTesting_TestAllTypes {
        var msg = SwiftProtoTesting_TestAllTypes()
        if payloadCount > 0 {
            msg.optionalBytes = Data((0..<payloadCount).map { UInt8(($0 &* 31 &+ 7) & 0xff) })
        }
        return msg
    }

    /// Builds a message with many repeated entries to force multiple geometric buffer doublings
    /// (`256 -> 1024 -> 2048 -> 4096 -> 8192 -> 16384` bytes).
    private static func makeMultiDoublingMessage(entryCount: Int) -> SwiftProtoTesting_TestAllTypes {
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.repeatedString = (0..<entryCount).map { index in
            "entry-\(index)-\(String(repeating: "x", count: 40))"
        }
        return msg
    }

    /// Generic unspecialized serialization wrapper to verify `Data` and `[UInt8]` internal fast paths fire even behind
    /// generic `<B: SwiftProtobufContiguousBytes>` callers.
    @inline(never)
    private static func serializeGeneric<M: Message, B: SwiftProtobufContiguousBytes>(_ message: M) throws -> B {
        try message.serializedBytes()
    }

    @Test func dataSerializationAcrossAllSizeRegimes() throws {
        // Empty (0 B), inline (<= 14 B), stack (15..256 B), spill below 50% utilization floor
        // (~257..511 B in 1024 B initial heap buffer -> fallback copy), exact 50% threshold (512 B),
        // adopted single-spill (>= 512 B), and multi-KB spills.
        // Note: field 15 (optionalBytes) adds 1 B tag + 1 B length (< 128) or 2 B length (128..16383).
        let payloadCounts = [
            0,  // 0 B (empty)
            1,  // 3 B (inline Data)
            12,  // 14 B (inline Data boundary)
            13,  // 15 B (stack, non-inline Data)
            125,  // 127 B (stack)
            253,  // 256 B (exact stack scratch fit)
            254,  // 257 B (spill to 1024 B, below 50% floor -> fallback copy)
            300,  // 303 B (spill to 1024 B, below 50% floor -> fallback copy)
            508,  // 511 B (spill to 1024 B, just below 50% floor -> fallback copy)
            509,  // 512 B (spill to 1024 B, exact 50% floor -> adopted)
            600,  // 603 B (spill to 1024 B -> adopted)
            1021,  // 1024 B (exact initial heap buffer, startOffset == 0 -> adopted via .free)
            1022,  // 1025 B (growth past 1024 B -> adopted)
            4096,  // 4099 B (single large jump -> adopted)
            12_000,  // 12003 B (multi-KB -> adopted)
        ]

        for payloadCount in payloadCounts {
            let msg = Self.makeBytesMessage(payloadCount: payloadCount)
            let expectedSize =
                payloadCount == 0 ? 0 : 1 + Varint.encodedSize(of: UInt64(payloadCount)) + payloadCount
            let asData: Data = try msg.serializedData()
            let asBytesData: Data = try msg.serializedBytes()
            let asGenericData: Data = try Self.serializeGeneric(msg)
            let asArray: [UInt8] = try msg.serializedBytes()

            #expect(asData.startIndex == 0)
            #expect(asData.count == expectedSize)
            #expect(asData == asBytesData)
            #expect(asData == asGenericData)
            #expect(asGenericData.startIndex == 0)
            #expect(Array(asData) == asArray)

            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: asData)
            #expect(decoded == msg)

            // Verify adopted Data handles mutation, slicing, and CoW cleanly without crashing.
            if !asData.isEmpty {
                var mutated = asData
                let originalFirst = mutated[0]
                mutated[0] = originalFirst ^ 0xff
                #expect(asData[0] == originalFirst)
                mutated.append(0xaa)
                #expect(mutated.count == expectedSize + 1)
                var sliced = asData
                sliced.removeFirst()
                #expect(sliced.count == expectedSize - 1)
            }
        }

        // Multi-doubling (> 8 KB) via repeated fields so the encoder grows 256 -> 1024 -> 2048 -> 4096 -> 8192 ->
        // 16384.
        let largeRepeated = Self.makeMultiDoublingMessage(entryCount: 250)
        let largeData = try largeRepeated.serializedData()
        let largeGenericData: Data = try Self.serializeGeneric(largeRepeated)
        let largeArray: [UInt8] = try largeRepeated.serializedBytes()
        #expect(largeData.startIndex == 0)
        #expect(largeData.count > 8192)
        #expect(largeData == largeGenericData)
        #expect(Array(largeData) == largeArray)
        let decodedLarge = try SwiftProtoTesting_TestAllTypes(serializedBytes: largeData)
        #expect(decodedLarge == largeRepeated)
    }

    @Test func uint8ArraySerializationAcrossEmptyStackAndMultiKBSpill() throws {
        let messages: [SwiftProtoTesting_TestAllTypes] = [
            Self.makeBytesMessage(payloadCount: 0),
            Self.makeBytesMessage(payloadCount: 1),
            Self.makeBytesMessage(payloadCount: 253),  // 256 B exact stack fit
            Self.makeBytesMessage(payloadCount: 254),  // 257 B spill
            Self.makeBytesMessage(payloadCount: 600),
            Self.makeMultiDoublingMessage(entryCount: 250),  // > 8 KB multi-doubling
        ]

        for msg in messages {
            let bytes: [UInt8] = try msg.serializedBytes()
            let genericBytes: [UInt8] = try Self.serializeGeneric(msg)
            let data = try msg.serializedData()
            #expect(bytes == genericBytes)
            #expect(bytes == Array(data))
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: bytes)
            #expect(decoded == msg)
        }
    }

    @Test func legacyConformerUsesDefaultImplementationsBackwardsCompatibly() throws {
        // Default ownership-transfer hook returns nil without freeing the buffer.
        let raw = malloc(64)!
        defer { free(raw) }
        let declined = LegacyContiguousBytes(
            takingOwnershipOfMallocBuffer: UnsafeMutableRawBufferPointer(start: raw, count: 64),
            startOffset: 0
        )
        #expect(declined == nil)

        for msg in [
            Self.makeBytesMessage(payloadCount: 0),
            Self.makeBytesMessage(payloadCount: 100),
            Self.makeBytesMessage(payloadCount: 253),
            Self.makeBytesMessage(payloadCount: 600),
            Self.makeMultiDoublingMessage(entryCount: 200),
        ] {
            let legacy: LegacyContiguousBytes = try msg.serializedBytes()
            let genericLegacy: LegacyContiguousBytes = try Self.serializeGeneric(msg)
            let reference: [UInt8] = try msg.serializedBytes()
            #expect(legacy.storage == reference)
            #expect(genericLegacy.storage == reference)
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: legacy)
            #expect(decoded == msg)
        }
    }

    @Test func adoptingConformerTakesOwnershipOnHeapSpillAndCopiesOnStack() throws {
        // Empty and stack-sized (<= 256 B) messages must copy, not take ownership of a malloc buffer.
        for payloadCount in [0, 1, 14, 128, 253] {
            let msg = Self.makeBytesMessage(payloadCount: payloadCount)
            let result: AdoptingContiguousBytes = try msg.serializedBytes()
            let reference: [UInt8] = try msg.serializedBytes()

            #expect(!result.wasAdopted)
            #expect(result.usedSequenceInit == (payloadCount > 0))
            #expect(result.bytesArray == reference)
            let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: result)
            #expect(decoded == msg)
        }

        // Heap-spilled messages (> 256 B, including multi-doubling > 8 KB) must adopt the malloc buffer zero-copy.
        let spilledMessages: [SwiftProtoTesting_TestAllTypes] = [
            Self.makeBytesMessage(payloadCount: 254),  // 257 B
            Self.makeBytesMessage(payloadCount: 600),  // 603 B
            Self.makeBytesMessage(payloadCount: 1021),  // 1024 B (startOffset == 0)
            Self.makeBytesMessage(payloadCount: 4096),  // 4099 B
            Self.makeMultiDoublingMessage(entryCount: 250),  // > 8 KB
        ]

        // Run multiple iterations to stress allocation and deallocation (no double-free or leak).
        for _ in 0..<4 {
            for msg in spilledMessages {
                let result: AdoptingContiguousBytes = try msg.serializedBytes()
                let reference: [UInt8] = try msg.serializedBytes()

                #expect(result.wasAdopted)
                #expect(!result.usedSequenceInit)
                let capacity = try #require(result.adoptedCapacity)
                let startOffset = try #require(result.adoptedStartOffset)
                #expect(startOffset >= 0)
                #expect(startOffset < capacity)
                #expect(capacity - startOffset == reference.count)
                #expect(result.bytesArray == reference)

                let decoded = try SwiftProtoTesting_TestAllTypes(serializedBytes: result)
                #expect(decoded == msg)
            }
        }
        // Also verify adoption via an unspecialized generic wrapper.
        let genericSpilled: AdoptingContiguousBytes = try Self.serializeGeneric(
            Self.makeBytesMessage(payloadCount: 600)
        )
        #expect(genericSpilled.wasAdopted)
        #expect(!genericSpilled.usedSequenceInit)
    }

    @Test func decliningConformerFallsBackToCopyWithoutLeakingOrDoubleFreeing() throws {
        DecliningContiguousBytes.tracker.reset()

        // Stack-sized message: ownership transfer is not attempted, init(_:) is called.
        let smallMsg = Self.makeBytesMessage(payloadCount: 100)
        let smallResult: DecliningContiguousBytes = try smallMsg.serializedBytes()
        let smallRef: [UInt8] = try smallMsg.serializedBytes()
        #expect(smallResult.storage == smallRef)
        let afterSmall = DecliningContiguousBytes.tracker.counts
        #expect(afterSmall.ownershipAttempts == 0)
        #expect(afterSmall.copyCalls == 1)

        // Heap-spilled messages: ownership transfer is attempted and declined, falling back to init(_:).
        let spilledMessages = [
            Self.makeBytesMessage(payloadCount: 300),
            Self.makeBytesMessage(payloadCount: 1500),
            Self.makeMultiDoublingMessage(entryCount: 200),
        ]
        for (idx, msg) in spilledMessages.enumerated() {
            let result: DecliningContiguousBytes = try msg.serializedBytes()
            let reference: [UInt8] = try msg.serializedBytes()
            #expect(result.storage == reference)
            let counts = DecliningContiguousBytes.tracker.counts
            #expect(counts.ownershipAttempts == idx + 1)
            #expect(counts.copyCalls == idx + 2)
        }
    }

    @Test func directDataOwnershipTransferEdgeCases() throws {
        // 1. nil baseAddress with count == 0 and startOffset == 0 succeeds with empty Data.
        let emptyNil = MessageStorageView.adoptMallocBufferAsData(
            UnsafeMutableRawBufferPointer(start: nil, count: 0),
            startOffset: 0
        )
        #expect(emptyNil == Data())
        #expect(emptyNil?.startIndex == 0)

        // 2. Non-nil malloc buffer with 0 payload bytes (startOffset == buffer.count) frees buffer and returns empty
        // Data.
        let zeroPayloadPtr = malloc(64)!
        let zeroPayload = MessageStorageView.adoptMallocBufferAsData(
            UnsafeMutableRawBufferPointer(start: zeroPayloadPtr, count: 64),
            startOffset: 64
        )
        #expect(zeroPayload == Data())
        #expect(zeroPayload?.startIndex == 0)

        // 3. Invalid startOffset (< 0 or > buffer.count) declines safely without freeing buffer.
        let invalidOffsetPtr = malloc(64)!
        defer { free(invalidOffsetPtr) }
        invalidOffsetPtr.storeBytes(of: UInt8(0x5a), as: UInt8.self)
        let invalidBuf = UnsafeMutableRawBufferPointer(start: invalidOffsetPtr, count: 64)
        #expect(MessageStorageView.adoptMallocBufferAsData(invalidBuf, startOffset: -1) == nil)
        #expect(MessageStorageView.adoptMallocBufferAsData(invalidBuf, startOffset: 65) == nil)
        #expect(invalidOffsetPtr.load(as: UInt8.self) == 0x5a)

        // Invalid startOffset with nil baseAddress also returns nil.
        #expect(
            MessageStorageView.adoptMallocBufferAsData(
                UnsafeMutableRawBufferPointer(start: nil, count: 0),
                startOffset: -1
            ) == nil
        )
        #expect(
            MessageStorageView.adoptMallocBufferAsData(
                UnsafeMutableRawBufferPointer(start: nil, count: 0),
                startOffset: 1
            ) == nil
        )

        // 4. Below 50% utilization floor returns nil without freeing buffer.
        let lowUtilPtr = malloc(1024)!
        defer { free(lowUtilPtr) }
        lowUtilPtr.storeBytes(of: UInt8(0xab), toByteOffset: 513, as: UInt8.self)
        let lowUtilBuf = UnsafeMutableRawBufferPointer(start: lowUtilPtr, count: 1024)
        #expect(MessageStorageView.adoptMallocBufferAsData(lowUtilBuf, startOffset: 513) == nil)
        // Caller still owns the buffer and can read it safely before defer frees it.
        #expect(lowUtilPtr.load(fromByteOffset: 513, as: UInt8.self) == 0xab)

        // 5. Exact 50% utilization floor (512 of 1024 bytes) adopts zero-copy.
        let exactFloorPtr = malloc(1024)!
        let exactExpected = (0..<512).map { UInt8($0 & 0xff) }
        exactExpected.withUnsafeBytes { src in
            (exactFloorPtr + 512).copyMemory(from: src.baseAddress!, byteCount: 512)
        }
        let exactFloorData = try #require(
            MessageStorageView.adoptMallocBufferAsData(
                UnsafeMutableRawBufferPointer(start: exactFloorPtr, count: 1024),
                startOffset: 512
            )
        )
        #expect(exactFloorData.startIndex == 0)
        #expect(exactFloorData.count == 512)
        #expect(Array(exactFloorData) == exactExpected)

        // 6. startOffset == 0 adopts via .free deallocator.
        let zeroOffsetPtr = malloc(64)!
        let zeroOffsetExpected = (0..<64).map { UInt8($0) }
        zeroOffsetExpected.withUnsafeBytes { src in
            zeroOffsetPtr.copyMemory(from: src.baseAddress!, byteCount: 64)
        }
        let zeroOffsetData = try #require(
            MessageStorageView.adoptMallocBufferAsData(
                UnsafeMutableRawBufferPointer(start: zeroOffsetPtr, count: 64),
                startOffset: 0
            )
        )
        #expect(zeroOffsetData.startIndex == 0)
        #expect(zeroOffsetData.count == 64)
        #expect(Array(zeroOffsetData) == zeroOffsetExpected)

        // 7. Small payload (<= 14 B) with non-zero startOffset exercises custom deallocator on inline-sized counts.
        let smallPtr = malloc(10)!
        let smallExpected: [UInt8] = [1, 2, 3, 4, 5, 6]
        smallExpected.withUnsafeBytes { src in
            (smallPtr + 4).copyMemory(from: src.baseAddress!, byteCount: 6)
        }
        let smallAdopted = try #require(
            MessageStorageView.adoptMallocBufferAsData(
                UnsafeMutableRawBufferPointer(start: smallPtr, count: 10),
                startOffset: 4
            )
        )
        #expect(smallAdopted.startIndex == 0)
        #expect(smallAdopted.count == 6)
        #expect(Array(smallAdopted) == smallExpected)

        // 8. Data does not override the protocol requirement directly (fast-pathed internally in MessageStorage), so
        // calling the protocol default on Data returns nil without freeing.
        let defaultDataPtr = malloc(64)!
        defer { free(defaultDataPtr) }
        defaultDataPtr.storeBytes(of: UInt8(0x7c), as: UInt8.self)
        #expect(
            Data(
                takingOwnershipOfMallocBuffer: UnsafeMutableRawBufferPointer(start: defaultDataPtr, count: 64),
                startOffset: 0
            ) == nil
        )
        #expect(defaultDataPtr.load(as: UInt8.self) == 0x7c)
    }
}
