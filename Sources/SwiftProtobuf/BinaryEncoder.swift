// Sources/SwiftProtobuf/BinaryEncoder.swift - Binary encoding support
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Core support for single-pass backwards protobuf binary encoding.
///
// -----------------------------------------------------------------------------

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(Bionic)
import Bionic
#elseif canImport(WASILibc)
import WASILibc
#elseif os(Windows)
import CRT
#elseif !hasFeature(Embedded)
#error("Unable to identify your C library")
#endif

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Backwards-growing encoder for the Protocol Buffers binary wire format.
///
/// Bytes are written from the end of the active buffer (`limit`) toward the beginning (`base`), allowing
/// length-delimited prefixes (submessages, map entries, packed fields, MessageSet items, and length-delimited
/// envelopes) to be computed directly from bytes already emitted in a single pass without a separate sizing traversal.
internal struct BinaryEncoder: ~Copyable {
    /// Maximum serialized message size in bytes (strictly less than `0x7fff_ffff`, matching the 2 GiB protobuf limit
    /// enforced by upstream C++).
    private static let maxEncodedSize = 0x7fff_fffe

    /// Maximum total size for a length-delimited message (payload + up to 5-byte varint prefix). On 64-bit platforms
    /// this permits payloads right up to `maxEncodedSize` (matching `serializedBytes()`); on 32-bit platforms it
    /// remains capped at `maxEncodedSize` to prevent signed `Int` overflow.
    #if _pointerBitWidth(_64)
    private static let maxDelimitedEncodedSize = maxEncodedSize + 5
    #else
    private static let maxDelimitedEncodedSize = maxEncodedSize
    #endif

    /// Minimum heap allocation size when spilling out of the initial caller-provided scratch buffer.
    private static let initialHeapCapacity = 1024

    /// Extra headroom added when a single large write jumps past `2 * currentCapacity`, preventing immediately
    /// enclosing field tags, length prefixes, and delimited headers from triggering a second 2x reallocation and full
    /// copy.
    private static let growHeadroom = 64

    private var base: UnsafeMutableRawPointer
    private var limit: UnsafeMutableRawPointer
    /// Current write cursor. Invariant: `base <= ptr <= limit`.
    private var ptr: UnsafeMutableRawPointer
    /// `false` while writing into the caller-provided scratch buffer, `true` after spilling to the heap.
    private var ownsBuffer: Bool

    /// Creates an encoder that starts by writing backwards from the end of `buffer`.
    ///
    /// If more space is needed than `buffer` provides, the encoder automatically spills to a heap-allocated buffer that
    /// is freed in `deinit`.
    init(forWritingInto buffer: UnsafeMutableRawBufferPointer) {
        if let baseAddress = buffer.baseAddress {
            self.base = baseAddress
            self.limit = baseAddress + buffer.count
        } else {
            let sentinel = UnsafeMutableRawPointer(bitPattern: 1)!
            self.base = sentinel
            self.limit = sentinel
        }
        self.ptr = self.limit
        self.ownsBuffer = false
    }

    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android) || canImport(Bionic) || canImport(WASILibc) || os(Windows)
    /// Whether heap-spilled buffers are allocated via C `malloc` and eligible for zero-copy ownership transfer via
    /// `SwiftProtobufContiguousBytes.init?(takingOwnershipOfMallocBuffer:startOffset:)`.
    private static let usesMallocHeapBuffers = true

    private static func allocateHeapBuffer(byteCount: Int) -> UnsafeMutableRawPointer {
        guard let pointer = malloc(byteCount) else {
            fatalError("Failed to allocate BinaryEncoder buffer")
        }
        return pointer
    }

    private static func deallocateHeapBuffer(_ pointer: UnsafeMutableRawPointer) {
        free(pointer)
    }
    #else
    private static let usesMallocHeapBuffers = false

    private static func allocateHeapBuffer(byteCount: Int) -> UnsafeMutableRawPointer {
        UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 1)
    }

    private static func deallocateHeapBuffer(_ pointer: UnsafeMutableRawPointer) {
        pointer.deallocate()
    }
    #endif

    deinit {
        if ownsBuffer {
            Self.deallocateHeapBuffer(base)
        }
    }

    /// The number of bytes encoded so far.
    var usedCount: Int {
        ptr.distance(to: limit)
    }

    /// The number of unused bytes remaining before the current write cursor.
    var available: Int {
        base.distance(to: ptr)
    }

    /// A view of the encoded bytes written so far, in wire order.
    var bytes: UnsafeRawBufferPointer {
        let count = usedCount
        return UnsafeRawBufferPointer(start: count > 0 ? ptr : nil, count: count)
    }

    /// The full `malloc`-allocated heap buffer and the start offset of the valid encoded payload, or `nil` if the
    /// encoder is still writing into the caller-provided scratch buffer (or if heap buffers are not backed by C
    /// `malloc`).
    var ownedMallocBuffer: (buffer: UnsafeMutableRawBufferPointer, startOffset: Int)? {
        guard Self.usesMallocHeapBuffers && ownsBuffer else {
            return nil
        }
        let capacity = base.distance(to: limit)
        let startOffset = base.distance(to: ptr)
        return (UnsafeMutableRawBufferPointer(start: base, count: capacity), startOffset)
    }

    /// Relinquishes ownership of the heap buffer after another owner has adopted it, resetting the encoder to an empty
    /// non-owning state so `deinit` will not free the buffer.
    mutating func relinquishOwnedBuffer() {
        assert(ownsBuffer)
        let sentinel = UnsafeMutableRawPointer(bitPattern: 1)!
        base = sentinel
        limit = sentinel
        ptr = sentinel
        ownsBuffer = false
    }

    /// Ensures that at least `needed` bytes are available before `ptr`.
    @inline(__always)
    private mutating func ensureAvailable(_ needed: Int) throws {
        if available < needed {
            try grow(needed: needed)
        }
    }

    /// Spills to or grows the heap buffer so that at least `needed` additional bytes fit before `ptr`, enforcing the 2
    /// GiB protobuf serialized size limit.
    @inline(never)
    mutating func grow(needed: Int, maxSize: Int = Self.maxEncodedSize) throws {
        assert(needed >= 0)
        let used = usedCount
        let (newUsed, usedOverflow) = used.addingReportingOverflow(needed)
        if usedOverflow || newUsed > maxSize {
            // Adding a new error is a breaking change.
            throw BinaryEncodingError.missingRequiredFields
        }

        let (newUsedWithHeadroom, headroomOverflow) = newUsed.addingReportingOverflow(Self.growHeadroom)
        let minTarget =
            (headroomOverflow || newUsedWithHeadroom > maxSize)
            ? maxSize
            : newUsedWithHeadroom
        let currentCapacity = base.distance(to: limit)
        let (doubled, doubleOverflow) = currentCapacity.multipliedReportingOverflow(by: 2)
        let candidateCapacity =
            (doubleOverflow || doubled > maxSize)
            ? maxSize
            : max(Self.initialHeapCapacity, max(doubled, minTarget))
        let newCapacity = min(max(candidateCapacity, newUsed), maxSize)

        let newBase = Self.allocateHeapBuffer(byteCount: newCapacity)
        let newLimit = newBase + newCapacity
        let newPtr = newLimit - used
        if used > 0 {
            newPtr.copyMemory(from: ptr, byteCount: used)
        }
        if ownsBuffer {
            Self.deallocateHeapBuffer(base)
        }
        base = newBase
        limit = newLimit
        ptr = newPtr
        ownsBuffer = true
    }

    /// Prepends the current `usedCount` as a delimited message length varint.
    ///
    /// On 64-bit platforms this permits up to `maxEncodedSize + 5` total bytes so a delimited message whose payload is
    /// right at the 2 GiB cap (`0x7fff_fffe`) matches `serializedBytes()`. On 32-bit platforms the total remains capped
    /// at `maxEncodedSize` to prevent signed `Int` overflow.
    mutating func prependDelimitedLength() throws {
        let payloadLength = UInt64(usedCount)
        let prefixLength = Varint.encodedSize(of: payloadLength)
        if available < prefixLength {
            try grow(needed: prefixLength, maxSize: Self.maxDelimitedEncodedSize)
        }
        ptr -= prefixLength
        let endPtr = Self.writeVarIntForward(payloadLength, to: ptr)
        assert(endPtr == ptr + prefixLength)
    }

    /// Prepends raw bytes into the encoder buffer without a tag or length prefix.
    mutating func prependRawBytes(_ buffer: UnsafeRawBufferPointer) throws {
        let count = buffer.count
        guard count > 0, let baseAddress = buffer.baseAddress else { return }
        try ensureAvailable(count)
        ptr -= count
        ptr.copyMemory(from: baseAddress, byteCount: count)
    }

    /// Prepends the raw bytes of a `Data` buffer without a tag or length prefix.
    mutating func prependRawBytes(_ bytes: Data) throws {
        guard !bytes.isEmpty else { return }
        try bytes.withUnsafeBytes { rawBuffer in
            try prependRawBytes(rawBuffer)
        }
    }

    mutating func prependUnknown(data: Data) throws {
        try prependRawBytes(data)
    }

    @inline(__always)
    mutating func prependTag(fieldNumber: Int, wireFormat: WireFormat) throws {
        try prependTag(FieldTag(fieldNumber: fieldNumber, wireFormat: wireFormat))
    }

    @inline(__always)
    mutating func prependTag(_ tag: FieldTag) throws {
        try prependVarInt(value: UInt64(tag.rawValue))
    }

    @inline(__always)
    mutating func prependVarInt(value: UInt64) throws {
        if value < 0x80 && available >= 1 {
            ptr -= 1
            ptr.storeBytes(of: UInt8(truncatingIfNeeded: value), as: UInt8.self)
        } else {
            try prependVarIntSlow(value)
        }
    }

    @inline(__always)
    mutating func prependVarInt(value: Int64) throws {
        try prependVarInt(value: UInt64(bitPattern: value))
    }

    @inline(__always)
    mutating func prependVarInt(value: Int) throws {
        try prependVarInt(value: Int64(value))
    }

    @inline(__always)
    mutating func prependZigZagVarInt(value: Int64) throws {
        try prependVarInt(value: UInt64(zigZagEncoded: value))
    }

    /// Prepends a field tag followed by a varint value (or length-delimited byte count).
    ///
    /// Fuses the common 1-byte tag and 1-byte value case into a single `(rawTag | value) < 0x80` check, one 2-byte
    /// store, and one cold fallback.
    @inline(__always)
    internal mutating func prependFieldVarInt(tag: FieldTag, value: UInt64) throws {
        let rawTag = UInt64(tag.rawValue)
        if (rawTag | value) < 0x80 && available >= 2 {
            let pair = UInt16(truncatingIfNeeded: rawTag | (value << 8))
            ptr -= 2
            ptr.storeBytes(of: pair.littleEndian, as: UInt16.self)
        } else {
            try prependTagAndVarIntSlow(rawTag, value)
        }
    }

    @inline(__always)
    internal mutating func prependFieldVarInt(tag: FieldTag, value: Int) throws {
        try prependFieldVarInt(tag: tag, value: UInt64(bitPattern: Int64(value)))
    }

    @inline(__always)
    internal mutating func prependFieldVarInt(fieldNumber: Int, wireFormat: WireFormat, value: UInt64) throws {
        try prependFieldVarInt(tag: FieldTag(fieldNumber: fieldNumber, wireFormat: wireFormat), value: value)
    }

    @inline(__always)
    internal mutating func prependFieldVarInt(fieldNumber: Int, wireFormat: WireFormat, value: Int64) throws {
        try prependFieldVarInt(
            fieldNumber: fieldNumber,
            wireFormat: wireFormat,
            value: UInt64(bitPattern: value)
        )
    }

    @inline(__always)
    internal mutating func prependFieldVarInt(fieldNumber: Int, wireFormat: WireFormat, value: Int) throws {
        try prependFieldVarInt(
            fieldNumber: fieldNumber,
            wireFormat: wireFormat,
            value: UInt64(bitPattern: Int64(value))
        )
    }

    /// Outlined slow path for prepending a varint when `value >= 0x80` or `available < 1`.
    @inline(never)
    private mutating func prependVarIntSlow(_ value: UInt64) throws {
        let length = Varint.encodedSize(of: value)
        try ensureAvailable(length)
        ptr -= length
        let endPtr = Self.writeVarIntForward(value, to: ptr)
        assert(endPtr == ptr + length)
    }

    /// Outlined slow path for prepending a tag and varint when either is multi-byte or space is insufficient.
    @inline(never)
    private mutating func prependTagAndVarIntSlow(_ rawTag: UInt64, _ value: UInt64) throws {
        let tagLength = Varint.encodedSize(of: rawTag)
        let valueLength = Varint.encodedSize(of: value)
        let totalLength = tagLength + valueLength
        try ensureAvailable(totalLength)
        ptr -= totalLength
        let valuePtr: UnsafeMutableRawPointer
        if rawTag < 0x80 {
            ptr.storeBytes(of: UInt8(truncatingIfNeeded: rawTag), as: UInt8.self)
            valuePtr = ptr + 1
        } else {
            valuePtr = Self.writeVarIntForward(rawTag, to: ptr)
        }
        let endPtr: UnsafeMutableRawPointer
        if value < 0x80 {
            valuePtr.storeBytes(of: UInt8(truncatingIfNeeded: value), as: UInt8.self)
            endPtr = valuePtr + 1
        } else {
            endPtr = Self.writeVarIntForward(value, to: valuePtr)
        }
        assert(endPtr == ptr + totalLength)
    }

    /// Writes `value` forward as a varint starting at `pointer`, encoding two 7-bit groups per iteration, and returns
    /// the pointer immediately after the last written byte.
    @inline(never)
    private static func writeVarIntForward(
        _ value: UInt64,
        to pointer: UnsafeMutableRawPointer
    ) -> UnsafeMutableRawPointer {
        var v = value
        var p = pointer
        while v >= 0x4000 {
            let pair = UInt16(truncatingIfNeeded: (v & 0x7f) | ((v & 0x3f80) << 1) | 0x8080)
            p.storeBytes(of: pair.littleEndian, as: UInt16.self)
            p += 2
            v >>= 14
        }
        if v >= 0x80 {
            let pair = UInt16(truncatingIfNeeded: (v & 0x7f) | ((v & 0x3f80) << 1) | 0x0080)
            p.storeBytes(of: pair.littleEndian, as: UInt16.self)
            return p + 2
        }
        p.storeBytes(of: UInt8(truncatingIfNeeded: v), as: UInt8.self)
        return p + 1
    }

    @inline(__always)
    mutating func prependFixedUInt32(value: UInt32) throws {
        try ensureAvailable(4)
        ptr -= 4
        ptr.storeBytes(of: value.littleEndian, as: UInt32.self)
    }

    @inline(__always)
    mutating func prependFixedUInt64(value: UInt64) throws {
        try ensureAvailable(8)
        ptr -= 8
        ptr.storeBytes(of: value.littleEndian, as: UInt64.self)
    }
}

// Higher-level field serialization methods shared by `MessageStorage`, `RareStorage`, and
// `PresentFieldValue`.
extension BinaryEncoder {
    /// Serializes the field tag, length, and payload for a `bytes` field.
    @inline(__always)
    mutating func serializeBytesField(_ value: borrowing Data, for fieldNumber: Int) throws {
        try prependRawBytes(value)
        try prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: UInt64(value.count))
    }

    /// Serializes the field tag and 32-bit little-endian value for a singular or unpacked `fixed32`, `sfixed32`, or
    /// `float` field.
    mutating func serializeFixed32Field(_ value: UInt32, for fieldNumber: Int) throws {
        let rawTag = UInt64(FieldTag(fieldNumber: fieldNumber, wireFormat: .fixed32).rawValue)
        if rawTag < 0x80 && available >= 5 {
            ptr -= 5
            ptr.storeBytes(of: UInt8(truncatingIfNeeded: rawTag), as: UInt8.self)
            ptr.storeBytes(of: value.littleEndian, toByteOffset: 1, as: UInt32.self)
        } else {
            try prependFixedUInt32(value: value)
            try prependVarInt(value: rawTag)
        }
    }

    /// Serializes the field tag and 64-bit little-endian value for a singular or unpacked `fixed64`, `sfixed64`, or
    /// `double` field.
    mutating func serializeFixed64Field(_ value: UInt64, for fieldNumber: Int) throws {
        let rawTag = UInt64(FieldTag(fieldNumber: fieldNumber, wireFormat: .fixed64).rawValue)
        if rawTag < 0x80 && available >= 9 {
            ptr -= 9
            ptr.storeBytes(of: UInt8(truncatingIfNeeded: rawTag), as: UInt8.self)
            ptr.storeBytes(of: value.littleEndian, toByteOffset: 1, as: UInt64.self)
        } else {
            try prependFixedUInt64(value: value)
            try prependVarInt(value: rawTag)
        }
    }

    /// Serializes the field tag, length, and UTF-8 bytes for a `string` field.
    mutating func serializeStringField(_ value: borrowing String, for fieldNumber: Int) throws {
        let utf8 = value.utf8
        let count = try utf8.withContiguousStorageIfAvailable { utf8Buffer -> Int in
            try prependRawBytes(UnsafeRawBufferPointer(utf8Buffer))
            return utf8Buffer.count
        }
        if let count {
            try prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: UInt64(count))
        } else {
            let slowCount = utf8.count
            if slowCount > 0 {
                try ensureAvailable(slowCount)
                ptr -= slowCount
                var dst = ptr
                for byte in utf8 {
                    dst.storeBytes(of: byte, as: UInt8.self)
                    dst += 1
                }
            }
            try prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .lengthDelimited, value: UInt64(slowCount))
        }
    }

    /// Serializes the field tag and varint value for a singular or unpacked varint field.
    @inline(__always)
    mutating func serializeUInt64Field(_ value: UInt64, for fieldNumber: Int) throws {
        try prependFieldVarInt(fieldNumber: fieldNumber, wireFormat: .varint, value: value)
    }
}
