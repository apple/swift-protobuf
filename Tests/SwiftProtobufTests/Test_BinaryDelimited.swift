// Tests/SwiftProtobufTests/Test_BinaryDelimited.swift - Delimited message tests
//
// Copyright (c) 2014 - 2017 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

#if BinaryDelimitedStreams

import Foundation
import SwiftProtobuf
import XCTest

private func openInputStream(_ bytes: [UInt8]) -> InputStream {
    let istream = InputStream(data: Data(bytes))
    istream.open()
    return istream
}

private func encodeVarint(_ value: UInt64) -> [UInt8] {
    var remaining = value
    var bytes = [UInt8]()
    while remaining >= 0x80 {
        bytes.append(UInt8(remaining & 0x7f) | 0x80)
        remaining >>= 7
    }
    bytes.append(UInt8(remaining))
    return bytes
}

private struct TestStreamError: Error, Equatable {}

/// An `InputStream` that yields at most `maxBytesPerRead` bytes per `read` call and, once `failAfter` bytes have
/// been read, returns `failureResult` from every later `read` call.
private final class ChunkedInputStream: InputStream {
    // All stored properties have defaults and the class only adds a convenience
    // initializer, so it inherits `init(data:)`.
    private var sourceBytes: [UInt8] = []
    private var offset = 0
    private var maxBytesPerRead = Int.max
    private var failAfter = Int.max
    private var failureResult = 0
    private var reportedError: (any Error)?

    convenience init(
        bytes: [UInt8],
        maxBytesPerRead: Int = Int.max,
        failAfter: Int = Int.max,
        failureResult: Int = 0,
        streamError: (any Error)? = nil
    ) {
        self.init(data: Data())
        self.sourceBytes = bytes
        self.maxBytesPerRead = maxBytesPerRead
        self.failAfter = failAfter
        self.failureResult = failureResult
        self.reportedError = streamError
    }

    override func open() {}

    override func close() {}

    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        if offset >= failAfter {
            return failureResult
        }
        let remaining = min(sourceBytes.count - offset, failAfter - offset)
        if remaining <= 0 {
            return 0
        }
        let count = min(len, maxBytesPerRead, remaining)
        sourceBytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            UnsafeMutableRawPointer(buffer).copyMemory(
                from: base.advanced(by: offset),
                byteCount: count
            )
        }
        offset += count
        return count
    }

    override var hasBytesAvailable: Bool { offset < min(sourceBytes.count, failAfter) }

    override var streamError: (any Error)? { reportedError }
}

/// An `OutputStream` that accepts at most `maxBytesPerWrite` bytes per `write` call and, once `failAfter` bytes have
/// been written, returns `failureResult` from every later `write` call.
private final class ChunkedOutputStream: OutputStream {
    // These have defaults and the class only adds a convenience initializer, so it
    // inherits `init(toMemory:)`, which is `required` in swift-corelibs-foundation.
    private var maxBytesPerWrite = Int.max
    private var failAfter = Int.max
    private var failureResult = 0
    private var reportedError: (any Error)?
    private(set) var bytes: [UInt8] = []

    convenience init(
        maxBytesPerWrite: Int,
        failAfter: Int = Int.max,
        failureResult: Int = 0,
        streamError: (any Error)? = nil
    ) {
        self.init(toMemory: ())
        self.maxBytesPerWrite = maxBytesPerWrite
        self.failAfter = failAfter
        self.failureResult = failureResult
        self.reportedError = streamError
    }

    override func write(_ buffer: UnsafePointer<UInt8>, maxLength len: Int) -> Int {
        if bytes.count >= failAfter {
            return failureResult
        }
        let count = min(len, maxBytesPerWrite, failAfter - bytes.count)
        bytes.append(contentsOf: UnsafeBufferPointer(start: buffer, count: count))
        return count
    }

    override var hasSpaceAvailable: Bool { bytes.count < failAfter }

    override var streamError: (any Error)? { reportedError }
}

final class Test_BinaryDelimited: XCTestCase {

    /// Helper to assert the next message read matches and expected one.
    func assertParse<M: Message & Equatable>(expected: M, onStream istream: InputStream) {
        do {
            let msg = try BinaryDelimited.parse(
                messageType: M.self,
                from: istream
            )
            XCTAssertEqual(msg, expected)
        } catch let e {
            XCTFail("Unexpected failure: \(e)")
        }
    }

    /// Helper to assert we're at the end of the stream.
    ///
    /// `hasBytesAvailable` is documented as maybe returning True and a read
    /// has to happen to really know if ones at the end. This is especially
    /// true with file based streams.
    func assertParseFails(atEndOfStream istream: InputStream) {
        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
        ) { error in
            XCTAssertTrue(
                self.isSwiftProtobufErrorEqual(error as! SwiftProtobufError, .BinaryStreamDecoding.noBytesAvailable())
            )
        }
    }

    func assertParsing(failsWithTruncatedStream istream: InputStream) {
        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, BinaryDelimited.Error.truncated)
        }
    }

    func testNoData() {
        let istream = openInputStream([])

        assertParseFails(atEndOfStream: istream)
    }

    func testZeroLengthMessage() {
        let istream = openInputStream([0])

        assertParse(expected: SwiftProtoTesting_TestAllTypes(), onStream: istream)

        assertParseFails(atEndOfStream: istream)
    }

    func testNoDataForMessage() {
        let istream = openInputStream([0x96, 0x01])

        // Length will be read, then the no data for the message, so .truncated.
        assertParsing(failsWithTruncatedStream: istream)
    }

    func testNotEnoughDataForMessage() {
        let istream = openInputStream([0x96, 0x01, 0x01, 0x02, 0x03])

        // Length will be read, but not enought data, so .truncated
        assertParsing(failsWithTruncatedStream: istream)
    }

    func testTruncatedLength() {
        let istream = openInputStream([0x96])  // Needs something like `, 0x01`

        assertParsing(failsWithTruncatedStream: istream)
    }

    func testTruncatedStreamWithLargeClaimedLength() {
        // Immediate EOF after claiming 16 MiB and 100 MiB lengths.
        assertParsing(failsWithTruncatedStream: openInputStream(encodeVarint(16 * 1024 * 1024)))
        assertParsing(failsWithTruncatedStream: openInputStream(encodeVarint(100 * 1024 * 1024)))

        // A few payload bytes followed by EOF after claiming 100 MiB.
        let partialPayload = encodeVarint(100 * 1024 * 1024) + [0x08, 0x01, 0x10, 0x02]
        assertParsing(failsWithTruncatedStream: openInputStream(partialPayload))
    }

    func testBoundaryTruncationAndErrorsAt64KiB() {
        let claimedLengthPrefix = encodeVarint(100 * 1024 * 1024)
        let boundaryBytes = claimedLengthPrefix + [UInt8](repeating: 0xab, count: 64 * 1024)

        // Exact 64 KiB payload followed by EOF on byte 64 KiB + 1.
        assertParsing(failsWithTruncatedStream: openInputStream(boundaryBytes))
        assertParsing(
            failsWithTruncatedStream: ChunkedInputStream(bytes: boundaryBytes, maxBytesPerRead: 10_000)
        )

        // Stream error right on byte 64 KiB + 1 (at the growth probe).
        let streamWithError = ChunkedInputStream(
            bytes: boundaryBytes + [0xcd],
            failAfter: boundaryBytes.count,
            failureResult: -1,
            streamError: TestStreamError()
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(messageType: SwiftProtoTesting_TestAllTypes.self, from: streamWithError)
        ) { error in
            XCTAssertEqual(error as? TestStreamError, TestStreamError())
        }

        let streamWithUnknownError = ChunkedInputStream(
            bytes: boundaryBytes + [0xcd],
            failAfter: boundaryBytes.count,
            failureResult: -1
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(messageType: SwiftProtoTesting_TestAllTypes.self, from: streamWithUnknownError)
        ) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, .unknownStreamError)
        }
    }

    func testParseStreamErrors() {
        // Stream error during varint decoding.
        let varintErrorStream = ChunkedInputStream(
            bytes: [0x96, 0x01],
            failAfter: 1,
            failureResult: -1,
            streamError: TestStreamError()
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(messageType: SwiftProtoTesting_TestAllTypes.self, from: varintErrorStream)
        ) { error in
            XCTAssertEqual(error as? TestStreamError, TestStreamError())
        }

        let varintUnknownErrorStream = ChunkedInputStream(
            bytes: [0x96, 0x01],
            failAfter: 0,
            failureResult: -1
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(messageType: SwiftProtoTesting_TestAllTypes.self, from: varintUnknownErrorStream)
        ) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, .unknownStreamError)
        }

        // Stream error partway through payload reading.
        let payloadBytes = encodeVarint(100 * 1024 * 1024) + [0x08, 0x01, 0x10, 0x02]
        let payloadErrorStream = ChunkedInputStream(
            bytes: payloadBytes,
            maxBytesPerRead: 2,
            failAfter: payloadBytes.count - 1,
            failureResult: -1,
            streamError: TestStreamError()
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(messageType: SwiftProtoTesting_TestAllTypes.self, from: payloadErrorStream)
        ) { error in
            XCTAssertEqual(error as? TestStreamError, TestStreamError())
        }

        let payloadUnknownErrorStream = ChunkedInputStream(
            bytes: payloadBytes,
            maxBytesPerRead: 2,
            failAfter: payloadBytes.count - 1,
            failureResult: -1
        )
        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: payloadUnknownErrorStream
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, .unknownStreamError)
        }
    }

    func testMultiChunkValidMessages() throws {
        // Exercise exact 64 KiB, 64 KiB + 1, 128 KiB, 128 KiB + 1, and > 128 KiB payloads
        // (multiple geometric buffer growths and 1-byte boundary probes), followed by a trailing small message.
        // For optionalBytes (field 15): 1B tag + 3B length varint + payload = serialized size.
        let exact64KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<65_532).map { UInt8(($0 &* 31) & 0xff) })
        }
        let justOver64KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<65_533).map { UInt8(($0 &* 17) & 0xff) })
        }
        let exact128KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<131_068).map { UInt8(($0 &* 29) & 0xff) })
        }
        let justOver128KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<131_069).map { UInt8(($0 &* 23) & 0xff) })
        }
        let over128KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<150_000).map { UInt8(($0 &* 13) & 0xff) })
        }
        let trailing = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt32 = 42
            $0.optionalString = "done"
        }

        XCTAssertEqual((try exact64KiB.serializedBytes() as [UInt8]).count, 64 * 1024)
        XCTAssertEqual((try justOver64KiB.serializedBytes() as [UInt8]).count, 64 * 1024 + 1)
        XCTAssertEqual((try exact128KiB.serializedBytes() as [UInt8]).count, 128 * 1024)
        XCTAssertEqual((try justOver128KiB.serializedBytes() as [UInt8]).count, 128 * 1024 + 1)

        let messages = [exact64KiB, justOver64KiB, exact128KiB, justOver128KiB, over128KiB, trailing]

        let ostream = OutputStream.toMemory()
        ostream.open()
        for message in messages {
            try BinaryDelimited.serialize(message: message, to: ostream)
        }
        ostream.close()

        let nsData = ostream.property(forKey: .dataWrittenToMemoryStreamKey) as! NSData
        let bytes = Array(Data(referencing: nsData))

        // Full-buffer reads from standard InputStream.
        let fullStream = openInputStream(bytes)
        for message in messages {
            assertParse(expected: message, onStream: fullStream)
        }
        assertParseFails(atEndOfStream: fullStream)

        // Partial reads crossing every buffer-growth boundary.
        let chunkedStream = ChunkedInputStream(bytes: bytes, maxBytesPerRead: 10_000)
        for message in messages {
            assertParse(expected: message, onStream: chunkedStream)
        }
        assertParseFails(atEndOfStream: chunkedStream)

        // Exact 64 KiB reads so each growth boundary is hit in a single read before the 1-byte probe.
        let exactBoundaryStream = ChunkedInputStream(bytes: bytes, maxBytesPerRead: 64 * 1024)
        for message in messages {
            assertParse(expected: message, onStream: exactBoundaryStream)
        }
        assertParseFails(atEndOfStream: exactBoundaryStream)
    }

    func testTooLarge() {
        let istream = openInputStream([0x80, 0x80, 0x80, 0x80, 0x08])  // 2GB

        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
        ) { error in
            XCTAssertEqual(error as! BinaryDecodingError, .malformedProtobuf)
        }
    }

    func testOverEncodedLength() {
        let istream = openInputStream([
            0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x08,
        ])

        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
        ) { error in
            XCTAssertEqual(error as! BinaryDecodingError, .malformedProtobuf)
        }
    }

    func testTwoMessages() {
        let stream1 = OutputStream.toMemory()
        stream1.open()

        let msg1 = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBool = true
            $0.optionalInt32 = 123
            $0.optionalInt64 = 123_456_789
            $0.optionalGroup.a = 456
            $0.optionalNestedEnum = .baz
            $0.repeatedString.append("wee")
            $0.repeatedFloat.append(1.23)
        }

        XCTAssertNoThrow(try BinaryDelimited.serialize(message: msg1, to: stream1))

        let msg2 = SwiftProtoTesting_TestPackedTypes.with {
            $0.packedBool.append(true)
            $0.packedInt32.append(234)
            $0.packedDouble.append(345.67)
        }

        XCTAssertNoThrow(try BinaryDelimited.serialize(message: msg2, to: stream1))

        stream1.close()
        // See https://bugs.swift.org/browse/SR-5404
        let nsData = stream1.property(forKey: .dataWrittenToMemoryStreamKey) as! NSData
        let data = Data(referencing: nsData)
        let stream2 = InputStream(data: data)
        stream2.open()

        // Test using `merge`
        var msg1a = SwiftProtoTesting_TestAllTypes()
        XCTAssertNoThrow(try BinaryDelimited.merge(into: &msg1a, from: stream2))
        XCTAssertEqual(msg1, msg1a)

        // Test using `parse`
        assertParse(expected: msg2, onStream: stream2)

        assertParseFails(atEndOfStream: stream2)
    }

    func testSerializeWithPartialWrites() throws {
        let stream = ChunkedOutputStream(maxBytesPerWrite: 3)

        let msg1 = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBool = true
            $0.optionalInt32 = 123
            $0.optionalInt64 = 123_456_789
            $0.optionalGroup.a = 456
            $0.optionalNestedEnum = .baz
            $0.repeatedString.append("wee")
            $0.repeatedFloat.append(1.23)
        }
        try BinaryDelimited.serialize(message: msg1, to: stream)

        let msg2 = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalString = String(repeating: "x", count: 200)
        }
        try BinaryDelimited.serialize(message: msg2, to: stream)

        let istream = openInputStream(stream.bytes)
        assertParse(expected: msg1, onStream: istream)
        assertParse(expected: msg2, onStream: istream)
        assertParseFails(atEndOfStream: istream)
    }

    func testSerializeWhenStreamStopsAcceptingData() {
        let msg = SwiftProtoTesting_TestAllTypes.with { $0.optionalString = "hello world" }
        let stream = ChunkedOutputStream(maxBytesPerWrite: 3, failAfter: 5, failureResult: 0)

        XCTAssertThrowsError(try BinaryDelimited.serialize(message: msg, to: stream)) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, .truncated)
        }
        XCTAssertEqual(stream.bytes.count, 5)
    }

    func testSerializeWhenStreamFailsPartway() {
        let msg = SwiftProtoTesting_TestAllTypes.with { $0.optionalString = "hello world" }

        let stream1 = ChunkedOutputStream(
            maxBytesPerWrite: 3,
            failAfter: 5,
            failureResult: -1,
            streamError: TestStreamError()
        )
        XCTAssertThrowsError(try BinaryDelimited.serialize(message: msg, to: stream1)) { error in
            XCTAssertEqual(error as? TestStreamError, TestStreamError())
        }

        let stream2 = ChunkedOutputStream(maxBytesPerWrite: 3, failAfter: 5, failureResult: -1)
        XCTAssertThrowsError(try BinaryDelimited.serialize(message: msg, to: stream2)) { error in
            XCTAssertEqual(error as? BinaryDelimited.Error, .unknownStreamError)
        }
    }

    func testSerializeEmptyStackAndHeapSpilledRoundTrips() throws {
        // Test empty message, stack-buffer boundary sizes (around 256 B including length prefix),
        // and multi-grow heap-spilled payloads.
        let messages: [SwiftProtoTesting_TestAllTypes] = [
            SwiftProtoTesting_TestAllTypes(),
            .with { $0.optionalInt32 = 42 },
            // 252-byte string: 1B tag + 2B length varint + 252B = 255B payload; +2B prefix = 257B (spill on prefix).
            .with { $0.optionalString = String(repeating: "a", count: 252) },
            // 251-byte string: 1B tag + 2B length varint + 251B = 254B payload; +2B prefix = 256B (exact stack fit).
            .with { $0.optionalString = String(repeating: "b", count: 251) },
            // 250-byte string: 255B total delimited (1 byte slack on stack).
            .with { $0.optionalString = String(repeating: "c", count: 250) },
            // Heap-spilled payloads crossing initial heap capacity (1024 B) and multiple growths.
            .with { $0.optionalBytes = Data(repeating: 0x5a, count: 1024) },
            .with { $0.optionalString = String(repeating: "d", count: 5000) },
        ]

        let stream = OutputStream.toMemory()
        stream.open()
        for message in messages {
            try BinaryDelimited.serialize(message: message, to: stream)
        }
        stream.close()

        let nsData = stream.property(forKey: .dataWrittenToMemoryStreamKey) as! NSData
        let istream = openInputStream(Array(Data(referencing: nsData)))
        for message in messages {
            assertParse(expected: message, onStream: istream)
        }
        assertParseFails(atEndOfStream: istream)

        // Verify heap-spilled delimited serialize cleans up cleanly when the stream fails partway.
        let failingStream = ChunkedOutputStream(
            maxBytesPerWrite: 64,
            failAfter: 128,
            failureResult: -1,
            streamError: TestStreamError()
        )
        let largeMsg = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data(repeating: 0x33, count: 4096)
        }
        XCTAssertThrowsError(try BinaryDelimited.serialize(message: largeMsg, to: failingStream)) { error in
            XCTAssertEqual(error as? TestStreamError, TestStreamError())
        }
    }

    func testZeroLengthMessageWithRequiredFields() throws {
        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllRequiredTypes.self,
                from: openInputStream([0])
            )
        ) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .missingRequiredFields)
        }

        var options = BinaryDecodingOptions()
        options.allowPartial = true
        let partialMsg = try BinaryDelimited.parse(
            messageType: SwiftProtoTesting_TestAllRequiredTypes.self,
            from: openInputStream([0]),
            options: options
        )
        XCTAssertFalse(partialMsg.isInitialized)
        XCTAssertEqual(partialMsg, SwiftProtoTesting_TestAllRequiredTypes())

        var uninitialized = SwiftProtoTesting_TestAllRequiredTypes()
        XCTAssertThrowsError(try BinaryDelimited.merge(into: &uninitialized, from: openInputStream([0]))) { error in
            XCTAssertEqual(error as? BinaryDecodingError, .missingRequiredFields)
        }

        let initialized = makeInitializedAllRequiredTypes()
        XCTAssertTrue(initialized.isInitialized)
        var merged = initialized
        try BinaryDelimited.merge(into: &merged, from: openInputStream([0]))
        XCTAssertEqual(merged, initialized)
    }

    private func makeInitializedAllRequiredTypes() -> SwiftProtoTesting_TestAllRequiredTypes {
        SwiftProtoTesting_TestAllRequiredTypes.with {
            $0.requiredInt32 = 1
            $0.requiredInt64 = 2
            $0.requiredUint32 = 3
            $0.requiredUint64 = 4
            $0.requiredSint32 = 5
            $0.requiredSint64 = 6
            $0.requiredFixed32 = 7
            $0.requiredFixed64 = 8
            $0.requiredSfixed32 = 9
            $0.requiredSfixed64 = 10
            $0.requiredFloat = 11
            $0.requiredDouble = 12
            $0.requiredBool = true
            $0.requiredString = "14"
            $0.requiredBytes = Data([15])
            $0.requiredGroup.a = 17
            $0.requiredNestedMessage.bb = 18
            $0.requiredForeignMessage.c = 19
            $0.requiredImportMessage.d = 20
            $0.requiredNestedEnum = .baz
            $0.requiredForeignEnum = .foreignBaz
            $0.requiredImportEnum = .importBaz
            $0.requiredPublicImportMessage.e = 26
            $0.defaultInt32 = 61
            $0.defaultInt64 = 62
            $0.defaultUint32 = 63
            $0.defaultUint64 = 64
            $0.defaultSint32 = 65
            $0.defaultSint64 = 66
            $0.defaultFixed32 = 67
            $0.defaultFixed64 = 68
            $0.defaultSfixed32 = 69
            $0.defaultSfixed64 = 70
            $0.defaultFloat = 71
            $0.defaultDouble = 72
            $0.defaultBool = false
            $0.defaultString = "74"
            $0.defaultBytes = Data([75])
            $0.defaultNestedEnum = .baz
            $0.defaultForeignEnum = .foreignBaz
            $0.defaultImportEnum = .importBaz
        }
    }

    // oss-fuzz found this case that runs slowly for AsyncMessageSequence
    // Copied here as well for comparison.
    func testLargeExample() throws {
        let messageCount = 100_000
        let bytes = [UInt8](repeating: 0, count: messageCount)
        let istream = openInputStream(bytes)

        for _ in 0..<messageCount {
            let msg = try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
            XCTAssertEqual(msg, SwiftProtoTesting_TestAllTypes())
        }
        XCTAssertThrowsError(
            try BinaryDelimited.parse(
                messageType: SwiftProtoTesting_TestAllTypes.self,
                from: istream
            )
        )
    }
}

#endif
