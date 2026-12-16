# Runtime instruction-count benchmarks

These benchmarks measure deterministic runtime cost across the `SwiftProtobuf`
runtime and generated code using [`ordo-one/package-benchmark`](https://github.com/ordo-one/package-benchmark),
tracking retired CPU instructions (primary metric) alongside heap allocation
counts (`mallocCountTotal`), ARC retain/release counts, and CPU time.

On Linux environments where hardware PMU counters are unavailable (such as
virtualized CI runners), `run_benchmarks.sh` automatically supports
deterministic `Ir` instruction counting via `valgrind --tool=callgrind` using
`CallgrindDriver`, paired with native `ordo-one/package-benchmark` allocation
and ARC metrics.

## Package layout

`Benchmarks/Runtime/` is a standalone Swift package so that the root
`Package.swift` remains dependency-free and keeps its existing platform
constraints.

* `Protos/Benchmarks/Runtime/` — Edition 2023 schemas (`runtime_benchmark.proto`
  and `runtime_benchmark_extensions.proto`), compatible with both `main` and
  `table-driven-branch`.
* `Sources/RuntimeBenchmarkProtos/` — Generated `.pb.swift` outputs live here at
  build time and are intentionally ignored by git so the same suite compiles
  cleanly across revisions with different codegen representations.
* `Sources/RuntimeBenchmarkFixtures/` — Deterministic messages and pre-encoded
  Binary, JSON, TextFormat, and Well-Known Type payloads.
* `Sources/RuntimeBenchmarkWorkloads/` — Shared workload definitions across all
  six benchmark categories.
* `Sources/CallgrindDriver/` — Lightweight driver executable (without
  `jemalloc`) used for Linux Valgrind/Callgrind `Ir` measurement.
* `Benchmarks/` — Six `ordo-one/package-benchmark` targets:
  * `Accessors` — Message construction, field population, scalar/non-trivial
    getters & setters, in-place mutations, presence checks, and `oneof` switching.
  * `CopyAndIdentity` — No-mutate copies, COW copy+mutate, equality, hashing,
    and `isInitialized`.
  * `BinaryFormat` — Binary encode/decode across trivial, small (`[UInt8]` and
    `Data`), large dense/heap-spill/sparse, tree, deep linear chain, packed &
    expanded repeated fields, unordered & deterministic maps, unknown fields,
    `merge(serializedBytes:)`, and delimited groups.
  * `JSONFormat` — JSON encode/decode across shapes, maps,
    `ignoreUnknownFields`, and Well-Known Types (`Any`, `Timestamp`, `Duration`,
    `Struct`, `FieldMask`).
  * `TextFormat` — TextFormat encode/decode across small, large dense, and tree
    messages.
  * `Extensions` — Paired non-extension vs. extension accessors, COW copies, and
    Binary/JSON/Text codecs across 4 and 16 extensions.

## Running locally

Measure the current working tree:

```sh
make runtime-benchmarks
```

Compare against a single baseline ref (e.g. `origin/main` or `HEAD^1`):

```sh
make runtime-benchmarks RUNTIME_BENCHMARKS_BASELINES=origin/main
```

Compare against two baselines (e.g. both `origin/main` and `HEAD^1` on
`table-driven-branch`):

```sh
make runtime-benchmarks RUNTIME_BENCHMARKS_BASELINES="origin/main HEAD^1"
```

Pass flags directly to `run_benchmarks.sh` for filtering or forcing Linux
Callgrind mode:

```sh
./Benchmarks/Runtime/run_benchmarks.sh --target BinaryFormat --filter Encode_DeepChain
./Benchmarks/Runtime/run_benchmarks.sh --callgrind --baseline origin/main
```

Outputs are written under `Benchmarks/Runtime/.build/`:

* `current/report.json` & `current/report.md` — Normalized single-revision
  metrics.
* `comparison.md` — Compact comparison report suitable for pull request
  comments (notable changes `|Δ| ≥ 1%` or allocation changes, per-category
  geometric mean summary, and collapsible full table).
* `comparison-details.md` — Full percentile (p50/p90/p99), allocation, ARC
  retain/release, and CPU breakdown.

`benchmark_report_test.py` contains unit tests for output parsing, Callgrind
fallback, and single/dual-baseline Markdown formatting; `run_benchmarks.sh`
runs them first.

## Caveats

* **Cold `ReflectionTable` decompression:** Schema reflection tables that lazily
  decompress once per process are warmed up before measurement so benchmarks
  track steady-state cost.
* **Linux dependencies:** `ordo-one/package-benchmark` tracks heap allocations
  and ARC traffic via its bundled `malloc-interposer` with no external system
  allocator library required. Deterministic Linux instruction counts on
  virtualized hosts where hardware PMU counters are unavailable require
  `valgrind` (`valgrind --tool=callgrind`).
