// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/CopyAndIdentityWorkloads.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import RuntimeBenchmarkFixtures
import RuntimeBenchmarkProtos
import SwiftProtobuf

public enum CopyAndIdentityWorkloads {
    public static let all: [BenchmarkDefinition] = [
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Copy/NoMutate_Trivial",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let template = BenchmarkFixtures.trivialMessage
            try withExtendedLifetime(template) {
                try measure {
                    for _ in 0..<iterations {
                        let copy = template
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Copy/NoMutate_Small",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let template = BenchmarkFixtures.smallMessage
            try withExtendedLifetime(template) {
                try measure {
                    for _ in 0..<iterations {
                        let copy = template
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Copy/NoMutate_Large",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let template = BenchmarkFixtures.largeDenseMessage
            try withExtendedLifetime(template) {
                try measure {
                    for _ in 0..<iterations {
                        let copy = template
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Copy/COW_Trivial",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let template = BenchmarkFixtures.trivialMessage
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
            category: "CopyAndIdentity",
            name: "Copy/COW_Small",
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
            category: "CopyAndIdentity",
            name: "Copy/COW_Large",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let template = BenchmarkFixtures.largeDenseMessage
            try withExtendedLifetime(template) {
                try measure {
                    for i in 0..<iterations {
                        var copy = template
                        copy.f1 = Int32(truncatingIfNeeded: i)
                        benchmarkSink(copy)
                    }
                }
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Equality/Equal_Small",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let lhs = BenchmarkFixtures.smallMessage
            let rhs = BenchmarkFixtures.smallMessageCopy
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if lhs == rhs { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Equality/Equal_Tree",
            scale: .one,
            callgrindIterations: 100
        ) { iterations, measure in
            let lhs = BenchmarkFixtures.treeMessage
            let rhs = BenchmarkFixtures.treeMessageCopy
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if lhs == rhs { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Equality/SameStorage",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let lhs = BenchmarkFixtures.largeDenseMessage
            let rhs = lhs
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if lhs == rhs { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Equality/Unequal_Early",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let lhs = BenchmarkFixtures.largeDenseMessage
            let rhs = BenchmarkFixtures.largeDenseUnequalEarly
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if lhs == rhs { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Equality/Unequal_Late",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let lhs = BenchmarkFixtures.largeDenseMessage
            let rhs = BenchmarkFixtures.largeDenseUnequalLate
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if lhs == rhs { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Hashing/Small",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.smallMessage
            try measure {
                var acc = 0
                for _ in 0..<iterations {
                    var hasher = Hasher()
                    message.hash(into: &hasher)
                    acc ^= hasher.finalize()
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "Hashing/Large",
            scale: .one,
            callgrindIterations: 200
        ) { iterations, measure in
            let message = BenchmarkFixtures.largeDenseMessage
            try measure {
                var acc = 0
                for _ in 0..<iterations {
                    var hasher = Hasher()
                    message.hash(into: &hasher)
                    acc ^= hasher.finalize()
                }
                benchmarkSink(acc)
            }
        },
        BenchmarkDefinition(
            category: "CopyAndIdentity",
            name: "IsInitialized/Valid",
            scale: .kilo,
            callgrindIterations: 1_000
        ) { iterations, measure in
            let message = BenchmarkFixtures.requiredAndDelimitedMessage
            try measure {
                var count = 0
                for _ in 0..<iterations {
                    if message.isInitialized { count &+= 1 }
                }
                benchmarkSink(count)
            }
        },
    ]
}
