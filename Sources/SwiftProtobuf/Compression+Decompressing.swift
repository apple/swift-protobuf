// Sources/SwiftProtobuf/Compression+Decompressing.swift - Decompression algorithm
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// The LZSS-inspired algorithm used to decompress reflection data.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension Compression {
    /// Decompresses a stream of 7-bit encoded bytes that were compressed using
    /// the custom LZSS and range coding algorithm.
    ///
    /// - Parameter compressed: A buffer pointer to the compressed data.
    /// - Returns: The decompressed data as an array of full 8-bit bytes.
    package static func decompress(_ compressed: UnsafeRawBufferPointer) -> [UInt8] {
        var reader = Bit7Reader(input: compressed)
        let size = decodeSize(from: &reader)
        // Avoid `Array(unsafeUninitializedCapacity: 0)`: in Swift's stdlib
        // (`ContiguousArray.init(unsafeUninitializedCapacity:initializingWith:)`),
        // a capacity of 0 still writes `0` into `_buffer.mutableCount` on the
        // shared `_swiftEmptyArrayStorage` singleton in `defer`, causing a TSan
        // data race when another thread reads `.count` or `.isEmpty` on an empty
        // `Array` (swiftlang/swift#95302). Still initialize `RangeDecoder` to
        // preserve the truncated-stream precondition check matching
        // `decompressPayload`.
        guard size > 0 else {
            _ = RangeDecoder(input: &reader)
            return []
        }
        return [UInt8](unsafeUninitializedCapacity: size) { buffer, initializedCount in
            decompressPayload(
                reader: &reader,
                size: size,
                into: UnsafeMutableRawBufferPointer(buffer)
            )
            initializedCount = size
        }
    }

    /// Decompresses a stream of 7-bit encoded bytes directly into caller-allocated storage.
    ///
    /// Calls `allocate` once with the uncompressed byte count decoded from the stream header and writes the
    /// decompressed bytes directly into the returned buffer without an intermediate array copy.
    package static func decompress<R>(
        _ compressed: UnsafeRawBufferPointer,
        into allocate: (Int) -> (result: R, buffer: UnsafeMutableRawBufferPointer)
    ) -> R {
        var reader = Bit7Reader(input: compressed)
        let size = decodeSize(from: &reader)
        let (result, buffer) = allocate(size)
        decompressPayload(reader: &reader, size: size, into: buffer)
        return result
    }

    private static func decodeSize(from reader: inout Bit7Reader) -> Int {
        guard let b0 = reader.nextByte(),
            let b1 = reader.nextByte(),
            let b2 = reader.nextByte(),
            let b3 = reader.nextByte()
        else {
            preconditionFailure("Compressed data too short to contain size header")
        }

        let rawSize = UInt32(b0) | (UInt32(b1) &<< 8) | (UInt32(b2) &<< 16) | (UInt32(b3) &<< 24)

        // The most significant bit of the size is reserved for future
        // expansion. Check it before converting to `Int`, which may only be
        // 32 bits wide.
        guard (rawSize & 0x8000_0000) == 0 else {
            preconditionFailure("Reserved bit in size header is set")
        }
        return Int(truncatingIfNeeded: rawSize)
    }

    private static func decompressPayload(
        reader: inout Bit7Reader,
        size: Int,
        into buffer: UnsafeMutableRawBufferPointer
    ) {
        precondition(buffer.count >= size, "Destination buffer is smaller than decompressed size")

        var rangeDecoder = RangeDecoder(input: &reader)
        guard size > 0 else { return }

        guard let rawBase = buffer.baseAddress else {
            preconditionFailure("Non-empty destination buffer has nil base address")
        }
        let dst = rawBase.assumingMemoryBound(to: UInt8.self)

        var mainModel = FrequencyModel(count: mainModelSize)
        var escapeModel = FrequencyModel(count: 256)  // one entry per possible byte value
        var offsetModel = FrequencyModel(count: windowSize)
        var lengthModel = FrequencyModel(count: 1 &<< lengthBits)

        var outputCount = 0
        while outputCount < size {
            let count = rangeDecoder.decode(total: mainModel.total)
            let code = mainModel.symbol(forCumulativeFrequency: count)
            let range = mainModel.frequencyRange(for: code)
            rangeDecoder.remove(
                cumulativeFrequency: range.cumulative,
                frequency: range.frequency,
                total: mainModel.total,
                input: &reader
            )
            mainModel.incrementFrequency(of: code)

            if let asciiByte = Symbol(code: UInt8(code)).asciiValue {
                // If the decoded symbol directly represents an ASCII code,
                // output it. There's nothing else to do.
                dst[outputCount] = asciiByte
                outputCount &+= 1
            } else if code == escapeCode {
                // If the decoded symbol is the escape symbol, decode the next
                // byte using the escape model and output the result.
                let escapeCount = rangeDecoder.decode(total: escapeModel.total)
                let escapedByte = escapeModel.symbol(forCumulativeFrequency: escapeCount)
                let escapeRange = escapeModel.frequencyRange(for: escapedByte)
                rangeDecoder.remove(
                    cumulativeFrequency: escapeRange.cumulative,
                    frequency: escapeRange.frequency,
                    total: escapeModel.total,
                    input: &reader
                )
                escapeModel.incrementFrequency(of: escapedByte)
                dst[outputCount] = UInt8(escapedByte)
                outputCount &+= 1
            } else if code == matchCode {
                // If the decoded symbol is the match symbol, decode the
                // back-reference offset and length from the appropriate models
                // and output the bytes.
                let offsetCount = rangeDecoder.decode(total: offsetModel.total)
                let offset = offsetModel.symbol(forCumulativeFrequency: offsetCount)
                let offsetRange = offsetModel.frequencyRange(for: offset)
                rangeDecoder.remove(
                    cumulativeFrequency: offsetRange.cumulative,
                    frequency: offsetRange.frequency,
                    total: offsetModel.total,
                    input: &reader
                )
                offsetModel.incrementFrequency(of: offset)

                let lengthCount = rangeDecoder.decode(total: lengthModel.total)
                let lengthSymbol = lengthModel.symbol(forCumulativeFrequency: lengthCount)
                let lengthRange = lengthModel.frequencyRange(for: lengthSymbol)
                rangeDecoder.remove(
                    cumulativeFrequency: lengthRange.cumulative,
                    frequency: lengthRange.frequency,
                    total: lengthModel.total,
                    input: &reader
                )
                lengthModel.incrementFrequency(of: lengthSymbol)

                // Restore the 1-based offset from the 0-based encoded value.
                let matchOffset = offset + 1
                let matchLength = lengthSymbol + minMatchLength

                let startIndex = outputCount - matchOffset
                guard startIndex >= 0 else {
                    preconditionFailure("Invalid match offset")
                }
                guard matchLength <= size - outputCount else {
                    preconditionFailure("Invalid match length")
                }

                for i in 0..<matchLength {
                    dst[outputCount] = dst[startIndex + i]
                    outputCount &+= 1
                }
            } else {
                preconditionFailure("Invalid symbol code: \(code)")
            }
        }
    }

    /// A helper structure that reads 7-bit encoded bytes from a stream and reconstructs full 8-bit bytes.
    struct Bit7Reader: ~Copyable {
        /// The input data stream.
        var input: UnsafeRawBufferPointer

        /// An internal buffer to hold pending bits.
        var buffer: UInt16 = 0

        /// The number of valid bits currently in `buffer`.
        var bitCount: Int = 0

        /// Initializes a new reader with the given input buffer.
        init(input: UnsafeRawBufferPointer) {
            self.input = input
        }

        /// Reads the next 8-bit byte from the stream.
        ///
        /// - Returns: The next decoded 8-bit byte, or `nil` if the end of the
        ///   stream is reached and not enough bits are available.
        mutating func nextByte() -> UInt8? {
            while bitCount < 8 {
                guard let byte = input.first else {
                    return nil
                }
                input = UnsafeRawBufferPointer(rebasing: input.dropFirst())
                buffer |= UInt16(byte & 0x7F) &<< bitCount
                bitCount &+= 7
            }
            let result = UInt8(buffer & 0xFF)
            buffer >>= 8
            bitCount &-= 8
            return result
        }
    }

    /// A reverse range coder used to decode symbols from a compressed stream.
    ///
    /// Range coding allows us to represent symbols using fractional bits and to
    /// do so adaptively so that we achieve good compression ratios for
    /// arbitrary protos instead of trying to build static tables that may only
    /// be optimal for some specific subset.
    struct RangeDecoder: ~Copyable {
        /// The lower bound of the current range.
        private var low: UInt32 = 0

        /// The size of the current range.
        ///
        /// This is not a valid size (since we reserve the MSB for future use).
        private var size: UInt32 = 0xFFFF_FFFF

        /// The current code value being decoded.
        private var code: UInt32 = 0

        /// Initializes a new range decoder and preloads the first 4 bytes of code.
        init(input: inout Bit7Reader) {
            for _ in 0..<4 {
                guard let byte = input.nextByte() else {
                    preconditionFailure("truncated compressed data")
                }
                code = (code &<< 8) | UInt32(byte)
            }
        }

        /// Decodes the next symbol's cumulative frequency.
        ///
        /// - Parameter total: The total frequency of all symbols in the model.
        /// - Returns: The cumulative frequency of the decoded symbol.
        mutating func decode(total: UInt32) -> UInt32 {
            code / (size / total)
        }

        /// Removes the effects of the decoded symbol from the range coder
        /// state.
        ///
        /// - Parameters:
        ///   - cumulativeFrequency: The cumulative frequency of the decoded
        ///     symbol.
        ///   - frequency: The individual frequency of the decoded symbol.
        ///   - total: The total frequency of all symbols in the model.
        ///   - input: The bit reader supplying compressed bytes.
        mutating func remove(
            cumulativeFrequency: UInt32,
            frequency: UInt32,
            total: UInt32,
            input: inout Bit7Reader
        ) {
            let r = size / total
            assert(r > 0)

            low &+= cumulativeFrequency &* r
            code &-= cumulativeFrequency &* r
            size = frequency &* r

            // Renormalization: If the top 8 bits of 'low' and 'low + size' are
            // identical, they are fixed. We shift them out and read a new byte.
            while (low & 0xFF00_0000) == ((low &+ size) & 0xFF00_0000) {
                low &<<= 8
                size &<<= 8
                guard let byte = input.nextByte() else {
                    preconditionFailure("truncated compressed data")
                }
                code = (code &<< 8) | UInt32(byte)
            }

            // Underflow prevention: If 'size' becomes too small but the top
            // bits didn't match, we force a shift to maintain precision for
            // division.
            while size < 0x10000 {
                low &<<= 8
                guard let byte = input.nextByte() else {
                    preconditionFailure("truncated compressed data")
                }
                code = (code &<< 8) | UInt32(byte)
                size = 0 &- low
            }
        }
    }
}
