// Benchmarks/Runtime/Sources/RuntimeBenchmarkWorkloads/AllWorkloads.swift
//
// Copyright (c) 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt

public enum AllRuntimeBenchmarkWorkloads {
    public static let all: [BenchmarkDefinition] =
        AccessorsWorkloads.all
        + CopyAndIdentityWorkloads.all
        + BinaryFormatWorkloads.all
        + JSONFormatWorkloads.all
        + TextFormatWorkloads.all
        + ExtensionsWorkloads.all
}
