// Sources/SwiftProtobuf/MapEntryWorkingSpace.swift - Temporary storage cache for map entries
//
// Copyright (c) 2014 - 2025 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Manages temporary message storage objects used to encode and decode map
/// entries.
///
// -----------------------------------------------------------------------------

/// Manages temporary message storage objects used to encode and decode map entries.
///
/// Map entries are represented on the wire as messages with two fields -- the key and the value.
/// We don't want to generate full message types for these because they would be mostly bloat. The
/// key observation is that we still store maps as Swift `Dictionary`s in memory; the message
/// representation is only used when encoding/decoding.
///
/// The encode/decode loop for a message creates an instance of this type to get the
/// `MessageStorage` objects that it uses as temporary workspace before/after transferring the key
/// and value into/out of the dictionary. This allows map entry serialization to be implemented in
/// essentially the same fashion as other types.
struct MapEntryWorkingSpace {
    /// Lazily allocated cache box so messages without map fields pay only a single `nil` pointer
    /// check on the stack.
    private final class Cache {
        var cachedIndex: Int
        var cachedStorage: MessageStorage
        var overflow: [(index: Int, storage: MessageStorage)] = []

        init(index: Int, storage: MessageStorage) {
            self.cachedIndex = index
            self.cachedStorage = storage
        }
    }

    /// The schema of the message that contains the map field being encoded/decoded.
    private let ownerSchema: MessageSchema

    /// Lazily allocated cache of reusable map-entry `MessageStorage` instances.
    private var cache: Cache? = nil

    /// Creates a new map entry working space for the message with the given schema.
    init(ownerSchema: MessageSchema) {
        self.ownerSchema = ownerSchema
    }

    /// Creates a fresh `MessageStorage` for a map entry without allocating a cache, for callers
    /// that iterate a map field at most once (such as encoding, FieldMask merging, or
    /// initialization checks).
    static func makeStorage(for submessageOrEnumIndex: Int, in ownerSchema: MessageSchema) -> MessageStorage? {
        let token = SubmessageOrEnumToken(index: submessageOrEnumIndex)
        guard let resolved = ownerSchema.submessageOrEnumResolver(token) else {
            return nil
        }
        guard case .message(let mapEntrySchema) = resolved else {
            preconditionFailure("map entry should have resolved to a message schema; this is a generator bug")
        }
        return MessageStorage.create(schema: mapEntrySchema)
    }

    /// Returns a clean `MessageStorage` used to encode/decode map entries with the given
    /// submessage/enum index, creating it if necessary or resetting a cached instance for reuse.
    /// Returns `nil` if the map entry schema cannot be resolved (e.g. if the value type is a
    /// weak-imported message/enum that is not linked).
    mutating func storage(for submessageOrEnumIndex: Int) -> MessageStorage? {
        if let cache {
            if submessageOrEnumIndex == cache.cachedIndex {
                cache.cachedStorage.resetForReuse()
                return cache.cachedStorage
            }
            for entry in cache.overflow where entry.index == submessageOrEnumIndex {
                entry.storage.resetForReuse()
                return entry.storage
            }
            guard let storage = Self.makeStorage(for: submessageOrEnumIndex, in: ownerSchema) else {
                return nil
            }
            cache.overflow.append((index: submessageOrEnumIndex, storage: storage))
            return storage
        }

        guard let storage = Self.makeStorage(for: submessageOrEnumIndex, in: ownerSchema) else {
            return nil
        }
        self.cache = Cache(index: submessageOrEnumIndex, storage: storage)
        return storage
    }
}
