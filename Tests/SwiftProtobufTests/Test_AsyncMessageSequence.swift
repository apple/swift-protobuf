// Tests/SwiftProtobufTests/Test_AsyncMessageSequence.swift -
//
// Copyright (c) 2023 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests the decoding of binary-delimited message streams, ensuring various invalid stream scenarios are
/// handled gracefully.
///
// -----------------------------------------------------------------------------

import Foundation
import SwiftProtobuf
import XCTest

final class Test_AsyncMessageSequence: XCTestCase {

    // Stream with a single zero varint
    func testStreamZeroVarintOnly() async throws {
        let seq = asyncByteStream(bytes: [0])
        let decoded = seq.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)

        var count = 0
        for try await message in decoded {
            XCTAssertEqual(message, SwiftProtoTesting_TestAllTypes())
            count += 1
        }
        XCTAssertEqual(count, 1)
    }

    // Empty stream with zero bytes
    func testEmptyStream() async throws {
        let asyncBytes = asyncByteStream(bytes: [])
        let messages = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        for try await _ in messages {
            XCTFail("Shouldn't have returned a value for an empty stream.")
        }
    }

    // A stream with legal non-zero varint but no message
    func testNonZeroVarintNoMessage() async throws {
        let asyncBytes = asyncByteStream(bytes: [0x96, 0x01])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var truncatedThrown = false
        do {
            for try await _ in decoded {
                XCTFail("Shouldn't have returned a value for truncated stream.")
            }
        } catch {
            if error as! BinaryDelimited.Error == .truncated {
                truncatedThrown = true
            }
        }
        XCTAssertTrue(truncatedThrown, "Should throw a SwiftProtobufError.BinaryDelimited.truncated")
    }

    // The data stops before the indicated payload length.
    func testNotEnoughDataForMessage() async throws {
        let asyncBytes = asyncByteStream(bytes: [0x96, 0x01, 0x01, 0x02, 0x03])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var truncatedThrown = false
        do {
            for try await _ in decoded {
                XCTFail("Shouldn't have returned a value for truncated stream.")
            }
        } catch {
            if error as! BinaryDelimited.Error == .truncated {
                truncatedThrown = true
            }
        }
        XCTAssertTrue(truncatedThrown, "Should throw a SwiftProtobufError.BinaryDelimited.truncated")
    }

    // Single varint describing a 2GB message
    func testTooLarge() async throws {
        let asyncBytes = asyncByteStream(bytes: [128, 128, 128, 128, 8])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        do {
            for try await _ in decoded {
                XCTFail("Shouldn't have returned a value for an invalid stream.")
            }
        } catch {
            XCTAssertTrue(self.isSwiftProtobufErrorEqual(error as! SwiftProtobufError, .BinaryDecoding.tooLarge()))
        }
    }

    // Stream with truncated varint
    func testTruncatedVarint() async throws {
        let asyncBytes = asyncByteStream(bytes: [192])

        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var truncatedThrown = false
        do {
            for try await _ in decoded {
                XCTFail("Shouldn't have returned a value for an empty stream.")
            }
        } catch {
            if error as! BinaryDelimited.Error == .truncated {
                truncatedThrown = true
            }
        }
        XCTAssertTrue(truncatedThrown, "Should throw a SwiftProtobufError.BinaryDelimited.truncated")
    }

    // Test with an over encoded varint value.
    func testOverEncodedVarint() async throws {
        let asyncBytes = asyncByteStream(bytes: [
            0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x08,
        ])

        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        do {
            for try await _ in decoded {
                XCTFail("Shouldn't have returned a value for an empty stream.")
            }
        } catch {
            XCTAssertTrue(
                self.isSwiftProtobufErrorEqual(error as! SwiftProtobufError, .BinaryStreamDecoding.malformedLength())
            )
        }
    }

    // Slow test case found by oss-fuzz: 1 million zero-sized messages
    // A similar test with BinaryDelimited is about 4x faster, showing
    // that we have some room for improvement here.
    // (Note this currently only tests 100,000 zero-sized messages,
    // but the constant below is easy to edit if you want to experiment.)
    func testLargeExample() async throws {
        let messageCount = 100_000
        let bytes = [UInt8](repeating: 0, count: messageCount)
        let byteStream = asyncByteStream(bytes: bytes)
        let decodedStream = byteStream.binaryProtobufDelimitedMessages(
            of: SwiftProtoTesting_TestAllTypes.self,
            extensions: SwiftProtoTesting_Fuzz_FuzzTesting_Extensions
        )
        var count = 0
        for try await message in decodedStream {
            XCTAssertEqual(message, SwiftProtoTesting_TestAllTypes())
            count += 1
        }
        XCTAssertEqual(count, messageCount)
    }

    // A malformed message ends the sequence, even if more valid messages follow it.
    func testMalformedMessageEndsSequence() async throws {
        // A one-byte message with an invalid field number 0, then a valid message.
        let asyncBytes = asyncByteStream(bytes: [0x01, 0x00, 0x02, 0x08, 0x2a])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have thrown for a malformed message.")
        } catch BinaryDecodingError.malformedProtobuf {
            // Expected.
        }
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
    }

    // A payload that is cut short by the end of the stream ends the sequence, and the
    // underlying sequence is not polled again.
    func testTruncatedPayloadEndsSequence() async throws {
        let bytes = ScriptedByteSequence(elements: [.success(0x05), .success(0x08), .success(0x01)])
        let decoded = bytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have thrown for a truncated payload.")
        } catch BinaryDelimited.Error.truncated {
            // Expected.
        }
        let nextCallsAfterError = bytes.counter.nextCalls
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
        XCTAssertEqual(
            bytes.counter.nextCalls,
            nextCallsAfterError,
            "The underlying sequence should not be polled after an error is thrown."
        )
    }

    // A message size that is too large ends the sequence, even if more bytes follow it.
    func testTooLargeEndsSequence() async throws {
        let asyncBytes = asyncByteStream(bytes: [0x80, 0x80, 0x80, 0x80, 0x08, 0x00])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have thrown for a message that is too large.")
        } catch let error as SwiftProtobufError {
            XCTAssertTrue(self.isSwiftProtobufErrorEqual(error, .BinaryDecoding.tooLarge()))
        }
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
    }

    // A zero-length message that fails required field checks ends the sequence.
    func testMissingRequiredFieldsInEmptyMessageEndsSequence() async throws {
        let asyncBytes = asyncByteStream(bytes: [0x00, 0x00])
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllRequiredTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have thrown for missing required fields.")
        } catch BinaryDecodingError.missingRequiredFields {
            // Expected.
        }
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
    }

    // An error thrown by the underlying byte sequence ends the sequence.
    func testUnderlyingErrorEndsSequence() async throws {
        let bytes = ScriptedByteSequence(elements: [.failure(TestError()), .success(0x00), .success(0x00)])
        let decoded = bytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have rethrown the underlying error.")
        } catch is TestError {
            // Expected.
        }
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
    }

    // An error thrown by the underlying byte sequence in the middle of a payload ends
    // the sequence, even if a valid message follows it.
    func testUnderlyingErrorMidPayloadEndsSequence() async throws {
        let bytes = ScriptedByteSequence(elements: [
            .success(0x02), .success(0x08), .failure(TestError()),
            .success(0x02), .success(0x08), .success(0x2a),
        ])
        let decoded = bytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        var iterator = decoded.makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have rethrown the underlying error.")
        } catch is TestError {
            // Expected.
        }
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
    }

    // Truncated streams claiming large message lengths throw .truncated promptly and end the sequence.
    func testTruncatedStreamWithLargeClaimedLength() async throws {
        let cases: [[UInt8]] = [
            encodeVarint(16 * 1024 * 1024),
            encodeVarint(100 * 1024 * 1024),
            encodeVarint(100 * 1024 * 1024) + [0x08, 0x01, 0x10, 0x02],
        ]
        for bytes in cases {
            let decoded = asyncByteStream(bytes: bytes).binaryProtobufDelimitedMessages(
                of: SwiftProtoTesting_TestAllTypes.self
            )
            var iterator = decoded.makeAsyncIterator()
            do {
                _ = try await iterator.next()
                XCTFail("Should have thrown for a truncated stream claiming a large length.")
            } catch BinaryDelimited.Error.truncated {
                // Expected.
            }
            let next = try await iterator.next()
            XCTAssertNil(next, "The sequence should end after an error is thrown.")
        }

        // Underlying error after a large claimed length ends the sequence without polling again.
        let elements: [Result<UInt8, TestError>] =
            encodeVarint(100 * 1024 * 1024).map { .success($0) } + [
                .success(0x08), .failure(TestError()), .success(0x00),
            ]
        let scripted = ScriptedByteSequence(elements: elements)
        var iterator = scripted.binaryProtobufDelimitedMessages(
            of: SwiftProtoTesting_TestAllTypes.self
        ).makeAsyncIterator()
        do {
            _ = try await iterator.next()
            XCTFail("Should have rethrown the underlying error.")
        } catch is TestError {
            // Expected.
        }
        let nextCallsAfterError = scripted.counter.nextCalls
        let next = try await iterator.next()
        XCTAssertNil(next, "The sequence should end after an error is thrown.")
        XCTAssertEqual(
            scripted.counter.nextCalls,
            nextCallsAfterError,
            "The underlying sequence should not be polled after an error is thrown."
        )
    }

    // Valid messages spanning exact 64 KiB boundary, 64 KiB + 1 byte, and > 128 KiB (multiple buffer growths).
    func testMultiChunkValidMessages() async throws {
        // For optionalBytes (field 15): 1B tag + 3B length varint + payload = serialized size.
        let exact64KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<65_532).map { UInt8(($0 &* 31) & 0xff) })
        }
        let justOver64KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<65_533).map { UInt8(($0 &* 17) & 0xff) })
        }
        let over128KiB = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalBytes = Data((0..<140_000).map { UInt8(($0 &* 13) & 0xff) })
        }
        let trailing = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt32 = 42
            $0.optionalString = "done"
        }

        let expected = [exact64KiB, justOver64KiB, over128KiB, trailing]
        var streamBytes = [UInt8]()
        for (index, message) in expected.enumerated() {
            let payload: [UInt8] = try message.serializedBytes()
            if index == 0 {
                XCTAssertEqual(payload.count, 64 * 1024)
            } else if index == 1 {
                XCTAssertEqual(payload.count, 64 * 1024 + 1)
            }
            streamBytes += encodeVarint(UInt64(payload.count))
            streamBytes += payload
        }

        let decoded = asyncByteStream(bytes: streamBytes).binaryProtobufDelimitedMessages(
            of: SwiftProtoTesting_TestAllTypes.self
        )
        var observed = [SwiftProtoTesting_TestAllTypes]()
        for try await message in decoded {
            observed.append(message)
        }
        XCTAssertEqual(observed, expected)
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

    private struct TestError: Error {}

    // A byte sequence that yields the given bytes and errors in order and counts calls
    // to `next()`. Unlike `AsyncStream`, it keeps yielding after an error, so tests can
    // check that the message iterator stops on its own.
    private struct ScriptedByteSequence: AsyncSequence {
        typealias Element = UInt8

        final class Counter {
            var nextCalls = 0
        }

        let elements: [Result<UInt8, TestError>]
        let counter = Counter()

        struct AsyncIterator: AsyncIteratorProtocol {
            var remaining: ArraySlice<Result<UInt8, TestError>>
            let counter: Counter

            mutating func next() async throws -> UInt8? {
                counter.nextCalls += 1
                guard let element = remaining.popFirst() else {
                    return nil
                }
                return try element.get()
            }
        }

        func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(remaining: elements[...], counter: counter)
        }
    }

    fileprivate func asyncByteStream(bytes: [UInt8]) -> AsyncStream<UInt8> {
        AsyncStream(UInt8.self) { continuation in
            for byte in bytes {
                continuation.yield(byte)
            }
            continuation.finish()
        }
    }

    // These tests all make use of other runtime apis gated against the trait, so the tests are also
    // gated.
    #if BinaryDelimitedStreams

    // Decode a valid binary delimited stream
    func testValidSequence() async throws {
        let expected: [Int32] = Array(1...5)
        var messages = [SwiftProtoTesting_TestAllTypes]()
        for messageNumber in expected {
            let message = SwiftProtoTesting_TestAllTypes.with {
                $0.optionalInt32 = messageNumber
            }
            messages.append(message)
        }
        let serialized = try serializedMessageData(messages: messages)
        let asyncBytes = asyncByteStream(bytes: serialized)

        // Recreate the original array
        let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
        let observed = try await decoded.reduce(into: [Int32]()) { array, element in
            array.append(element.optionalInt32)
        }
        XCTAssertEqual(observed, expected, "The original and re-created arrays should be equal.")
    }

    // Decode a message from a stream, discarding unknown fields
    func testBinaryDecodingOptions() async throws {
        let unknownFields: [UInt8] = [
            // Field 1, 150
            0x08, 0x96, 0x01,
            // Field 2, string "testing"
            0x12, 0x07, 0x74, 0x65, 0x73, 0x74, 0x69, 0x6e, 0x67,
        ]
        let message = try SwiftProtoTesting_TestEmptyMessage(serializedBytes: unknownFields)
        let serialized = try serializedMessageData(messages: [message])
        var asyncBytes = asyncByteStream(bytes: serialized)
        var decodingOptions = BinaryDecodingOptions()
        let decodedWithUnknown = asyncBytes.binaryProtobufDelimitedMessages(
            of: SwiftProtoTesting_TestEmptyMessage.self,
            options: decodingOptions
        )

        // First ensure unknown fields are decoded
        for try await message in decodedWithUnknown {
            XCTAssertEqual(Array(message.unknownFields.data), unknownFields)
        }
        asyncBytes = asyncByteStream(bytes: serialized)
        // Then re-run ensuring unknowh fields are discarded
        decodingOptions.discardUnknownFields = true
        let decodedWithUnknownDiscarded = asyncBytes.binaryProtobufDelimitedMessages(
            of: SwiftProtoTesting_TestEmptyMessage.self,
            options: decodingOptions
        )
        var count = 0
        for try await message in decodedWithUnknownDiscarded {
            XCTAssertTrue(message.unknownFields.data.isEmpty)
            count += 1
        }
        XCTAssertEqual(count, 1, "Expected one message with unknown fields discarded.")
    }

    // Decode zero length messages
    func testZeroLengthMessages() async throws {
        var messages = [SwiftProtoTesting_TestAllTypes]()
        for _ in 1...5 {
            messages.append(SwiftProtoTesting_TestAllTypes())
        }
        let serialized = try serializedMessageData(messages: messages)
        let asyncBytes = asyncByteStream(bytes: serialized)

        var count = 0
        let decoded = AsyncMessageSequence<AsyncStream<UInt8>, SwiftProtoTesting_TestAllTypes>(base: asyncBytes)
        for try await message in decoded {
            XCTAssertEqual(message, SwiftProtoTesting_TestAllTypes())
            count += 1
        }
        XCTAssertEqual(count, 5, "Expected five messages with default fields.")
    }

    // Stream with a valid varint and message, but the following varint is truncated
    func testValidMessageThenTruncatedVarint() async throws {
        var truncatedThrown = false
        let msg = SwiftProtoTesting_TestAllTypes.with {
            $0.optionalInt64 = 123_456_789
        }
        let truncatedVarint: [UInt8] = [224, 216]
        var serialized = try serializedMessageData(messages: [msg])
        serialized += truncatedVarint
        let asyncBytes = asyncByteStream(bytes: serialized)

        do {
            var count = 0
            let decoded = asyncBytes.binaryProtobufDelimitedMessages(of: SwiftProtoTesting_TestAllTypes.self)
            for try await message in decoded {
                XCTAssertEqual(
                    message,
                    SwiftProtoTesting_TestAllTypes.with {
                        $0.optionalInt64 = 123_456_789
                    }
                )
                count += 1
                if count > 1 {
                    XCTFail("Expected one message only.")
                }
            }
            XCTAssertEqual(count, 1, "One message should be deserialized")
        } catch {
            if error as! BinaryDelimited.Error == .truncated {
                truncatedThrown = true
            }
        }
        XCTAssertTrue(truncatedThrown, "Should throw a SwiftProtobuf.BinaryDelimited.truncated")
    }

    fileprivate func serializedMessageData(messages: [any Message]) throws -> [UInt8] {
        let memoryOutputStream = OutputStream.toMemory()
        memoryOutputStream.open()
        for message in messages {
            XCTAssertNoThrow(try BinaryDelimited.serialize(message: message, to: memoryOutputStream))
        }
        memoryOutputStream.close()
        let nsData = memoryOutputStream.property(forKey: .dataWrittenToMemoryStreamKey) as! NSData
        let data = Data(referencing: nsData)
        return [UInt8](data)
    }
    #endif  // BinaryDelimitedStreams

}
