// Sources/SwiftProtobuf/MessageStorageView+Hashing.swift - Table-driven message hashing
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Implementation of hashing for `MessageStorageView`.
///
// -----------------------------------------------------------------------------

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

extension MessageStorageView {
    /// Hashes the values of this message's fields into the given hasher.
    ///
    /// As required by the definitions of those operations, hashing -- like equality -- considers field presence. That
    /// is, a message containing an integer field set to 100 will hash differently from one where that field is not
    /// present but has a default defined to be 100.
    @inline(never)
    func hash(into hasher: inout Hasher) {
        withSchema { schema in
            // Hash all of the trivial values (including has-bits and oneof discriminators) as a single
            // slice of bytes up front.
            let firstNontrivialStorageOffset = schema.firstNontrivialOffset
            if firstNontrivialStorageOffset != 0 {
                hasher.combine(bytes: UnsafeRawBufferPointer(start: base, count: firstNontrivialStorageOffset))
            }
            // An empty rare storage contributes nothing to the hash, so a message whose rare storage
            // was never allocated hashes the same as one whose storage is allocated but empty.
            if let rareRaw = (base + Int(schema.rareOffset)).load(as: UnsafeRawPointer?.self) {
                Unmanaged<RareStorage>.fromOpaque(rareRaw)._withUnsafeGuaranteedRef { $0.hash(into: &hasher) }
            }

            // If the message contains only trivial fields, we are done since we hashed them above.
            guard firstNontrivialStorageOffset != schema.storageSize else {
                return
            }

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
                let ptr = base + schema.byteOffset(of: field)

                switch field.fieldMode.cardinality {
                case .map:
                    let mapSchema = schema.messageSchema(for: field)
                    withUnsafeMutablePointer(to: &hasher) {
                        mapSchema.invokeWitness(.mapHash(pointer: ptr, hasher: $0))
                    }

                case .array:
                    switch field.rawFieldType {
                    case .bool:
                        ptr.bindMemory(to: [Bool].self, capacity: 1).pointee.hash(into: &hasher)
                    case .bytes:
                        ptr.bindMemory(to: [Data].self, capacity: 1).pointee.hash(into: &hasher)
                    case .double:
                        ptr.bindMemory(to: [Double].self, capacity: 1).pointee.hash(into: &hasher)
                    case .enum:
                        forEachRawValue(inAssumedPresentRepeatedEnumField: field) {
                            $0.hash(into: &hasher)
                            return .continue
                        }
                    case .group, .message:
                        hashAssumedPresentRepeatedMessageField(field, into: &hasher)
                    case .fixed32, .uint32:
                        ptr.bindMemory(to: [UInt32].self, capacity: 1).pointee.hash(into: &hasher)
                    case .fixed64, .uint64:
                        ptr.bindMemory(to: [UInt64].self, capacity: 1).pointee.hash(into: &hasher)
                    case .float:
                        ptr.bindMemory(to: [Float].self, capacity: 1).pointee.hash(into: &hasher)
                    case .int32, .sfixed32, .sint32:
                        ptr.bindMemory(to: [Int32].self, capacity: 1).pointee.hash(into: &hasher)
                    case .int64, .sfixed64, .sint64:
                        ptr.bindMemory(to: [Int64].self, capacity: 1).pointee.hash(into: &hasher)
                    case .string:
                        ptr.bindMemory(to: [String].self, capacity: 1).pointee.hash(into: &hasher)
                    default:
                        preconditionFailure("Unreachable")
                    }

                case .scalar:
                    switch field.rawFieldType {
                    case .bytes:
                        ptr.bindMemory(to: Data.self, capacity: 1).pointee.hash(into: &hasher)

                    case .group, .message:
                        singularSubmessageStorageView(
                            forAssumedPresentField: field,
                            at: ptr,
                            parentSchema: schema
                        ).hash(into: &hasher)

                    case .string:
                        ptr.bindMemory(to: String.self, capacity: 1).pointee.hash(into: &hasher)

                    default:
                        continue
                    }

                default:
                    preconditionFailure("Unreachable")
                }
            }
        }
    }
}
