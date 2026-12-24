// Sources/SwiftProtobuf/MapEntryWorkingSpace.swift - Temporary stack storage for map entries
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Manages stack-allocated temporary message storage views used to encode, decode, merge, and validate map entries with
/// zero heap allocations.
///
// -----------------------------------------------------------------------------

/// Provides temporary stack-allocated `MutableMessageStorageView` buffers for map entries.
///
/// Map entries are represented on the wire as messages with two fields (key and value), so their storage size is
/// strictly bounded (at most ~48 bytes). Using `withUnsafeTemporaryAllocation` avoids heap allocations for temporary
/// map-entry storage during encode, decode, `FieldMask` merging, and `isInitialized` checks.
enum MapEntryWorkingSpace {
    /// Leading prefix reserved immediately before `base` to hold the working space's `RareStorage?` slot while keeping
    /// `base` 8-byte aligned.
    static let rarePrefixSize = MemoryLayout<UInt64>.stride

    /// Negative byte offset from `base` to the leading `RareStorage?` slot stored in `MessageSchema.rareOffset`.
    static let rareOffsetFromBase = -Int16(rarePrefixSize)

    /// Resolves the map entry schema for `submessageOrEnumIndex` in `ownerSchema`, allocates a temporary
    /// zero-initialized buffer (typically on the stack), and invokes `body` with a `MutableMessageStorageView` backed
    /// by that buffer.
    ///
    /// Returns `nil` without invoking `body` if the map entry schema cannot be resolved (for example, if the value type
    /// is a weakly-imported message or enum that was not linked).
    @discardableResult
    static func withWorkingSpace<Result>(
        for submessageOrEnumIndex: Int,
        in ownerSchema: MessageSchema,
        _ body: (inout MutableMessageStorageView) throws -> Result
    ) rethrows -> Result? {
        let token = SubmessageOrEnumToken(index: submessageOrEnumIndex)
        guard let resolved = ownerSchema.submessageOrEnumResolver(token) else {
            return nil
        }
        guard case .message(let mapEntrySchema) = resolved else {
            preconditionFailure("map entry should have resolved to a message schema; this is a generator bug")
        }
        return try withWorkingSpace(schema: mapEntrySchema, body)
    }

    /// Allocates a temporary zero-initialized buffer for `mapEntrySchema` and invokes `body` with a
    /// `MutableMessageStorageView` backed by that buffer, deinitializing any present non-trivial fields before
    /// returning.
    static func withWorkingSpace<Result>(
        schema mapEntrySchema: MessageSchema,
        _ body: (inout MutableMessageStorageView) throws -> Result
    ) rethrows -> Result {
        let byteCount = Self.rarePrefixSize + max(mapEntrySchema.storageSize, 1)
        return try withUnsafeTemporaryAllocation(
            byteCount: byteCount,
            alignment: MemoryLayout<UInt64>.alignment
        ) { buffer in
            try runWithBuffer(buffer, byteCount: mapEntrySchema.storageSize, schema: mapEntrySchema, body)
        }
    }

    /// Kept in a separate method outside `withUnsafeTemporaryAllocation` to work around the Swift 6.3/6.4 SILGen
    /// throwing-closure lowering bug documented in `MessageStorageView+Witnesses.swift`.
    private static func runWithBuffer<Result>(
        _ buffer: UnsafeMutableRawBufferPointer,
        byteCount: Int,
        schema mapEntrySchema: MessageSchema,
        _ body: (inout MutableMessageStorageView) throws -> Result
    ) rethrows -> Result {
        let rawStart = buffer.baseAddress!
        let rarePtr = rawStart.bindMemory(to: RareStorage?.self, capacity: 1)
        rarePtr.initialize(to: nil)
        let base = rawStart + Self.rarePrefixSize
        if byteCount > 0 {
            base.withMemoryRebound(to: UInt8.self, capacity: byteCount) {
                $0.initialize(repeating: 0, count: byteCount)
            }
        }
        var view = MutableMessageStorageView(
            unmanagedSchema: .passUnretained(mapEntrySchema),
            base: base
        )
        defer {
            view.deinitializeAllNontrivialFields()
            rarePtr.deinitialize(count: 1)
        }
        return try body(&view)
    }
}
