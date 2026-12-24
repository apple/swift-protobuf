// Tests/SwiftProtobufTests/Test_ModifyAccessors.swift - Tests for _modify accessors
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Tests in-place mutation (`_modify`) semantics, copy-on-write uniqueness, empty-value clearing, and throwing `inout`
/// cleanup across regular, oneof, and extension fields.
///
// -----------------------------------------------------------------------------

import Foundation
import Testing

@_spi(ForGeneratedCodeOnly) @testable import SwiftProtobuf

private struct TestMutationError: Error {}

private func storageID(_ message: some Message) -> UnsafeRawPointer? {
    message._protobuf_heapStorage(accessToken: MessageStorageToken()).map {
        UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque())
    }
}

@Suite struct Test_ModifyAccessors {
    @Test func nestedSubmessageMutatesInPlaceWithoutExtraCopy() {
        // Heap-backed submessage mutates in place preserving storage identity.
        var heapMsg = SwiftProtoTesting_Fuzz_Message()
        heapMsg.singularMessage.singularInt32 = 1
        let heapNestedBefore = storageID(heapMsg.singularMessage)
        #expect(heapNestedBefore != nil)
        heapMsg.singularMessage.singularInt32 = 2
        let heapNestedAfter = storageID(heapMsg.singularMessage)
        #expect(heapNestedBefore == heapNestedAfter)
        #expect(heapMsg.singularMessage.singularInt32 == 2)

        let heapCopy = heapMsg
        heapMsg.singularMessage.singularInt32 = 3
        #expect(heapMsg.singularMessage.singularInt32 == 3)
        #expect(heapCopy.singularMessage.singularInt32 == 2)

        // Boxed inline submessage mutates via `_modify` and isolates via CoW.
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.optionalNestedMessage.bb = 1
        msg.optionalNestedMessage.bb = 2
        #expect(msg.optionalNestedMessage.bb == 2)

        let copy = msg
        msg.optionalNestedMessage.bb = 3
        #expect(msg.optionalNestedMessage.bb == 3)
        #expect(copy.optionalNestedMessage.bb == 2)
    }

    @Test func modifyExtendsOuterStorageLifetimePastYield() {
        @inline(never)
        func copyOut<T>(_ value: inout T) -> T {
            value
        }

        @inline(never)
        func genericSwap<T>(_ lhs: inout T, _ rhs: inout T) {
            Swift.swap(&lhs, &rhs)
        }

        func consumeSingularSubmessage(_ msg: consuming SwiftProtoTesting_TestAllTypes) -> Int32 {
            let nested = copyOut(&msg.optionalNestedMessage)
            return nested.bb
        }

        func consumeOneofSubmessage(_ msg: consuming SwiftProtoTesting_TestAllTypes) -> Int32 {
            var replacement = SwiftProtoTesting_TestAllTypes.NestedMessage()
            replacement.bb = 99
            genericSwap(&msg.oneofNestedMessage, &replacement)
            return replacement.bb
        }

        func consumeRepeated(_ msg: consuming SwiftProtoTesting_TestAllTypes) -> [Int32] {
            var other: [Int32] = [100]
            genericSwap(&msg.repeatedInt32, &other)
            return other
        }

        func consumeMap(_ msg: consuming SwiftProtoTesting_TestMap) -> [Int32: Int32] {
            var other: [Int32: Int32] = [9: 9]
            genericSwap(&msg.mapInt32Int32, &other)
            return other
        }

        for i: Int32 in 1...16 {
            var singular = SwiftProtoTesting_TestAllTypes()
            singular.optionalNestedMessage.bb = i
            #expect(consumeSingularSubmessage(singular) == i)

            var oneof = SwiftProtoTesting_TestAllTypes()
            oneof.oneofNestedMessage.bb = i * 10
            #expect(consumeOneofSubmessage(oneof) == i * 10)

            var repeated = SwiftProtoTesting_TestAllTypes()
            repeated.repeatedInt32 = [i, i + 1]
            #expect(consumeRepeated(repeated) == [i, i + 1])

            var mapMsg = SwiftProtoTesting_TestMap()
            mapMsg.mapInt32Int32 = [i: i * 2]
            #expect(consumeMap(mapMsg) == [i: i * 2])
        }
    }

    @Test func repeatedMapStringAndBytesMutateInPlaceAndClearWhenEmptied() {
        var msg = SwiftProtoTesting_TestAllTypes()
        for i: Int32 in 0..<64 {
            msg.repeatedInt32.append(i)
        }
        #expect(msg.repeatedInt32.count == 64)
        #expect(msg.repeatedInt32.last == 63)

        msg.repeatedInt32.removeAll()
        #expect(msg.repeatedInt32.isEmpty)
        #expect(msg == SwiftProtoTesting_TestAllTypes())
        #expect(msg.hashValue == SwiftProtoTesting_TestAllTypes().hashValue)

        var mapMsg = SwiftProtoTesting_TestMap()
        mapMsg.mapStringString["a"] = "1"
        mapMsg.mapStringString["b"] = "2"
        #expect(mapMsg.mapStringString == ["a": "1", "b": "2"])
        mapMsg.mapStringString.removeAll()
        #expect(mapMsg == SwiftProtoTesting_TestMap())
        #expect(mapMsg.hashValue == SwiftProtoTesting_TestMap().hashValue)

        // Proto3 implicit presence string/bytes clear presence when mutated to empty.
        var proto3 = SwiftProtoTesting_Proto3_TestAllTypes()
        proto3.optionalString.append("abc")
        proto3.optionalBytes.append(contentsOf: [1, 2, 3])
        #expect(proto3.optionalString == "abc")
        #expect(proto3.optionalBytes == Data([1, 2, 3]))
        proto3.optionalString.removeAll()
        proto3.optionalBytes.removeAll()
        #expect(proto3 == SwiftProtoTesting_Proto3_TestAllTypes())
        #expect(proto3.hashValue == SwiftProtoTesting_Proto3_TestAllTypes().hashValue)

        // Proto2 explicit presence string/bytes retain presence when mutated to empty, and
        // mutating an unset field with a non-empty default starts from the default value.
        var proto2 = SwiftProtoTesting_TestAllTypes()
        proto2.defaultString.append("!")
        #expect(proto2.hasDefaultString)
        #expect(proto2.defaultString == "hello!")
        proto2.defaultString.removeAll()
        #expect(proto2.hasDefaultString)
        #expect(proto2.defaultString.isEmpty)
    }

    @Test func throwingInoutMutationMaintainsEmptyInvariants() {
        func mutateAndThrow<T>(_ value: inout T, body: (inout T) -> Void) throws {
            body(&value)
            throw TestMutationError()
        }

        var msg = SwiftProtoTesting_TestAllTypes()
        msg.repeatedInt32 = [1, 2, 3]
        #expect(throws: TestMutationError.self) {
            try mutateAndThrow(&msg.repeatedInt32) { $0.removeAll() }
        }
        #expect(msg.repeatedInt32.isEmpty)
        #expect(msg == SwiftProtoTesting_TestAllTypes())
        #expect(msg.hashValue == SwiftProtoTesting_TestAllTypes().hashValue)

        var mapMsg = SwiftProtoTesting_TestMap()
        mapMsg.mapInt32Int32 = [1: 2]
        #expect(throws: TestMutationError.self) {
            try mutateAndThrow(&mapMsg.mapInt32Int32) { $0.removeAll() }
        }
        #expect(mapMsg.mapInt32Int32.isEmpty)
        #expect(mapMsg == SwiftProtoTesting_TestMap())

        var proto3 = SwiftProtoTesting_Proto3_TestAllTypes()
        proto3.optionalString = "nonempty"
        #expect(throws: TestMutationError.self) {
            try mutateAndThrow(&proto3.optionalString) { $0.removeAll() }
        }
        #expect(proto3 == SwiftProtoTesting_Proto3_TestAllTypes())

        var extMsg = SwiftProtoTesting_TestAllExtensions()
        extMsg.SwiftProtoTesting_repeatedInt32Extension = [10, 20]
        #expect(throws: TestMutationError.self) {
            try mutateAndThrow(&extMsg.SwiftProtoTesting_repeatedInt32Extension) { $0.removeAll() }
        }
        #expect(extMsg.SwiftProtoTesting_repeatedInt32Extension.isEmpty)
        #expect(extMsg == SwiftProtoTesting_TestAllExtensions())
    }

    @Test func oneofNonTrivialFieldsMutateInPlaceAndSwitchCleanly() {
        // Heap-backed oneof submessage preserves storage identity across `_modify`.
        var heapMsg = SwiftProtoTesting_Fuzz_Message()
        heapMsg.oneofMessage.singularInt32 = 10
        let heapBefore = storageID(heapMsg.oneofMessage)
        #expect(heapBefore != nil)
        heapMsg.oneofMessage.singularInt32 = 20
        let heapAfter = storageID(heapMsg.oneofMessage)
        #expect(heapBefore == heapAfter)
        #expect(heapMsg.oneofMessage.singularInt32 == 20)

        // Boxed inline oneof submessage mutates cleanly and switches to string/bytes cases.
        var msg = SwiftProtoTesting_TestAllTypes()
        msg.oneofNestedMessage.bb = 10
        msg.oneofNestedMessage.bb = 20
        #expect(msg.oneofNestedMessage.bb == 20)

        msg.oneofString.append("hello")
        msg.oneofString.append(" world")
        #expect(msg.oneofString == "hello world")
        msg.oneofBytes.append(contentsOf: [4, 5])
        #expect(msg.oneofBytes == Data([4, 5]))
    }

    @Test func extensionsMutateInPlace() {
        // Heap-backed extension submessage preserves storage identity across `_modify`.
        var heapMsg = SwiftProtoTesting_Fuzz_Message()
        heapMsg.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32 = 1
        let heapExtBefore = storageID(heapMsg.SwiftProtoTesting_Fuzz_singularMessageExt)
        #expect(heapExtBefore != nil)
        heapMsg.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32 = 2
        let heapExtAfter = storageID(heapMsg.SwiftProtoTesting_Fuzz_singularMessageExt)
        #expect(heapExtBefore == heapExtAfter)
        #expect(heapMsg.SwiftProtoTesting_Fuzz_singularMessageExt.singularInt32 == 2)

        // Inline extension submessage mutates cleanly in place inside `ExtensionValueStorage`.
        var msg = SwiftProtoTesting_TestAllExtensions()
        msg.SwiftProtoTesting_optionalNestedMessageExtension.bb = 1
        msg.SwiftProtoTesting_optionalNestedMessageExtension.bb = 2
        #expect(msg.SwiftProtoTesting_optionalNestedMessageExtension.bb == 2)

        for i: Int32 in 0..<32 {
            msg.SwiftProtoTesting_repeatedInt32Extension.append(i)
        }
        #expect(msg.SwiftProtoTesting_repeatedInt32Extension.count == 32)
        msg.SwiftProtoTesting_repeatedInt32Extension.removeAll()
        #expect(msg.SwiftProtoTesting_repeatedInt32Extension.isEmpty)

        msg.SwiftProtoTesting_optionalStringExtension.append("foo")
        msg.SwiftProtoTesting_optionalStringExtension.append("bar")
        #expect(msg.SwiftProtoTesting_optionalStringExtension == "foobar")
    }

    @Test func oneofSameCaseOverwriteAndTrivialSwitchingMaintainEquality() {
        var a = SwiftProtoTesting_TestAllTypes()
        a.oneofUint32 = 10
        a.oneofUint32 = 20
        #expect(a.oneofUint32 == 20)

        // Switching from a trivial oneof case to a non-trivial one must still zero the old trivial
        // slot so bitwise equality and hashing match a message that only set the non-trivial case.
        a.oneofString = "switched"
        var b = SwiftProtoTesting_TestAllTypes()
        b.oneofString = "switched"
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)

        // Overwriting the same string case updates cleanly without losing equality.
        a.oneofString = "updated"
        b.oneofString = "updated"
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)

        // Clearing an already-unset field or nil oneof on a shared message does not trigger a copy.
        var empty = SwiftProtoTesting_TestAllTypes()
        let beforeClear = storageID(empty)
        empty.clearOptionalInt32()
        empty.clearOptionalString()
        empty.oneofField = nil
        let afterClear = storageID(empty)
        #expect(beforeClear == afterClear)
    }
}
