// Sources/SwiftProtobuf/ExtensionStorage+ModifyHelpers.swift - Out-of-line helpers for extension `_modify`
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Out-of-line slot lookup helpers shared by generated extension `_modify` accessors. Kept in a separate file from
/// `ExtensionStorage+Modify.swift` so client-inlined wrappers are never pulled into per-file static archives.
///
// -----------------------------------------------------------------------------

extension ExtensionStorage {
    /// Looks up the entry slot for `ext`, returning its non-negative index if present or `~insertionIndex` if absent.
    @inline(never)
    public func lookupModifySlot(for ext: ExtensionSchema) -> Int {
        let (index, found) = index(forFieldNumber: ext.field.fieldNumber)
        return found ? index : ~index
    }

    /// Ensures an entry exists for the weakly-imported singular message extension `ext` and returns its entry index.
    @inline(never)
    public func ensureWeakMessageModifySlot(for ext: ExtensionSchema) -> Int {
        let (index, found) = index(forFieldNumber: ext.field.fieldNumber)
        if !found {
            insertDefaultMessageEntry(for: ext, at: index)
        }
        return index
    }
}
