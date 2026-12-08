#!/bin/bash
#
# Builds the binary size benchmark scenarios, links them the way a size-conscious
# client would (static archives, dead stripping), and reports how many bytes of
# each executable come from generated code, the SwiftProtobuf runtime, and
# everything else.
#
# Like CompileTests/WeakImports/run_test.sh, this invokes the compiler and linker
# directly instead of going through SwiftPM. SwiftPM links object files directly
# (and on Linux it builds the runtime into a single object file), which prevents
# the linker from leaving out the parts of the runtime that a client never uses.
# Here, the runtime is compiled into one object file per source file and put in a
# static archive.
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

LINK_FLAGS=()
if [ "${OS}" = "Darwin" ]; then
  LINK_FLAGS+=(-Xlinker -dead_strip)
else
  LINK_FLAGS+=(-use-ld=lld -Xlinker --gc-sections)
fi

# Scenarios are listed explicitly so that their order in reports is stable.
SCENARIOS=(
  Empty
  Accessors
)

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
  # `-num-threads` makes whole-module optimization emit one object file per
  # source file. The `-D` flags enable the package's default traits.
  (
    cd "${out}/runtime"
    "${SWIFTC}" "${SWIFT_FLAGS[@]}" -parse-as-library \
      -wmo -num-threads 4 \
      -module-name SwiftProtobuf \
      -package-name swift_protobuf \
      -enable-upcoming-feature ExistentialAny \
      -D BinaryDelimitedStreams -D FieldMaskUtilities \
      -emit-module -emit-module-path "${out}/runtime/SwiftProtobuf.swiftmodule" \
      -c "${source_root}"/Sources/SwiftProtobuf/*.swift
    ar cr libSwiftProtobuf.a ./*.o
    ranlib libSwiftProtobuf.a
  )

  echo "==> [${revision}] Generating and compiling SizeBenchmarkProtos..."
  "${PROTOC}" \
    --plugin=protoc-gen-tfiws="${plugin}" \
    --tfiws_opt=Visibility=Public \
    --tfiws_out="${out}/generated-src" \
    -I "${REPO_ROOT}/Protos/Benchmarks/BinarySize" \
    "${REPO_ROOT}"/Protos/Benchmarks/BinarySize/*.proto
  local generated_sources=()
  while IFS= read -r -d '' f; do
    generated_sources+=("${f}")
  done < <(find "${out}/generated-src" -name '*.swift' -print0 | sort -z)
  (
    cd "${out}/generated"
    "${SWIFTC}" "${SWIFT_FLAGS[@]}" "${CLIENT_FLAGS[@]}" -parse-as-library \
      -module-name SizeBenchmarkProtos \
      -I "${out}/runtime" \
      -emit-module -emit-module-path "${out}/generated/SizeBenchmarkProtos.swiftmodule" \
      -c "${generated_sources[@]}"
    ar cr libSizeBenchmarkProtos.a ./*.o
    ranlib libSizeBenchmarkProtos.a
  )

  local analyze_args=()
  local scenario
  for scenario in "${SCENARIOS[@]}"; do
    echo "==> [${revision}] Building ${scenario}..."
    local source="${SCRIPT_DIR}/Scenarios/${scenario}.swift"
    local binary="${out}/scenarios/${scenario}"
    local map="${out}/scenarios/${scenario}.map"
    "${SWIFTC}" "${SWIFT_FLAGS[@]}" "${CLIENT_FLAGS[@]}" -parse-as-library \
      -module-name "${scenario}" \
      -I "${out}/runtime" -I "${out}/generated" \
      -c "${source}" -o "${out}/scenarios/${scenario}.o"
    local map_flags=(-Xlinker -Map="${map}")
    if [ "${OS}" = "Darwin" ]; then
      map_flags=(-Xlinker -map -Xlinker "${map}")
    fi
    "${SWIFTC}" "${out}/scenarios/${scenario}.o" \
      "${out}/generated/libSizeBenchmarkProtos.a" \
      "${out}/runtime/libSwiftProtobuf.a" \
      "${LINK_FLAGS[@]}" "${map_flags[@]}" \
      -o "${binary}"

    # Make sure the scenario actually runs, and that it doesn't contain symbols
    # it isn't supposed to.
    "${binary}" > /dev/null
    if grep -q "HAS-SYMBOL" "${source}"; then
      "${PYTHON}" "${REPO_ROOT}/CompileTests/WeakImports/check_symbols.py" \
        --binary "${binary}" --check-file "${source}"
    fi

    analyze_args+=(--scenario "${scenario}" "${binary}" "${map}")
  done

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
  "${BUILD_ROOT}/baseline/report.json" \
  "${BUILD_ROOT}/current/report.json"
