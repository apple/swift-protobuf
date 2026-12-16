#!/usr/bin/env python3
"""Normalizes SwiftProtobuf runtime benchmark outputs and renders reports.

Supports native `ordo-one/package-benchmark` output (`--format markdown`,
`--format text`, and `--format jmh`), plus optional Linux Valgrind/Callgrind
`Ir` instruction-count overlays for deterministic instruction measurement on
virtualized runners where hardware PMU counters are unavailable.

Usage:

    benchmark_report.py parse --output report.json [--markdown report.md] \\
        [--platform NAME] [--toolchain TEXT] [--revision TEXT] \\
        [--benchmark-markdown FILE] [--benchmark-jmh FILE] \\
        [--callgrind FILE]

    benchmark_report.py compare --markdown comparison.md \\
        [--details-markdown comparison-details.md] \\
        [--threshold-pct 1.0] \\
        [--baseline LABEL:PATH ...] \\
        head.json
"""

import argparse
import collections
import json
import math
import os
import re
import sys

SCHEMA_VERSION = 1

CATEGORY_ORDER = [
    "Accessors",
    "CopyAndIdentity",
    "BinaryFormat",
    "JSONFormat",
    "TextFormat",
    "Extensions",
]

# Maps benchmark name prefixes to their canonical category when not provided
# explicitly by the runner output.
PREFIX_TO_CATEGORY = {
    "Init/": "Accessors",
    "Populate/": "Accessors",
    "Get/": "Accessors",
    "Set/": "Accessors",
    "MutateInPlace/": "Accessors",
    "Presence/": "Accessors",
    "Oneof/": "Accessors",
    "Copy/": "CopyAndIdentity",
    "Equality/": "CopyAndIdentity",
    "Hashing/": "CopyAndIdentity",
    "IsInitialized/": "CopyAndIdentity",
    "Binary/": "BinaryFormat",
    "JSON/": "JSONFormat",
    "Text/": "TextFormat",
    "Ext/": "Extensions",
}

# Canonical internal metric keys and aliases emitted by ordo-one/package-benchmark.
METRIC_PATTERNS = [
    ("instructions", re.compile(r"^instructions\b", re.IGNORECASE)),
    ("malloc_count_total", re.compile(r"^(?:malloc\s*\(total\)|malloccounttotal\b)", re.IGNORECASE)),
    ("retain_count", re.compile(r"^(?:retains?\b|retain\s*count\b|retaincount\b|arc\s*retains?\b)", re.IGNORECASE)),
    ("release_count", re.compile(r"^(?:releases?\b|release\s*count\b|releasecount\b|arc\s*releases?\b)", re.IGNORECASE)),
    ("cpu_total", re.compile(r"^(?:time\s*\(total\s*cpu\)|cpu\s*\(total\)|cputotal\b)", re.IGNORECASE)),
    ("wall_clock", re.compile(r"^(?:time\s*\(wall\s*clock\)|wall\s*clock\b|wallclock\b)", re.IGNORECASE)),
]

UNIT_MULTIPLIERS = {
    "k": 1e3,
    "m": 1e6,
    "g": 1e9,
    "ns": 1.0,
    "us": 1e3,
    "μs": 1e3,
    "µs": 1e3,
    "ms": 1e6,
    "s": 1e9,
}

SCALE_SUFFIX_RE = re.compile(r"\(([^()]+)\)")
NUMBER_RE = re.compile(r"^-?\d[\d,_]*(?:\.\d+)?(?:[eE][+-]?\d+)?$")


def infer_category(name, explicit_category=None):
  """Returns the category for a benchmark name."""
  if explicit_category and explicit_category in CATEGORY_ORDER:
    return explicit_category
  for prefix, category in PREFIX_TO_CATEGORY.items():
    if name.startswith(prefix):
      return category
  return explicit_category or "Other"


def parse_number(cell):
  """Parses a numeric table cell (with optional thousands separators)."""
  cleaned = cell.strip().replace(",", "").replace("_", "").replace("`", "")
  if not cleaned or cleaned in ("-", "—", "n/a", "N/A", "nan", "NaN"):
    return None
  if not NUMBER_RE.match(cleaned):
    return None
  val = float(cleaned)
  return int(val) if val.is_integer() else val


def classify_metric_label(raw_label):
  """Normalizes an ordo-one/package-benchmark metric header.

  Returns `(canonical_key, unit_multiplier, per_scale_divisor)`.
  For example:
    - `Instructions (K)` -> `("instructions", 1000.0, 1.0)`
    - `Instructions (*)` -> `("instructions", 1.0, 1.0)`
    - `Time (total CPU) (μs)` -> `("cpu_total", 1000.0, 1.0)`
    - `Malloc (total)` -> `("malloc_count_total", 1.0, 1.0)`
  """
  label = raw_label.strip().strip("*`")
  canonical = None
  for key, pattern in METRIC_PATTERNS:
    if pattern.search(label):
      canonical = key
      break
  if canonical is None:
    return None, 1.0, 1.0

  multiplier = 1.0
  # Check parenthesized unit annotations from right to left (ignore descriptive
  # parens like "(total)" or "(total CPU)").
  for match in reversed(list(SCALE_SUFFIX_RE.finditer(label))):
    token = match.group(1).strip().lower()
    if token in UNIT_MULTIPLIERS:
      multiplier = UNIT_MULTIPLIERS[token]
      break
  return canonical, multiplier, 1.0


def parse_markdown_output(text):
  """Parses `swift package benchmark --format markdown` (and similar tables).

  Returns a dict mapping `benchmark_name -> {category, metrics: {key: {p0..p100, samples}}}`.
  """
  benchmarks = {}
  current_target = None
  current_bench = None
  headers = None

  for raw_line in text.splitlines():
    line = raw_line.strip()
    if not line:
      continue

    # Target heading: `## Accessors` (or `## Benchmark target: Accessors`)
    if line.startswith("## ") and not line.startswith("### "):
      heading = line[3:].strip().strip("`")
      if heading.lower().startswith("benchmark"):
        parts = heading.split(":", 1)
        heading = parts[1].strip() if len(parts) == 2 else heading
      current_target = heading
      current_bench = None
      headers = None
      continue

    # Benchmark heading: `### Binary/Encode_Small metrics`, `### Binary/Encode_Small`,
    # or `#### Binary/Encode_Small`
    if line.startswith("### ") or line.startswith("#### "):
      heading = line.lstrip("#").strip().strip("`")
      if heading.endswith(" metrics"):
        heading = heading[:-len(" metrics")].strip()
      # Strip optional target prefix like `BinaryFormat: Binary/Encode_Small`
      if ": " in heading:
        maybe_target, rest = heading.split(": ", 1)
        if maybe_target in CATEGORY_ORDER:
          current_target = maybe_target
          heading = rest.strip()
      current_bench = heading
      headers = None
      benchmarks.setdefault(
          current_bench,
          {
              "category": infer_category(current_bench, current_target),
              "metrics": {},
          },
      )
      continue

    # Markdown table rows
    if line.startswith("|") and line.endswith("|") and current_bench is not None:
      cells = [c.strip() for c in line.strip("|").split("|")]
      if not cells:
        continue
      # Separator row: `| --- | ---: |`
      if all(re.match(r"^:?-{2,}:?$", c) for c in cells if c):
        continue
      first_lower = cells[0].lower().strip("*`")
      if first_lower in ("metric", "metrics", "benchmark"):
        headers = [c.lower().strip("*`") for c in cells]
        continue
      if headers is None:
        continue

      metric_key, multiplier, divisor = classify_metric_label(cells[0])
      if metric_key is None:
        continue

      entry = {}
      for col_idx, col_name in enumerate(headers[1:], start=1):
        if col_idx >= len(cells):
          break
        val = parse_number(cells[col_idx])
        if val is None:
          continue
        if col_name == "samples":
          entry["samples"] = int(round(val))
        elif re.match(r"^p\d+$", col_name):
          scaled = (val * multiplier) / divisor
          entry[col_name] = round(scaled, 3) if isinstance(scaled, float) and not scaled.is_integer() else int(round(scaled))
      if entry:
        benchmarks[current_bench]["metrics"][metric_key] = entry

  return benchmarks


def parse_jmh_output(text):
  """Parses `swift package benchmark --format jmh` JSON output."""
  data = json.loads(text)
  if not isinstance(data, list):
    return {}
  benchmarks = {}
  for item in data:
    full_name = item.get("benchmark", "")
    # JMH names are often `<Target>.<BenchmarkName>` or `<BenchmarkName>`
    target = None
    name = full_name
    if "." in full_name:
      maybe_target, rest = full_name.split(".", 1)
      if maybe_target in CATEGORY_ORDER:
        target = maybe_target
        name = rest
    entry = benchmarks.setdefault(
        name,
        {
            "category": infer_category(name, target),
            "metrics": {},
        },
    )
    metric_blocks = []
    if "primaryMetric" in item and isinstance(item["primaryMetric"], dict):
      metric_blocks.append((item.get("metric", "wall_clock"), item["primaryMetric"]))
    for sec_name, sec_block in (item.get("secondaryMetrics") or {}).items():
      if isinstance(sec_block, dict):
        metric_blocks.append((sec_name, sec_block))

    for raw_name, block in metric_blocks:
      key, mult, _ = classify_metric_label(raw_name)
      if key is None:
        unit = str(block.get("scoreUnit", "")).lower()
        if "instruction" in unit:
          key = "instructions"
      if key is None:
        continue
      percentiles = block.get("scorePercentiles") or {}
      parsed = {}
      for pct_key, pct_val in percentiles.items():
        try:
          pct_num = float(pct_key)
          val = float(pct_val) * mult
        except (TypeError, ValueError):
          continue
        if pct_num in (0.0, 25.0, 50.0, 75.0, 90.0, 99.0, 100.0):
          label = f"p{int(pct_num)}"
          parsed[label] = int(round(val)) if abs(val - round(val)) < 1e-6 else round(val, 3)
      if "p50" not in parsed and "score" in block:
        try:
          val = float(block["score"]) * mult
          parsed["p50"] = int(round(val)) if abs(val - round(val)) < 1e-6 else round(val, 3)
        except (TypeError, ValueError):
          pass
      if parsed:
        entry["metrics"][key] = parsed
  return benchmarks


def parse_callgrind_tsv(text):
  """Parses a TSV file of Callgrind measurements.

  Expected columns per non-empty, non-comment line:
      <category>\t<benchmark_name>\t<total_ir>\t<iterations>
  """
  results = {}
  for raw_line in text.splitlines():
    line = raw_line.strip()
    if not line or line.startswith("#"):
      continue
    parts = line.split("\t")
    if len(parts) < 4:
      continue
    category, name = parts[0].strip(), parts[1].strip()
    try:
      total_ir = int(parts[2].strip())
      iterations = int(parts[3].strip())
    except ValueError:
      continue
    if iterations <= 0:
      continue
    ir_per_op = total_ir / iterations
    ir_val = int(round(ir_per_op)) if abs(ir_per_op - round(ir_per_op)) < 1e-6 else round(ir_per_op, 2)
    results[name] = {
        "category": infer_category(name, category),
        "total_ir": total_ir,
        "iterations": iterations,
        "ir_per_op": ir_val,
    }
  return results


def merge_sources(bench_data, callgrind_data, prefer_callgrind=False):
  """Merges native `ordo-one/package-benchmark` metrics and Callgrind `Ir`.

  Determines `instruction_source` (`"pmu"`, `"callgrind"`, or `"unavailable"`):
  - If `prefer_callgrind` is True and Callgrind data is present -> `"callgrind"`.
  - Else if native `.instructions` has non-zero p50 values -> `"pmu"`.
  - Else if Callgrind data is present -> `"callgrind"`.
  - Else -> `"unavailable"`.
  """
  merged = {}
  all_names = list(bench_data.keys())
  for name in callgrind_data:
    if name not in bench_data:
      all_names.append(name)

  has_nonzero_pmu = False
  for name in all_names:
    b = bench_data.get(name, {})
    cg = callgrind_data.get(name)
    metrics = dict(b.get("metrics") or {})
    inst = metrics.get("instructions") or {}
    if (inst.get("p50") or 0) > 0:
      has_nonzero_pmu = True
    category = infer_category(name, b.get("category") or (cg["category"] if cg else None))
    entry = {
        "category": category,
        "metrics": metrics,
    }
    if cg is not None:
      entry["callgrind"] = {
          "ir_per_op": cg["ir_per_op"],
          "total_ir": cg["total_ir"],
          "iterations": cg["iterations"],
      }
    merged[name] = entry

  if prefer_callgrind and callgrind_data:
    instruction_source = "callgrind"
  elif has_nonzero_pmu:
    instruction_source = "pmu"
  elif callgrind_data:
    instruction_source = "callgrind"
  else:
    instruction_source = "unavailable"

  # Populate canonical `primary_instructions` (p50) per benchmark so comparisons
  # are uniform across PMU and Callgrind runs.
  for entry in merged.values():
    if instruction_source == "callgrind" and "callgrind" in entry:
      entry["primary_instructions"] = entry["callgrind"]["ir_per_op"]
    elif instruction_source == "pmu":
      inst = entry["metrics"].get("instructions") or {}
      entry["primary_instructions"] = inst.get("p50")
    else:
      entry["primary_instructions"] = None

  return merged, instruction_source


def sorted_benchmark_names(names, benchmarks_by_name):
  """Returns benchmark names sorted by canonical category order, preserving order within each."""
  cat_rank = {c: i for i, c in enumerate(CATEGORY_ORDER)}
  indexed = list(enumerate(names))
  indexed.sort(
      key=lambda item: (
          cat_rank.get(benchmarks_by_name.get(item[1], {}).get("category", "Other"), len(CATEGORY_ORDER)),
          item[0],
      )
  )
  return [name for _, name in indexed]


def format_count(value):
  """Formats an instruction or allocation count compactly."""
  if value is None:
    return "n/a"
  if isinstance(value, float) and not value.is_integer():
    if abs(value) >= 100:
      return f"{int(round(value)):,}"
    return f"{value:,.1f}"
  return f"{int(round(value)):,}"


def format_pct(base_val, head_val, bold=False):
  """Formats relative percentage change `(head - base) / base`."""
  if base_val is None or head_val is None or base_val <= 0:
    return "n/a"
  pct = ((head_val - base_val) / base_val) * 100.0
  if abs(pct) < 0.05:
    text = "0.0%"
  else:
    text = f"{pct:+.1f}%"
  return f"**{text}**" if bold else text


def pct_delta(base_val, head_val):
  """Returns percentage change float or None if undefined."""
  if base_val is None or head_val is None or base_val <= 0:
    return None
  return ((head_val - base_val) / base_val) * 100.0


def get_primary_value(entry, use_cpu_time=False):
  """Returns primary instructions/op, or CPU time (ns) when `use_cpu_time` is True."""
  if entry is None:
    return None
  if use_cpu_time:
    cpu = (entry.get("metrics") or {}).get("cpu_total") or {}
    return cpu.get("p50")
  return entry.get("primary_instructions")


def get_allocs_p50(entry):
  """Returns p50 `malloc_count_total` or None."""
  if entry is None:
    return None
  m = (entry.get("metrics") or {}).get("malloc_count_total") or {}
  return m.get("p50")


def get_metric_pct(entry, metric_key, pct_key="p50"):
  if entry is None:
    return None
  m = (entry.get("metrics") or {}).get(metric_key) or {}
  return m.get(pct_key)


def format_alloc_pair(head_entry, ref_entry, primary_entry=None):
  """Formats `Allocs` cell: `PR / ref`, or `base → PR / ref` when changed in dual-baseline mode."""
  h = get_allocs_p50(head_entry)
  r = get_allocs_p50(ref_entry)
  if primary_entry is not None:
    p = get_allocs_p50(primary_entry)
    if p is not None and h is not None and h != p:
      return f"{format_count(p)} → {format_count(h)} / {format_count(r)}"
  if h is None and r is None:
    return "n/a"
  return f"{format_count(h)} / {format_count(r)}"


def geometric_mean_ratio(pairs):
  """Computes geometric mean of `(head / base)` ratios for positive pairs."""
  logs = [math.log(head / base) for base, head in pairs if base is not None and head is not None and base > 0 and head > 0]
  if not logs:
    return None
  return math.exp(sum(logs) / len(logs))


def describe_instruction_source(source):
  if source == "pmu":
    return "hardware PMU `.instructions`"
  if source == "callgrind":
    return "Valgrind Callgrind `Ir`"
  return "instructions unavailable; showing CPU time (ns)"


def render_single_report(report):
  """Renders a standalone Markdown table for a single revision."""
  source = report.get("instruction_source", "unavailable")
  use_cpu_fallback = source == "unavailable"
  primary_col = "CPU p50 (ns)" if use_cpu_fallback else "Instructions (p50)"
  lines = [
      f"## Runtime benchmarks ({report.get('platform', 'unknown')})",
      "",
      f"Revision: `{report.get('revision') or 'current'}` | toolchain: `{report.get('toolchain', 'unknown')}`",
      f"Primary metric: **{primary_col}** ({describe_instruction_source(source)})",
      "",
      f"| Category | Benchmark | {primary_col} | Allocs | Retains | Releases | CPU p50 (ns) |",
      "| :-- | :-- | --: | --: | --: | --: | --: |",
  ]
  benchmarks = report.get("benchmarks", {})
  for name in sorted_benchmark_names(list(benchmarks.keys()), benchmarks):
    entry = benchmarks[name]
    primary = get_primary_value(entry, use_cpu_time=use_cpu_fallback)
    allocs = get_allocs_p50(entry)
    retains = get_metric_pct(entry, "retain_count", "p50")
    releases = get_metric_pct(entry, "release_count", "p50")
    cpu = get_metric_pct(entry, "cpu_total", "p50")
    lines.append(
        f"| {entry.get('category', 'Other')} | `{name}` | {format_count(primary)} | "
        f"{format_count(allocs)} | {format_count(retains)} | {format_count(releases)} | {format_count(cpu)} |"
    )
  return "\n".join(lines) + "\n"


def render_comparison(baselines, head, threshold_pct=1.0):
  """Renders `(compact_markdown, details_markdown)` for 1 or 2+ baselines.

  `baselines` is a non-empty list of `(label, report)` tuples ordered from
  reference baseline(s) to the primary/immediate baseline (e.g.
  `[("main", main_report), ("tdb base", tdb_report)]` for dual-baseline, or
  `[("base", base_report)]` for single-baseline).
  """
  if not baselines:
    raise ValueError("at least one baseline report is required")

  primary_label, primary_report = baselines[-1]
  ref_label, ref_report = baselines[0]
  dual = len(baselines) >= 2

  source = head.get("instruction_source", "unavailable")
  use_cpu_fallback = (
      source == "unavailable"
      or any(rep.get("instruction_source", "unavailable") == "unavailable" for _, rep in baselines)
  )
  primary_metric_name = "p50 CPU time (ns / op)" if use_cpu_fallback else "p50 instructions / op"

  # Header metadata line
  rev_parts = [f"PR: `{head.get('revision') or 'PR'}`"]
  for label, rep in reversed(baselines):
    rev_parts.append(f"{label}: `{rep.get('revision') or label}`")
  rev_parts.append(f"toolchain: `{head.get('toolchain', 'unknown')}`")

  effective_source = "unavailable" if use_cpu_fallback else source

  alloc_desc = (
      f"`PR / {ref_label}`, or `{primary_label} → PR / {ref_label}` when changed"
      if dual
      else f"`PR / {primary_label}`"
  )
  lines = [
      f"## Runtime benchmarks ({head.get('platform', 'unknown')})",
      "",
      " | ".join(rev_parts),
      f"Primary metric: **{primary_metric_name}** ({describe_instruction_source(effective_source)}; heap allocations shown as {alloc_desc})",
  ]
  if use_cpu_fallback:
    lines.append(
        "Note: Hardware instruction counters are unavailable on this runner, so CPU-time deltas "
        "are excluded from notable regression flagging (only allocation changes and added/removed "
        "benchmarks are flagged; full CPU timings remain in the collapsible table and workflow summary)."
    )

  # Warn on toolchain or instruction-source mismatch across baselines.
  warnings = []
  for label, rep in baselines:
    if rep.get("toolchain") != head.get("toolchain"):
      warnings.append(f"`{label}` was measured with toolchain `{rep.get('toolchain')}`.")
    if rep.get("instruction_source") != source:
      warnings.append(
          f"`{label}` used instruction source `{rep.get('instruction_source')}` vs. PR `{source}`."
      )
  if warnings:
    lines.append("")
    lines.append("**Warning:** " + " ".join(warnings))

  head_benches = head.get("benchmarks", {})
  primary_benches = primary_report.get("benchmarks", {})
  ref_benches = ref_report.get("benchmarks", {})

  all_names = []
  seen = set()
  for bmap in [head_benches, primary_benches] + [r.get("benchmarks", {}) for _, r in baselines[:-1]]:
    for name in bmap:
      if name not in seen:
        seen.add(name)
        all_names.append(name)

  # Build combined metadata lookup for sorting
  meta_lookup = {}
  for name in all_names:
    meta_lookup[name] = head_benches.get(name) or primary_benches.get(name) or ref_benches.get(name) or {}
  ordered_names = sorted_benchmark_names(all_names, meta_lookup)

  # Identify notable changes vs. primary baseline
  notable = []
  for name in ordered_names:
    h_entry = head_benches.get(name)
    p_entry = primary_benches.get(name)
    r_entry = ref_benches.get(name)
    h_val = get_primary_value(h_entry, use_cpu_time=use_cpu_fallback)
    p_val = get_primary_value(p_entry, use_cpu_time=use_cpu_fallback)
    r_val = get_primary_value(r_entry, use_cpu_time=use_cpu_fallback)

    d_primary = pct_delta(p_val, h_val)
    h_alloc = get_allocs_p50(h_entry)
    p_alloc = get_allocs_p50(p_entry)
    alloc_changed = h_alloc is not None and p_alloc is not None and h_alloc != p_alloc
    is_new_or_removed = (h_entry is None) != (p_entry is None)
    is_notable = (
        is_new_or_removed
        or alloc_changed
        or (not use_cpu_fallback and d_primary is not None and abs(d_primary) >= threshold_pct)
    )
    if is_notable:
      if use_cpu_fallback:
        sort_mag = float("inf") if is_new_or_removed else abs((h_alloc or 0) - (p_alloc or 0))
        secondary_mag = abs(d_primary) if d_primary is not None else 0.0
      else:
        sort_mag = abs(d_primary) if d_primary is not None else float("inf")
        secondary_mag = abs((h_alloc or 0) - (p_alloc or 0))
      notable.append((sort_mag, secondary_mag, name, p_val, h_val, r_val, h_entry, p_entry, r_entry))

  notable.sort(key=lambda item: (-item[0], -item[1], item[2]))

  lines.append("")
  if not notable:
    if use_cpu_fallback:
      lines.append(
          f"No allocation changes (or added/removed benchmarks) vs. `{primary_label}` "
          "(hardware instructions unavailable; CPU-time deltas are not flagged)."
      )
    else:
      lines.append(
          f"No benchmark changed by ≥ {threshold_pct:g}% (or changed allocations) vs. `{primary_label}`."
      )
  else:
    if use_cpu_fallback:
      lines.append(
          f"### Notable changes vs. `{primary_label}` (allocation changes or added/removed benchmarks)"
      )
    else:
      lines.append(
          f"### Notable changes vs. `{primary_label}` (|Δ| ≥ {threshold_pct:g}% or allocation change)"
      )
    lines.append("")
    if dual:
      lines.append(
          f"| Benchmark | {primary_label} | PR | vs. {primary_label} | vs. {ref_label} | Allocs (PR / {ref_label}) |"
      )
      lines.append("| :-- | --: | --: | --: | --: | --: |")
      for _, _, name, p_val, h_val, r_val, h_entry, p_entry, r_entry in notable:
        p_str = "(new)" if name not in primary_benches else format_count(p_val)
        h_str = "(removed)" if name not in head_benches else format_count(h_val)
        vs_p = format_pct(p_val, h_val, bold=not use_cpu_fallback)
        vs_r = format_pct(r_val, h_val, bold=False)
        allocs = format_alloc_pair(h_entry, r_entry, primary_entry=p_entry)
        lines.append(f"| `{name}` | {p_str} | {h_str} | {vs_p} | {vs_r} | {allocs} |")
    else:
      lines.append(f"| Benchmark | {primary_label} | PR | vs. {primary_label} | Allocs (PR / {primary_label}) |")
      lines.append("| :-- | --: | --: | --: | --: |")
      for _, _, name, p_val, h_val, _, h_entry, p_entry, _ in notable:
        p_str = "(new)" if name not in primary_benches else format_count(p_val)
        h_str = "(removed)" if name not in head_benches else format_count(h_val)
        vs_p = format_pct(p_val, h_val, bold=not use_cpu_fallback)
        allocs = format_alloc_pair(h_entry, p_entry)
        lines.append(f"| `{name}` | {p_str} | {h_str} | {vs_p} | {allocs} |")
    lines.append("")
    noun = "benchmark" if len(ordered_names) == 1 else "benchmarks"
    if use_cpu_fallback:
      lines.append(
          f"{len(notable)} of {len(ordered_names)} {noun} changed allocations or membership "
          f"vs. `{primary_label}` (hardware instructions unavailable; CPU-time deltas are not flagged)."
      )
    else:
      lines.append(
          f"{len(notable)} of {len(ordered_names)} {noun} changed by ≥ {threshold_pct:g}% "
          f"or allocations vs. `{primary_label}`."
      )

  # Per-category geometric mean summary
  by_cat = collections.defaultdict(list)
  for name in ordered_names:
    cat = meta_lookup[name].get("category", "Other")
    by_cat[cat].append(name)

  cat_list = [c for c in CATEGORY_ORDER if c in by_cat] + [c for c in by_cat if c not in CATEGORY_ORDER]
  summary_heading = (
      "### Summary by category (geometric mean, CPU time — informational)"
      if use_cpu_fallback
      else "### Summary by category (geometric mean)"
  )
  lines.append("")
  if dual:
    lines.append(summary_heading)
    lines.append("")
    lines.append(f"| Category | Benchmarks | PR vs. {primary_label} | PR vs. {ref_label} |")
    lines.append("| :-- | --: | --: | --: |")
    for cat in cat_list:
      names = by_cat[cat]
      p_pairs = [
          (
              get_primary_value(primary_benches.get(n), use_cpu_time=use_cpu_fallback),
              get_primary_value(head_benches.get(n), use_cpu_time=use_cpu_fallback),
          )
          for n in names
      ]
      r_pairs = [
          (
              get_primary_value(ref_benches.get(n), use_cpu_time=use_cpu_fallback),
              get_primary_value(head_benches.get(n), use_cpu_time=use_cpu_fallback),
          )
          for n in names
      ]
      p_gm = geometric_mean_ratio(p_pairs)
      r_gm = geometric_mean_ratio(r_pairs)
      p_pct = format_pct(1.0, p_gm) if p_gm is not None else "n/a"
      r_pct = format_pct(1.0, r_gm) if r_gm is not None else "n/a"
      lines.append(f"| {cat} | {len(names)} | {p_pct} | {r_pct} |")
  else:
    lines.append(summary_heading)
    lines.append("")
    lines.append(f"| Category | Benchmarks | PR vs. {primary_label} |")
    lines.append("| :-- | --: | --: |")
    for cat in cat_list:
      names = by_cat[cat]
      p_pairs = [
          (
              get_primary_value(primary_benches.get(n), use_cpu_time=use_cpu_fallback),
              get_primary_value(head_benches.get(n), use_cpu_time=use_cpu_fallback),
          )
          for n in names
      ]
      p_gm = geometric_mean_ratio(p_pairs)
      p_pct = format_pct(1.0, p_gm) if p_gm is not None else "n/a"
      lines.append(f"| {cat} | {len(names)} | {p_pct} |")

  # Collapsible full table in compact PR comment
  lines.append("")
  lines.append(f"<details><summary>All {len(ordered_names)} benchmarks</summary>")
  lines.append("")
  if dual:
    lines.append(
        f"| Benchmark | {primary_label} | PR | vs. {primary_label} | vs. {ref_label} | Allocs (PR / {ref_label}) |"
    )
    lines.append("| :-- | --: | --: | --: | --: | --: |")
    for name in ordered_names:
      h_entry = head_benches.get(name)
      p_entry = primary_benches.get(name)
      r_entry = ref_benches.get(name)
      p_val = get_primary_value(p_entry, use_cpu_time=use_cpu_fallback)
      h_val = get_primary_value(h_entry, use_cpu_time=use_cpu_fallback)
      r_val = get_primary_value(r_entry, use_cpu_time=use_cpu_fallback)
      lines.append(
          f"| `{name}` | {format_count(p_val)} | {format_count(h_val)} | "
          f"{format_pct(p_val, h_val)} | {format_pct(r_val, h_val)} | "
          f"{format_alloc_pair(h_entry, r_entry, primary_entry=p_entry)} |"
      )
  else:
    lines.append(f"| Benchmark | {primary_label} | PR | vs. {primary_label} | Allocs (PR / {primary_label}) |")
    lines.append("| :-- | --: | --: | --: | --: |")
    for name in ordered_names:
      h_entry = head_benches.get(name)
      p_entry = primary_benches.get(name)
      p_val = get_primary_value(p_entry, use_cpu_time=use_cpu_fallback)
      h_val = get_primary_value(h_entry, use_cpu_time=use_cpu_fallback)
      lines.append(
          f"| `{name}` | {format_count(p_val)} | {format_count(h_val)} | "
          f"{format_pct(p_val, h_val)} | {format_alloc_pair(h_entry, p_entry)} |"
      )
  lines.append("")
  lines.append("</details>")
  lines.append("")
  lines.append(
      "Full percentiles (p50/p90/p99), ARC retain/release counts, and raw data are in the workflow run summary and artifacts."
  )

  compact_md = "\n".join(lines).rstrip("\n") + "\n"

  # Detailed Markdown report for job summary / artifacts
  detail_lines = [
      f"## Runtime benchmarks in detail ({head.get('platform', 'unknown')})",
      "",
      " | ".join(rev_parts),
      f"Primary metric: **{primary_metric_name}** ({describe_instruction_source(effective_source)})",
      "",
      "| Category | Benchmark | Primary (base) | Primary (PR) | Δ | p90 (PR) | p99 (PR) | Allocs (base/PR) | Retains (base/PR) | Releases (base/PR) | CPU p50 ns (base/PR) |",
      "| :-- | :-- | --: | --: | --: | --: | --: | --: | --: | --: | --: |",
  ]
  for name in ordered_names:
    h_entry = head_benches.get(name)
    p_entry = primary_benches.get(name)
    cat = meta_lookup[name].get("category", "Other")
    p_val = get_primary_value(p_entry, use_cpu_time=use_cpu_fallback)
    h_val = get_primary_value(h_entry, use_cpu_time=use_cpu_fallback)
    pct_metric = "cpu_total" if use_cpu_fallback else "instructions"
    p90 = get_metric_pct(h_entry, pct_metric, "p90")
    p99 = get_metric_pct(h_entry, pct_metric, "p99")
    if not use_cpu_fallback and source == "callgrind" and h_entry and "callgrind" in h_entry:
      p90 = h_entry["callgrind"]["ir_per_op"]
      p99 = h_entry["callgrind"]["ir_per_op"]
    alloc_cell = f"{format_count(get_allocs_p50(p_entry))} / {format_count(get_allocs_p50(h_entry))}"
    ret_cell = (
        f"{format_count(get_metric_pct(p_entry, 'retain_count', 'p50'))} / "
        f"{format_count(get_metric_pct(h_entry, 'retain_count', 'p50'))}"
    )
    rel_cell = (
        f"{format_count(get_metric_pct(p_entry, 'release_count', 'p50'))} / "
        f"{format_count(get_metric_pct(h_entry, 'release_count', 'p50'))}"
    )
    cpu_cell = (
        f"{format_count(get_metric_pct(p_entry, 'cpu_total', 'p50'))} / "
        f"{format_count(get_metric_pct(h_entry, 'cpu_total', 'p50'))}"
    )
    detail_lines.append(
        f"| {cat} | `{name}` | {format_count(p_val)} | {format_count(h_val)} | "
        f"{format_pct(p_val, h_val)} | {format_count(p90)} | {format_count(p99)} | "
        f"{alloc_cell} | {ret_cell} | {rel_cell} | {cpu_cell} |"
    )

  details_md = "\n".join(detail_lines).rstrip("\n") + "\n"
  return compact_md, details_md


def write_text(path, text):
  os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
  with open(path, "w", encoding="utf-8") as f:
    f.write(text)


def load_report(path):
  with open(path, "r", encoding="utf-8") as f:
    report = json.load(f)
  if report.get("schema_version") != SCHEMA_VERSION:
    sys.exit(
        f"error: {path} has schema version {report.get('schema_version')}, expected {SCHEMA_VERSION}"
    )
  return report


def parse_baseline_spec(spec):
  """Parses `LABEL:PATH` or plain `PATH` (including paths containing colons)."""
  if os.path.exists(spec):
    return os.path.basename(os.path.dirname(os.path.abspath(spec))) or "base", spec
  if ":" in spec:
    label, path = spec.split(":", 1)
    if label and path:
      return label, path
  return os.path.basename(os.path.dirname(os.path.abspath(spec))) or "base", spec


def command_parse(args):
  bench_data = {}
  if args.benchmark_markdown:
    with open(args.benchmark_markdown, "r", encoding="utf-8", errors="replace") as f:
      bench_data.update(parse_markdown_output(f.read()))
  if args.benchmark_jmh:
    with open(args.benchmark_jmh, "r", encoding="utf-8") as f:
      for k, v in parse_jmh_output(f.read()).items():
        if k in bench_data:
          bench_data[k]["metrics"].update(v["metrics"])
        else:
          bench_data[k] = v
  callgrind_data = {}
  if args.callgrind:
    with open(args.callgrind, "r", encoding="utf-8") as f:
      callgrind_data = parse_callgrind_tsv(f.read())

  merged, instruction_source = merge_sources(
      bench_data, callgrind_data, prefer_callgrind=args.prefer_callgrind
  )
  report = {
      "schema_version": SCHEMA_VERSION,
      "platform": args.platform,
      "toolchain": args.toolchain,
      "revision": args.revision,
      "instruction_source": instruction_source,
      "benchmarks": merged,
  }
  os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
  with open(args.output, "w", encoding="utf-8") as f:
    json.dump(report, f, indent=2, sort_keys=True)
    f.write("\n")

  markdown = render_single_report(report)
  if args.markdown:
    write_text(args.markdown, markdown)
  print(markdown)


def command_compare(args):
  baselines = []
  for spec in args.baselines or []:
    label, path = parse_baseline_spec(spec)
    baselines.append((label, load_report(path)))
  for pos_path in args.positional_baselines or []:
    label, path = parse_baseline_spec(pos_path)
    baselines.append((label, load_report(path)))
  if not baselines:
    sys.exit("error: compare requires at least one baseline report")

  head = load_report(args.head)
  compact_md, details_md = render_comparison(
      baselines, head, threshold_pct=args.threshold_pct
  )
  if args.markdown:
    write_text(args.markdown, compact_md)
  if args.details_markdown:
    write_text(args.details_markdown, details_md)
  print(compact_md)


def main():
  parser = argparse.ArgumentParser(
      description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
  )
  subparsers = parser.add_subparsers(dest="command", required=True)

  parse_cmd = subparsers.add_parser(
      "parse", help="Normalize raw benchmark and/or Callgrind outputs into JSON and Markdown."
  )
  parse_cmd.add_argument("--output", required=True, help="Path of the JSON report to write")
  parse_cmd.add_argument("--markdown", help="Path of the Markdown report to write")
  parse_cmd.add_argument("--platform", default=sys.platform, help="Platform label")
  parse_cmd.add_argument("--toolchain", default="unknown", help="Toolchain version string")
  parse_cmd.add_argument("--revision", default="", help="Source revision label")
  parse_cmd.add_argument(
      "--benchmark-markdown",
      help="Raw stdout from `swift package benchmark --format markdown`",
  )
  parse_cmd.add_argument(
      "--benchmark-jmh",
      help="Raw JSON from `swift package benchmark --format jmh`",
  )
  parse_cmd.add_argument(
      "--callgrind",
      help="TSV file of Callgrind Ir measurements (<category>\\t<name>\\t<total_ir>\\t<iterations>)",
  )
  parse_cmd.add_argument(
      "--prefer-callgrind",
      action="store_true",
      help="Prefer Callgrind Ir over native PMU .instructions when both are present",
  )
  parse_cmd.set_defaults(func=command_parse)

  compare_cmd = subparsers.add_parser(
      "compare", help="Compare a head JSON report against 1 or more baseline reports."
  )
  compare_cmd.add_argument("--markdown", help="Path of compact Markdown comparison to write")
  compare_cmd.add_argument(
      "--details-markdown", help="Path of detailed Markdown comparison to write"
  )
  compare_cmd.add_argument(
      "--threshold-pct",
      type=float,
      default=1.0,
      help="Minimum absolute percentage change to highlight as notable (default: 1.0)",
  )
  compare_cmd.add_argument(
      "--baseline",
      dest="baselines",
      action="append",
      metavar="LABEL:PATH",
      help="Baseline report (repeatable; last baseline is treated as the primary comparison target)",
  )
  compare_cmd.add_argument(
      "positional_baselines",
      nargs="*",
      help="Optional positional baseline report path(s) before head.json",
  )
  compare_cmd.add_argument("head", help="Head (PR) JSON report path")
  compare_cmd.set_defaults(func=command_compare)

  args = parser.parse_args()
  args.func(args)


if __name__ == "__main__":
  main()
