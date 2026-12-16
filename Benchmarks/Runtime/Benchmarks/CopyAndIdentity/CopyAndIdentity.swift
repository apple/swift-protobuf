// Benchmarks/Runtime/Benchmarks/CopyAndIdentity/CopyAndIdentity.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import Benchmark
import RuntimeBenchmarkWorkloads

private func makeConfiguration(scale: BenchmarkScale) -> Benchmark.Configuration {
    Benchmark.Configuration(
        metrics: [
            .instructions,
            .mallocCountTotal,
            .retainCount,
            .releaseCount,
            .cpuTotal,
        ],
        warmupIterations: 2,
        scalingFactor: scale == .kilo ? .kilo : .one,
        maxDuration: .milliseconds(500),
        maxIterations: 1_000
    )
}

let benchmarks: @Sendable () -> Void = {
    for spec in CopyAndIdentityWorkloads.all {
        Benchmark(spec.name, configuration: makeConfiguration(scale: spec.scale)) { benchmark in
            do {
                let count = benchmark.scaledIterations.count
                try spec.execute(count) { body in
                    benchmark.startMeasurement()
                    try body()
                    benchmark.stopMeasurement()
                }
                blackHole(count)
            } catch {
                fatalError("Benchmark \(spec.name) failed: \(error)")
            }
        }
    }
}
