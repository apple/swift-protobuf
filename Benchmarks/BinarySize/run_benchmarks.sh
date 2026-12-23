#!/bin/bash
#
# Builds the binary size benchmark scenarios, links them against static archives
# of the runtime and the generated code, and reports how many bytes of each
# executable come from generated code, the SwiftProtobuf runtime, and everything
# else.
#
# This uses the same generator options, compiler flags, and linker flags as
# CompileTests/WeakImports/run_test.sh, and like it, invokes the compiler and
# linker directly instead of going through SwiftPM. The main differences are:
#
# - CompileTests/WeakImports builds the runtime with `swift build -c release`,
#   which uses whole-module optimization (and on Linux puts the whole runtime
#   in a single object file). Here, the runtime is compiled (with the same
#   flags) without whole-module optimization, one object file per source file,
#   and put in a static archive, like Bazel builds it by default.
# - On Linux, everything is compiled with `-Xfrontend -function-sections` and
#   linked with `lld` and `--gc-sections` so unreferenced hidden functions are
#   dead-stripped and `size_report.py` can read `lld`'s map format.
#
# With `--baseline <ref>`, the same scenarios are also built against the runtime
# and `protoc-gen-swift` from `<ref>` (checked out into a temporary git worktree)
# and the two results are compared. The benchmark sources and protos always come
# from the current checkout, so only changes to the runtime and the generator
# show up in the comparison.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

SWIFT="${SWIFT:-swift}"
SWIFTC="${SWIFTC:-swiftc}"
PYTHON="${PYTHON:-python3}"
# Don't leave `__pycache__` directories in the source tree.
export PYTHONDONTWRITEBYTECODE=1

BUILD_ROOT="${SCRIPT_DIR}/.build"
BASELINE_REF=""

usage() {
  echo "Usage: $0 [options]"
  echo ""
  echo "Options:"
  echo "  --baseline <ref>     Also measure <ref> and compare the results against it"
  echo "  --build-dir <dir>    Directory for build outputs (default: ${BUILD_ROOT})"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --baseline)
      BASELINE_REF="$2"
      shift 2
      ;;
    --build-dir)
      BUILD_ROOT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

mkdir -p "${BUILD_ROOT}"
BUILD_ROOT="$(cd "${BUILD_ROOT}" && pwd)"

OS="$(uname -s)"
PLATFORM="$(echo "${OS}" | tr '[:upper:]' '[:lower:]')-$(uname -m)"
TOOLCHAIN="$("${SWIFTC}" --version 2>/dev/null | head -n1)"

# Settings shared by everything we compile. These match the settings used by
# CompileTests/WeakImports, which are what a client that cares about binary size
# would likely use.
SWIFT_FLAGS=(
  -O
  -swift-version 6
  -Xfrontend -internalize-at-link
)
CLIENT_FLAGS=(
  -Xfrontend -disable-reflection-metadata
  -Xfrontend -disable-reflection-names
)

# The generated code uses weak imports, which look up some symbols by name at
# runtime, so the executables need to allow unresolved symbols and (on Linux)
# export their symbols. On Linux, lld is used because size_report.py reads its
# linker map format, and `-function-sections` with `--gc-sections` lets the
# linker dead-strip unreferenced hidden functions within linked object files.
LINK_FLAGS=()
if [ "${OS}" = "Darwin" ]; then
  LINK_FLAGS+=(
    -Xlinker -dead_strip
    -Xlinker -undefined -Xlinker dynamic_lookup
  )
else
  SWIFT_FLAGS+=(
    -Xfrontend -function-sections
  )
  LINK_FLAGS+=(
    -use-ld=lld
    -Xlinker --gc-sections
    -Xlinker -export-dynamic
    -Xlinker --unresolved-symbols=ignore-in-object-files
  )
fi

# Scenarios are listed explicitly so that their order in reports is stable.
SCENARIOS=(
  Empty
  Accessors
  AccessorsExt
  BinaryParse
  BinarySerialize
  BinaryParseExt
  BinarySerializeExt
  TextParse
  TextSerialize
  JSONParse
  JSONSerialize
  All
  AllExt
  WellKnownTypes
  LargeSchema
)

# Scenarios are built in parallel, one per CPU.
if [ -z "${JOBS:-}" ]; then
  JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
fi
if ! [ "${JOBS}" -ge 1 ] 2>/dev/null; then
  JOBS=1
fi

PROTO_DIR="${REPO_ROOT}/Protos/Benchmarks/BinarySize"

echo "==> Testing size_report.py..."
"${PYTHON}" "${SCRIPT_DIR}/size_report_test.py"

# The host `protoc` is only used to parse the benchmark protos, so the same one
# is used for every measured revision.
PROTOC="${PROTOC:-}"
if [ -z "${PROTOC}" ]; then
  echo "==> Building protoc..."
  "${SWIFT}" build --package-path "${REPO_ROOT}" --product protoc
  PROTOC="$("${SWIFT}" build --package-path "${REPO_ROOT}" --show-bin-path)/protoc"
fi

# Compiles, links, and runs one scenario against the runtime and generated
# modules in an output directory.
#
#   build_scenario <output directory> <scenario> [check_symbols: 1|0]
build_scenario() {
  local out="$1"
  local scenario="$2"
  local check_symbols="${3:-1}"
  local source="${SCRIPT_DIR}/Scenarios/${scenario}.swift"
  local binary="${out}/scenarios/${scenario}"
  local map="${out}/scenarios/${scenario}.map"

  local extra_includes=()
  if [ -d "${out}/runtime/_SwiftProtobufAtomics" ]; then
    extra_includes+=(-I "${out}/runtime/_SwiftProtobufAtomics")
  fi

  set -x
  "${SWIFTC}" "${SWIFT_FLAGS[@]}" "${CLIENT_FLAGS[@]}" -parse-as-library \
    -module-name "${scenario}" \
    -I "${out}/runtime" -I "${out}/generated" \
    ${extra_includes[@]+"${extra_includes[@]}"} \
    -c "${source}" -o "${out}/scenarios/${scenario}.o"
  local map_flags=(-Xlinker -Map="${map}")
  if [ "${OS}" = "Darwin" ]; then
    map_flags=(-Xlinker -map -Xlinker "${map}")
  fi
  "${SWIFTC}" "${out}/scenarios/${scenario}.o" \
    "${out}/generated/libSizeBenchmarkExtensions.a" \
    "${out}/generated/libSizeBenchmarkProtos.a" \
    "${out}/generated/libSizeBenchmarkLargeProtos.a" \
    "${out}/runtime/libSwiftProtobuf.a" \
    "${LINK_FLAGS[@]}" "${map_flags[@]}" \
    -o "${binary}"

  # Make sure the scenario actually runs, and (when measuring the current
  # revision) that it doesn't contain symbols it isn't supposed to. Baseline
  # builds are compiled against the current scenario sources for an
  # apples-to-apples size comparison, so newly added HAS-SYMBOL directives are
  # only enforced on the current tree.
  "${binary}" > /dev/null
  if [ "${check_symbols}" = "1" ] && grep -q "HAS-SYMBOL" "${source}"; then
    "${PYTHON}" "${REPO_ROOT}/CompileTests/WeakImports/check_symbols.py" \
      --binary "${binary}" --check-file "${source}"
  fi
}

# Builds and measures the scenarios against the runtime and generator in a
# source tree.
#
#   measure <source root> <output directory> <revision label>
measure() {
  local source_root="$1"
  local out="$2"
  local revision="$3"

  rm -rf "${out}"
  mkdir -p "${out}/runtime" "${out}/generated-src" "${out}/generated" "${out}/scenarios"

  echo "==> [${revision}] Building protoc-gen-swift..."
  "${SWIFT}" build --package-path "${source_root}" --product protoc-gen-swift
  local plugin
  plugin="$("${SWIFT}" build --package-path "${source_root}" --show-bin-path)/protoc-gen-swift"

  echo "==> [${revision}] Compiling the SwiftProtobuf runtime..."
  # Without whole-module optimization, each source file is compiled into its own
  # object file, and the compiler doesn't move code between them. With it, the
  # compiler can put shared code (such as generic specializations) in any object
  # file, so a client that uses one part of the runtime ends up linking object
  # files, and everything they keep alive, that it otherwise wouldn't need. The
  # `-D` flags enable the package's default traits.
  local atomics_include_flags=()
  if [ -d "${source_root}/Sources/_SwiftProtobufAtomics/include" ]; then
    mkdir -p "${out}/runtime/_SwiftProtobufAtomics"
    cp "${source_root}/Sources/_SwiftProtobufAtomics/include/_SwiftProtobufAtomics.h" \
      "${source_root}/Sources/_SwiftProtobufAtomics/include/module.modulemap" \
      "${out}/runtime/_SwiftProtobufAtomics/"
    atomics_include_flags=(-I "${out}/runtime/_SwiftProtobufAtomics")
  fi
  (
    cd "${out}/runtime"
    "${SWIFTC}" "${SWIFT_FLAGS[@]}" ${atomics_include_flags[@]+"${atomics_include_flags[@]}"} -parse-as-library \
      -enable-batch-mode -j "${JOBS}" \
      -module-name SwiftProtobuf \
      -package-name swift_protobuf \
      -enable-upcoming-feature ExistentialAny \
      -D BinaryDelimitedStreams -D FieldMaskUtilities \
      -emit-module -emit-module-path "${out}/runtime/SwiftProtobuf.swiftmodule" \
      -c "${source_root}"/Sources/SwiftProtobuf/*.swift
    ar cr libSwiftProtobuf.a ./*.o
    ranlib libSwiftProtobuf.a
  )

  echo "==> [${revision}] Generating the benchmark protos..."
  # These are the same generator options that CompileTests/WeakImports uses:
  # each proto file is its own module, and they import each other weakly.
  "${PROTOC}" \
    --plugin=protoc-gen-tfiws="${plugin}" \
    --tfiws_opt=Visibility=Public \
    --tfiws_opt=ExperimentalWeakImports=true \
    --tfiws_opt=ProtoPathModuleMappings="${PROTO_DIR}/module_mappings.pbascii" \
    --tfiws_out="${out}/generated-src" \
    -I "${PROTO_DIR}" \
    "${PROTO_DIR}/size_benchmark.proto" \
    "${PROTO_DIR}/size_benchmark_extensions.proto" \
    "${PROTO_DIR}/size_benchmark_large.proto"

  # Compiles a generated module into a static archive.
  #
  #   compile_generated_module <module name> <proto file base name>
  compile_generated_module() {
    local module="$1"
    local base="$2"
    echo "==> [${revision}] Compiling ${module}..."
    mkdir -p "${out}/generated/${module}"
    (
      cd "${out}/generated/${module}"
      "${SWIFTC}" "${SWIFT_FLAGS[@]}" "${CLIENT_FLAGS[@]}" -parse-as-library \
        -module-name "${module}" \
        -I "${out}/runtime" -I "${out}/generated" \
        ${atomics_include_flags[@]+"${atomics_include_flags[@]}"} \
        -emit-module -emit-module-path "${out}/generated/${module}.swiftmodule" \
        -c "${out}/generated-src/${base}".*.swift
      ar cr "${out}/generated/lib${module}.a" ./*.o
      ranlib "${out}/generated/lib${module}.a"
    )
  }
  compile_generated_module SizeBenchmarkProtos size_benchmark
  compile_generated_module SizeBenchmarkExtensions size_benchmark_extensions
  compile_generated_module SizeBenchmarkLargeProtos size_benchmark_large

  local check_symbols=1
  if [ "${source_root}" != "${REPO_ROOT}" ]; then
    check_symbols=0
  fi

  local scenario
  local pids=()
  for scenario in "${SCENARIOS[@]}"; do
    # Don't run more than `JOBS` scenario builds at once.
    while [ "$(jobs -rp | wc -l)" -ge "${JOBS}" ]; do
      sleep 0.2
    done
    echo "==> [${revision}] Building ${scenario}..."
    build_scenario "${out}" "${scenario}" "${check_symbols}" > "${out}/scenarios/${scenario}.log" 2>&1 &
    pids+=("$!")
  done

  local analyze_args=()
  local failed=0
  local i
  for i in "${!SCENARIOS[@]}"; do
    scenario="${SCENARIOS[$i]}"
    if ! wait "${pids[$i]}"; then
      echo "error: [${revision}] ${scenario} failed:" >&2
      cat "${out}/scenarios/${scenario}.log" >&2
      failed=1
    fi
    analyze_args+=(--scenario "${scenario}" \
      "${out}/scenarios/${scenario}" "${out}/scenarios/${scenario}.map")
  done
  if [ "${failed}" -ne 0 ]; then
    exit 1
  fi

  "${PYTHON}" "${SCRIPT_DIR}/size_report.py" analyze \
    --platform "${PLATFORM}" \
    --toolchain "${TOOLCHAIN}" \
    --revision "${revision}" \
    --output "${out}/report.json" \
    --markdown "${out}/report.md" \
    "${analyze_args[@]}"
}

describe_revision() {
  git -C "$1" rev-parse --short HEAD 2>/dev/null || echo "working tree"
}

if [ -z "${BASELINE_REF}" ]; then
  measure "${REPO_ROOT}" "${BUILD_ROOT}/current" "$(describe_revision "${REPO_ROOT}")"
  exit 0
fi

BASELINE_SRC="${BUILD_ROOT}/baseline-src"
cleanup_worktree() {
  git -C "${REPO_ROOT}" worktree remove --force "${BASELINE_SRC}" > /dev/null 2>&1 || true
}
cleanup_worktree
rm -rf "${BASELINE_SRC}"
git -C "${REPO_ROOT}" worktree prune
trap cleanup_worktree EXIT
git -C "${REPO_ROOT}" worktree add --detach "${BASELINE_SRC}" "${BASELINE_REF}"

measure "${BASELINE_SRC}" "${BUILD_ROOT}/baseline" "${BASELINE_REF} ($(describe_revision "${BASELINE_SRC}"))"
measure "${REPO_ROOT}" "${BUILD_ROOT}/current" "$(describe_revision "${REPO_ROOT}")"

"${PYTHON}" "${SCRIPT_DIR}/size_report.py" compare \
  --markdown "${BUILD_ROOT}/comparison.md" \
  --details-markdown "${BUILD_ROOT}/comparison-details.md" \
  "${BUILD_ROOT}/baseline/report.json" \
  "${BUILD_ROOT}/current/report.json"
