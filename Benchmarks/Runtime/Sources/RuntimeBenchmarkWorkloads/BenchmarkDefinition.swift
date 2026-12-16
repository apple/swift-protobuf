// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/BenchmarkDefinition.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import CBenchmarkSupport

/// Iteration scaling factor matching `ordo-one/package-benchmark`'s `.one` and `.kilo`.
public enum BenchmarkScale: Sendable {
    case one
    case kilo
}

/// Non-inlinable opaque sink preventing dead-code elimination without boxing values or depending on `jemalloc`.
@inline(__always)
public func benchmarkSink<T>(_ value: T) {
    withUnsafePointer(to: value) { ptr in
        swift_protobuf_benchmark_blackhole(ptr)
    }
}

/// Non-inlinable opaque barrier on an `inout` value preventing dead-store elimination and store-to-load forwarding
/// across loop iterations without copying or altering reference counts.
@inline(__always)
public func benchmarkTouch<T>(_ value: inout T) {
    withUnsafeMutablePointer(to: &value) { ptr in
        swift_protobuf_benchmark_touch(ptr)
    }
}

/// A single runtime benchmark scenario shared between `ordo-one/package-benchmark` targets and `CallgrindDriver`.
public struct BenchmarkDefinition: Sendable {
    public let category: String
    public let name: String
    public let scale: BenchmarkScale
    public let callgrindIterations: Int
    public let execute:
        @Sendable (_ iterations: Int, _ measure: (_ body: () throws -> Void) throws -> Void) throws -> Void

    public init(
        category: String,
        name: String,
        scale: BenchmarkScale,
        callgrindIterations: Int,
        execute:
            @escaping @Sendable (_ iterations: Int, _ measure: (_ body: () throws -> Void) throws -> Void) throws ->
            Void
    ) {
        self.category = category
        self.name = name
        self.scale = scale
        self.callgrindIterations = callgrindIterations
        self.execute = execute
    }
}
