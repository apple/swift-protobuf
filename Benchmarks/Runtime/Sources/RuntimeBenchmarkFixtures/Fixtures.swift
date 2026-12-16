// Benchmarks/Runtime/Sources/RuntimeBenchmarkFixtures/Fixtures.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import RuntimeBenchmarkProtos
import SwiftProtobuf

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Deterministic messages and pre-encoded wire/text/JSON payloads shared across all runtime benchmark targets.
public enum BenchmarkFixtures {
    public static let extensionMap: SimpleExtensionMap = RuntimeBenchmark_RuntimeBenchmarkExtensions_Extensions

    // MARK: - Message Builders

    public static func makeTrivialMessage(seed: Int32 = 42) -> RuntimeBenchmark_TrivialMessage {
        var message = RuntimeBenchmark_TrivialMessage()
        message.id = seed
        message.timestamp = Int64(seed) &* 1_000_000 &+ 123_456
        message.enabled = (seed & 1) == 0
        message.score = Double(seed) * 0.25 + 3.14159
        message.tag = UInt64(bitPattern: Int64(seed) &* 0x0101_0101)
        message.kind = .second
        return message
    }

    public static func makeSmallMessage(seed: Int32 = 42) -> RuntimeBenchmark_SmallMessage {
        var message = RuntimeBenchmark_SmallMessage()
        message.id = seed
        message.timestamp = Int64(seed) &* 1000 &+ 987_654
        message.enabled = true
        message.score = Double(seed) * 1.5 + 0.125
        message.name = "small-message-\(seed)"
        message.payload = Data([
            0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
        ])
        message.kind = .first
        message.nested.id = seed &+ 10
        message.nested.label = "nested-label-\(seed)"
        message.values = [1, 10, 100, 1000, 10_000, -42, 131_071, 2_097_151]
        message.counts = [
            "alpha": seed &+ 1,
            "beta": seed &+ 2,
            "gamma": seed &+ 3,
            "delta": seed &+ 4,
        ]
        message.note = "deterministic-note-value"
        message.textChoice = "chosen-text-\(seed)"
        return message
    }

    public static func makeLargeDenseMessage(seed: Int32 = 42) -> RuntimeBenchmark_LargeDenseMessage {
        var message = RuntimeBenchmark_LargeDenseMessage()
        message.f1 = seed &+ 1
        message.f2 = seed &+ 2
        message.f3 = seed &+ 3
        message.f4 = seed &+ 4
        message.f5 = seed &+ 5
        message.f6 = seed &+ 6
        message.f7 = seed &+ 7
        message.f8 = seed &+ 8
        message.f9 = seed &+ 9
        message.f10 = seed &+ 10
        message.f11 = Int64(seed) &* 101
        message.f12 = Int64(seed) &* 102
        message.f13 = Int64(seed) &* 103
        message.f14 = Int64(seed) &* 104
        message.f15 = Int64(seed) &* 105
        message.f16 = Int64(seed) &* 106
        message.f17 = Int64(seed) &* 107
        message.f18 = Int64(seed) &* 108
        message.f19 = true
        message.f20 = false
        message.f21 = true
        message.f22 = false
        message.f23 = true
        message.f24 = true
        message.f25 = 1.25
        message.f26 = 2.5
        message.f27 = 3.75
        message.f28 = 4.125
        message.f29 = 5.625
        message.f30 = 6.875
        message.f31 = 0x1111_2222_3333_4444
        message.f32 = 0x5555_6666_7777_8888
        message.f33 = 0x9999_AAAA_BBBB_CCCC
        message.f34 = 0xDDDD_EEEE_FFFF_0001
        message.f35 = .first
        message.f36 = .third
        message.f37 = "dense-string-37"
        message.f38 = "dense-string-38-longer-payload"
        message.f39 = "dense-string-39"
        message.f40 = "dense-string-40-longer-payload"
        message.f41 = "dense-string-41"
        message.f42 = "dense-string-42"
        message.f43 = Data(repeating: 0xAA, count: 24)
        message.f44 = Data(repeating: 0xBB, count: 32)
        message.f45 = Data(repeating: 0xCC, count: 40)
        message.f46.id = 46
        message.f46.label = "dense-nested-46"
        message.f47.id = 47
        message.f47.label = "dense-nested-47"
        message.f48.id = 48
        message.f48.label = "dense-nested-48"
        message.f49 = (0..<16).map { Int32($0 * 37 + 11) }
        message.f50 = [
            "k0": 0, "k1": 10, "k2": 20, "k3": 30,
            "k4": 40, "k5": 50, "k6": 60, "k7": 70,
        ]
        return message
    }

    /// Produces a ~3 KB serialized `LargeDenseMessage` to exercise heap-spilled / chunked buffer growth paths (> 512
    /// B).
    public static func makeLargeHeapSpillMessage() -> RuntimeBenchmark_LargeDenseMessage {
        var message = makeLargeDenseMessage(seed: 99)
        message.f37 = String(repeating: "heap-spill-string-37-", count: 16)
        message.f38 = String(repeating: "heap-spill-string-38-", count: 16)
        message.f39 = String(repeating: "heap-spill-string-39-", count: 16)
        message.f40 = String(repeating: "heap-spill-string-40-", count: 16)
        message.f43 = Data((0..<512).map { UInt8(truncatingIfNeeded: $0) })
        message.f44 = Data((0..<512).map { UInt8(truncatingIfNeeded: $0 &+ 64) })
        message.f45 = Data((0..<512).map { UInt8(truncatingIfNeeded: $0 &+ 128) })
        message.f49 = (0..<128).map { Int32($0 * 4099 + 17) }
        var map: [String: Int32] = [:]
        for i in 0..<32 {
            map["spill_key_\(i)"] = Int32(i * 100)
        }
        message.f50 = map
        return message
    }

    public static func makeLargeSparseMessage(seed: Int32 = 42) -> RuntimeBenchmark_LargeSparseMessage {
        var message = RuntimeBenchmark_LargeSparseMessage()
        message.f1 = seed &+ 1
        message.f2 = seed &+ 2
        message.f3 = seed &+ 3
        message.f4 = seed &+ 4
        message.f5 = seed &+ 5
        message.f6 = seed &+ 6
        message.f7 = seed &+ 7
        message.f8 = seed &+ 8
        message.f9 = seed &+ 9
        message.f10 = seed &+ 10
        message.f11 = Int64(seed) &* 201
        message.f12 = Int64(seed) &* 202
        message.f13 = Int64(seed) &* 203
        message.f14 = Int64(seed) &* 204
        message.f15 = Int64(seed) &* 205
        message.f16 = Int64(seed) &* 206
        message.f17 = Int64(seed) &* 207
        message.f18 = Int64(seed) &* 208
        message.f19 = true
        message.f20 = false
        message.f21 = true
        message.f22 = false
        message.f23 = true
        message.f24 = true
        message.f25 = 10.25
        message.f26 = 20.5
        message.f27 = 30.75
        message.f28 = 40.125
        message.f29 = 50.625
        message.f30 = 60.875
        message.f31 = 0x1010_2020_3030_4040
        message.f32 = 0x5050_6060_7070_8080
        message.f33 = 0x9090_A0A0_B0B0_C0C0
        message.f34 = 0xD0D0_E0E0_F0F0_0101
        message.f35 = .second
        message.f36 = .third
        message.f37 = "sparse-string-37"
        message.f38 = "sparse-string-38-longer-payload"
        message.f39 = "sparse-string-39"
        message.f40 = "sparse-string-40-longer-payload"
        message.f41 = "sparse-string-41"
        message.f42 = "sparse-string-42"
        message.f43 = Data(repeating: 0x11, count: 24)
        message.f44 = Data(repeating: 0x22, count: 32)
        message.f45 = Data(repeating: 0x33, count: 40)
        message.f46.id = 460
        message.f46.label = "sparse-nested-46"
        message.f47.id = 470
        message.f47.label = "sparse-nested-47"
        message.f48.id = 480
        message.f48.label = "sparse-nested-48"
        message.f49 = (0..<16).map { Int32($0 * 53 + 7) }
        message.f50 = [
            "s0": 0, "s1": 11, "s2": 22, "s3": 33,
            "s4": 44, "s5": 55, "s6": 66, "s7": 77,
        ]
        return message
    }

    /// Builds a 4-level branching tree with fan-out 3 (40 total nodes).
    public static func makeTreeMessage(
        depth: Int = 3,
        fanout: Int = 3,
        nextID: inout Int32
    ) -> RuntimeBenchmark_TreeMessage {
        var node = RuntimeBenchmark_TreeMessage()
        let currentID = nextID
        nextID &+= 1
        node.id = currentID
        node.label = "node-\(currentID)"
        node.value = Int64(currentID) &* 1000 &+ 7
        if depth > 0 {
            var children: [RuntimeBenchmark_TreeMessage] = []
            children.reserveCapacity(fanout)
            for _ in 0..<fanout {
                children.append(makeTreeMessage(depth: depth - 1, fanout: fanout, nextID: &nextID))
            }
            node.children = children
        }
        return node
    }

    public static func makeTreeMessage() -> RuntimeBenchmark_TreeMessage {
        var nextID: Int32 = 1
        return makeTreeMessage(depth: 3, fanout: 3, nextID: &nextID)
    }

    /// Builds a deep linear nested chain (depth 28) via `TreeMessage.next`.
    public static func makeDeepChainMessage(depth: Int = 28) -> RuntimeBenchmark_TreeMessage {
        var current = RuntimeBenchmark_TreeMessage()
        current.id = Int32(depth)
        current.label = "chain-leaf-\(depth)"
        current.value = Int64(depth) &* 1024
        for level in stride(from: depth - 1, through: 1, by: -1) {
            var parent = RuntimeBenchmark_TreeMessage()
            parent.id = Int32(level)
            parent.label = "chain-node-\(level)"
            parent.value = Int64(level) &* 1024
            parent.next = current
            current = parent
        }
        return current
    }

    public static func makePackedVarintMessage(count: Int = 256) -> RuntimeBenchmark_RepeatedAndMapMessage {
        var message = RuntimeBenchmark_RepeatedAndMapMessage()
        message.packedVarints = (0..<count).map { index in
            let v = Int32(index &* 131_071 &+ 1_048_573)
            return (index % 7 == 0) ? -v : v
        }
        return message
    }

    public static func makePackedEnumMessage(count: Int = 256) -> RuntimeBenchmark_RepeatedAndMapMessage {
        let kinds: [RuntimeBenchmark_SmallMessage.Kind] = [.first, .second, .third, .unspecified]
        var message = RuntimeBenchmark_RepeatedAndMapMessage()
        message.packedEnums = (0..<count).map { kinds[$0 % kinds.count] }
        return message
    }

    public static func makePackedFixed64Message(count: Int = 256) -> RuntimeBenchmark_RepeatedAndMapMessage {
        var message = RuntimeBenchmark_RepeatedAndMapMessage()
        message.packedFixed64Values = (0..<count).map { index in
            UInt64(index) &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234_5678_9ABC_DEF0
        }
        return message
    }

    public static func makeExpandedVarintMessage(count: Int = 256) -> RuntimeBenchmark_RepeatedAndMapMessage {
        var message = RuntimeBenchmark_RepeatedAndMapMessage()
        message.expandedVarints = (0..<count).map { index in
            Int32(index &* 65_537 &+ 129)
        }
        return message
    }

    public static func makeMapsMessage(
        stringEntries: Int = 32,
        nestedEntries: Int = 16
    ) -> RuntimeBenchmark_RepeatedAndMapMessage {
        var message = RuntimeBenchmark_RepeatedAndMapMessage()
        var stringToInt: [String: Int32] = [:]
        stringToInt.reserveCapacity(stringEntries)
        for i in 0..<stringEntries {
            stringToInt["entry_key_\(i)"] = Int32(i &* 17 &+ 3)
        }
        message.stringToInt = stringToInt

        var intToNested: [Int64: RuntimeBenchmark_SmallMessage.Nested] = [:]
        intToNested.reserveCapacity(nestedEntries)
        for i in 0..<nestedEntries {
            var nested = RuntimeBenchmark_SmallMessage.Nested()
            nested.id = Int32(i)
            nested.label = "map-nested-\(i)"
            intToNested[Int64(i) &* 1000 &+ 7] = nested
        }
        message.intToNested = intToNested
        message.implicitCount = Int32(stringEntries + nestedEntries)
        return message
    }

    public static func makeRequiredAndDelimitedMessage() -> RuntimeBenchmark_RequiredAndDelimitedMessage {
        var root = RuntimeBenchmark_RequiredAndDelimitedMessage()
        root.requiredID = 1
        root.requiredName = "root-required"
        root.group.groupID = 100
        root.group.groupLabel = "root-group"
        root.group.groupValue = 999_001
        root.children = (1...3).map { i in
            var child = RuntimeBenchmark_RequiredAndDelimitedMessage()
            child.requiredID = Int32(i + 1)
            child.requiredName = "child-required-\(i)"
            child.group.groupID = Int32(200 + i)
            child.group.groupLabel = "child-group-\(i)"
            child.group.groupValue = Int64(i) &* 10_000
            return child
        }
        return root
    }

    public static func makeUnknownFieldsCarrier() -> RuntimeBenchmark_UnknownFieldsCarrier {
        var carrier = RuntimeBenchmark_UnknownFieldsCarrier()
        carrier.id = 42
        carrier.name = "carrier-name"
        carrier.unknownVarint1 = 999_999
        carrier.unknownVarint2 = 8_765_432_109
        carrier.unknownFixed64 = 0xDEAD_BEEF_CAFE_BABE
        carrier.unknownFixed32 = 0x1234_5678
        carrier.unknownString1 = "unknown-string-payload-one"
        carrier.unknownString2 = "unknown-string-payload-two-extra"
        carrier.unknownBytes = Data(repeating: 0x5A, count: 48)
        carrier.unknownNested.id = 777
        carrier.unknownNested.label = "unknown-nested-label"
        carrier.unknownPacked = [10, 20, 30, 40, 50, 60, 70, 80]
        return carrier
    }

    public static func makeSmallMessageWithFewExtensions() -> RuntimeBenchmark_SmallMessage {
        var message = makeSmallMessage()
        message.RuntimeBenchmark_extCount = 100
        message.RuntimeBenchmark_extLabel = "ext-label-101"
        message.RuntimeBenchmark_extNested.id = 102
        message.RuntimeBenchmark_extNested.label = "ext-nested-102"
        message.RuntimeBenchmark_extValues = [10, 20, 30, 40]
        return message
    }

    public static func makeSmallMessageWithManyExtensions() -> RuntimeBenchmark_SmallMessage {
        var message = makeSmallMessageWithFewExtensions()
        message.RuntimeBenchmark_extTimestamp = 1_700_000_000
        message.RuntimeBenchmark_extEnabled = true
        message.RuntimeBenchmark_extScore = 98.6
        message.RuntimeBenchmark_extTag = 0xFEDC_BA98_7654_3210
        message.RuntimeBenchmark_extPayload = Data(repeating: 0xEF, count: 24)
        message.RuntimeBenchmark_extKind = .third
        message.RuntimeBenchmark_extExtraInt1 = 149
        message.RuntimeBenchmark_extExtraInt2 = 157
        message.RuntimeBenchmark_extExtraStr1 = "ext-extra-166"
        message.RuntimeBenchmark_extExtraStr2 = "ext-extra-174"
        message.RuntimeBenchmark_extExtraNested.id = 183
        message.RuntimeBenchmark_extExtraNested.label = "ext-extra-nested-183"
        message.RuntimeBenchmark_extExtraValues = [1, 2, 3, 4, 5, 6, 7, 8]
        return message
    }

    // MARK: - Pre-built Instances & Encoded Payloads

    public static let trivialMessage = makeTrivialMessage()
    public static let smallMessage = makeSmallMessage()
    public static let smallMessageCopy = makeSmallMessage()
    public static let emptySmallMessage = RuntimeBenchmark_SmallMessage()
    public static let largeDenseMessage = makeLargeDenseMessage()
    public static let largeHeapSpillMessage = makeLargeHeapSpillMessage()
    public static let largeSparseMessage = makeLargeSparseMessage()
    public static let treeMessage = makeTreeMessage()
    public static let treeMessageCopy = makeTreeMessage()
    public static let deepChainMessage = makeDeepChainMessage()
    public static let packedVarintMessage = makePackedVarintMessage()
    public static let packedEnumMessage = makePackedEnumMessage()
    public static let packedFixed64Message = makePackedFixed64Message()
    public static let expandedVarintMessage = makeExpandedVarintMessage()
    public static let mapsMessage = makeMapsMessage()
    public static let requiredAndDelimitedMessage = makeRequiredAndDelimitedMessage()
    public static let smallWithFewExtensions = makeSmallMessageWithFewExtensions()
    public static let smallWithManyExtensions = makeSmallMessageWithManyExtensions()

    public static let largeDenseUnequalEarly: RuntimeBenchmark_LargeDenseMessage = {
        var copy = largeDenseMessage
        copy.f1 &+= 1
        return copy
    }()

    public static let largeDenseUnequalLate: RuntimeBenchmark_LargeDenseMessage = {
        var copy = largeDenseMessage
        copy.f50["k7"] = 9999
        return copy
    }()

    // Binary payloads
    public static let smallBinaryBytes: [UInt8] = try! smallMessage.serializedBytes()
    public static let smallBinaryData: Data = try! smallMessage.serializedBytes()
    public static let largeDenseBinaryBytes: [UInt8] = try! largeDenseMessage.serializedBytes()
    public static let largeSparseBinaryBytes: [UInt8] = try! largeSparseMessage.serializedBytes()
    public static let treeBinaryBytes: [UInt8] = try! treeMessage.serializedBytes()
    public static let packedVarintBinaryBytes: [UInt8] = try! packedVarintMessage.serializedBytes()
    public static let packedFixed64BinaryBytes: [UInt8] = try! packedFixed64Message.serializedBytes()
    public static let expandedVarintBinaryBytes: [UInt8] = try! expandedVarintMessage.serializedBytes()
    public static let mapsBinaryBytes: [UInt8] = try! mapsMessage.serializedBytes()
    public static let requiredAndDelimitedBinaryBytes: [UInt8] = try! requiredAndDelimitedMessage.serializedBytes()
    public static let unknownFieldsBinaryBytes: [UInt8] = try! makeUnknownFieldsCarrier().serializedBytes()
    public static let smallWithUnknownFields: RuntimeBenchmark_SmallMessage = try! RuntimeBenchmark_SmallMessage(
        serializedBytes: unknownFieldsBinaryBytes
    )
    public static let smallWithManyExtensionsBinaryBytes: [UInt8] = try! smallWithManyExtensions.serializedBytes()

    // JSON payloads
    public static let smallJSONBytes: [UInt8] = try! smallMessage.jsonUTF8Bytes()
    public static let largeDenseJSONBytes: [UInt8] = try! largeDenseMessage.jsonUTF8Bytes()
    public static let treeJSONBytes: [UInt8] = try! treeMessage.jsonUTF8Bytes()
    public static let mapsJSONBytes: [UInt8] = try! mapsMessage.jsonUTF8Bytes()
    public static let smallWithManyExtensionsJSONBytes: [UInt8] = try! smallWithManyExtensions.jsonUTF8Bytes()
    public static let smallJSONWithUnknownFieldsBytes: [UInt8] = {
        let base = try! smallMessage.jsonString()
        let prefix = String(base.dropLast())
        let extended =
            prefix
            + #","unknownScalar":12345,"unknownString":"ignored-value","unknownArray":[1,2,3,"a",{"k":"v"}],"unknownObject":{"nestedA":true,"nestedB":[10,20,30],"nestedC":{"deep":"skip"}}}"#
        return Array(extended.utf8)
    }()

    // TextFormat payloads
    public static let smallTextFormat: String = smallMessage.textFormatString()
    public static let largeDenseTextFormat: String = largeDenseMessage.textFormatString()
    public static let treeTextFormat: String = treeMessage.textFormatString()
    public static let smallWithManyExtensionsTextFormat: String = smallWithManyExtensions.textFormatString()

    // Well-Known Types fixtures
    public static let wktTimestamp = Google_Protobuf_Timestamp(seconds: 1_700_000_000, nanos: 123_456_789)
    public static let wktDuration = Google_Protobuf_Duration(seconds: 3661, nanos: 500_000_000)
    public static let wktStruct: Google_Protobuf_Struct = {
        var strVal = Google_Protobuf_Value()
        strVal.stringValue = "example-value"
        var numVal = Google_Protobuf_Value()
        numVal.numberValue = 42.5
        var boolVal = Google_Protobuf_Value()
        boolVal.boolValue = true
        var listVal = Google_Protobuf_Value()
        listVal.listValue.values = [strVal, numVal, boolVal]
        var nestedStruct = Google_Protobuf_Value()
        nestedStruct.structValue = Google_Protobuf_Struct(fields: ["inner": strVal, "count": numVal])
        return Google_Protobuf_Struct(fields: [
            "name": strVal,
            "score": numVal,
            "active": boolVal,
            "items": listVal,
            "nested": nestedStruct,
        ])
    }()
    public static let wktFieldMask = Google_Protobuf_FieldMask(protoPaths: [
        "id", "name", "nested.label", "text_choice",
    ])

    public static func registerWellKnownAnyTypes() {
        _ = Google_Protobuf_Any.register(messageType: RuntimeBenchmark_SmallMessage.self)
    }
}
