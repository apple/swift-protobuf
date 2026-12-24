// Tests/SwiftProtobufTests/Test_InlineStorage.swift - Tests for InlineStorage shapes & BoxedInlineStorage
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Unit tests for the six fixed-size `@frozen` inline storage shapes (`InlineStorage_T0`, `T8`, `T16`, `T24`, `T8_S1`,
/// `T8_D1`), `BoxedInlineStorage`, and `InlineMessageWitnesses`.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

// MARK: - Hand-constructed inline test messages for Commit 3 unit testing

/// Empty 0-field inline message backed by `InlineStorage_T0`.
private struct InlineEmptyMsg: GeneratedMessage, @unchecked Sendable {
    private var _storage = InlineStorage_T0()
    init() {}

    static let messageSchema = MessageSchema(
        schema: "\0\0\0\0\0\0\0\0\0@\0\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{10}\0test.InlineEmpty",
        reflection: "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T0>.perform
    )
}

/// 1-field proto3 `int32 x = 1` backed by `InlineStorage_T8` (offset 0, hasBit (4, 1), stableSize 5).
private struct InlineT8Msg: GeneratedMessage, @unchecked Sendable {
    private var _storage = InlineStorage_T8()
    init() {}
    var x: Int32 {
        get { _storage.value(at: 0, hasBit: (4, 1)) }
        set { _storage.updateValue(at: 0, to: newValue, willBeSet: newValue != 0, hasBit: (4, 1)) }
    }

    static let messageSchema = MessageSchema(
        schema:
            "\0\u{5}\0\0\u{1}\0\0\0\0\0\0\0\0\u{2}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\u{5}\u{9}\0test.T8Ms",
        reflection: "$\0\0\0\0?'L)\u{7}&p\u{1d}-`\u{15}Wp\u{1f}>3\rN%6c'\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T8>.perform
    )
}

@Suite struct Test_InlineStorage {
    @Test func inlineStorageMemoryLayouts() {
        let ptrSize = MemoryLayout<UnsafeRawPointer>.stride
        #expect(MemoryLayout<InlineStorage_T0>.size == ptrSize)
        #expect(MemoryLayout<InlineStorage_T8>.size == 8 + ptrSize)
        #expect(MemoryLayout<InlineStorage_T16>.size == 16 + ptrSize)
        #expect(MemoryLayout<InlineStorage_T24>.size == 24 + ptrSize)
        #expect(MemoryLayout<InlineStorage_T40>.size == 40 + ptrSize)
        #expect(MemoryLayout<InlineStorage_T8_S1>.size == 8 + MemoryLayout<String>.stride + ptrSize)
        #expect(MemoryLayout<InlineStorage_T8_D1>.size == 8 + MemoryLayout<Data>.stride + ptrSize)

        // Inline messages have the exact size of their backing inline storage struct.
        #expect(MemoryLayout<InlineEmptyMsg>.size == MemoryLayout<InlineStorage_T0>.size)
        #expect(MemoryLayout<InlineT8Msg>.size == MemoryLayout<InlineStorage_T8>.size)

        // BoxedInlineStorage is a 1-pointer reference type so it fits in Bucket 3 slots.
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T0>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T8>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T16>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T24>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T40>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T8_S1>>.stride == ptrSize)
        #expect(MemoryLayout<BoxedInlineStorage<InlineStorage_T8_D1>>.stride == ptrSize)

        // Keep views register-sized (2 words) and witness operations compact (<= 4 words).
        #expect(MemoryLayout<MessageStorageView>.size <= 2 * ptrSize)
        #expect(MemoryLayout<MutableMessageStorageView>.size <= 2 * ptrSize)
        #expect(MemoryLayout<MessageWitnessOperation>.stride <= 4 * ptrSize)
        #expect(MessageStorage.rareOffsetFromElements < 0)
    }

    @Test func emptyInlineMessageRoundTripAndRareStorageCoW() throws {
        var a = InlineEmptyMsg()
        let b = InlineEmptyMsg()
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
        #expect(try a.serializedBytes() as [UInt8] == [])

        a.unknownFields.append(protobufData: Data([0x08, 0x2A]))
        #expect(a != b)
        var c = a
        #expect(c == a)
        #expect(c.hashValue == a.hashValue)

        // Mutating unknownFields on `c` triggers nested CoW on RareStorage without mutating `a`.
        c.unknownFields.append(protobufData: Data([0x10, 0x07]))
        #expect(a.unknownFields.data == Data([0x08, 0x2A]))
        #expect(c.unknownFields.data == Data([0x08, 0x2A, 0x10, 0x07]))

        let wire: [UInt8] = try c.serializedBytes()
        let decoded = try InlineEmptyMsg(serializedBytes: wire)
        #expect(decoded == c)
    }

    @Test func trivialInlineMessageRoundTripEqualityAndValueSemantics() throws {
        var msg = InlineT8Msg()
        #expect(msg.x == 0)
        #expect(msg == InlineT8Msg())

        msg.x = 42
        var copy = msg
        copy.x = 99
        #expect(msg.x == 42)
        #expect(copy.x == 99)
        #expect(msg != copy)

        let bytes: [UInt8] = try msg.serializedBytes()
        #expect(bytes == [0x08, 42])
        let decoded = try InlineT8Msg(serializedBytes: bytes)
        #expect(decoded == msg)
        #expect(decoded.hashValue == msg.hashValue)

        // Setting back to default clears presence and zeros bytes so equality & hash match empty.
        copy.x = 0
        #expect(copy == InlineT8Msg())
        #expect(copy.hashValue == InlineT8Msg().hashValue)
    }

    @Test func inlineStorageStringAndDataAccessors() {
        var s = InlineStorage_T8_S1()
        #expect(s.value(atIndex: 0, hasBit: (4, 1)) == "")
        #expect(!s.isPresent(hasBit: (4, 1)))
        s.updateValue(atIndex: 0, to: "hello world long enough for heap allocation", willBeSet: true, hasBit: (4, 1))
        #expect(s.isPresent(hasBit: (4, 1)))
        #expect(s.value(atIndex: 0, hasBit: (4, 1)) == "hello world long enough for heap allocation")
        s.clearValue(atIndex: 0, type: String.self, hasBit: (4, 1))
        #expect(!s.isPresent(hasBit: (4, 1)))
        #expect(s.s0.isEmpty)

        var d = InlineStorage_T8_D1()
        let payload = Data(repeating: 0xAB, count: 64)
        #expect(d.value(atIndex: 0, hasBit: (4, 1)).isEmpty)
        d.updateValue(atIndex: 0, to: payload, willBeSet: true, hasBit: (4, 1))
        #expect(d.isPresent(hasBit: (4, 1)))
        #expect(d.value(atIndex: 0, hasBit: (4, 1)) == payload)
        d.clearValue(atIndex: 0, type: Data.self, hasBit: (4, 1))
        #expect(!d.isPresent(hasBit: (4, 1)))
        #expect(d.d0.isEmpty)
    }

    @Test func boxedInlineStorageDefaultEmptyAndCopy() {
        let default1 = BoxedInlineStorage<InlineStorage_T8>.defaultEmpty
        let default2 = BoxedInlineStorage<InlineStorage_T8>.defaultEmpty
        #expect(default1 === default2)

        let box = BoxedInlineStorage<InlineStorage_T8_S1>.create()
        box.withUnsafeMutablePointerToElements { ptr in
            ptr.pointee.updateValue(
                atIndex: 0,
                to: String(repeating: "x", count: 64),
                willBeSet: true,
                hasBit: (4, 1)
            )
        }
        let cloned = box.copy()
        cloned.withUnsafeMutablePointerToElements { ptr in
            ptr.pointee.s0.append("!")
        }
        #expect(box.withUnsafeMutablePointerToElements { $0.pointee.s0 } == String(repeating: "x", count: 64))
        #expect(cloned.withUnsafeMutablePointerToElements { $0.pointee.s0 } == String(repeating: "x", count: 64) + "!")
    }

    @Test func inlineMessageWitnessSlotAndDirectOperations() throws {
        let schema = InlineT8Msg.messageSchema
        #expect(schema.messageSize == MemoryLayout<InlineT8Msg>.size)
        #expect(schema.messageAlignment == MemoryLayout<InlineT8Msg>.alignment)

        // Verify 1-pointer slot witness lifecycle (initializeAndVisit, read, mutate with CoW, deinit).
        let slotBuf = UnsafeMutableRawPointer.allocate(
            byteCount: MemoryLayout<UnsafeRawPointer>.stride,
            alignment: MemoryLayout<UnsafeRawPointer>.alignment
        )
        defer { slotBuf.deallocate() }

        var expectedVal: Int32 = 123
        withUnsafeMutablePointer(to: &expectedVal) { valPtr in
            var req = MutableVisitRequest(
                context: UnsafeMutableRawPointer(valPtr),
                visitor: { view, rawCtx in
                    let val = rawCtx.assumingMemoryBound(to: Int32.self).pointee
                    view.pointee.updateValue(of: view.pointee.schema[fieldNumber: 1]!, to: val)
                    return true
                }
            )
            withUnsafeMutablePointer(to: &req) { reqPtr in
                schema.invokeWitness(.slotMessageInitializeAndVisit(pointer: slotBuf, request: reqPtr))
            }
            #expect(req.succeeded)
        }

        // Copy-initialize into a second slot to test CoW isolation on mutation.
        let slotBuf2 = UnsafeMutableRawPointer.allocate(
            byteCount: MemoryLayout<UnsafeRawPointer>.stride,
            alignment: MemoryLayout<UnsafeRawPointer>.alignment
        )
        defer { slotBuf2.deallocate() }

        let obj = UnsafeRawPointer(slotBuf).load(as: Unmanaged<AnyObject>.self)
        _ = obj.retain()
        slotBuf2.storeBytes(of: obj, as: Unmanaged<AnyObject>.self)

        var newVal: Int32 = 456
        withUnsafeMutablePointer(to: &newVal) { valPtr in
            schema.invokeWitness(
                .slotMessageWithMutableStorageView(
                    pointer: slotBuf2,
                    context: UnsafeMutableRawPointer(valPtr),
                    visitor: { view, rawCtx in
                        let val = rawCtx.assumingMemoryBound(to: Int32.self).pointee
                        view.pointee.updateValue(of: view.pointee.schema[fieldNumber: 1]!, to: val)
                        return true
                    }
                )
            )
        }

        func readBoxedInt32(_ slotPtr: UnsafeRawPointer) -> Int32 {
            let boxPtr = slotPtr.load(as: UnsafeRawPointer.self)
            let subBase = boxPtr + Int(schema.inlineBoxStorageOffset)
            let view = MessageStorageView(
                unmanagedSchema: .passUnretained(schema),
                base: subBase
            )
            return view.value(of: schema[fieldNumber: 1]!)
        }
        #expect(readBoxedInt32(slotBuf) == 123)
        #expect(readBoxedInt32(slotBuf2) == 456)

        UnsafeRawPointer(slotBuf).load(as: Unmanaged<AnyObject>.self).release()
        UnsafeRawPointer(slotBuf2).load(as: Unmanaged<AnyObject>.self).release()
    }

}
