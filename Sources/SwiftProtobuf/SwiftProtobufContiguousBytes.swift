// Sources/SwiftProtobuf/SwiftProtobufContiguousBytes.swift
//
// Copyright (c) 2022 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Conformance to this protocol gives users a way to provide their own "bag of bytes" types to be used for
/// serialization and deserialization of protobufs. It provides a general interface for bytes since the Swift Standard
/// Library currently does not provide such a protocol.
///
/// By conforming your own types to this protocol, you will be able to pass instances of said types directly to
/// ``Message``'s deserialisation methods (i.e. `init(contiguousBytes:)` for binary format and `init(jsonUTF8Bytes:)`
/// for JSON).
public protocol SwiftProtobufContiguousBytes {
    /// An initializer for a bag of bytes type.
    ///
    /// - Parameters:
    ///   - repeating: the byte value to be repeated.
    ///   - count: the number of times to repeat the byte value.
    init(repeating: UInt8, count: Int)

    /// An initializer for a bag of bytes type, given a sequence of bytes.
    ///
    /// - Parameters:
    ///   - sequence: a sequence of UInt8 from which the bag of bytes should be constructed.
    init<S: Sequence>(_ sequence: S) where S.Element == UInt8

    /// Creates an instance by taking ownership of a `malloc`-allocated buffer whose valid serialized payload occupies
    /// `buffer[startOffset..<buffer.count]`.
    ///
    /// This optional hook enables single-pass backwards binary serialization to transfer heap-spilled buffers without
    /// copying or shifting bytes for external conformers (such as `ByteBuffer`-backed types). `SwiftProtobuf` handles
    /// `Foundation.Data` buffer adoption internally during serialization.
    ///
    /// - Parameters:
    ///   - buffer: A raw buffer whose `baseAddress` (when non-`nil`) was allocated by the C standard library's `malloc`
    ///     family and must be released with `free(buffer.baseAddress!)`. If `buffer.baseAddress` is `nil`,
    ///     `buffer.count` must be `0`.
    ///   - startOffset: The byte offset within `buffer` where the valid payload begins. Must satisfy
    ///     `0 <= startOffset && startOffset <= buffer.count`.
    ///
    /// - Note: Ownership contract:
    ///   - If this initializer succeeds (returns a non-`nil` instance), it takes exclusive ownership of `buffer` and is
    ///     responsible for eventually freeing `buffer.baseAddress` via C `free` (including when
    ///     `startOffset == buffer.count`). The caller must not read, write, or free `buffer` afterward.
    ///   - If this initializer returns `nil`, ownership remains with the caller, which will copy
    ///     `buffer[startOffset..<buffer.count]` via ``init(_:)`` and free `buffer` itself.
    ///
    /// A default implementation is provided that always returns `nil`.
    init?(
        takingOwnershipOfMallocBuffer buffer: UnsafeMutableRawBufferPointer,
        startOffset: Int
    )

    /// The number of bytes in the bag of bytes.
    var count: Int { get }

    /// Calls the given closure with the contents of underlying storage.
    ///
    /// - note: Calling `withUnsafeBytes` multiple times does not guarantee that the same buffer pointer will be passed
    ///   in every time.
    /// - warning: The buffer argument to the body should not be stored or used outside of the lifetime of the call to
    ///   the closure.
    func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R

    /// Calls the given closure with the contents of underlying storage.
    ///
    /// - note: Calling `withUnsafeBytes` multiple times does not guarantee that the same buffer pointer will be passed
    ///   in every time.
    /// - warning: The buffer argument to the body should not be stored or used outside of the lifetime of the call to
    ///   the closure.
    mutating func withUnsafeMutableBytes<R>(_ body: (UnsafeMutableRawBufferPointer) throws -> R) rethrows -> R
}

extension SwiftProtobufContiguousBytes {
    public init?(
        takingOwnershipOfMallocBuffer buffer: UnsafeMutableRawBufferPointer,
        startOffset: Int
    ) {
        return nil
    }
}

extension Array: SwiftProtobufContiguousBytes where Array.Element == UInt8 {}

extension Data: SwiftProtobufContiguousBytes {}
