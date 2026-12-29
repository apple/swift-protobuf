// Sources/SwiftProtobuf/BinaryDelimited.swift - Delimited support
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Helpers to read/write message with a length prefix.
///
// -----------------------------------------------------------------------------

#if !os(WASI) && BinaryDelimitedStreams
import Foundation
#endif

/// Helper methods for reading/writing messages with a length prefix.
public enum BinaryDelimited {
    /// Additional errors for delimited message handing.
    public enum Error: Swift.Error {
        /// If a read/write to the stream fails, but the stream's `streamError` is nil,
        /// this error will be throw instead since the stream didn't provide anything
        /// more specific. A common cause for this can be failing to open the stream
        /// before trying to read/write to it.
        case unknownStreamError

        /// While reading/writing to the stream, less than the expected bytes was
        /// read/written.
        case truncated
    }

    #if !os(WASI) && BinaryDelimitedStreams
    /// Serialize a single size-delimited message to the given stream. Delimited
    /// format allows a single file or stream to contain multiple messages,
    /// whereas normally writing multiple non-delimited messages to the same
    /// stream would cause them to be merged. A delimited message is a varint
    /// encoding the message size followed by a message of exactly that size.
    ///
    /// - Parameters:
    ///   - message: The message to be written.
    ///   - stream: The `OutputStream` to write the message to.  The stream is
    ///     is assumed to be ready to be written to.
    ///   - partial: If `false` (the default), this method will check
    ///     ``Message/isInitialized-6abgi`` before encoding to verify that all required
    ///     fields are present. If any are missing, this method throws
    ///     ``BinaryEncodingError/missingRequiredFields``.
    /// - Throws: ``BinaryDelimited/Error`` if encoding fails or some writing errors occur; or the
    /// underlying `OutputStream.streamError` for a stream error.
    public static func serialize(
        message: any Message,
        to stream: OutputStream,
        partial: Bool = false
    ) throws {
        // TODO: Revisit to avoid the extra buffering when encoding is streamed in general.
        let serialized: [UInt8] = try message.serializedBytes(partial: partial)
        let totalSize = Varint.encodedSize(of: UInt64(serialized.count)) + serialized.count
        var bytes: [UInt8] = Array(repeating: 0, count: totalSize)
        bytes.withUnsafeMutableBytes { (body: UnsafeMutableRawBufferPointer) in
            var encoder = BinaryEncoder(forWritingInto: body)
            encoder.putBytesValue(value: serialized)
        }

        var totalWritten: Int = 0
        var writeError = false
        bytes.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
            if let baseAddress = body.baseAddress, body.count > 0 {
                // This assumingMemoryBound is technically unsafe, but without SR-11078
                // (https://bugs.swift.org/browse/SR-11087) we don't have another option.
                // It should be "safe enough".
                let pointer = baseAddress.assumingMemoryBound(to: UInt8.self)
                // A stream can accept fewer bytes than requested, so keep writing until
                // everything is written or the stream stops accepting data.
                while totalWritten < totalSize {
                    let written = stream.write(
                        pointer.advanced(by: totalWritten),
                        maxLength: totalSize - totalWritten
                    )
                    if written <= 0 {
                        writeError = (written == -1)
                        break
                    }
                    totalWritten += written
                }
            }
        }

        if totalWritten != totalSize {
            if writeError {
                if let streamError = stream.streamError {
                    throw streamError
                }
                throw BinaryDelimited.Error.unknownStreamError
            }
            throw BinaryDelimited.Error.truncated
        }
    }

    /// Reads a single size-delimited message from the given stream. Delimited
    /// format allows a single file or stream to contain multiple messages,
    /// whereas normally parsing consumes the entire input. A delimited message
    /// is a varint encoding the message size followed by a message of exactly
    /// exactly that size.
    ///
    /// - Parameters:
    ///   - messageType: The type of message to read.
    ///   - stream: The `InputStream` to read the data from.  The stream is assumed
    ///     to be ready to read from.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will check
    ///     ``Message/isInitialized-6abgi`` after decoding to verify that all required
    ///     fields are present. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The ``BinaryDecodingOptions`` to use.
    /// - Returns: The message read.
    /// - Throws: ``BinaryDelimited/Error`` or ``SwiftProtobufError`` if decoding fails,
    /// some reading errors; or the underlying `InputStream.streamError` for a stream error.
    public static func parse<M: Message>(
        messageType: M.Type,
        from stream: InputStream,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool = false,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws -> M {
        var message = M()
        try merge(
            into: &message,
            from: stream,
            extensions: extensions,
            partial: partial,
            options: options
        )
        return message
    }

    /// Updates the message by reading a single size-delimited message from
    /// the given stream. Delimited format allows a single file or stream to
    /// contain multiple messages, whereas normally parsing consumes the entire
    /// input. A delimited message is a varint encoding the message size
    /// followed by a message of exactly that size.
    ///
    /// - Note: If this method throws an error, the message may still have been
    ///   partially mutated by the binary data that was decoded before the error
    ///   occurred.
    ///
    /// - Parameters:
    ///   - message: The message to merge the data into.
    ///   - stream: The `InputStream` to read the data from.  The stream is assumed
    ///     to be ready to read from.
    ///   - extensions: An ``ExtensionMap`` used to look up and decode any
    ///     extensions in this message or messages nested within this message's
    ///     fields.
    ///   - partial: If `false` (the default), this method will check
    ///     ``Message/isInitialized-6abgi`` after decoding to verify that all required
    ///     fields are present. If any are missing, this method throws
    ///     ``BinaryDecodingError/missingRequiredFields``.
    ///   - options: The BinaryDecodingOptions to use.
    /// - Throws: ``BinaryDelimited/Error`` or ``SwiftProtobufError`` if decoding fails,
    /// and for some reading errors; or the underlying `InputStream.streamError` for a stream error.
    public static func merge<M: Message>(
        into message: inout M,
        from stream: InputStream,
        extensions: (any ExtensionMap)? = nil,
        partial: Bool = false,
        options: BinaryDecodingOptions = BinaryDecodingOptions()
    ) throws {
        let unsignedLength = try decodeVarint(stream)
        if unsignedLength == 0 {
            // The message was all defaults, nothing to actually read, but any
            // required fields still need to be checked.
            if !partial && !message.isInitialized {
                throw BinaryDecodingError.missingRequiredFields
            }
            return
        }
        guard unsignedLength <= 0x7fff_ffff else {
            // Adding a new case is a breaking change, reuse malformedProtobuf.
            throw BinaryDecodingError.malformedProtobuf
        }
        let length = Int(unsignedLength)

        // TODO: Consider doing a version with getBuffer:length: if the InputStream
        // support it and thus avoiding this local copy.

        // Even though the buffer grows incrementally as bytes arrive, things can
        // still hard fail if there isn't enough memory to hold the full message
        // for parsing.
        let initialBufferSize = 64 * 1024
        let maxReadSize = 16 * 1024 * 1024
        var capacity = min(length, initialBufferSize)
        var buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }

        var totalRead = 0
        while totalRead < length {
            if totalRead == capacity {
                // Probe 1 byte before growing so a stream that hits EOF or errors
                // right on a capacity boundary does not allocate a larger buffer.
                var nextByte: UInt8 = 0
                let probeRead = withUnsafeMutablePointer(to: &nextByte) {
                    stream.read($0, maxLength: 1)
                }
                if probeRead < 0 {
                    if let streamError = stream.streamError {
                        throw streamError
                    }
                    throw BinaryDelimited.Error.unknownStreamError
                }
                if probeRead == 0 {
                    // Hit the end of the stream
                    throw BinaryDelimited.Error.truncated
                }
                precondition(probeRead == 1, "InputStream.read returned more bytes than requested")

                let remaining = length - capacity
                let newCapacity = capacity + min(remaining, capacity)
                let newBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: newCapacity)
                newBuffer.initialize(from: buffer, count: totalRead)
                newBuffer.advanced(by: totalRead).initialize(to: nextByte)
                buffer.deallocate()
                buffer = newBuffer
                capacity = newCapacity
                totalRead += 1
                continue
            }
            let maxLength = min(capacity - totalRead, maxReadSize)
            let bytesRead = stream.read(buffer.advanced(by: totalRead), maxLength: maxLength)
            if bytesRead < 0 {
                if let streamError = stream.streamError {
                    throw streamError
                }
                throw BinaryDelimited.Error.unknownStreamError
            }
            if bytesRead == 0 {
                // Hit the end of the stream
                throw BinaryDelimited.Error.truncated
            }
            precondition(bytesRead <= maxLength, "InputStream.read returned more bytes than requested")
            totalRead += bytesRead
        }

        try message._merge(
            rawBuffer: UnsafeRawBufferPointer(start: buffer, count: length),
            extensions: extensions,
            partial: partial,
            options: options
        )
    }
    #endif  // !os(WASI)
}

#if !os(WASI) && BinaryDelimitedStreams
// TODO: This should go away when encoding/decoding are more stream based
// as that should provide a more direct way to do this. This is basically
// a rewrite of BinaryDecoder.decodeVarint().
internal func decodeVarint(_ stream: InputStream) throws -> UInt64 {
    func nextByte() throws -> UInt8? {
        var byte: UInt8 = 0
        let bytesRead = withUnsafeMutablePointer(to: &byte) {
            stream.read($0, maxLength: 1)
        }
        switch bytesRead {
        case 1:
            return byte
        case 0:
            return nil
        default:
            precondition(bytesRead == -1)
            if let streamError = stream.streamError {
                throw streamError
            }
            throw BinaryDelimited.Error.unknownStreamError
        }
    }

    var value: UInt64 = 0
    var shift: UInt64 = 0
    while true {
        guard let c = try nextByte() else {
            if shift == 0 {
                throw SwiftProtobufError.BinaryStreamDecoding.noBytesAvailable()
            }
            throw BinaryDelimited.Error.truncated
        }
        value |= UInt64(c & 0x7f) << shift
        if c & 0x80 == 0 {
            return value
        }
        shift += 7
        if shift > 63 {
            throw BinaryDecodingError.malformedProtobuf
        }
    }
}
#endif  // !os(WASI)
