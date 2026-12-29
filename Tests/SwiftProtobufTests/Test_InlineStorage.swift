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
/// Unit tests for the seven fixed-size `@frozen` inline storage shapes (`InlineStorage_T0`, `T8`, `T16`, `T24`, `T40`,
/// `T8_S1`, `T8_D1`), `BoxedInlineStorage`, and `InlineMessageWitnesses`.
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

/// 3-field proto3 message (`int64 a = 1; int64 b = 2; int32 c = 3;`, `stableSize == 21`) backed by `InlineStorage_T24`.
private struct InlineT24Msg: GeneratedMessage, @unchecked Sendable {
    private var _storage = InlineStorage_T24()
    init() {}

    var a: Int64 {
        get { _storage.value(at: 0, hasBit: (20, 1)) }
        set { _storage.updateValue(at: 0, to: newValue, willBeSet: newValue != 0, hasBit: (20, 1)) }
    }
    var b: Int64 {
        get { _storage.value(at: 8, hasBit: (20, 2)) }
        set { _storage.updateValue(at: 8, to: newValue, willBeSet: newValue != 0, hasBit: (20, 2)) }
    }
    var c: Int32 {
        get { _storage.value(at: 16, hasBit: (20, 4)) }
        set { _storage.updateValue(at: 16, to: newValue, willBeSet: newValue != 0, hasBit: (20, 4)) }
    }

    static let messageSchema = MessageSchema(
        schema:
            "\0\u{15}\0\0\u{3}\0\0\0\0@\0\0\0\u{4}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\u{3}\u{2}\0\0\0\0\u{8}\0\0\u{1}\0\0\0\u{3}\u{3}\0\0\0\0\u{10}\0\0\u{2}\0\0\0\u{5}\u{e}\0test.InlineT24",
        reflection: "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T24>.perform
    )
}

/// 5-field proto3 message (`int64 a..d = 1..4; int32 e = 5;`, `stableSize == 37`) backed by `InlineStorage_T40`.
private struct InlineT40Msg: GeneratedMessage, @unchecked Sendable {
    private var _storage = InlineStorage_T40()
    init() {}

    var a: Int64 {
        get { _storage.value(at: 0, hasBit: (36, 1)) }
        set { _storage.updateValue(at: 0, to: newValue, willBeSet: newValue != 0, hasBit: (36, 1)) }
    }
    var b: Int64 {
        get { _storage.value(at: 8, hasBit: (36, 2)) }
        set { _storage.updateValue(at: 8, to: newValue, willBeSet: newValue != 0, hasBit: (36, 2)) }
    }
    var c: Int64 {
        get { _storage.value(at: 16, hasBit: (36, 4)) }
        set { _storage.updateValue(at: 16, to: newValue, willBeSet: newValue != 0, hasBit: (36, 4)) }
    }
    var d: Int64 {
        get { _storage.value(at: 24, hasBit: (36, 8)) }
        set { _storage.updateValue(at: 24, to: newValue, willBeSet: newValue != 0, hasBit: (36, 8)) }
    }
    var e: Int32 {
        get { _storage.value(at: 32, hasBit: (36, 16)) }
        set { _storage.updateValue(at: 32, to: newValue, willBeSet: newValue != 0, hasBit: (36, 16)) }
    }

    static let messageSchema = MessageSchema(
        schema:
            "\0%\0\0\u{5}\0\0\0\0@\0\0\0\u{6}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\0\0\0\0\0\0\u{3}\u{2}\0\0\0\0\u{8}\0\0\u{1}\0\0\0\u{3}\u{3}\0\0\0\0\u{10}\0\0\u{2}\0\0\0\u{3}\u{4}\0\0\0\0\u{18}\0\0\u{3}\0\0\0\u{3}\u{5}\0\0\0\0 \0\0\u{4}\0\0\0\u{5}\u{e}\0test.InlineT40",
        reflection: "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T40>.perform
    )
}

/// Inline `oneof kind { int32 num = 1; string text = 2; }` backed by `InlineStorage_T8_S1`.
private struct InlineOneofStringMsg: GeneratedMessage, @unchecked Sendable {
    enum OneOf_Kind: Equatable, Sendable {
        case num(Int32)
        case text(String)
    }

    fileprivate var _storage = InlineStorage_T8_S1()
    init() {}

    var kind: OneOf_Kind? {
        get {
            switch _storage.populatedOneofMember(at: 0) {
            case 1: return .num(_storage.value(at: 4, oneofPresence: (0, 1)))
            case 2: return .text(_storage.value(atIndex: 0, oneofPresence: (0, 2)))
            default: return nil
            }
        }
        set {
            switch newValue {
            case .num(let v)?:
                _storage.updateValue(at: 4, to: v, oneofPresence: (0, 1), schema: Self.messageSchema)
            case .text(let v)?:
                _storage.updateValue(atIndex: 0, to: v, oneofPresence: (0, 2), schema: Self.messageSchema)
            case nil:
                _storage.clearPopulatedOneofMember(at: 0, schema: Self.messageSchema)
            }
        }
    }

    static let messageSchema = MessageSchema(
        schema:
            "\0\u{8}\0\0\u{2}\0\0\0\0@\0\0\0\u{3}\0\0\0\0\0\0\0\0\0\0\0\u{1}\0\0\0\0\0\u{1}\0\0\0\0\u{4}\0\0\u{7f}\u{7f}\0\0\u{5}\u{2}\0\0\0\0\0\0@\u{7f}\u{7f}\0\0\u{9}\u{c}\0test.OneofS1",
        reflection: "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T8_S1>.perform
    )
}

/// Inline `oneof kind { int32 num = 1; bytes blob = 2; }` backed by `InlineStorage_T8_D1`.
private struct InlineOneofDataMsg: GeneratedMessage, @unchecked Sendable {
    enum OneOf_Kind: Equatable, Sendable {
        case num(Int32)
        case blob(Data)
    }

    fileprivate var _storage = InlineStorage_T8_D1()
    init() {}

    var kind: OneOf_Kind? {
        get {
            switch _storage.populatedOneofMember(at: 0) {
            case 1: return .num(_storage.value(at: 4, oneofPresence: (0, 1)))
            case 2: return .blob(_storage.value(atIndex: 0, oneofPresence: (0, 2)))
            default: return nil
            }
        }
        set {
            switch newValue {
            case .num(let v)?:
                _storage.updateValue(at: 4, to: v, oneofPresence: (0, 1), schema: Self.messageSchema)
            case .blob(let v)?:
                _storage.updateValue(atIndex: 0, to: v, oneofPresence: (0, 2), schema: Self.messageSchema)
            case nil:
                _storage.clearPopulatedOneofMember(at: 0, schema: Self.messageSchema)
            }
        }
    }

    static let messageSchema = MessageSchema(
        schema:
            "\0\u{8}\0\0\u{2}\0\0\0\0@\0\0\0\u{3}\0\0\0\0\0\0\0\0\0\0\0\0\0\0\u{1}\0\0\u{1}\0\0\0\0\u{4}\0\0\u{7f}\u{7f}\0\0\u{5}\u{2}\0\0\0\0\0\0P\u{7f}\u{7f}\0\0\u{c}\u{c}\0test.OneofD1",
        reflection: "\u{10}\0\0\0\0_Si=ArYy^\u{15}d\0\0\0",
        invokeWitness: InlineMessageWitnesses<Self, InlineStorage_T8_D1>.perform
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

    @Test func consecutiveStringKeyedInlineMapEntriesResetReusedWorkingSpace() throws {
        // Build a wire payload for `TestMap.map_string_foreign_message` (field 18, tag 0x92 0x01)
        // with four consecutive entries exercising non-trivial String key `deinitializeRawField` + `zeroOut`
        // and boxed inline value reuse under ASan/LSan:
        //   1) long heap-allocated key + value with unknown fields
        //   2) key omitted (must decode to "" without leaking entry 1's key) + value {c = 12}
        //   3) long heap-allocated key + value omitted (must decode to default empty ForeignMessage)
        //   4) short key + value {c = 7}
        let key1 = String(repeating: "heap-map-key-1-", count: 4)
        let key3 = String(repeating: "heap-map-key-3-", count: 4)

        var val1 = SwiftProtoTesting_ForeignMessage()
        val1.c = 99
        val1.unknownFields.append(protobufData: Data([0x98, 0x06, 0x05]))
        let val1Bytes: [UInt8] = try val1.serializedBytes()

        var val2 = SwiftProtoTesting_ForeignMessage()
        val2.c = 12
        let val2Bytes: [UInt8] = try val2.serializedBytes()

        var val4 = SwiftProtoTesting_ForeignMessage()
        val4.c = 7
        let val4Bytes: [UInt8] = try val4.serializedBytes()

        func stringMapEntry(key: String?, valueBytes: [UInt8]?) -> [UInt8] {
            var entry: [UInt8] = []
            if let key {
                let utf8 = Array(key.utf8)
                entry.append(0x0A)  // field 1 (key), length-delimited
                entry.append(UInt8(utf8.count))
                entry.append(contentsOf: utf8)
            }
            if let valueBytes {
                entry.append(0x12)  // field 2 (value), length-delimited
                entry.append(UInt8(valueBytes.count))
                entry.append(contentsOf: valueBytes)
            }
            return [0x92, 0x01, UInt8(entry.count)] + entry
        }

        let payload =
            stringMapEntry(key: key1, valueBytes: val1Bytes)
            + stringMapEntry(key: nil, valueBytes: val2Bytes)
            + stringMapEntry(key: key3, valueBytes: nil)
            + stringMapEntry(key: "k4", valueBytes: val4Bytes)

        let decoded = try SwiftProtoTesting_TestMap(serializedBytes: payload)
        #expect(decoded.mapStringForeignMessage.count == 4)
        #expect(decoded.mapStringForeignMessage[key1] == val1)
        #expect(decoded.mapStringForeignMessage[""] == val2)
        #expect(decoded.mapStringForeignMessage[key3] == SwiftProtoTesting_ForeignMessage())
        #expect(decoded.mapStringForeignMessage[key3]?.hasC == false)
        #expect(decoded.mapStringForeignMessage[key3]?.unknownFields.data.isEmpty == true)
        #expect(decoded.mapStringForeignMessage["k4"] == val4)
    }

    @Test func inlineT24AndT40RoundTripEqualityAndCoW() throws {
        // InlineStorage_T24 hand-constructed message.
        #expect(MemoryLayout<InlineT24Msg>.size == MemoryLayout<InlineStorage_T24>.size)
        var t24 = InlineT24Msg()
        t24.a = 1_000_000_000_001
        t24.b = -2_000_000_000_002
        t24.c = 33
        t24.unknownFields.append(protobufData: Data([0x98, 0x06, 0x09]))

        var t24Copy = t24
        t24Copy.b = 77
        t24Copy.unknownFields.append(protobufData: Data([0xA0, 0x06, 0x02]))
        #expect(t24.b == -2_000_000_000_002)
        #expect(t24.unknownFields.data == Data([0x98, 0x06, 0x09]))
        #expect(t24 != t24Copy)

        let t24Bytes: [UInt8] = try t24.serializedBytes()
        let t24Decoded = try InlineT24Msg(serializedBytes: t24Bytes)
        #expect(t24Decoded == t24)
        #expect(t24Decoded.hashValue == t24.hashValue)

        // InlineStorage_T40 hand-constructed message.
        #expect(MemoryLayout<InlineT40Msg>.size == MemoryLayout<InlineStorage_T40>.size)
        var t40 = InlineT40Msg()
        t40.a = 10
        t40.b = 20
        t40.c = 30
        t40.d = 40
        t40.e = 50
        var t40Copy = t40
        t40Copy.d = 999
        #expect(t40.d == 40)
        #expect(t40 != t40Copy)
        let t40Decoded = try InlineT40Msg(serializedBytes: try t40.serializedBytes() as [UInt8])
        #expect(t40Decoded == t40)
        #expect(t40Decoded.hashValue == t40.hashValue)

        // Generated InlineStorage_T40 message (`Google_Protobuf_FeatureSet`): binary, JSON, text, and RareStorage CoW.
        #expect(MemoryLayout<Google_Protobuf_FeatureSet>.size == MemoryLayout<InlineStorage_T40>.size)
        var features = Google_Protobuf_FeatureSet()
        features.fieldPresence = .explicit
        features.enumType = .closed
        #expect(try Google_Protobuf_FeatureSet(jsonString: try features.jsonString()) == features)
        #expect(try Google_Protobuf_FeatureSet(textFormatString: features.textFormatString()) == features)

        features.unknownFields.append(protobufData: Data([0x98, 0x06, 0x03]))
        var featuresCopy = features
        featuresCopy.enumType = .open
        featuresCopy.unknownFields.append(protobufData: Data([0xA0, 0x06, 0x04]))
        #expect(features.enumType == .closed)
        #expect(features.unknownFields.data == Data([0x98, 0x06, 0x03]))
        #expect(features != featuresCopy)

        let featuresDecoded = try Google_Protobuf_FeatureSet(
            serializedBytes: try features.serializedBytes() as [UInt8]
        )
        #expect(featuresDecoded == features)
        #expect(featuresDecoded.hashValue == features.hashValue)
    }

    @Test func inlineOneofScalarStringDataSwitchingAndClearing() throws {
        // InlineStorage_T8_S1 oneof: scalar <-> heap-allocated String <-> nil.
        var strMsg = InlineOneofStringMsg()
        let longStr1 = String(repeating: "oneof-str-1-", count: 6)
        let longStr2 = String(repeating: "oneof-str-2-", count: 6)

        strMsg.kind = .num(42)
        #expect(strMsg.kind == .num(42))
        #expect(strMsg._storage.s0.isEmpty)
        #expect(try InlineOneofStringMsg(serializedBytes: try strMsg.serializedBytes() as [UInt8]) == strMsg)

        strMsg.kind = .text(longStr1)
        #expect(strMsg.kind == .text(longStr1))
        #expect(strMsg._storage.s0 == longStr1)
        let strDecoded = try InlineOneofStringMsg(serializedBytes: try strMsg.serializedBytes() as [UInt8])
        #expect(strDecoded == strMsg)
        #expect(strDecoded.hashValue == strMsg.hashValue)

        // Switching back to scalar must release/clear `s0`.
        strMsg.kind = .num(99)
        #expect(strMsg.kind == .num(99))
        #expect(strMsg._storage.s0.isEmpty)

        // Switching to String and clearing to `nil` must match a fresh empty message.
        strMsg.kind = .text(longStr2)
        strMsg.kind = nil
        #expect(strMsg.kind == nil)
        #expect(strMsg._storage.s0.isEmpty)
        #expect(strMsg == InlineOneofStringMsg())
        #expect(strMsg.hashValue == InlineOneofStringMsg().hashValue)

        // InlineStorage_T8_D1 oneof: scalar <-> heap-allocated Data <-> nil.
        var dataMsg = InlineOneofDataMsg()
        let blob1 = Data(repeating: 0xAA, count: 64)
        let blob2 = Data(repeating: 0xBB, count: 64)

        dataMsg.kind = .num(7)
        #expect(dataMsg.kind == .num(7))
        #expect(dataMsg._storage.d0.isEmpty)
        #expect(try InlineOneofDataMsg(serializedBytes: try dataMsg.serializedBytes() as [UInt8]) == dataMsg)

        dataMsg.kind = .blob(blob1)
        #expect(dataMsg.kind == .blob(blob1))
        #expect(dataMsg._storage.d0 == blob1)
        let dataDecoded = try InlineOneofDataMsg(serializedBytes: try dataMsg.serializedBytes() as [UInt8])
        #expect(dataDecoded == dataMsg)
        #expect(dataDecoded.hashValue == dataMsg.hashValue)

        // Switching back to scalar must release/clear `d0`.
        dataMsg.kind = .num(123)
        #expect(dataMsg.kind == .num(123))
        #expect(dataMsg._storage.d0.isEmpty)

        // Switching to Data and clearing to `nil` must match a fresh empty message.
        dataMsg.kind = .blob(blob2)
        dataMsg.kind = nil
        #expect(dataMsg.kind == nil)
        #expect(dataMsg._storage.d0.isEmpty)
        #expect(dataMsg == InlineOneofDataMsg())
        #expect(dataMsg.hashValue == InlineOneofDataMsg().hashValue)
    }

    @Test func extensionsWithLargeInlineMessagesUseHeapBoxPath() throws {
        // Verify all four shapes whose struct size exceeds ExtensionValueStorage's 24-byte inline payload
        // (`T24`, `T40`, `T8_S1`, `T8_D1`) round-trip through ExtensionValueStorage's heap-box path with
        // CoW isolation, equality, hashing, and clean ASan/LSan teardown.
        #expect(MemoryLayout<InlineT24Msg>.size > 24)
        #expect(MemoryLayout<Google_Protobuf_FeatureSet>.size > 24)
        #expect(MemoryLayout<Google_Protobuf_StringValue>.size > 24)
        #expect(MemoryLayout<Google_Protobuf_BytesValue>.size > 24)

        let extT24 = SwiftProtobuf.ExtensionSchema(
            schema: "\0)F\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{13}\0test.ext_inline_t24",
            extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
            submessageOrEnumResolver: { .message(InlineT24Msg.messageSchema) }
        )
        let extT40 = SwiftProtobuf.ExtensionSchema(
            schema: "\0*F\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{13}\0test.ext_inline_t40",
            extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
            submessageOrEnumResolver: { .message(Google_Protobuf_FeatureSet.messageSchema) }
        )
        let extT8S1 = SwiftProtobuf.ExtensionSchema(
            schema: "\0+F\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{15}\0test.ext_inline_t8_s1",
            extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
            submessageOrEnumResolver: { .message(Google_Protobuf_StringValue.messageSchema) }
        )
        let extT8D1 = SwiftProtobuf.ExtensionSchema(
            schema: "\0,F\0\0@\0\0\0\0\0\u{1}\0\u{b}\u{15}\0test.ext_inline_t8_d1",
            extendedMessageResolver: { SwiftProtoTesting_TestAllExtensions.messageSchema },
            submessageOrEnumResolver: { .message(Google_Protobuf_BytesValue.messageSchema) }
        )

        var t24Val = InlineT24Msg()
        t24Val.a = 111
        t24Val.b = 222
        t24Val.c = 333

        var t40Val = Google_Protobuf_FeatureSet()
        t40Val.fieldPresence = .implicit
        t40Val.enumType = .closed

        let s1Val = Google_Protobuf_StringValue(String(repeating: "ext-inline-s1-", count: 5))
        let d1Val = Google_Protobuf_BytesValue(Data(repeating: 0xEF, count: 64))

        var msg = SwiftProtoTesting_TestAllExtensions()
        msg._protobuf_uniqueExtensionStorage().updateValue(of: extT24, to: t24Val)
        msg._protobuf_uniqueExtensionStorage().updateValue(of: extT40, to: t40Val)
        msg._protobuf_uniqueExtensionStorage().updateValue(of: extT8S1, to: s1Val)
        msg._protobuf_uniqueExtensionStorage().updateValue(of: extT8D1, to: d1Val)

        #expect(msg._protobuf_extensionStorage().value(of: extT24, default: InlineT24Msg()) == t24Val)
        #expect(msg._protobuf_extensionStorage().value(of: extT40, default: Google_Protobuf_FeatureSet()) == t40Val)
        #expect(msg._protobuf_extensionStorage().value(of: extT8S1, default: Google_Protobuf_StringValue()) == s1Val)
        #expect(msg._protobuf_extensionStorage().value(of: extT8D1, default: Google_Protobuf_BytesValue()) == d1Val)

        // Value copy + CoW mutation must isolate all heap-boxed extension payloads.
        var copy = msg
        #expect(copy == msg)
        #expect(copy.hashValue == msg.hashValue)

        let updatedS1 = Google_Protobuf_StringValue(String(repeating: "mutated-s1-", count: 5))
        copy._protobuf_uniqueExtensionStorage().updateValue(of: extT8S1, to: updatedS1)
        #expect(msg._protobuf_extensionStorage().value(of: extT8S1, default: Google_Protobuf_StringValue()) == s1Val)
        #expect(
            copy._protobuf_extensionStorage().value(of: extT8S1, default: Google_Protobuf_StringValue()) == updatedS1
        )
        #expect(copy != msg)

        // Binary serialization of all four heap-boxed inline extensions must succeed cleanly.
        let wireBytes: [UInt8] = try msg.serializedBytes()
        #expect(!wireBytes.isEmpty)

        // Clearing extensions releases heap boxes cleanly.
        copy._protobuf_uniqueExtensionStorage().clearValue(of: extT24)
        copy._protobuf_uniqueExtensionStorage().clearValue(of: extT40)
        copy._protobuf_uniqueExtensionStorage().clearValue(of: extT8S1)
        copy._protobuf_uniqueExtensionStorage().clearValue(of: extT8D1)
        #expect(copy == SwiftProtoTesting_TestAllExtensions())
    }

    @Test func failedDecodeOfInlineOneofSubmessagePreservesExistingCase() {
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.oneofUint32 = 42
        #expect(msg.oneofField == .oneofUint32(42))

        // Field 112 (`oneof_nested_message`, wire type 2 -> tag 0x82 0x07), claiming length 5 with only 1 byte.
        let truncatedPayload: [UInt8] = [0x82, 0x07, 0x05, 0x08]
        #expect(throws: BinaryDecodingError.truncated) {
            try msg.merge(serializedBytes: truncatedPayload)
        }
        // Failed initialization of the inline submessage must leave the prior oneof case intact.
        #expect(msg.oneofField == .oneofUint32(42))
    }
}
