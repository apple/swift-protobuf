// swift-tools-version: 6.2

// Benchmarks/Runtime/Package.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

import Foundation
import PackageDescription

let swiftProtobufPath = ProcessInfo.processInfo.environment["SWIFT_PROTOBUF_PACKAGE_PATH"] ?? "../.."

let benchmarkTargets = [
    "Accessors",
    "CopyAndIdentity",
    "BinaryFormat",
    "JSONFormat",
    "TextFormat",
    "Extensions",
]

let package = Package(
    name: "SwiftProtobufRuntimeBenchmarks",
    platforms: [
        .macOS(.v15)
    ],
    dependencies: [
        .package(name: "swift-protobuf", path: swiftProtobufPath),
        .package(url: "https://github.com/ordo-one/package-benchmark", from: "1.22.0"),
    ],
    targets: [
        .target(
            name: "CBenchmarkSupport",
            path: "Sources/CBenchmarkSupport"
        ),
        .target(
            name: "RuntimeBenchmarkProtos",
            dependencies: [
                .product(name: "SwiftProtobuf", package: "swift-protobuf")
            ],
            path: "Sources/RuntimeBenchmarkProtos"
        ),
        .target(
            name: "RuntimeBenchmarkFixtures",
            dependencies: [
                "RuntimeBenchmarkProtos",
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            path: "Sources/RuntimeBenchmarkFixtures"
        ),
        .target(
            name: "RuntimeBenchmarkWorkloads",
            dependencies: [
                "CBenchmarkSupport",
                "RuntimeBenchmarkFixtures",
                "RuntimeBenchmarkProtos",
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            path: "Sources/RuntimeBenchmarkWorkloads"
        ),
        .executableTarget(
            name: "CallgrindDriver",
            dependencies: [
                "CBenchmarkSupport",
                "RuntimeBenchmarkFixtures",
                "RuntimeBenchmarkProtos",
                "RuntimeBenchmarkWorkloads",
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            path: "Sources/CallgrindDriver"
        ),
    ]
        + benchmarkTargets.map { targetName in
            .executableTarget(
                name: targetName,
                dependencies: [
                    "RuntimeBenchmarkFixtures",
                    "RuntimeBenchmarkProtos",
                    "RuntimeBenchmarkWorkloads",
                    .product(name: "SwiftProtobuf", package: "swift-protobuf"),
                    .product(name: "Benchmark", package: "package-benchmark"),
                ],
                path: "Benchmarks/\(targetName)",
                plugins: [
                    .plugin(name: "BenchmarkPlugin", package: "package-benchmark")
                ]
            )
        },
    swiftLanguageModes: [.v6]
)
