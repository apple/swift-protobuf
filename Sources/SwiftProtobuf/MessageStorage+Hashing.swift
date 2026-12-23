// Sources/SwiftProtobuf/MessageStorage+Hashing.swift - Table-driven message storage hashing
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implementation of hashing for `MessageStorage`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorage {
    /// Hashes the values of this storage object's fields into the given hasher.
    ///
    /// As required by the definitions of those operations, hashing -- like equality -- considers
    /// field presence. That is, a message containing an integer field set to 100 will hash
    /// differently from one where that field is not present but has a default defined to be 100.
    @inline(never)
    func hash(into hasher: inout Hasher) {
        withUnsafeMutablePointers { headerPtr, elementsPtr in
            let schema = headerPtr.pointee.schema
            // Hash all of the trivial values (including has-bits and oneof discriminators) as a single
            // slice of bytes up front.
            let firstNontrivialStorageOffset = schema.firstNontrivialOffset
            if firstNontrivialStorageOffset != 0 {
                hasher.combine(bytes: UnsafeRawBufferPointer(start: elementsPtr, count: firstNontrivialStorageOffset))
            }
            // An empty rare storage contributes nothing to the hash, so a message whose rare storage
            // was never allocated hashes the same as one whose storage is allocated but empty.
            headerPtr.pointee.rareStorage?.hash(into: &hasher)

            // If the message contains only trivial fields, we are done since we hashed them above.
            guard firstNontrivialStorageOffset != schema.storageSize else {
                return
            }

            let base = UnsafeMutableRawPointer(elementsPtr)
            for field in schema.fields {
                switch field.fieldMode.cardinality {
                case .map:
                    guard isPresent(field) else { continue }
                    hashMapField(field, into: &hasher)

                case .array:
                    guard isPresent(field) else { continue }
                    let offset = schema.byteOffset(of: field)
                    switch field.rawFieldType {
                    case .bool:
                        hasher.combine((base + offset).bindMemory(to: [Bool].self, capacity: 1).pointee)
                    case .bytes:
                        hasher.combine((base + offset).bindMemory(to: [Data].self, capacity: 1).pointee)
                    case .double:
                        hasher.combine((base + offset).bindMemory(to: [Double].self, capacity: 1).pointee)
                    case .enum:
                        forEachRawValue(inAssumedPresentRepeatedEnumField: field) {
                            $0.hash(into: &hasher)
                            return .continue
                        }
                    case .group, .message:
                        forEachMessage(inAssumedPresentRepeatedMessageField: field) {
                            $0.hash(into: &hasher)
                            return .continue
                        }
                    case .fixed32, .uint32:
                        hasher.combine((base + offset).bindMemory(to: [UInt32].self, capacity: 1).pointee)
                    case .fixed64, .uint64:
                        hasher.combine((base + offset).bindMemory(to: [UInt64].self, capacity: 1).pointee)
                    case .float:
                        hasher.combine((base + offset).bindMemory(to: [Float].self, capacity: 1).pointee)
                    case .int32, .sfixed32, .sint32:
                        hasher.combine((base + offset).bindMemory(to: [Int32].self, capacity: 1).pointee)
                    case .int64, .sfixed64, .sint64:
                        hasher.combine((base + offset).bindMemory(to: [Int64].self, capacity: 1).pointee)
                    case .string:
                        hasher.combine((base + offset).bindMemory(to: [String].self, capacity: 1).pointee)
                    default:
                        preconditionFailure("Unreachable")
                    }

                case .scalar:
                    switch field.rawFieldType {
                    case .bytes:
                        guard isPresent(field) else { continue }
                        let offset = schema.byteOffset(of: field)
                        hasher.combine((base + offset).bindMemory(to: Data.self, capacity: 1).pointee)

                    case .group, .message:
                        guard isPresent(field) else { continue }
                        messageStorage(forAssumedPresentSingularMessageField: field).hash(into: &hasher)

                    case .string:
                        guard isPresent(field) else { continue }
                        let offset = schema.byteOffset(of: field)
                        hasher.combine((base + offset).bindMemory(to: String.self, capacity: 1).pointee)

                    default:
                        // Do nothing. Trivial fields were hashed above.
                        continue
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            }
        }
    }
}
