#!/usr/bin/env python3
"""Attributes the size of linked benchmark executables and compares results.

Every byte of every allocated section in an executable is attributed to the
input file that contributed it, using the map file written by the linker
(`ld.lld -Map` on ELF platforms, `ld -map` on Darwin). Input files are then
grouped into buckets (generated code, runtime, runtime well-known types, the
scenario itself, and toolchain/system files); bytes that no input file claims,
such as symbol tables or stubs created by the linker, are reported as
"linker-synthesized".

The comparison comes in two parts: a compact one (one row per scenario and the
largest symbol changes), short enough for a pull request comment, and a
detailed one with the buckets and the symbols that were added, removed, or
changed in each scenario, sorted by how much they changed.

Usage:

    size_report.py analyze --output report.json [--markdown report.md] \\
        [--platform NAME] [--toolchain TEXT] [--revision TEXT] \\
        --scenario NAME BINARY MAP [--scenario NAME BINARY MAP ...]

    size_report.py compare [--markdown comparison.md] \\
        [--details-markdown comparison-details.md] [--symbol-limit N] \\
        base.json head.json
"""

import argparse
import collections
import json
import os
import re
import shutil
import subprocess
import sys

SCHEMA_VERSION = 2

# The well-known types (and descriptor.proto) that are generated into the
# runtime itself. Archive members are named after the source files they were
# compiled from.
RUNTIME_WKT_MEMBERS = {
    "any.pb.o",
    "api.pb.o",
    "descriptor.pb.o",
    "duration.pb.o",
    "empty.pb.o",
    "field_mask.pb.o",
    "source_context.pb.o",
    "struct.pb.o",
    "timestamp.pb.o",
    "type.pb.o",
    "wrappers.pb.o",
}

BUCKET_GENERATED = "generated"
BUCKET_RUNTIME = "runtime"
BUCKET_RUNTIME_WKT = "runtime (WKTs)"
BUCKET_SCENARIO = "scenario"
BUCKET_TOOLCHAIN = "toolchain/system"
BUCKET_LINKER = "linker-synthesized"

BUCKET_ORDER = [
    BUCKET_GENERATED,
    BUCKET_RUNTIME,
    BUCKET_RUNTIME_WKT,
    BUCKET_SCENARIO,
    BUCKET_TOOLCHAIN,
    BUCKET_LINKER,
]

# Names of symbols that the compiler or linker numbers or names after their
# contents (string literals, anonymous constants, unwind info, ...). These change
# whenever unrelated code changes, so they are grouped into a single entry per
# bucket to keep symbol diffs focused on real changes.
ANONYMOUS_SYMBOL_RE = re.compile(r"^(?:\.L|L_|l_|ltmp\d|literal string: |CIE$|FDE for: |<)|^_?\.str(?:\.\d+)?$")

# A numeric suffix that compilers add to make local symbol names unique (for
# example `foo.123`).
UNIQUING_SUFFIX_RE = re.compile(r"\.\d+$")

# Matches `libFoo.a(member.o)` (lld and classic ld64) and `libFoo.a[3](member.o)`
# (the Darwin linker in Xcode 15 and later).
ARCHIVE_MEMBER_RE = re.compile(r"(?:^|/)lib([^/]+)\.a(?:\[\d+\])?\(([^)]+)\)$")


def classify(input_path, scenario):
  """Returns the bucket that bytes from the given linker input belong to."""
  if not input_path or input_path.startswith("<internal>") or input_path == "linker synthesized":
    return BUCKET_LINKER
  m = ARCHIVE_MEMBER_RE.search(input_path)
  if m:
    library, member = m.group(1), m.group(2)
    if library == "SwiftProtobuf":
      return BUCKET_RUNTIME_WKT if member in RUNTIME_WKT_MEMBERS else BUCKET_RUNTIME
    if library.startswith("SizeBenchmark"):
      return BUCKET_GENERATED
    return BUCKET_TOOLCHAIN
  if os.path.basename(input_path) == scenario + ".o":
    return BUCKET_SCENARIO
  return BUCKET_TOOLCHAIN


class Attribution:
  """Sizes attributed while parsing a map file."""

  def __init__(self):
    # Output section name -> its total size.
    self.sections = {}
    # Output section name -> bucket -> bytes.
    self.by_section = collections.defaultdict(collections.Counter)
    # (symbol name, bucket) -> bytes.
    self.symbols = collections.Counter()

  def totals(self):
    """Returns the per-bucket totals, charging unclaimed bytes to the linker."""
    totals = collections.Counter()
    for section, size in self.sections.items():
      claimed = self.by_section[section]
      totals.update(claimed)
      unclaimed = size - sum(claimed.values())
      if unclaimed > 0:
        totals[BUCKET_LINKER] += unclaimed
    return totals


def parse_lld_map(path, scenario):
  """Parses an `ld.lld -Map` file.

  Each line has `VMA LMA Size Align` columns followed by the output section,
  input section, or symbol name, indented by 0, 8, or 16 columns respectively.
  Sections that are not allocated (debug info, `.comment`, ...) have a VMA of
  zero and are skipped.
  """
  result = Attribution()
  line_re = re.compile(r"^\s*([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+(\d+) (.*)$")
  section = None
  bucket = None
  with open(path, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
      m = line_re.match(line)
      if not m:
        continue
      vma = int(m.group(1), 16)
      size = int(m.group(3), 16)
      rest = m.group(5)
      name = rest.strip()
      indent = len(rest) - len(rest.lstrip(" "))
      if indent == 0:
        section = name if vma != 0 else None
        if section:
          result.sections[section] = result.sections.get(section, 0) + size
      elif section is None:
        continue
      elif indent == 8:
        input_path = re.sub(r":\(.*\)$", "", name)
        bucket = classify(input_path, scenario)
        result.by_section[section][bucket] += size
      elif indent >= 16 and bucket is not None and size > 0:
        result.symbols[(name, bucket)] += size
  return result


def parse_ld64_map(path, scenario):
  """Parses a Darwin `ld -map` file.

  The file lists the input files (`[  N] path`), the output sections with their
  addresses and sizes, and every symbol with its address, size, and the index
  of the input file that defined it. Symbols are assigned to sections by
  address.
  """
  result = Attribution()
  files = {}
  section_ranges = []
  mode = None
  file_re = re.compile(r"^\[\s*(\d+)\]\s+(.*)$")
  section_re = re.compile(r"^0x([0-9A-Fa-f]+)\s+0x([0-9A-Fa-f]+)\s+(\S+)\s+(\S+)\s*$")
  symbol_re = re.compile(r"^0x([0-9A-Fa-f]+)\s+0x([0-9A-Fa-f]+)\s+\[\s*(\d+)\]\s+(.*)$")
  with open(path, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
      line = line.rstrip("\n")
      if line.startswith("# Object files:"):
        mode = "files"
        continue
      if line.startswith("# Sections:"):
        mode = "sections"
        continue
      if line.startswith("# Symbols:"):
        mode = "symbols"
        section_ranges.sort()
        continue
      if line.startswith("# Dead Stripped Symbols:"):
        mode = None
        continue
      if line.startswith("#") or not line:
        continue
      if mode == "files":
        m = file_re.match(line)
        if m:
          files[int(m.group(1))] = m.group(2).strip()
      elif mode == "sections":
        m = section_re.match(line)
        if m:
          start, size = int(m.group(1), 16), int(m.group(2), 16)
          name = m.group(3) + "," + m.group(4)
          result.sections[name] = result.sections.get(name, 0) + size
          section_ranges.append((start, start + size, name))
      elif mode == "symbols":
        m = symbol_re.match(line)
        if not m:
          continue
        address, size = int(m.group(1), 16), int(m.group(2), 16)
        if size == 0:
          continue
        section = find_section(section_ranges, address)
        if section is None:
          continue
        bucket = classify(files.get(int(m.group(3)), ""), scenario)
        result.by_section[section][bucket] += size
        result.symbols[(m.group(4).strip(), bucket)] += size
  return result


def find_section(section_ranges, address):
  lo, hi = 0, len(section_ranges)
  while lo < hi:
    mid = (lo + hi) // 2
    start, end, name = section_ranges[mid]
    if address < start:
      hi = mid
    elif address >= end:
      lo = mid + 1
    else:
      return name
  return None


def parse_map(path, scenario):
  with open(path, "r", encoding="utf-8", errors="replace") as f:
    head = f.read(4096)
  if "# Object files:" in head or head.startswith("# Path:"):
    return parse_ld64_map(path, scenario)
  return parse_lld_map(path, scenario)


def demangle(names):
  """Demangles Swift symbol names, returning them unchanged on failure."""
  swift = shutil.which("swift")
  if not names or not swift:
    return list(names)
  try:
    proc = subprocess.run(
        [swift, "demangle", "--simplified"],
        input="\n".join(names) + "\n",
        capture_output=True,
        text=True,
        check=True)
  except (OSError, subprocess.CalledProcessError):
    return list(names)
  demangled = proc.stdout.splitlines()
  if len(demangled) != len(names):
    return list(names)
  return demangled


def normalize_symbol(name, bucket):
  """Returns the name under which a symbol is tracked in reports."""
  if ANONYMOUS_SYMBOL_RE.search(name):
    return f"<anonymous constants in {bucket}>"
  return UNIQUING_SUFFIX_RE.sub("", name)


def symbol_table(attribution):
  """Returns `[name, bucket, size]` entries for every symbol, largest first.

  Symbols are keyed by their normalized name, so a symbol that appears more
  than once (and all anonymous symbols in a bucket) is reported once with its
  combined size. If its bytes come from more than one bucket, the bucket
  that contributed the most is reported.
  """
  sizes = collections.Counter()
  by_bucket = collections.defaultdict(collections.Counter)
  for (name, bucket), size in attribution.symbols.items():
    normalized = normalize_symbol(name, bucket)
    sizes[normalized] += size
    by_bucket[normalized][bucket] += size
  return [[name, by_bucket[name].most_common(1)[0][0], size]
          for name, size in sorted(sizes.items(), key=lambda kv: (-kv[1], kv[0]))]


def analyze_scenario(name, binary, map_path, top_count):
  attribution = parse_map(map_path, name)
  totals = attribution.totals()
  symbols = symbol_table(attribution)
  top = symbols[:top_count]
  demangled = demangle([symbol for symbol, _, _ in top])
  return {
      "total": sum(attribution.sections.values()),
      "file_size": os.path.getsize(binary),
      "buckets": {bucket: totals.get(bucket, 0) for bucket in BUCKET_ORDER},
      "sections": dict(sorted(attribution.sections.items(), key=lambda kv: -kv[1])),
      "top_symbols": [
          {"name": pretty, "bucket": bucket, "size": size}
          for (_, bucket, size), pretty in zip(top, demangled)
      ],
      "symbols": symbols,
  }


def diff_symbols(base_symbols, head_symbols):
  """Compares two symbol tables from `symbol_table`.

  Returns a dictionary with "added", "removed", and "changed" lists of
  `(name, bucket, base_size, head_size)` tuples, each sorted by the size of the
  change (largest first, then by name). "changed" has the symbols whose size or
  bucket changed; its bucket is the head's, or `"base -> head"` if it moved.
  """
  base = {name: (bucket, size) for name, bucket, size in base_symbols}
  head = {name: (bucket, size) for name, bucket, size in head_symbols}
  result = {"added": [], "removed": [], "changed": []}
  for name, (bucket, size) in head.items():
    if name not in base:
      result["added"].append((name, bucket, 0, size))
    else:
      base_bucket, base_size = base[name]
      if base_size != size or base_bucket != bucket:
        moved = bucket if base_bucket == bucket else f"{base_bucket} -> {bucket}"
        result["changed"].append((name, moved, base_size, size))
  for name, (bucket, size) in base.items():
    if name not in head:
      result["removed"].append((name, bucket, size, 0))
  for entries in result.values():
    entries.sort(key=lambda e: (-abs(e[3] - e[2]), e[0]))
  return result


def format_signed(value):
  return f"{value:+,}" if value else "0"


def format_bytes(value):
  return f"{value:,}"


def format_delta(base, head):
  delta = head - base
  if delta == 0:
    return "0", ""
  percent = f"{100.0 * delta / base:+.2f}%" if base else "new"
  return f"{delta:+,}", percent


def escape_cell(text):
  return text.replace("|", "\\|").replace("<", "&lt;").replace(">", "&gt;")


def render_report(report):
  lines = [f"## Binary size ({report['platform']})", ""]
  lines.append(f"Toolchain: `{report['toolchain']}`")
  if report.get("revision"):
    lines.append(f"Revision: `{report['revision']}`")
  lines.append("")
  lines.append("Sizes are allocated bytes (code and data loaded at runtime), attributed using the linker map.")
  lines.append("")
  lines.append("| Scenario | Total | " + " | ".join(BUCKET_ORDER) + " |")
  lines.append("| :-- | --: | " + " | ".join("--:" for _ in BUCKET_ORDER) + " |")
  for name, scenario in report["scenarios"].items():
    cells = [format_bytes(scenario["buckets"].get(bucket, 0)) for bucket in BUCKET_ORDER]
    lines.append(f"| {name} | {format_bytes(scenario['total'])} | " + " | ".join(cells) + " |")
  for name, scenario in report["scenarios"].items():
    lines.append("")
    lines.append(f"<details><summary>{name}: largest symbols</summary>")
    lines.append("")
    lines.append("| Size | Bucket | Symbol |")
    lines.append("| --: | :-- | :-- |")
    for symbol in scenario["top_symbols"]:
      lines.append(f"| {format_bytes(symbol['size'])} | {symbol['bucket']} | {escape_cell(symbol['name'])} |")
    lines.append("")
    lines.append("</details>")
  return "\n".join(lines) + "\n"


def summarize_symbol_changes(name, changes):
  parts = []
  for kind, label in (("added", "added"), ("removed", "removed"), ("changed", "changed")):
    entries = changes[kind]
    if entries:
      delta = sum(e[3] - e[2] for e in entries)
      parts.append(f"{len(entries):,} {label} ({format_signed(delta)} bytes)")
  return f"{name}: " + ", ".join(parts)


def render_symbol_changes(name, changes, limit):
  """Renders a collapsible section listing a scenario's symbol changes."""
  shown = {kind: entries[:limit] for kind, entries in changes.items()}
  names = [e[0] for entries in shown.values() for e in entries]
  pretty = dict(zip(names, demangle(names)))
  lines = [f"<details><summary>{escape_cell(summarize_symbol_changes(name, changes))}</summary>", ""]
  for kind, title in (("added", "Added"), ("removed", "Removed"), ("changed", "Changed size or bucket")):
    entries = changes[kind]
    if not entries:
      continue
    lines.append(f"**{title}**")
    lines.append("")
    lines.append("| Change | Base | Head | Bucket | Symbol |")
    lines.append("| --: | --: | --: | :-- | :-- |")
    for symbol, bucket, base_size, head_size in shown[kind]:
      lines.append(f"| {format_signed(head_size - base_size)} | {format_bytes(base_size) if base_size else ''} | "
                   f"{format_bytes(head_size) if head_size else ''} | {escape_cell(bucket)} | "
                   f"{escape_cell(pretty[symbol])} |")
    hidden = entries[len(shown[kind]):]
    if hidden:
      delta = sum(e[3] - e[2] for e in hidden)
      lines.append(f"| {format_signed(delta)} | | | | ...and {len(hidden):,} more |")
    lines.append("")
  lines.append("</details>")
  lines.append("")
  return lines


def render_header(title, base, head):
  lines = [f"## {title} ({head['platform']})", ""]
  lines.append(f"Base: `{base.get('revision') or 'base'}`, head: `{head.get('revision') or 'head'}`, "
               f"toolchain: `{head['toolchain']}`")
  if base["toolchain"] != head["toolchain"]:
    lines.append("")
    lines.append(f"**Warning:** the base was measured with a different toolchain (`{base['toolchain']}`).")
  lines.append("")
  return lines


def scenario_changed(base_scenario, head_scenario):
  """Returns whether a scenario's total or any of its buckets changed."""
  if base_scenario is None or base_scenario["total"] != head_scenario["total"]:
    return True
  return any(
      base_scenario["buckets"].get(bucket, 0) != head_scenario["buckets"].get(bucket, 0) for bucket in BUCKET_ORDER)


def plural(count, noun):
  """Returns `noun`, pluralized if `count` isn't 1."""
  return noun if count == 1 else noun + "s"


def render_comparison_summary(base, head, symbol_limit=10):
  """Renders a compact comparison: one row per scenario, plus the largest symbol changes.

  This is meant to be short enough for a pull request comment; the details
  are in `render_comparison`.
  """
  lines = render_header("Binary size changes", base, head)
  lines.append("| Scenario | Base | Head | Change | % |")
  lines.append("| :-- | --: | --: | --: | --: |")
  changed = 0
  for name, head_scenario in head["scenarios"].items():
    base_scenario = base["scenarios"].get(name)
    if base_scenario is None:
      changed += 1
      lines.append(f"| {name} | (new) | {format_bytes(head_scenario['total'])} | | |")
      continue
    if scenario_changed(base_scenario, head_scenario):
      changed += 1
    delta, percent = format_delta(base_scenario["total"], head_scenario["total"])
    lines.append(f"| {name} | {format_bytes(base_scenario['total'])} | {format_bytes(head_scenario['total'])} | "
                 f"{delta} | {percent} |")
  for name in base["scenarios"]:
    if name not in head["scenarios"]:
      changed += 1
      lines.append(f"| {name} | {format_bytes(base['scenarios'][name]['total'])} | (removed) | | |")
  lines.append("")

  # A symbol usually changes the same way in every scenario that links it, so
  # list each symbol once, with its largest change and the scenarios it changed
  # in.
  by_symbol = {}
  for name, head_scenario in head["scenarios"].items():
    base_scenario = base["scenarios"].get(name)
    if base_scenario is None:
      continue
    for entries in diff_symbols(base_scenario["symbols"], head_scenario["symbols"]).values():
      for symbol, _, base_size, head_size in entries:
        delta = head_size - base_size
        largest, scenarios = by_symbol.get(symbol, (0, []))
        scenarios.append(name)
        by_symbol[symbol] = (delta if abs(delta) > abs(largest) else largest, scenarios)

  if changed == 0 and not by_symbol:
    lines.append("No scenario changed size.")
  else:
    total = len(set(base["scenarios"]) | set(head["scenarios"]))
    lines.append(f"{changed:,} of {total:,} {plural(total, 'scenario')} changed size or composition.")
  if by_symbol:
    ranked = sorted(by_symbol.items(), key=lambda kv: (-abs(kv[1][0]), kv[0]))
    shown = ranked[:symbol_limit]
    pretty = dict(zip([s for s, _ in shown], demangle([s for s, _ in shown])))
    lines.append("")
    count = len(by_symbol)
    lines.append(f"<details><summary>Largest symbol changes ({count:,} {plural(count, 'symbol')} changed)</summary>")
    lines.append("")
    lines.append("| Change | Symbol | Scenarios |")
    lines.append("| --: | :-- | :-- |")
    for symbol, (delta, scenarios) in shown:
      where = ", ".join(scenarios[:3]) + (f" and {len(scenarios) - 3} more" if len(scenarios) > 3 else "")
      lines.append(f"| {format_signed(delta)} | {escape_cell(pretty[symbol])} | {escape_cell(where)} |")
    if len(ranked) > len(shown):
      lines.append(f"| | ...and {len(ranked) - len(shown):,} more | |")
    lines.append("")
    lines.append("</details>")
  lines.append("")
  lines.append("Per-bucket sizes and the symbols that changed in each scenario are in the detailed comparison "
               "(the workflow run's summary page, or `comparison-details.md`).")
  return "\n".join(lines).rstrip("\n") + "\n"


def render_comparison(base, head, symbol_limit=20):
  """Renders the detailed comparison: per-bucket sizes and symbol changes of every changed scenario."""
  lines = render_header("Binary size changes in detail", base, head)
  unchanged = []
  rows = []
  for name, head_scenario in head["scenarios"].items():
    base_scenario = base["scenarios"].get(name)
    if base_scenario is None:
      rows.append(f"| {name} | total | (new) | {format_bytes(head_scenario['total'])} | | |")
      continue
    if not scenario_changed(base_scenario, head_scenario):
      unchanged.append(name)
      continue
    values = [("**total**", base_scenario["total"], head_scenario["total"])]
    for bucket in BUCKET_ORDER:
      values.append((bucket, base_scenario["buckets"].get(bucket, 0), head_scenario["buckets"].get(bucket, 0)))
    for bucket, base_value, head_value in values:
      if bucket != "**total**" and base_value == head_value:
        continue
      delta, percent = format_delta(base_value, head_value)
      rows.append(f"| {name} | {bucket} | {format_bytes(base_value)} | {format_bytes(head_value)} | "
                  f"{delta} | {percent} |")
  for name in base["scenarios"]:
    if name not in head["scenarios"]:
      rows.append(f"| {name} | total | {format_bytes(base['scenarios'][name]['total'])} | (removed) | | |")
  if rows:
    lines.append("Buckets that didn't change are left out.")
    lines.append("")
    lines.append("| Scenario | Bucket | Base | Head | Change | % |")
    lines.append("| :-- | :-- | --: | --: | --: | --: |")
    lines.extend(rows)
    lines.append("")
  if unchanged:
    lines.append("No size changes: " + ", ".join(unchanged) + ".")
    lines.append("")
  lines.append("### Symbol changes")
  lines.append("")
  without_changes = []
  for name, head_scenario in head["scenarios"].items():
    base_scenario = base["scenarios"].get(name)
    if base_scenario is None:
      continue
    changes = diff_symbols(base_scenario["symbols"], head_scenario["symbols"])
    if any(changes.values()):
      lines.extend(render_symbol_changes(name, changes, symbol_limit))
    else:
      without_changes.append(name)
  if without_changes:
    lines.append("No symbol changes: " + ", ".join(without_changes) + ".")
  return "\n".join(lines).rstrip("\n") + "\n"


def write_text(path, text):
  with open(path, "w", encoding="utf-8") as f:
    f.write(text)


def command_analyze(args):
  scenarios = {}
  for name, binary, map_path in args.scenarios:
    scenarios[name] = analyze_scenario(name, binary, map_path, args.top)
  report = {
      "schema_version": SCHEMA_VERSION,
      "platform": args.platform,
      "toolchain": args.toolchain,
      "revision": args.revision,
      "scenarios": scenarios,
  }
  with open(args.output, "w", encoding="utf-8") as f:
    # The symbol tables make the report large, so it isn't indented.
    json.dump(report, f, separators=(",", ":"))
    f.write("\n")
  markdown = render_report(report)
  if args.markdown:
    write_text(args.markdown, markdown)
  print(markdown)


def load_report(path):
  with open(path, "r", encoding="utf-8") as f:
    report = json.load(f)
  if report.get("schema_version") != SCHEMA_VERSION:
    sys.exit(f"error: {path} has schema version {report.get('schema_version')}, expected {SCHEMA_VERSION}")
  return report


def non_negative_int(text):
  value = int(text)
  if value < 0:
    raise argparse.ArgumentTypeError(f"expected a non-negative integer, got {value}")
  return value


def command_compare(args):
  base = load_report(args.base)
  head = load_report(args.head)
  summary = render_comparison_summary(base, head)
  if args.markdown:
    write_text(args.markdown, summary)
  details = render_comparison(base, head, args.symbol_limit)
  if args.details_markdown:
    write_text(args.details_markdown, details)
  print(summary)
  print(details)


def main():
  parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
  subparsers = parser.add_subparsers(dest="command", required=True)

  analyze = subparsers.add_parser("analyze", help="Attribute the sizes of linked scenarios.")
  analyze.add_argument("--output", required=True, help="Path of the JSON report to write")
  analyze.add_argument("--markdown", help="Path of a Markdown summary to write")
  analyze.add_argument("--platform", default=sys.platform, help="Platform label for the report")
  analyze.add_argument("--toolchain", default="unknown", help="Toolchain description for the report")
  analyze.add_argument("--revision", default="", help="Source revision for the report")
  analyze.add_argument("--top", type=int, default=15, help="Number of largest symbols to list per scenario")
  analyze.add_argument(
      "--scenario",
      dest="scenarios",
      action="append",
      nargs=3,
      required=True,
      metavar=("NAME", "BINARY", "MAP"),
      help="A scenario's name, linked executable, and linker map file")
  analyze.set_defaults(func=command_analyze)

  compare = subparsers.add_parser("compare", help="Compare two JSON reports.")
  compare.add_argument("--markdown", help="Path of the compact Markdown comparison to write")
  compare.add_argument("--details-markdown", help="Path of the detailed Markdown comparison to write")
  compare.add_argument(
      "--symbol-limit",
      type=non_negative_int,
      default=20,
      help="Maximum number of added, removed, and changed symbols to list per scenario in the details")
  compare.add_argument("base")
  compare.add_argument("head")
  compare.set_defaults(func=command_compare)

  args = parser.parse_args()
  args.func(args)


if __name__ == "__main__":
  main()
