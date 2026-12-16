#ifndef SWIFT_PROTOBUF_BENCHMARK_SUPPORT_H
#define SWIFT_PROTOBUF_BENCHMARK_SUPPORT_H

// Non-inlinable opaque sink used by workloads to prevent dead-code elimination
// without boxing values or depending on jemalloc under Valgrind.
void swift_protobuf_benchmark_blackhole(const void *ptr);

// Non-inlinable opaque read/write barrier on an in-place value used by
// mutation loops to prevent dead-store elimination and store-to-load
// forwarding without copying or altering reference counts.
void swift_protobuf_benchmark_touch(void *ptr);

// Stable C symbol toggled by `valgrind --tool=callgrind --collect-atstart=no
// --toggle-collect=swift_protobuf_callgrind_measure` so only the measured loop
// contributes to Callgrind's `Ir` instruction count.
void swift_protobuf_callgrind_measure(void (*fn)(void *), void *ctx);

#endif
