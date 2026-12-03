// Tests/protoc-gen-swiftTests/Test_Compression.swift - Compression algorithm tests
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests for the LZSS-inspired compression algorithm.
///
// -----------------------------------------------------------------------------

import SwiftProtobuf
import Testing
import protoc_gen_swift

extension Compression {
    static func decompress(_ compressed: [UInt8]) -> [UInt8] {
        compressed.withUnsafeBytes { buf in
            decompress(buf)
        }
    }
}

@Test func roundTrip() throws {
    let input = "ABABABABA"
    let inputBytes = Array(input.utf8)

    let compressed = Compression.compress(inputBytes)

    // Check constraint: high bit not set
    for byte in compressed {
        #expect(byte & 0x80 == 0, "High bit set in byte \(byte)")
    }

    let decompressed = Compression.decompress(compressed)
    #expect(decompressed == inputBytes)
}

@Test func emptyInput() throws {
    let inputBytes: [UInt8] = []
    let compressed = Compression.compress(inputBytes)
    let decompressed = Compression.decompress(compressed)
    #expect(decompressed == inputBytes)
}

@Test func repetitiveInput() throws {
    let input = String(repeating: "A", count: 100)
    let inputBytes = Array(input.utf8)
    let compressed = Compression.compress(inputBytes)

    // Check constraint
    for byte in compressed {
        #expect(byte & 0x80 == 0)
    }

    let decompressed = Compression.decompress(compressed)
    #expect(decompressed == inputBytes)

    // It should be compressed
    #expect(compressed.count < inputBytes.count)
}

@Test func largeInput() throws {
    var inputBytes = [UInt8](repeating: 0, count: 10000)
    for i in 0..<10000 {
        inputBytes[i] = UInt8(i % 256)
    }

    let compressed = Compression.compress(inputBytes)

    for byte in compressed {
        #expect(byte & 0x80 == 0)
    }

    let decompressed = Compression.decompress(compressed)
    #expect(decompressed == inputBytes)
}

@Test func largeHighEntropyInput() throws {
    // Pseudo-random bytes rarely form matches, so each one is encoded as its
    // own main-model symbol. This pushes the main model past its rescaling
    // threshold (0x10000) and keeps the range coder busy long enough to hit
    // its underflow renormalization path.
    let count = 100_000
    var state: UInt64 = 0x9E37_79B9_7F4A_7C15
    var inputBytes = [UInt8]()
    inputBytes.reserveCapacity(count)
    for _ in 0..<count {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        inputBytes.append(UInt8(truncatingIfNeeded: state >> 56))
    }

    let compressed = Compression.compress(inputBytes)
    #expect(compressed.allSatisfy { $0 & 0x80 == 0 })

    let decompressed = Compression.decompress(compressed)
    #expect(decompressed == inputBytes)
}

@Test func frequencyModelRescale() throws {
    var model = Compression.FrequencyModel(count: 5)
    var expected: [UInt32] = [1, 1, 1, 1, 1]

    func expectConsistent() {
        #expect(model.total == expected.reduce(0, +))
        var cumulative: UInt32 = 0
        for (symbol, frequency) in expected.enumerated() {
            let range = model.frequencyRange(for: symbol)
            #expect(range.cumulative == cumulative)
            #expect(range.frequency == frequency)
            #expect(model.symbol(forCumulativeFrequency: cumulative) == symbol)
            #expect(model.symbol(forCumulativeFrequency: cumulative + frequency - 1) == symbol)
            cumulative += frequency
        }
    }

    // Increment a skewed mix of symbols, leaving symbols 1 and 3 untouched so
    // that rescaling has to keep their frequencies from dropping to zero.
    let pattern = [0, 0, 0, 2, 2, 4]
    var rescaleCount = 0
    for i in 0..<0x18000 {
        let symbol = pattern[i % pattern.count]
        model.incrementFrequency(of: symbol)
        expected[symbol] += 1
        if expected.reduce(0, +) > 0x10000 {
            expected = expected.map { max(1, $0 / 2) }
            rescaleCount += 1
            expectConsistent()
        }
    }

    #expect(rescaleCount > 0)
    expectConsistent()
}
