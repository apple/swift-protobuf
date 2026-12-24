// Sources/SwiftProtobuf/MessageStorageView+Equality.swift - Table-driven message equality
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implementation of equality for `MessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(WASILibc)
import WASILibc
#elseif canImport(Darwin)
import Darwin
#elseif os(Windows)
import CRT
#endif

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorageView {
    /// Tests this message view for equality with `other`.
    ///
    /// Precondition: Both views represent messages of the same `MessageSchema`.
    ///
    /// Message equality in SwiftProtobuf includes presence. That is, a message with an integer field set to 100 is not
    /// considered equal to one where that field is not present but has a default defined to be 100.
    @inline(never)
    func isEqual(to other: MessageStorageView) -> Bool {
        if base == other.base {
            // Identical storage buffer (and therefore identical rare slot at `base + rareOffset`) means equal.
            return true
        }

        return withSchema { schema in
            // Compare all trivial values (including has-bits and oneof discriminators) in bitwise
            // fashion up front.
            let firstNontrivialStorageOffset = schema.firstNontrivialOffset
            if firstNontrivialStorageOffset != 0 {
                if memcmp(base, other.base, firstNontrivialStorageOffset) != 0 {
                    return false
                }
            }

            // A message whose rare storage was never allocated is equal to one whose rare storage is
            // allocated but empty, and two messages sharing the same rare storage short-circuit in O(1).
            let rareOffset = Int(schema.rareOffset)
            let lhsRareRaw = (base + rareOffset).load(as: UnsafeRawPointer?.self)
            let rhsRareRaw = (other.base + rareOffset).load(as: UnsafeRawPointer?.self)
            if lhsRareRaw != rhsRareRaw {
                let equal: Bool
                switch (lhsRareRaw, rhsRareRaw) {
                case (let lRaw?, let rRaw?):
                    equal = Unmanaged<RareStorage>.fromOpaque(lRaw)._withUnsafeGuaranteedRef { l in
                        Unmanaged<RareStorage>.fromOpaque(rRaw)._withUnsafeGuaranteedRef { r in l.isEqual(to: r) }
                    }
                case (let lRaw?, nil):
                    equal = Unmanaged<RareStorage>.fromOpaque(lRaw)._withUnsafeGuaranteedRef { $0.isEmpty }
                case (nil, let rRaw?):
                    equal = Unmanaged<RareStorage>.fromOpaque(rRaw)._withUnsafeGuaranteedRef { $0.isEmpty }
                case (nil, nil):
                    equal = true
                }
                if !equal {
                    return false
                }
            }

            // If the message contains only trivial fields, we are done since we compared them above.
            guard firstNontrivialStorageOffset != schema.storageSize else {
                return true
            }

            // Because the memcmp above already verified that all has-bits and oneof discriminators
            // match, every field has identical presence in `self` and `other`.
            let hasBitsOffset = schema.hasBitsOffset
            var iterator = schema.makeFieldIterator()
            while let field = iterator.next() {
                guard field.storageBucket != .stable else { continue }
                let rawPresence = field.rawPresence
                let present: Bool
                if rawPresence >= 0x2000 {
                    let oneofOffset = Int(~(UInt16(rawPresence) | 0xc000))
                    present = base.load(fromByteOffset: oneofOffset, as: UInt32.self) == field.fieldNumber
                } else {
                    present =
                        (base.load(fromByteOffset: hasBitsOffset &+ (rawPresence &>> 3), as: UInt8.self)
                            & (1 &<< UInt8(rawPresence & 7))) != 0
                }
                guard present else { continue }
                let offset = schema.byteOffset(of: field)
                let lhsPtr = base + offset
                let rhsPtr = other.base + offset

                switch field.fieldMode.cardinality {
                case .map:
                    let mapSchema = schema.messageSchema(for: field)
                    var mapEqual = false
                    withUnsafeMutablePointer(to: &mapEqual) {
                        mapSchema.invokeWitness(.mapCheckEquality(lhs: lhsPtr, rhs: rhsPtr, result: $0))
                    }
                    guard mapEqual else { return false }

                case .array:
                    switch field.rawFieldType {
                    case .bool:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Bool].self) else { return false }
                    case .bytes:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Data].self) else { return false }
                    case .double:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Double].self) else { return false }
                    case .enum:
                        guard isRepeatedEnumFieldEqual(field, lhsPointer: lhsPtr, rhsPointer: rhsPtr) else {
                            return false
                        }
                    case .group, .message:
                        guard areAssumedPresentRepeatedMessageFieldsEqual(field, in: other) else {
                            return false
                        }
                    case .fixed32, .uint32:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [UInt32].self) else { return false }
                    case .fixed64, .uint64:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [UInt64].self) else { return false }
                    case .float:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Float].self) else { return false }
                    case .int32, .sfixed32, .sint32:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Int32].self) else { return false }
                    case .int64, .sfixed64, .sint64:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [Int64].self) else { return false }
                    case .string:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: [String].self) else { return false }
                    default:
                        preconditionFailure("Unreachable")
                    }

                case .scalar:
                    switch field.rawFieldType {
                    case .bytes:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: Data.self) else { return false }

                    case .group, .message:
                        if lhsPtr.load(as: UnsafeRawPointer.self) == rhsPtr.load(as: UnsafeRawPointer.self) {
                            continue
                        }
                        let lhsObj = lhsPtr.load(as: Unmanaged<AnyObject>.self)
                        let lhsView: MessageStorageView
                        let rhsView: MessageStorageView
                        if lhsObj._withUnsafeGuaranteedRef({ type(of: $0) == MessageStorage.self }) {
                            lhsView = unsafeBitCast(lhsObj, to: Unmanaged<MessageStorage>.self)
                                ._withUnsafeGuaranteedRef { $0.makeStorageView() }
                            rhsView = rhsPtr.load(as: Unmanaged<MessageStorage>.self)
                                ._withUnsafeGuaranteedRef { $0.makeStorageView() }
                        } else {
                            let submessageSchema = schema.messageSchema(for: field)
                            let boxOffset = Int(submessageSchema.inlineBoxStorageOffset)
                            let unmanagedSub = Unmanaged.passUnretained(submessageSchema)
                            lhsView = MessageStorageView(
                                unmanagedSchema: unmanagedSub,
                                base: lhsObj.toOpaque() + boxOffset
                            )
                            rhsView = MessageStorageView(
                                unmanagedSchema: unmanagedSub,
                                base: rhsPtr.load(as: UnsafeRawPointer.self) + boxOffset
                            )
                        }
                        guard lhsView.isEqual(to: rhsView) else { return false }

                    case .string:
                        guard Self.isFieldEqual(lhsPtr, rhsPtr, type: String.self) else { return false }

                    default:
                        continue
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            }
            return true
        }
    }

    private func isRepeatedEnumFieldEqual(
        _ field: MessageSchema.Field,
        lhsPointer: UnsafeRawPointer,
        rhsPointer: UnsafeRawPointer
    ) -> Bool {
        let resolvedEnumSchema = enumSchema(for: field)
        var lhsCount = 0
        var rhsCount = 0
        withUnsafeMutablePointer(to: &lhsCount) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: lhsPointer, result: $0))
        }
        withUnsafeMutablePointer(to: &rhsCount) {
            resolvedEnumSchema.invokeWitness(.arrayGetCount(pointer: rhsPointer, result: $0))
        }
        guard lhsCount == rhsCount else { return false }
        for i in 0..<lhsCount {
            var lhsValue: Int32 = 0
            var rhsValue: Int32 = 0
            withUnsafeMutablePointer(to: &lhsValue) {
                resolvedEnumSchema.invokeWitness(
                    .arrayGetElementRawValue(pointer: lhsPointer, index: i, result: $0)
                )
            }
            withUnsafeMutablePointer(to: &rhsValue) {
                resolvedEnumSchema.invokeWitness(
                    .arrayGetElementRawValue(pointer: rhsPointer, index: i, result: $0)
                )
            }
            guard lhsValue == rhsValue else { return false }
        }
        return true
    }

    @inline(__always)
    private static func isFieldEqual<T: Equatable>(
        _ lhs: UnsafeRawPointer,
        _ rhs: UnsafeRawPointer,
        type: T.Type
    ) -> Bool {
        lhs.bindMemory(to: T.self, capacity: 1).pointee == rhs.bindMemory(to: T.self, capacity: 1).pointee
    }
}
