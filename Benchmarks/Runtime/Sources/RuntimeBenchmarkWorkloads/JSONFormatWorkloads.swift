// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/JSONFormatWorkloads.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import RuntimeBenchmarkFixtures
import RuntimeBenchmarkProtos
import SwiftProtobuf

public enum JSONFormatWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Encode_Small",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.jsonUTF8Bytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Decode_Small",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallJSONBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(jsonUTF8Bytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Encode_LargeDense",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeDenseMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.jsonUTF8Bytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Decode_LargeDense",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.largeDenseJSONBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_LargeDenseMessage(jsonUTF8Bytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Encode_Tree",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let message = BenchmarkFixtures.treeMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.jsonUTF8Bytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Decode_Tree",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.treeJSONBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_TreeMessage(jsonUTF8Bytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Encode_Maps",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let message = BenchmarkFixtures.mapsMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.jsonUTF8Bytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Decode_Maps",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.mapsJSONBytes
            var options = JSONDecodingOptions()
            options.ignoreUnknownFields = true
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RepeatedAndMapMessage(
                        jsonUTF8Bytes: bytes,
                        options: options
                    )
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/Decode_IgnoreUnknownFields",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallJSONWithUnknownFieldsBytes
            var options = JSONDecodingOptions()
            options.ignoreUnknownFields = true
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(jsonUTF8Bytes: bytes, options: options)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/WKT_Any_RoundTrip",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            BenchmarkFixtures.registerWellKnownAnyTypes()
            let message = BenchmarkFixtures.smallMessage
            try measure {
                for _ in 0..<iterations {
                    let packed = try Google_Protobuf_Any(message: message)
                    let jsonBytes: [UInt8] = try packed.jsonUTF8Bytes()
                    let decodedAny = try Google_Protobuf_Any(jsonUTF8Bytes: jsonBytes)
                    let unpacked = try RuntimeBenchmark_SmallMessage(unpackingAny: decodedAny)
                    benchmarkSink(unpacked)
                }
            }
        },
        BenchmarkDefinition(
            category: "JSONFormat",
            name: "JSON/WKT_TimestampDurationStruct",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let timestamp = BenchmarkFixtures.wktTimestamp
            let duration = BenchmarkFixtures.wktDuration
            let structValue = BenchmarkFixtures.wktStruct
            let fieldMask = BenchmarkFixtures.wktFieldMask
            try measure {
                for _ in 0..<iterations {
                    let tsBytes: [UInt8] = try timestamp.jsonUTF8Bytes()
                    let durBytes: [UInt8] = try duration.jsonUTF8Bytes()
                    let structBytes: [UInt8] = try structValue.jsonUTF8Bytes()
                    let maskBytes: [UInt8] = try fieldMask.jsonUTF8Bytes()

                    let tsOut = try Google_Protobuf_Timestamp(jsonUTF8Bytes: tsBytes)
                    let durOut = try Google_Protobuf_Duration(jsonUTF8Bytes: durBytes)
                    let structOut = try Google_Protobuf_Struct(jsonUTF8Bytes: structBytes)
                    let maskOut = try Google_Protobuf_FieldMask(jsonUTF8Bytes: maskBytes)
                    benchmarkSink((tsOut, durOut, structOut, maskOut))
                }
            }
        },
    ]
}
