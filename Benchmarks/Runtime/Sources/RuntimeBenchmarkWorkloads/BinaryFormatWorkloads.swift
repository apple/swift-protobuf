// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/BinaryFormatWorkloads.swift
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

public enum BinaryFormatWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Trivial_SmallStack",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.trivialMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Small",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_Small",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.smallBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Small_Data",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                for _ in 0..<iterations {
                    let data: Data = try message.serializedBytes()
                    benchmarkSink(data)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_Small_Data",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let data = BenchmarkFixtures.smallBinaryData
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(serializedBytes: data)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_LargeDense",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeDenseMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_LargeDense",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.largeDenseBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_LargeDenseMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_LargeHeapSpill",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeHeapSpillMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_LargeSparse",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeSparseMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_LargeSparse",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.largeSparseBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_LargeSparseMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Tree",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.treeMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_Tree",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.treeBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_TreeMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_DeepChain",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.deepChainMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_RepeatedPackedVarint",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.packedVarintMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_RepeatedPackedEnum",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.packedEnumMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_RepeatedPackedFixed64",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.packedFixed64Message
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_RepeatedPackedVarint",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.packedVarintBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RepeatedAndMapMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_RepeatedPackedFixed64",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.packedFixed64BinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RepeatedAndMapMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_RepeatedExpanded",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.expandedVarintBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RepeatedAndMapMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Maps",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.mapsMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Maps_Deterministic",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.mapsMessage
            var options = BinaryEncodingOptions()
            options.useDeterministicOrdering = true
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes(options: options)
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_Maps",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.mapsBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RepeatedAndMapMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_UnknownFields_Keep",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.unknownFieldsBinaryBytes
            var options = BinaryDecodingOptions()
            options.discardUnknownFields = false
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(serializedBytes: bytes, options: options)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_UnknownFields_Discard",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.unknownFieldsBinaryBytes
            var options = BinaryDecodingOptions()
            options.discardUnknownFields = true
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(serializedBytes: bytes, options: options)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_UnknownFields",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallWithUnknownFields
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Merge_IntoPopulated",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let base = BenchmarkFixtures.smallMessage
            let bytes = BenchmarkFixtures.smallBinaryBytes
            try withExtendedLifetime(base) {
                try measure {
                    for _ in 0..<iterations {
                        var copy = base
                        try copy.merge(serializedBytes: bytes)
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Encode_Delimited",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let message = BenchmarkFixtures.requiredAndDelimitedMessage
            try measure {
                for _ in 0..<iterations {
                    let bytes: [UInt8] = try message.serializedBytes()
                    benchmarkSink(bytes)
                }
            }
        },
        BenchmarkDefinition(
            category: "BinaryFormat",
            name: "Binary/Decode_Delimited",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let bytes = BenchmarkFixtures.requiredAndDelimitedBinaryBytes
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_RequiredAndDelimitedMessage(serializedBytes: bytes)
                    benchmarkSink(message)
                }
            }
        },
    ]
}
