// Sources/SwiftProtobuf/RareStorage+ModifyHelpers.swift - Out-of-line helpers for extension `_modify`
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
/// `RareStorage+Modify.swift` so client-inlined wrappers are never pulled into per-file static archives.
///
// -----------------------------------------------------------------------------

extension RareStorage {
    /// Looks up the entry slot for `ext`, returning its non-negative index if a compatible entry is present or
    /// `~insertionIndex` if absent or occupied by an incompatible extension.
    @inline(never)
    public func lookupModifySlot(for ext: ExtensionSchema) -> Int {
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        if found, entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) {
            return index
        }
        return ~index
    }

    /// Ensures a compatible entry exists for the weakly-imported singular message extension `ext` and returns its entry
    /// index.
    @inline(never)
    public func ensureWeakMessageModifySlot(for ext: ExtensionSchema) -> Int {
        let (index, found) = index(forFieldNumber: ext.cachedFieldNumber)
        if !found {
            insertDefaultMessageEntry(for: ext, at: index)
        } else if !entries.unsafelyUnwrapped[index].value.schema.isCompatible(with: ext) {
            assert(self !== RareStorage.empty, "The shared empty rare storage must not be mutated")
            entries.unsafelyUnwrapped[index].value = ExtensionValueStorage(initializingSchema: ext) { pointer in
                ext.messageSchema.invokeWitness(.directMessageInitializeDefault(pointer: pointer))
            }
        }
        return index
    }
}
