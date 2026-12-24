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

    @Test func generatedInlineMessagesLayoutsAndRoundTrips() throws {
        // Verify generated small WKTs and test messages use the expected inline storage shapes.
        #expect(MemoryLayout<Google_Protobuf_Empty>.size == MemoryLayout<InlineStorage_T0>.size)
        #expect(MemoryLayout<SwiftProtoTesting_TestAllExtensions>.size == MemoryLayout<InlineStorage_T0>.size)
        #expect(MemoryLayout<Google_Protobuf_BoolValue>.size == MemoryLayout<InlineStorage_T8>.size)
        #expect(MemoryLayout<Google_Protobuf_Int32Value>.size == MemoryLayout<InlineStorage_T8>.size)
        #expect(MemoryLayout<SwiftProtoTesting_TestAllTypes.NestedMessage>.size == MemoryLayout<InlineStorage_T8>.size)
        #expect(MemoryLayout<Google_Protobuf_Int64Value>.size == MemoryLayout<InlineStorage_T16>.size)
        #expect(MemoryLayout<Google_Protobuf_Timestamp>.size == MemoryLayout<InlineStorage_T16>.size)
        #expect(MemoryLayout<Google_Protobuf_Duration>.size == MemoryLayout<InlineStorage_T16>.size)
        #expect(MemoryLayout<SwiftProtoTesting_ForeignMessage>.size == MemoryLayout<InlineStorage_T16>.size)
        #expect(MemoryLayout<Google_Protobuf_StringValue>.size == MemoryLayout<InlineStorage_T8_S1>.size)
        #expect(MemoryLayout<Google_Protobuf_BytesValue>.size == MemoryLayout<InlineStorage_T8_D1>.size)

        // Larger or multi-string/bytes messages remain heap-backed (1-word pointer).
        #expect(MemoryLayout<Google_Protobuf_Any>.size == MemoryLayout<UnsafeRawPointer>.stride)
        #expect(MemoryLayout<SwiftProtoTesting_TestAllTypes>.size == MemoryLayout<UnsafeRawPointer>.stride)

        // End-to-end binary, JSON, and text round-trips across inline shapes, maps, and arrays.
        var ts = Google_Protobuf_Timestamp()
        ts.seconds = 1_700_000_000
        ts.nanos = 123_456_789
        #expect(ts._protobuf_heapStorage(accessToken: MessageStorageToken()) == nil)
        #expect(try Google_Protobuf_Timestamp(serializedBytes: try ts.serializedBytes() as [UInt8]) == ts)
        #expect(try Google_Protobuf_Timestamp(jsonString: try ts.jsonString()) == ts)
        #expect(try Google_Protobuf_Timestamp(textFormatString: ts.textFormatString()) == ts)

        let sv = Google_Protobuf_StringValue(String(repeating: "inline-string-", count: 4))
        #expect(try Google_Protobuf_StringValue(serializedBytes: try sv.serializedBytes() as [UInt8]) == sv)
        #expect(try Google_Protobuf_StringValue(jsonString: try sv.jsonString()) == sv)

        let bv = Google_Protobuf_BytesValue(Data(repeating: 0xCD, count: 48))
        #expect(try Google_Protobuf_BytesValue(serializedBytes: try bv.serializedBytes() as [UInt8]) == bv)
        #expect(try Google_Protobuf_BytesValue(jsonString: try bv.jsonString()) == bv)

        var parent = SwiftProtoTesting_TestMap()
        parent.mapInt32ForeignMessage[1] = .with { $0.c = 11 }
        parent.mapStringForeignMessage["k"] = .with { $0.c = 22 }
        #expect(parent.isInitialized)
        let parentDecoded = try SwiftProtoTesting_TestMap(serializedBytes: try parent.serializedBytes() as [UInt8])
        #expect(parentDecoded == parent)
        #expect(parentDecoded.mapInt32ForeignMessage[1]?.c == 11)
        #expect(parentDecoded.mapStringForeignMessage["k"]?.c == 22)
        #expect(try SwiftProtoTesting_TestMap(jsonString: try parent.jsonString()) == parent)
        #expect(try SwiftProtoTesting_TestMap(textFormatString: parent.textFormatString()) == parent)

        // Rvalue temporary inline message with uniquely-owned RareStorage (unknown fields + extensions).
        func makeInlineWithRare() -> SwiftProtoTesting_TestAllExtensions {
            var m = SwiftProtoTesting_TestAllExtensions()
            m.SwiftProtoTesting_optionalInt32Extension = 77
            m.unknownFields.append(protobufData: Data([0xF8, 0x07, 0x01]))
            return m
        }
        let rareBytes: [UInt8] = try makeInlineWithRare().serializedBytes()
        let decodedRare = try SwiftProtoTesting_TestAllExtensions(
            serializedBytes: rareBytes,
            extensions: SwiftProtoTesting_Unittest_Extensions
        )
        #expect(decodedRare.SwiftProtoTesting_optionalInt32Extension == 77)
        #expect(decodedRare.unknownFields.data == Data([0xF8, 0x07, 0x01]))
        #expect(makeInlineWithRare() == decodedRare)
    }

    @Test func consecutiveInlineMapEntriesResetReusedBox() throws {
        // Build a wire payload for `TestMap.map_int32_foreign_message` (field 17, tag 0x8A 0x01)
        // with three consecutive entries:
        //   1) key=1, value={c=99, unknown varint field 99=5}
        //   2) key=2, value omitted (must decode to default empty ForeignMessage, not leak entry 1)
        //   3) key=3, value={c=7}
        var firstVal = SwiftProtoTesting_ForeignMessage()
        firstVal.c = 99
        firstVal.unknownFields.append(protobufData: Data([0x98, 0x06, 0x05]))
        let firstValBytes: [UInt8] = try firstVal.serializedBytes()

        var thirdVal = SwiftProtoTesting_ForeignMessage()
        thirdVal.c = 7
        let thirdValBytes: [UInt8] = try thirdVal.serializedBytes()

        func mapEntry(key: UInt8, valueBytes: [UInt8]?) -> [UInt8] {
            var entry: [UInt8] = [0x08, key]  // field 1 (key)
            if let valueBytes {
                entry.append(0x12)  // field 2 (value), length-delimited
                entry.append(UInt8(valueBytes.count))
                entry.append(contentsOf: valueBytes)
            }
            return [0x8A, 0x01, UInt8(entry.count)] + entry
        }

        let payload =
            mapEntry(key: 1, valueBytes: firstValBytes)
            + mapEntry(key: 2, valueBytes: nil)
            + mapEntry(key: 3, valueBytes: thirdValBytes)

        let decoded = try SwiftProtoTesting_TestMap(serializedBytes: payload)
        #expect(decoded.mapInt32ForeignMessage.count == 3)
        #expect(decoded.mapInt32ForeignMessage[1] == firstVal)
        #expect(decoded.mapInt32ForeignMessage[2] == SwiftProtoTesting_ForeignMessage())
        #expect(decoded.mapInt32ForeignMessage[2]?.hasC == false)
        #expect(decoded.mapInt32ForeignMessage[2]?.unknownFields.data.isEmpty == true)
        #expect(decoded.mapInt32ForeignMessage[3] == thirdVal)
    }

    @Test func anyTranscodingOfInlineMessages() throws {
        Google_Protobuf_Any.register(messageType: SwiftProtoTesting_ForeignMessage.self)

        // Inline string-bearing WKT packed into Any: JSON and text round-trips.
        let stringVal = Google_Protobuf_StringValue(String(repeating: "inline-any-string-", count: 3))
        let anyString = try Google_Protobuf_Any(packing: stringVal)
        let anyStringFromJSON = try Google_Protobuf_Any(jsonString: try anyString.jsonString())
        #expect(try Google_Protobuf_StringValue(unpackingAny: anyStringFromJSON) == stringVal)
        let anyStringFromText = try Google_Protobuf_Any(textFormatString: anyString.textFormatString())
        #expect(try Google_Protobuf_StringValue(unpackingAny: anyStringFromText) == stringVal)

        // Inline message with unknown fields packed into Any: ensures `withTemporaryMutableStorageView`
        // resolves `rareOffset` properly during Any JSON and text transcoding.
        var foreign = SwiftProtoTesting_ForeignMessage()
        foreign.c = 42
        foreign.unknownFields.append(protobufData: Data([0x98, 0x06, 0x05]))
        let anyForeign = try Google_Protobuf_Any(packing: foreign)
        let anyForeignText = anyForeign.textFormatString()
        #expect(anyForeignText.contains("c: 42"))
        let anyForeignJSON = try anyForeign.jsonString()
        #expect(anyForeignJSON.contains("\"c\":42"))
        let unpackedFromJSON = try SwiftProtoTesting_ForeignMessage(
            unpackingAny: try Google_Protobuf_Any(jsonString: anyForeignJSON)
        )
        #expect(unpackedFromJSON.c == 42)

        // Default/empty inline WKTs packed into Any (where Any.value has-bit is unset):
        // JSON encoding must use stack-allocated storage rather than `MessageSchema.defaultStorage`.
        #expect(try Google_Protobuf_Any(packing: Google_Protobuf_Duration()).jsonString().contains("\"value\":\"0s\""))
        #expect(
            try Google_Protobuf_Any(packing: Google_Protobuf_Timestamp()).jsonString().contains(
                "\"value\":\"1970-01-01T00:00:00Z\""
            )
        )
        #expect(try Google_Protobuf_Any(packing: Google_Protobuf_Int32Value()).jsonString().contains("\"value\":0"))
        #expect(try Google_Protobuf_Any(packing: Google_Protobuf_StringValue()).jsonString().contains("\"value\":\"\""))
        #expect(try Google_Protobuf_Any(packing: Google_Protobuf_BytesValue()).jsonString().contains("\"value\":\"\""))
    }
}
