// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/AccessorsWorkloads.swift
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

public enum AccessorsWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "Accessors",
            name: "Init/Trivial",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            try measure {
                for _ in 0..<iterations {
                    let message = RuntimeBenchmark_TrivialMessage()
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Init/Small",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            try measure {
                for _ in 0..<iterations {
                    let message = RuntimeBenchmark_SmallMessage()
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Init/LargeDense",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            try measure {
                for _ in 0..<iterations {
                    let message = RuntimeBenchmark_LargeDenseMessage()
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Populate/Small_Direct",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let payload = BenchmarkFixtures.smallMessage.payload
            let values = BenchmarkFixtures.smallMessage.values
            let counts = BenchmarkFixtures.smallMessage.counts
            try measure {
                for i in 0..<iterations {
                    let seed = Int32(truncatingIfNeeded: i)
                    var message = RuntimeBenchmark_SmallMessage()
                    message.id = seed
                    message.timestamp = Int64(seed) &* 1000
                    message.enabled = (seed & 1) == 0
                    message.score = Double(seed)
                    message.name = "direct-name"
                    message.payload = payload
                    message.kind = .first
                    message.nested.id = seed &+ 1
                    message.nested.label = "nested-label"
                    message.values = values
                    message.counts = counts
                    message.note = "direct-note"
                    message.textChoice = "direct-choice"
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Populate/Small_With",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let payload = BenchmarkFixtures.smallMessage.payload
            let values = BenchmarkFixtures.smallMessage.values
            let counts = BenchmarkFixtures.smallMessage.counts
            try measure {
                for i in 0..<iterations {
                    let seed = Int32(truncatingIfNeeded: i)
                    let message = RuntimeBenchmark_SmallMessage.with {
                        $0.id = seed
                        $0.timestamp = Int64(seed) &* 1000
                        $0.enabled = (seed & 1) == 0
                        $0.score = Double(seed)
                        $0.name = "with-name"
                        $0.payload = payload
                        $0.kind = .first
                        $0.nested.id = seed &+ 1
                        $0.nested.label = "nested-label"
                        $0.values = values
                        $0.counts = counts
                        $0.note = "with-note"
                        $0.textChoice = "with-choice"
                    }
                    benchmarkSink(message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Get/Scalar_Set",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                var acc: Int64 = 0
                for _ in 0..<iterations {
                    acc &+= Int64(message.id)
                    acc &+= message.timestamp
                    acc &+= message.enabled ? 1 : 0
                    acc &+= Int64(message.score.bitPattern)
                    acc &+= Int64(message.kind.rawValue)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Get/Scalar_Unset",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.emptySmallMessage
            try measure {
                var acc: Int64 = 0
                for _ in 0..<iterations {
                    acc &+= Int64(message.id)
                    acc &+= message.timestamp
                    acc &+= message.enabled ? 1 : 0
                    acc &+= Int64(message.score.bitPattern)
                    acc &+= Int64(message.kind.rawValue)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Get/NonTrivial_Set",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                var acc = 0
                for _ in 0..<iterations {
                    acc &+= message.name.utf8.count
                    acc &+= message.payload.count
                    acc &+= message.values.count
                    acc &+= message.counts.count
                    acc &+= Int(message.nested.id)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Get/NonTrivial_Unset",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.emptySmallMessage
            try measure {
                var acc = 0
                for _ in 0..<iterations {
                    acc &+= message.name.utf8.count
                    acc &+= message.payload.count
                    acc &+= message.values.count
                    acc &+= message.counts.count
                    acc &+= Int(message.nested.id)
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Set/Scalar_Unique",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            try measure {
                for i in 0..<iterations {
                    let v = Int32(truncatingIfNeeded: i)
                    message.id = v
                    message.timestamp = Int64(v) &* 100
                    message.enabled = (v & 1) == 0
                    message.score = Double(v)
                    message.kind = (v & 1) == 0 ? .first : .second
                    benchmarkTouch(&message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Set/NonTrivial_Unique",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            let names = ["name-alpha-long-enough-to-heap", "name-beta-long-enough-to-heap"]
            let payloads = [Data(repeating: 0x11, count: 24), Data(repeating: 0x22, count: 24)]
            let arrays: [[Int32]] = [[1, 2, 3, 4], [5, 6, 7, 8]]
            let maps: [[String: Int32]] = [["a": 1, "b": 2], ["c": 3, "d": 4]]
            let nestedA = BenchmarkFixtures.smallMessage.nested
            var nestedB = nestedA
            nestedB.id = 99
            let nesteds = [nestedA, nestedB]
            try measure {
                for i in 0..<iterations {
                    let idx = i & 1
                    message.name = names[idx]
                    message.payload = payloads[idx]
                    message.values = arrays[idx]
                    message.counts = maps[idx]
                    message.nested = nesteds[idx]
                    benchmarkTouch(&message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "MutateInPlace/RepeatedAppend",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            message.values.reserveCapacity(64)
            message.values.removeAll(keepingCapacity: true)
            try measure {
                for i in 0..<iterations {
                    if message.values.count == 64 {
                        message.values.removeAll(keepingCapacity: true)
                    }
                    message.values.append(Int32(truncatingIfNeeded: i))
                    benchmarkTouch(&message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "MutateInPlace/MapInsert",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let keys = (0..<16).map { "key_\($0)" }
            var message = BenchmarkFixtures.makeSmallMessage()
            message.counts.removeAll(keepingCapacity: true)
            try measure {
                for i in 0..<iterations {
                    let key = keys[i & 15]
                    message.counts[key] = Int32(truncatingIfNeeded: i)
                    benchmarkTouch(&message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "MutateInPlace/NestedField",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            let labels = ["label-one", "label-two"]
            try measure {
                for i in 0..<iterations {
                    message.nested.id = Int32(truncatingIfNeeded: i)
                    message.nested.label = labels[i & 1]
                    benchmarkTouch(&message)
                }
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Presence/HasAndClear",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            let name = "presence-name"
            try measure {
                var flags = 0
                for i in 0..<iterations {
                    if message.hasID { flags &+= 1 }
                    if message.hasName { flags &+= 1 }
                    message.clearID()
                    message.clearName()
                    benchmarkTouch(&message)
                    if message.hasID { flags &+= 1 }
                    if message.hasName { flags &+= 1 }
                    message.id = Int32(truncatingIfNeeded: i)
                    message.name = name
                    benchmarkTouch(&message)
                }
                benchmarkSink(flags)
            }
        },
        BenchmarkDefinition(
            category: "Accessors",
            name: "Oneof/ReadAndSwitch",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            var message = BenchmarkFixtures.makeSmallMessage()
            let nested = BenchmarkFixtures.smallMessage.nested
            let text = "switched-choice-text"
            try measure {
                for i in 0..<iterations {
                    switch i % 3 {
                    case 0:
                        message.intChoice = Int32(truncatingIfNeeded: i)
                    case 1:
                        message.textChoice = text
                    default:
                        message.nestedChoice = nested
                    }
                    benchmarkTouch(&message)
                    benchmarkSink(message.choice)
                }
            }
        },
    ]
}
