// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/TextFormatWorkloads.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import RuntimeBenchmarkFixtures
import RuntimeBenchmarkProtos
import SwiftProtobuf

public enum TextFormatWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Encode_Small",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                for _ in 0..<iterations {
                    let text = message.textFormatString()
                    benchmarkSink(text)
                }
            }
        },
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Decode_Small",
            scale: .one,
            callgrindIterations: 50
        ) { iterations, measure in
            let text = BenchmarkFixtures.smallTextFormat
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_SmallMessage(textFormatString: text)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Encode_LargeDense",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeDenseMessage
            try measure {
                for _ in 0..<iterations {
                    let text = message.textFormatString()
                    benchmarkSink(text)
                }
            }
        },
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Decode_LargeDense",
            scale: .one,
            callgrindIterations: 25
        ) { iterations, measure in
            let text = BenchmarkFixtures.largeDenseTextFormat
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_LargeDenseMessage(textFormatString: text)
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Encode_Tree",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let message = BenchmarkFixtures.treeMessage
            try measure {
                for _ in 0..<iterations {
                    let text = message.textFormatString()
                    benchmarkSink(text)
                }
            }
        },
        BenchmarkDefinition(
            category: "TextFormat",
            name: "Text/Decode_Tree",
            scale: .one,
            callgrindIterations: 20
        ) { iterations, measure in
            let text = BenchmarkFixtures.treeTextFormat
            try measure {
                for _ in 0..<iterations {
                    let message = try RuntimeBenchmark_TreeMessage(textFormatString: text)
                    benchmarkSink(message)
                }
            }
        },
    ]
}
