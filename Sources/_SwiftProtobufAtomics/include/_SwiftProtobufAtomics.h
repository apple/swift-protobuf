// Sources/_SwiftProtobufAtomics/include/_SwiftProtobufAtomics.h - C11 atomic pointer shims
//
// Copyright (c) 2014 - 2026 Apple Inc. and the project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See LICENSE.txt for license information:
// https://github.com/apple/swift-protobuf/blob/main/LICENSE.txt
//
// -----------------------------------------------------------------------------

#ifndef SWIFTPROTOBUF_ATOMICS_H
#define SWIFTPROTOBUF_ATOMICS_H

#if defined(__APPLE__)
static inline const void *_Nullable _pb_atomic_load_acquire(
    const void *_Nullable const *_Nonnull slot) {
  return __atomic_load_n(slot, __ATOMIC_ACQUIRE);
}

static inline void _pb_atomic_store_release(
    const void *_Nullable *_Nonnull slot,
    const void *_Nullable value) {
  __atomic_store_n(slot, value, __ATOMIC_RELEASE);
}
#endif

#endif  // SWIFTPROTOBUF_ATOMICS_H
