// Sources/SwiftProtobuf/Message+BinaryAdditions.swift - Per-type binary coding
//
// Copyright (c) 2014 - 2016 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Extensions to ``Message`` to provide binary coding and decoding.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Binary encoding and decoding methods for messages.
extension Message {
    /// Returns a ``SwiftProtobufContiguousBytes`` instance containing the Protocol Buffer binary
    /// format serialization of the message.
    ///
    /// - Parameters:
    ///   - options: The ``BinaryEncodingOptions`` to use.
    /// - Returns: A ``SwiftProtobufContiguousBytes`` instance containing the binary serialization
    /// of the message.
    ///
    /// - Throws: ``SwiftProtobufError`` or ``BinaryEncodingError`` if encoding fails.
    public func serializedBytes<Bytes: SwiftProtobufContiguousBytes>(
        options: BinaryEncodingOptions = BinaryEncodingOptions()
    ) throws -> Bytes {
        try storageForRuntime.serializedBytes(options: options)
    }

    /// Returns a ``SwiftProtobufContiguousBytes`` instance containing the Protocol Buffer binary
    /// format serialization of the message.
    ///
    /// - Parameters:
    ///   - partial: If `false` (the default), this method will verify that all required
    ///     fields are present while encoding. If any are missing, this method throws
    ///     ``BinaryEncodingError/missingRequiredFields``.
    ///   - options: The ``BinaryEncodingOptions`` to use.
    /// - Returns: A ``SwiftProtobufContiguousBytes`` instance containing the binary serialization
    /// of the message.
    ///
    /// - Throws: ``SwiftProtobufError`` or ``BinaryEncodingError`` if encoding fails.
    @available(*, deprecated, message: "Use serializedBytes(options:) with options.allowPartial instead")
    public func serializedBytes<Bytes: SwiftProtobufContiguousBytes>(
        partial: Bool,
        options: BinaryEncodingOptions = BinaryEncodingOptions()
    ) throws -> Bytes {
        var options = options
        options.allowPartial = partial
        return try serializedBytes(options: options)
    }

    /// Creates a new message by decoding the given ``SwiftProtobufContiguousBytes`` value
    /// containing a serialized message in Protocol Buffer binary format.
    ///
    /// - Parameters:
    ///   - bytes: The binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @inlinable
    public init<Bytes: SwiftProtobufContiguousBytes>(
        serializedBytes bytes: Bytes,
        extensions: (any ExtensionMap)? = nil,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        self.init()
        try bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            try _decode(rawBuffer: body, extensions: extensions, options: options, isNewInstance: true)
        }
    }

    /// Creates a new message by decoding the given ``SwiftProtobufContiguousBytes`` value
    /// containing a serialized message in Protocol Buffer binary format.
    ///
    /// - Parameters:
    ///   - bytes: The binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will verify that all required
    ///     fields are present while decoding. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @available(
        *,
        deprecated,
        message: "Use init(serializedBytes:extensions:options:) with options.allowPartial instead"
    )
    @inlinable
    public init<Bytes: SwiftProtobufContiguousBytes>(
        serializedBytes bytes: Bytes,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        var options = options
        options.allowPartial = partial
        try self.init(serializedBytes: bytes, extensions: extensions, options: options)
    }

    /// Creates a new message by decoding the bytes provided by a `RawSpan`
    /// containing a serialized message in Protocol Buffer binary format.
    ///
    /// - Parameters:
    ///   - bytes: The `RawSpan` of binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @inlinable
    @available(macOS 10.14.4, iOS 12.2, watchOS 5.2, tvOS 12.2, visionOS 1.0, *)
    public init(
        serializedBytes bytes: RawSpan,
        extensions: (any ExtensionMap)? = nil,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        self.init()
        try bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            try _decode(rawBuffer: body, extensions: extensions, options: options, isNewInstance: true)
        }
    }

    /// Creates a new message by decoding the bytes provided by a `RawSpan`
    /// containing a serialized message in Protocol Buffer binary format.
    ///
    /// - Parameters:
    ///   - bytes: The `RawSpan` of binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will verify that all required
    ///     fields are present while decoding. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @available(
        *,
        deprecated,
        message: "Use init(serializedBytes:extensions:options:) with options.allowPartial instead"
    )
    @inlinable
    @available(macOS 10.14.4, iOS 12.2, watchOS 5.2, tvOS 12.2, visionOS 1.0, *)
    public init(
        serializedBytes bytes: RawSpan,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        self.init()
        var options = options
        options.allowPartial = partial
        try bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            try _decode(rawBuffer: body, extensions: extensions, options: options, isNewInstance: true)
        }
    }

    /// Updates the message by decoding the given ``SwiftProtobufContiguousBytes`` value
    /// containing a serialized message in Protocol Buffer binary format into the
    /// receiver.
    ///
    /// - Note: If this method throws an error, the message may still have been
    ///   partially mutated by the binary data that was decoded before the error
    ///   occurred.
    ///
    /// - Parameters:
    ///   - bytes: The binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @inlinable
    public mutating func merge<Bytes: SwiftProtobufContiguousBytes>(
        serializedBytes bytes: Bytes,
        extensions: (any ExtensionMap)? = nil,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        try bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            try _decode(rawBuffer: body, extensions: extensions, options: options, isNewInstance: false)
        }
    }

    /// Updates the message by decoding the given ``SwiftProtobufContiguousBytes`` value
    /// containing a serialized message in Protocol Buffer binary format into the
    /// receiver.
    ///
    /// - Note: If this method throws an error, the message may still have been
    ///   partially mutated by the binary data that was decoded before the error
    ///   occurred.
    ///
    /// - Parameters:
    ///   - bytes: The binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will verify that all required
    ///     fields are present while decoding. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @available(
        *,
        deprecated,
        message: "Use merge(serializedBytes:extensions:options:) with options.allowPartial instead"
    )
    @inlinable
    public mutating func merge<Bytes: SwiftProtobufContiguousBytes>(
        serializedBytes bytes: Bytes,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        var options = options
        options.allowPartial = partial
        try merge(serializedBytes: bytes, extensions: extensions, options: options)
    }

    /// Updates the message by decoding the bytes provided by a `RawSpan` containing
    /// a serialized message in Protocol Buffer binary format into the receiver.
    ///
    /// - Note: If this method throws an error, the message may still have been
    ///   partially mutated by the binary data that was decoded before the error
    ///   occurred.
    ///
    /// - Parameters:
    ///   - bytes: The `RawSpan` of binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @inlinable
    @available(macOS 10.14.4, iOS 12.2, watchOS 5.2, tvOS 12.2, visionOS 1.0, *)
    public mutating func merge(
        serializedBytes bytes: RawSpan,
        extensions: (any ExtensionMap)? = nil,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        try bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            try _decode(rawBuffer: body, extensions: extensions, options: options, isNewInstance: false)
        }
    }

    /// Updates the message by decoding the bytes provided by a `RawSpan` containing
    /// a serialized message in Protocol Buffer binary format into the receiver.
    ///
    /// - Note: If this method throws an error, the message may still have been
    ///   partially mutated by the binary data that was decoded before the error
    ///   occurred.
    ///
    /// - Parameters:
    ///   - bytes: The `RawSpan` of binary-encoded message data to decode.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will verify that all required
    ///     fields are present while decoding. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Throws: ``BinaryDecodingError`` if decoding fails.
    @available(
        *,
        deprecated,
        message: "Use merge(serializedBytes:extensions:options:) with options.allowPartial instead"
    )
    @inlinable
    @available(macOS 10.14.4, iOS 12.2, watchOS 5.2, tvOS 12.2, visionOS 1.0, *)
    public mutating func merge(
        serializedBytes bytes: RawSpan,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        var options = options
        options.allowPartial = partial
        try merge(serializedBytes: bytes, extensions: extensions, options: options)
    }

    @usableFromInline
    mutating func _decode(
        rawBuffer body: UnsafeRawBufferPointer,
        extensions: (any ExtensionMap)?,
        options: BinaryDecodingOptions,
        isNewInstance: Bool
    ) throws {
        if isNewInstance && body.isEmpty {
            if !options.allowPartial && !storageForRuntime.isMessageInitializedShallow {
                throw BinaryDecodingError.missingRequiredFields
            }
            return
        }
        _protobuf_ensureUniqueStorage(accessToken: MessageStorageToken())
        try storageForRuntime.merge(
            byReadingFrom: body,
            extensions: extensions,
            options: options,
            target: isNewInstance ? .newInstance : .existingInstance
        )
    }
}
