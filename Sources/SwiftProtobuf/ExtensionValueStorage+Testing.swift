// Sources/SwiftProtobuf/ExtensionValueStorage+Testing.swift - Test helpers for ExtensionValueStorage
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------
///
/// Package-scoped testing helpers for `ExtensionValueStorage`, kept in a separate file so non-test per-file static
/// builds do not link them.
///
// -----------------------------------------------------------------------------

extension ExtensionValueStorage {
    /// Moves the stored value out and frees any fallback heap allocation.
    ///
    /// Intended for unit tests exercising synthetic oversized value types with a trivial schema whose `deinit` is a
    /// no-op for the value bytes.
    package mutating func takeAndDeallocateForTesting<Value>(as type: Value.Type) -> Value {
        let result = takeValue(as: type)
        if !Self.isStoredInline(Value.self) {
            Self.unpackHeapPointer(from: storage).deallocate()
            storage = (0, 0, 0)
        }
        return result
    }
}
