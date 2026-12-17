#!/bin/bash
#
# Runs the SwiftProtobuf runtime instruction-count benchmark suite using
# `ordo-one/package-benchmark` (and Valgrind/Callgrind on Linux when hardware
# PMU instruction counters are unavailable or `--callgrind` is requested).
#
# Supports 0, 1, or 2+ baselines via repeatable `--baseline <ref>` flags or the
# space-separated `RUNTIME_BENCHMARKS_BASELINES` environment variable.
#
# For each measured revision:
#   1. Checks out each baseline ref into a temporary git worktree (whose
#      basename is `swift-protobuf` to preserve SwiftPM package identity).
#   2. Builds that revision's `protoc-gen-swift` and generates `.pb.swift`
#      sources from the *current checkout's* `Protos/Benchmarks/Runtime/*.proto`
#      using options compatible with both `main` and `table-driven-branch`
#      (`Visibility=Public`, `FileNaming=DropPath`).
#   3. Stages a copy of the current checkout's `Benchmarks/Runtime/` package
#      pointing `SWIFT_PROTOBUF_PACKAGE_PATH` at that revision's source root
#      while sharing a single SwiftPM cache across revisions.
#   4. Runs `swift package benchmark` in release mode and (on Linux when
#      needed/requested) runs `CallgrindDriver` under `valgrind --tool=callgrind`
#      for deterministic `Ir` instruction counts.
#   5. Produces `report.json` + `report.md` per revision and, when baselines
#      were supplied, `comparison.md` + `comparison-details.md`.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

SWIFT="${SWIFT:-swift}"
PYTHON="${PYTHON:-python3}"
export PYTHONDONTWRITEBYTECODE=1
# Disable per-process randomized Swift Hasher seeds so Dictionary iteration
# order, hash probing, and map sorting remain deterministic across revisions.
export SWIFT_DETERMINISTIC_HASHING=1

BUILD_ROOT="${SCRIPT_DIR}/.build"
BASELINES=()
CALLGRIND_MODE="auto"
FILTER_ARGS=()
TARGET_ARGS=()

if [ "${RUNTIME_BENCHMARKS_CALLGRIND:-}" = "1" ]; then
  CALLGRIND_MODE="force"
elif [ "${RUNTIME_BENCHMARKS_CALLGRIND:-}" = "0" ]; then
  CALLGRIND_MODE="off"
fi

usage() {
  echo "Usage: $0 [options]"
  echo ""
  echo "Options:"
  echo "  --baseline <ref>     Also measure <ref> and compare against it (repeatable)"
  echo "  --build-dir <dir>    Directory for build outputs (default: ${BUILD_ROOT})"
  echo "  --callgrind          Force Valgrind/Callgrind Ir measurement on Linux"
  echo "  --no-callgrind       Disable automatic Callgrind fallback on Linux"
  echo "  --target <name>      Only run benchmarks in the given target (repeatable)"
  echo "  --filter <regex>     Filter benchmarks by name regex (repeatable)"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --baseline)
      BASELINES+=("$2")
      shift 2
      ;;
    --build-dir)
      BUILD_ROOT="$2"
      shift 2
      ;;
    --callgrind)
      CALLGRIND_MODE="force"
      shift
      ;;
    --no-callgrind)
      CALLGRIND_MODE="off"
      shift
      ;;
    --target)
      TARGET_ARGS+=(--target "$2")
      shift 2
      ;;
    --filter)
      FILTER_ARGS+=(--filter "$2")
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

# Only fall back to RUNTIME_BENCHMARKS_BASELINES when no --baseline flag was
# passed on the command line (avoids duplicates when invoked via `make`).
if [ "${#BASELINES[@]}" -eq 0 ] && [ -n "${RUNTIME_BENCHMARKS_BASELINES:-}" ]; then
  read -r -a BASELINES <<< "${RUNTIME_BENCHMARKS_BASELINES}"
fi

mkdir -p "${BUILD_ROOT}"
BUILD_ROOT="$(cd "${BUILD_ROOT}" && pwd)"

OS="$(uname -s)"
PLATFORM="$(echo "${OS}" | tr '[:upper:]' '[:lower:]')-$(uname -m)"
TOOLCHAIN="$("${SWIFT}" --version 2>/dev/null | head -n1)"

if [ -z "${JOBS:-}" ]; then
  JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
fi
if ! [ "${JOBS}" -ge 1 ] 2>/dev/null; then
  JOBS=1
fi

PROTO_DIR="${REPO_ROOT}/Protos/Benchmarks/Runtime"
SWIFTPM_CACHE="${BUILD_ROOT}/swiftpm-cache"
SEED_RESOLVED="${BUILD_ROOT}/Package.resolved.seed"
mkdir -p "${SWIFTPM_CACHE}"

echo "==> Testing benchmark_report.py..."
"${PYTHON}" "${SCRIPT_DIR}/benchmark_report_test.py"

# Build host `protoc` once from the current checkout.
PROTOC="${PROTOC:-}"
if [ -z "${PROTOC}" ]; then
  echo "==> Building protoc..."
  "${SWIFT}" build --package-path "${REPO_ROOT}" --product protoc
  PROTOC="$("${SWIFT}" build --package-path "${REPO_ROOT}" --show-bin-path)/protoc"
fi

describe_revision() {
  git -C "$1" rev-parse --short HEAD 2>/dev/null || echo "working tree"
}

label_for_ref() {
  local ref="$1"
  case "${ref}" in
    origin/main|main) echo "main" ;;
    origin/table-driven-branch|table-driven-branch) echo "tdb" ;;
    HEAD^1|HEAD~1) echo "base" ;;
    *) echo "${ref}" ;;
  esac
}

sanitize_slug() {
  echo "$1" | tr -c 'A-Za-z0-9._-' '_'
}

# Runs `CallgrindDriver` under `valgrind --tool=callgrind` for all selected
# benchmarks in parallel and writes `<category>\t<name>\t<total_ir>\t<iters>`.
run_callgrind_pass() {
  local source_root="$1"
  local pkg_dir="$2"
  local out="$3"
  local revision="$4"

  echo "==> [${revision}] Building CallgrindDriver (release)..."
  SWIFT_PROTOBUF_PACKAGE_PATH="${source_root}" \
    "${SWIFT}" build -c release \
      --package-path "${pkg_dir}" \
      --cache-path "${SWIFTPM_CACHE}" \
      --product CallgrindDriver

  local bin_path
  bin_path="$(SWIFT_PROTOBUF_PACKAGE_PATH="${source_root}" \
    "${SWIFT}" build -c release \
      --package-path "${pkg_dir}" \
      --cache-path "${SWIFTPM_CACHE}" \
      --show-bin-path)/CallgrindDriver"

  local cg_dir="${out}/callgrind"
  mkdir -p "${cg_dir}"
  local cg_tsv="${out}/callgrind.tsv"
  printf '# category\tbenchmark\ttotal_ir\titerations\n' > "${cg_tsv}"

  local entries=()
  local list_output
  list_output="$("${bin_path}" --list)"
  local line
  while IFS= read -r line; do
    [ -z "${line}" ] && continue
    local cat name iters
    IFS=$'\t' read -r cat name iters <<< "${line}"
    # Apply optional --target filter.
    if [ "${#TARGET_ARGS[@]}" -gt 0 ]; then
      local matched_target=0
      local idx=0
      while [ "${idx}" -lt "${#TARGET_ARGS[@]}" ]; do
        if [ "${TARGET_ARGS[$((idx + 1))]}" = "${cat}" ]; then
          matched_target=1
          break
        fi
        idx=$((idx + 2))
      done
      [ "${matched_target}" -eq 0 ] && continue
    fi
    # Apply optional --filter regex.
    if [ "${#FILTER_ARGS[@]}" -gt 0 ]; then
      local matched_filter=0
      local idx=0
      while [ "${idx}" -lt "${#FILTER_ARGS[@]}" ]; do
        if echo "${name}" | grep -Eq "${FILTER_ARGS[$((idx + 1))]}"; then
          matched_filter=1
          break
        fi
        idx=$((idx + 2))
      done
      [ "${matched_filter}" -eq 0 ] && continue
    fi
    entries+=("${cat}"$'\t'"${name}"$'\t'"${iters}")
  done <<< "${list_output}"

  if [ "${#entries[@]}" -eq 0 ]; then
    echo "error: [${revision}] CallgrindDriver returned no matching benchmarks" >&2
    exit 1
  fi

  echo "==> [${revision}] Running Valgrind/Callgrind across ${#entries[@]} benchmarks (jobs=${JOBS})..."
  local pids=()
  local cg_files=()
  local entry
  for entry in ${entries[@]+"${entries[@]}"}; do
    local cat name iters slug cg_file log_file
    IFS=$'\t' read -r cat name iters <<< "${entry}"
    slug="$(sanitize_slug "${name}")"
    cg_file="${cg_dir}/${slug}.cg"
    log_file="${cg_dir}/${slug}.log"
    cg_files+=("${cg_file}")

    while [ "$(jobs -rp | wc -l)" -ge "${JOBS}" ]; do
      sleep 0.1
    done

    valgrind \
      --tool=callgrind \
      --collect-atstart=no \
      --toggle-collect=swift_protobuf_callgrind_measure \
      --dump-instr=no \
      --collect-jumps=no \
      --callgrind-out-file="${cg_file}" \
      "${bin_path}" --benchmark "${name}" --iterations "${iters}" \
      > "${log_file}" 2>&1 &
    pids+=("$!")
  done

  local failed=0
  local i
  for i in "${!entries[@]}"; do
    local cat name iters slug cg_file log_file
    IFS=$'\t' read -r cat name iters <<< "${entries[$i]}"
    slug="$(sanitize_slug "${name}")"
    cg_file="${cg_files[$i]}"
    log_file="${cg_dir}/${slug}.log"
    if ! wait "${pids[$i]}"; then
      echo "error: [${revision}] callgrind failed for ${name}:" >&2
      cat "${log_file}" >&2
      failed=1
      continue
    fi
    local ir
    ir="$(awk '/^summary:/ { print $2; exit }' "${cg_file}" 2>/dev/null || true)"
    if [ -z "${ir}" ]; then
      echo "error: [${revision}] no Callgrind summary Ir for ${name}" >&2
      cat "${log_file}" >&2
      failed=1
      continue
    fi
    printf '%s\t%s\t%s\t%s\n' "${cat}" "${name}" "${ir}" "${iters}" >> "${cg_tsv}"
  done

  if [ "${failed}" -ne 0 ]; then
    exit 1
  fi
}

# Stages the runtime benchmark package, generates protos using `<source_root>`'s
# `protoc-gen-swift`, and measures the suite.
#
#   measure <source_root> <output_dir> <revision_label>
measure() {
  local source_root="$1"
  local out="$2"
  local revision="$3"

  rm -rf "${out}"
  local pkg_dir="${out}/pkg"
  mkdir -p "${pkg_dir}"

  echo "==> [${revision}] Building protoc-gen-swift..."
  "${SWIFT}" build --package-path "${source_root}" --product protoc-gen-swift
  local plugin
  plugin="$("${SWIFT}" build --package-path "${source_root}" --show-bin-path)/protoc-gen-swift"

  # Stage current checkout's benchmark package files.
  cp "${SCRIPT_DIR}/Package.swift" "${pkg_dir}/Package.swift"
  if [ -f "${SEED_RESOLVED}" ]; then
    cp "${SEED_RESOLVED}" "${pkg_dir}/Package.resolved"
  elif [ -f "${SCRIPT_DIR}/Package.resolved" ]; then
    cp "${SCRIPT_DIR}/Package.resolved" "${pkg_dir}/Package.resolved"
  fi
  cp -R "${SCRIPT_DIR}/Sources" "${pkg_dir}/Sources"
  cp -R "${SCRIPT_DIR}/Benchmarks" "${pkg_dir}/Benchmarks"
  rm -f "${pkg_dir}/Sources/RuntimeBenchmarkProtos/"*.pb.swift

  echo "==> [${revision}] Generating benchmark protos..."
  "${PROTOC}" \
    --plugin=protoc-gen-tfiws="${plugin}" \
    --tfiws_opt=Visibility=Public \
    --tfiws_opt=FileNaming=DropPath \
    --tfiws_out="${pkg_dir}/Sources/RuntimeBenchmarkProtos" \
    -I "${PROTO_DIR}" \
    "${PROTO_DIR}/runtime_benchmark.proto" \
    "${PROTO_DIR}/runtime_benchmark_extensions.proto"

  local raw_md="${out}/benchmark-raw.md"
  local bench_ran=0

  echo "==> [${revision}] Running swift package benchmark (release)..."
  local bench_args=(
    package
    --package-path "${pkg_dir}"
    --cache-path "${SWIFTPM_CACHE}"
    benchmark
    --no-progress
    --format markdown
  )
  if [ "${#TARGET_ARGS[@]}" -gt 0 ]; then
    bench_args+=("${TARGET_ARGS[@]}")
  fi
  if [ "${#FILTER_ARGS[@]}" -gt 0 ]; then
    bench_args+=("${FILTER_ARGS[@]}")
  fi
  SWIFT_PROTOBUF_PACKAGE_PATH="${source_root}" \
    "${SWIFT}" "${bench_args[@]}" > "${raw_md}"
  bench_ran=1

  # Cache resolved dependency versions for subsequent baselines in the same run.
  if [ ! -f "${SEED_RESOLVED}" ] && [ -f "${pkg_dir}/Package.resolved" ]; then
    cp "${pkg_dir}/Package.resolved" "${SEED_RESOLVED}"
  fi

  local parse_args=(
    parse
    --platform "${PLATFORM}"
    --toolchain "${TOOLCHAIN}"
    --revision "${revision}"
    --output "${out}/report.json"
    --markdown "${out}/report.md"
  )
  if [ "${bench_ran}" -eq 1 ]; then
    parse_args+=(--benchmark-markdown "${raw_md}")
  fi

  # Determine whether to run Linux Callgrind:
  # - Always if `--callgrind` / `RUNTIME_BENCHMARKS_CALLGRIND=1`
  # - Automatically on Linux when native `.instructions` is 0/unavailable and `valgrind` is installed.
  local run_callgrind=0
  if [ "${OS}" = "Linux" ] && [ "${CALLGRIND_MODE}" != "off" ]; then
    if [ "${CALLGRIND_MODE}" = "force" ]; then
      run_callgrind=1
    else
      if [ "${bench_ran}" -eq 0 ]; then
        run_callgrind=1
      else
        # Probe whether native PMU instructions were non-zero.
        "${PYTHON}" "${SCRIPT_DIR}/benchmark_report.py" "${parse_args[@]}" > /dev/null
        local src
        src="$("${PYTHON}" -c 'import json,sys; print(json.load(open(sys.argv[1]))["instruction_source"])' "${out}/report.json")"
        if [ "${src}" != "pmu" ]; then
          run_callgrind=1
        fi
      fi
    fi
  fi

  if [ "${run_callgrind}" -eq 1 ]; then
    if command -v valgrind >/dev/null 2>&1; then
      run_callgrind_pass "${source_root}" "${pkg_dir}" "${out}" "${revision}"
      parse_args+=(--callgrind "${out}/callgrind.tsv")
      if [ "${CALLGRIND_MODE}" = "force" ]; then
        parse_args+=(--prefer-callgrind)
      fi
    else
      if [ "${CALLGRIND_MODE}" = "force" ]; then
        echo "error: --callgrind requested but 'valgrind' is not installed" >&2
        exit 1
      fi
      echo "warning: [${revision}] PMU instructions unavailable and 'valgrind' not installed; proceeding without instruction counts." >&2
    fi
  fi

  if [ "${bench_ran}" -eq 0 ] && [ ! -f "${out}/callgrind.tsv" ]; then
    echo "error: [${revision}] neither ordo-one/package-benchmark nor Valgrind/Callgrind could run" >&2
    exit 1
  fi

  "${PYTHON}" "${SCRIPT_DIR}/benchmark_report.py" "${parse_args[@]}"
}

WORKTREES=()
cleanup_worktrees() {
  if [ "${#WORKTREES[@]}" -eq 0 ]; then
    return 0
  fi
  local wt
  for wt in "${WORKTREES[@]}"; do
    git -C "${REPO_ROOT}" worktree remove --force "${wt}" > /dev/null 2>&1 || true
    rm -rf "$(dirname "${wt}")"
  done
}
trap cleanup_worktrees EXIT

if [ "${#BASELINES[@]}" -eq 0 ]; then
  measure "${REPO_ROOT}" "${BUILD_ROOT}/current" "$(describe_revision "${REPO_ROOT}")"
  exit 0
fi

COMPARE_BASELINE_ARGS=()
idx=0
for ref in "${BASELINES[@]}"; do
  wt_parent="${BUILD_ROOT}/worktrees/baseline-${idx}"
  # Keep the worktree basename `swift-protobuf` so SwiftPM package identity matches.
  wt_dir="${wt_parent}/swift-protobuf"
  git -C "${REPO_ROOT}" worktree remove --force "${wt_dir}" > /dev/null 2>&1 || true
  rm -rf "${wt_parent}"
  git -C "${REPO_ROOT}" worktree prune
  mkdir -p "${wt_parent}"
  git -C "${REPO_ROOT}" worktree add --detach "${wt_dir}" "${ref}"
  WORKTREES+=("${wt_dir}")

  label="$(label_for_ref "${ref}")"
  rev_short="$(describe_revision "${wt_dir}")"
  out_dir="${BUILD_ROOT}/baseline-${idx}"
  measure "${wt_dir}" "${out_dir}" "${label} (${rev_short})"
  COMPARE_BASELINE_ARGS+=(--baseline "${label}:${out_dir}/report.json")
  idx=$((idx + 1))
done

measure "${REPO_ROOT}" "${BUILD_ROOT}/current" "$(describe_revision "${REPO_ROOT}")"

"${PYTHON}" "${SCRIPT_DIR}/benchmark_report.py" compare \
  --markdown "${BUILD_ROOT}/comparison.md" \
  --details-markdown "${BUILD_ROOT}/comparison-details.md" \
  "${COMPARE_BASELINE_ARGS[@]}" \
  "${BUILD_ROOT}/current/report.json"
