// Sources/SwiftProtobuf/MessageStorage+Equality.swift - Table-driven message storage equality
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implementation of equality for `MessageStorage`.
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

extension MessageStorage {
    /// Tests this message storage for equality with the other storage.
    ///
    /// Precondition: Both instances of storage are assumed to be represented by the same message
    /// type.
    ///
    /// Message equality in SwiftProtobuf includes presence. That is, a message with an integer
    /// field set to 100 is not considered equal to one where that field is not present but has a
    /// default defined to be 100.
    @usableFromInline
    @inline(never)
    func isEqual(to other: MessageStorage) -> Bool {
        if self === other {
            /// Identical message storage means they must be equal.
            return true
        }

        // Compare all of the trivial values (including has-bits and oneof discriminators) in bitwise
        // fashion up front.
        let firstNontrivialStorageOffset = schema.firstNontrivialOffset
        if firstNontrivialStorageOffset != 0 {
            let trivialEqual = withUnsafeMutablePointerToElements { lhsElements in
                other.withUnsafeMutablePointerToElements { rhsElements in
                    memcmp(lhsElements, rhsElements, firstNontrivialStorageOffset) == 0
                }
            }
            if !trivialEqual {
                return false
            }
        }
        if (!unknownFields.data.isEmpty || !other.unknownFields.data.isEmpty)
            && unknownFields.data != other.unknownFields.data
        {
            return false
        }
        // A message whose extension storage was never allocated is equal to one whose extension
        // storage is allocated but empty.
        if extensionStorage !== other.extensionStorage
            && !(extensionStorage ?? .empty).isEqual(to: other.extensionStorage ?? .empty)
        {
            return false
        }

        // If the message contains only trivial fields, we are done since we compared them above.
        guard firstNontrivialStorageOffset != schema.storageSize else {
            return true
        }

        // Because the memcmp above already verified that all has-bits and oneof discriminators
        // match, every field has identical presence in `self` and `other`.
        for field in schema.fields {
            switch field.fieldMode.cardinality {
            case .map:
                guard isPresent(field) else { continue }
                guard isMapField(field, equalToSameFieldIn: other) else { return false }

            case .array:
                guard isPresent(field) else { continue }
                switch field.rawFieldType {
                case .bool:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Bool].self) else {
                        return false
                    }
                case .bytes:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Data].self) else {
                        return false
                    }
                case .double:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Double].self) else {
                        return false
                    }
                case .enum:
                    let offset = schema.byteOffset(of: field)
                    let resolvedEnumSchema = enumSchema(for: field)
                    let isEqual = withRawPointer(at: offset) { lhsPointer in
                        other.withRawPointer(at: offset) { rhsPointer in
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
                    }
                    guard isEqual else { return false }

                case .group, .message:
                    let offset = schema.byteOffset(of: field)
                    let submessageSchema = messageSchema(for: field)
                    let isEqual = withRawPointer(at: offset) { lhsPointer in
                        other.withRawPointer(at: offset) { rhsPointer in
                            var lhsCount = 0
                            var rhsCount = 0
                            withUnsafeMutablePointer(to: &lhsCount) {
                                submessageSchema.invokeWitness(.arrayGetCount(pointer: lhsPointer, result: $0))
                            }
                            withUnsafeMutablePointer(to: &rhsCount) {
                                submessageSchema.invokeWitness(.arrayGetCount(pointer: rhsPointer, result: $0))
                            }
                            guard lhsCount == rhsCount else { return false }
                            for i in 0..<lhsCount {
                                var lhsStorage: Unmanaged<MessageStorage>? = nil
                                var rhsStorage: Unmanaged<MessageStorage>? = nil
                                withUnsafeMutablePointer(to: &lhsStorage) {
                                    submessageSchema.invokeWitness(
                                        .arrayGetElementStorage(pointer: lhsPointer, index: i, result: $0)
                                    )
                                }
                                withUnsafeMutablePointer(to: &rhsStorage) {
                                    submessageSchema.invokeWitness(
                                        .arrayGetElementStorage(pointer: rhsPointer, index: i, result: $0)
                                    )
                                }
                                guard
                                    lhsStorage!.takeUnretainedValue().isEqual(to: rhsStorage!.takeUnretainedValue())
                                else {
                                    return false
                                }
                            }
                            return true
                        }
                    }
                    guard isEqual else { return false }

                case .fixed32, .uint32:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [UInt32].self) else {
                        return false
                    }
                case .fixed64, .uint64:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [UInt64].self) else {
                        return false
                    }
                case .float:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Float].self) else {
                        return false
                    }
                case .int32, .sfixed32, .sint32:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Int32].self) else {
                        return false
                    }
                case .int64, .sfixed64, .sint64:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [Int64].self) else {
                        return false
                    }
                case .string:
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: [String].self) else {
                        return false
                    }
                default:
                    preconditionFailure("Unreachable")
                }

            case .scalar:
                switch field.rawFieldType {
                case .bytes:
                    guard isPresent(field) else { continue }
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: Data.self) else {
                        return false
                    }

                case .group, .message:
                    guard isPresent(field) else { continue }
                    let offset = schema.byteOffset(of: field)
                    let submessageSchema = messageSchema(for: field)
                    let lhsSubmessage = withRawPointer(at: offset) { lhsPointer -> MessageStorage in
                        var lhsStorage: Unmanaged<MessageStorage>? = nil
                        withUnsafeMutablePointer(to: &lhsStorage) {
                            submessageSchema.invokeWitness(.messageGetStorage(pointer: lhsPointer, result: $0))
                        }
                        return lhsStorage!.takeUnretainedValue()
                    }
                    let rhsSubmessage = other.withRawPointer(at: offset) { rhsPointer -> MessageStorage in
                        var rhsStorage: Unmanaged<MessageStorage>? = nil
                        withUnsafeMutablePointer(to: &rhsStorage) {
                            submessageSchema.invokeWitness(.messageGetStorage(pointer: rhsPointer, result: $0))
                        }
                        return rhsStorage!.takeUnretainedValue()
                    }
                    guard lhsSubmessage.isEqual(to: rhsSubmessage) else {
                        return false
                    }

                case .string:
                    guard isPresent(field) else { continue }
                    guard isAssumedPresentField(field, equalToSameFieldIn: other, type: String.self) else {
                        return false
                    }

                default:
                    // Do nothing. The fields were all bitwise-compared above.
                    continue
                }

            default:
                preconditionFailure("Unreachable")
            }
        }
        return true
    }

    /// Returns whether the given assumed-present field in the receiver is equal to the same field
    /// in the other storage, given the expected type of that field.
    private func isAssumedPresentField<T: Equatable>(
        _ field: MessageSchema.Field,
        equalToSameFieldIn other: MessageStorage,
        type: T.Type
    ) -> Bool {
        let offset = schema.byteOffset(of: field)
        return withTypedPointer(at: offset, as: T.self) { selfPointer in
            other.withTypedPointer(at: offset, as: T.self) { otherPointer in
                selfPointer.pointee == otherPointer.pointee
            }
        }
    }
}
