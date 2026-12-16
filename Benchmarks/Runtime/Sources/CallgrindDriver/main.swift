// Benchmarks/Runtime/Sources/CallgrindDriver/main.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import CBenchmarkSupport
import RuntimeBenchmarkWorkloads

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

private final class MeasureBox {
    let body: () throws -> Void
    var error: (any Error)?

    init(_ body: @escaping () throws -> Void) {
        self.body = body
    }
}

private func writeStderr(_ message: String) {
    message.withCString { cstr in
        _ = write(STDERR_FILENO, cstr, strlen(cstr))
    }
}

private func runMeasured(_ body: () throws -> Void) throws {
    try withoutActuallyEscaping(body) { escapingBody in
        let box = MeasureBox(escapingBody)
        let unmanaged = Unmanaged.passUnretained(box)
        swift_protobuf_callgrind_measure(
            { rawPtr in
                guard let rawPtr else { return }
                let inner = Unmanaged<MeasureBox>.fromOpaque(rawPtr).takeUnretainedValue()
                do {
                    try inner.body()
                } catch {
                    inner.error = error
                }
            },
            unmanaged.toOpaque()
        )
        if let error = box.error {
            throw error
        }
    }
}

private func printUsage() {
    writeStderr(
        """
        Usage:
          CallgrindDriver --list
          CallgrindDriver --benchmark <name> [--iterations <N>] [--warmup <W>]

        """
    )
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args.contains("--help") || args.contains("-h") {
    printUsage()
    exit(args.isEmpty ? 1 : 0)
}

if args.contains("--list") {
    for spec in AllRuntimeBenchmarkWorkloads.all {
        print("\(spec.category)\t\(spec.name)\t\(spec.callgrindIterations)")
    }
    exit(0)
}

var selectedName: String?
var customIterations: Int?
var warmupCount = 2

var index = 0
while index < args.count {
    switch args[index] {
    case "--benchmark":
        guard index + 1 < args.count else {
            writeStderr("error: --benchmark requires a value\n")
            exit(1)
        }
        selectedName = args[index + 1]
        index += 2
    case "--iterations":
        guard index + 1 < args.count, let parsed = Int(args[index + 1]), parsed > 0 else {
            writeStderr("error: --iterations requires a positive integer\n")
            exit(1)
        }
        customIterations = parsed
        index += 2
    case "--warmup":
        guard index + 1 < args.count, let parsed = Int(args[index + 1]), parsed >= 0 else {
            writeStderr("error: --warmup requires a non-negative integer\n")
            exit(1)
        }
        warmupCount = parsed
        index += 2
    default:
        writeStderr("error: unknown argument '\(args[index])'\n")
        printUsage()
        exit(1)
    }
}

guard let name = selectedName else {
    writeStderr("error: missing --benchmark <name>\n")
    printUsage()
    exit(1)
}

guard let spec = AllRuntimeBenchmarkWorkloads.all.first(where: { $0.name == name }) else {
    writeStderr("error: unknown benchmark '\(name)'\n")
    exit(1)
}

let iterations = customIterations ?? spec.callgrindIterations

do {
    for _ in 0..<warmupCount {
        try spec.execute(iterations) { body in
            try body()
        }
    }
    try spec.execute(iterations) { body in
        try runMeasured(body)
    }
} catch {
    writeStderr("error: benchmark '\(name)' failed: \(error)\n")
    exit(1)
}
