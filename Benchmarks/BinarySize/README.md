# Binary size benchmarks

These benchmarks measure how much binary size SwiftProtobuf adds to a client
that uses it in a particular way. Each scenario in `Scenarios/` is a tiny
executable that uses the messages in
`Protos/Benchmarks/BinarySize/size_benchmark.proto` in one way, such as only
reading and writing fields.

The scenarios are linked the way a client that cares about binary size would
link them: the runtime and the generated code are static archives, and the
linker strips anything that isn't used. `size_report.py` then reads the map
file written by the linker and attributes every byte of the executable to the
input that contributed it:

| Bucket | Contents |
| :-- | :-- |
| generated | Code generated from the benchmark protos |
| runtime | The SwiftProtobuf runtime, except for the well-known types |
| runtime (WKTs) | The well-known types (and `descriptor.proto`) generated into the runtime |
| scenario | The scenario's own code |
| toolchain/system | Startup code and other libraries linked by the toolchain |
| linker-synthesized | Bytes the linker creates itself, such as symbol tables and stubs |

Sizes are allocated bytes (the code and data that are loaded at runtime), so
they don't include symbol tables or debug info that would be stripped from a
shipping binary.

## Running

```sh
make size-benchmarks
```

This writes `Benchmarks/BinarySize/.build/current/report.json` and
`report.md`. To compare against another revision, pass a git ref:

```sh
make size-benchmarks SIZE_BENCHMARKS_BASELINE=origin/table-driven-branch
```

The ref is checked out into a temporary worktree, and the scenarios are built
against its runtime and `protoc-gen-swift`. The benchmark sources and protos
always come from the current checkout, so only changes to the runtime and the
generator show up in `Benchmarks/BinarySize/.build/comparison.md`.

Besides the size of each bucket, the comparison lists the symbols that were
added, removed, or changed in size or bucket in each scenario, largest change
first and demangled when `swift demangle` is available. Pass `--symbol-limit`
to `size_report.py compare` to show more than 20 symbols of each kind. Symbols
that the compiler names after a counter or their contents, such as string
literals, are combined into one `<anonymous constants in ...>` entry per
bucket, so that unrelated changes don't show up as renamed symbols.

`size_report_test.py` has unit tests for the map parsers and the report
formatting; `run_benchmarks.sh` runs them first.

## Continuous integration

The `Binary Size` workflow (`.github/workflows/binary_size.yml`) runs the
benchmarks on Linux for every pull request and every push to the branch. For a
pull request, it measures the pull request merged into the latest base branch
and compares it against that base branch, which is about the same as running
this on the pull request's branch:

```sh
make size-benchmarks SIZE_BENCHMARKS_BASELINE=origin/table-driven-branch
```

For a push, it compares the pushed commit against its first parent.

The comparison and the report are shown on the workflow run's summary page,
and the JSON reports and linker maps are uploaded as the `binary-size-report`
artifact. The workflow only reports sizes; it doesn't fail when they grow.

For pull requests, the artifact also has a `pr.json` with the pull request's
number and head commit. The `Binary Size Comment` workflow on the default
branch uses it to post the comparison as a comment on the pull request,
updating the same comment on each push. That workflow runs separately with
permission to comment, because this one can't when the pull request comes from
a fork.

## Adding a scenario

Add a file to `Scenarios/` with an `@main` type and add its name to `SCENARIOS`
in `run_benchmarks.sh`. Derive the values the scenario uses from its command
line arguments, so that the optimizer can't remove the work being measured.

Scenarios can also assert that symbols are or aren't present in the linked
executable, using the `// HAS-SYMBOL:` and `// HAS-SYMBOL-NOT:` directives
understood by `CompileTests/WeakImports/check_symbols.py`.

## Caveats

The runtime is compiled with whole-module optimization, like a release build
would be. That lets the compiler put code in a different object file than the
source file it came from (for example, a specialization of a generic runtime
function for one of the well-known types can end up in any of the runtime's
object files), so the split between "runtime" and "runtime (WKTs)" is
approximate. The split between generated code, the runtime, and the scenario is
exact, because those are separate modules, except that on ELF platforms the
linker merges identical string literals and constants from all files into
sections of its own, which are counted as "linker-synthesized".

## Platform differences

On Darwin, the linker removes unused code at the level of individual functions
(`-dead_strip`). On Linux, the scenarios are linked with `ld.lld
--gc-sections`, which can only remove whole sections, so the Linux numbers can
include parts of the runtime that a scenario never uses.
