#include "CBenchmarkSupport.h"

__attribute__((noinline))
void swift_protobuf_benchmark_blackhole(const void *ptr) {
    (void)ptr;
    __asm__ __volatile__("" : : "r"(ptr) : "memory");
}

__attribute__((noinline))
void swift_protobuf_benchmark_touch(void *ptr) {
    __asm__ __volatile__("" : "+r"(ptr) : : "memory");
}

__attribute__((noinline))
void swift_protobuf_callgrind_measure(void (*fn)(void *), void *ctx) {
    fn(ctx);
    // Barrier prevents tail-call elimination so Callgrind sees both entry and
    // return of `swift_protobuf_callgrind_measure` for `--toggle-collect`.
    __asm__ __volatile__("" : : : "memory");
}
