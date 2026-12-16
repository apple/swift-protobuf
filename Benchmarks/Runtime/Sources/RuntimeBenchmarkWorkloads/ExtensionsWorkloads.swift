// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/ExtensionsWorkloads.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import RuntimeBenchmarkFixtures
import RuntimeBenchmarkProtos
import SwiftProtobuf

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

public enum ExtensionsWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Accessor_GetSet_Few",
            scale: .kilo,
            callgrindIterations: 500
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessageWithFewExtensions()
            let labels = ["ext-a", "ext-b"]
            let values: [[Int32]] = [[1, 2, 3], [4, 5, 6]]
            try measure {
                var acc: Int32 = 0
                for i in 0..<iterations {
                    let v = Int32(truncatingIfNeeded: i)
                    message.RuntimeBenchmark_extCount = v
                    message.RuntimeBenchmark_extLabel = labels[i & 1]
                    message.RuntimeBenchmark_extNested.id = v &+ 1
                    message.RuntimeBenchmark_extValues = values[i & 1]
                    benchmarkTouch(&message)
                    acc &+= message.RuntimeBenchmark_extCount
                    acc &+= Int32(message.RuntimeBenchmark_extLabel.utf8.count)
                    acc &+= message.RuntimeBenchmark_extNested.id
                    acc &+= Int32(message.RuntimeBenchmark_extValues.count)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Accessor_GetSet_Many",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let payload = Data(repeating: 0xAB, count: 16)
            let nestedA = BenchmarkFixtures.smallMessage.nested
            try measure {
                var acc: Int64 = 0
                for i in 0..<iterations {
                    let v = Int32(truncatingIfNeeded: i)
                    var message = RuntimeBenchmark_SmallMessage()
                    // Write upper extensions in reverse field-number order to
                    // exercise sorted insertion and shifts, then interleave the rest.
                    message.RuntimeBenchmark_extExtraValues = [v, v &+ 1, v &+ 2]
                    message.RuntimeBenchmark_extExtraNested = nestedA
                    message.RuntimeBenchmark_extExtraStr2 = "ext-174"
                    message.RuntimeBenchmark_extExtraStr1 = "ext-166"
                    message.RuntimeBenchmark_extExtraInt2 = v &+ 2
                    message.RuntimeBenchmark_extExtraInt1 = v &+ 1
                    message.RuntimeBenchmark_extKind = .second
                    message.RuntimeBenchmark_extPayload = payload
                    message.RuntimeBenchmark_extCount = v
                    message.RuntimeBenchmark_extTag = UInt64(bitPattern: Int64(v))
                    message.RuntimeBenchmark_extLabel = "ext-101"
                    message.RuntimeBenchmark_extScore = Double(v)
                    message.RuntimeBenchmark_extNested = nestedA
                    message.RuntimeBenchmark_extEnabled = (v & 1) == 0
                    message.RuntimeBenchmark_extValues = [10, 20, 30]
                    message.RuntimeBenchmark_extTimestamp = Int64(v) &* 1000

                    acc &+= Int64(message.RuntimeBenchmark_extCount)
                    acc &+= Int64(message.RuntimeBenchmark_extLabel.utf8.count)
                    acc &+= Int64(message.RuntimeBenchmark_extNested.id)
                    acc &+= Int64(message.RuntimeBenchmark_extValues.count)
                    acc &+= message.RuntimeBenchmark_extTimestamp
                    acc &+= message.RuntimeBenchmark_extEnabled ? 1 : 0
                    acc &+= Int64(message.RuntimeBenchmark_extScore.bitPattern)
                    acc &+= Int64(bitPattern: message.RuntimeBenchmark_extTag)
                    acc &+= Int64(message.RuntimeBenchmark_extPayload.count)
                    acc &+= Int64(message.RuntimeBenchmark_extKind.rawValue)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraInt1)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraInt2)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraStr1.utf8.count)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraStr2.utf8.count)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraNested.id)
                    acc &+= Int64(message.RuntimeBenchmark_extExtraValues.count)
                    benchmarkSink(message)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Copy_COW_NoExt",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let template = BenchmarkFixtures.smallMessage
            try withExtendedLifetime(template) {
                try measure {
                    for i in 0..<iterations {
                        var copy = template
                        copy.id = Int32(truncatingIfNeeded: i)
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Copy_COW_WithExt",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let template = BenchmarkFixtures.smallWithManyExtensions
            try withExtendedLifetime(template) {
                try measure {
                    for i in 0..<iterations {
                        var copy = template
                        copy.id = Int32(truncatingIfNeeded: i)
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Binary_Decode_NoExtMap",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallWithManyExtensionsBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Binary_Decode_WithExtMap",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallWithManyExtensionsBinaryBytes
            let extensions = BenchmarkFixtures.extensionMap
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(
                        serializedBytes: bytes,
                        extensions: extensions
                    )
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Binary_Decode_NonExtPayload_WithExtMap",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallBinaryBytes
            let extensions = BenchmarkFixtures.extensionMap
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(
                        serializedBytes: bytes,
                        extensions: extensions
                    )
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Binary_Encode_WithExt",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallWithManyExtensions
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/JSON_Encode_WithExt",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallWithManyExtensions
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.jsonUTF8Bytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/JSON_Decode_WithExt",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallWithManyExtensionsJSONBytes
            let extensions = BenchmarkFixtures.extensionMap
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(
                        jsonUTF8Bytes: bytes,
                        extensions: extensions
                    )
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Text_Encode_WithExt",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallWithManyExtensions
            try measure {
                for _ in 0..<iterations {
                    let text = message.textFormatString()
                    benchmarkSink(text)
                }
            }
        },
        BenchmarkDefinition(
            category: "Extensions",
            name: "Ext/Text_Decode_WithExt",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let text = BenchmarkFixtures.smallWithManyExtensionsTextFormat
            let extensions = BenchmarkFixtures.extensionMap
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(
                        textFormatString: text,
                        extensions: extensions
                    )
                    benchmarkSink(message)
                }
            }
        },
    ]
}
