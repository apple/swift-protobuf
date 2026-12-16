#!/usr/bin/env python3
"""Unit tests for Benchmarks/Runtime/benchmark_report.py."""

import json
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import benchmark_report as br


SAMPLE_MARKDOWN = """
## Accessors

### Init/Trivial metrics

| Metric | p0 | p25 | p50 | p75 | p90 | p99 | p100 | Samples |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Instructions | 120 | 120 | 120 | 120 | 121 | 125 | 130 | 100 |
| Malloc (total) | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 |
| Retain count | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 |
| Release count | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 |
| Time (total CPU) (ns) | 40 | 42 | 43 | 44 | 45 | 50 | 60 | 100 |

## JSONFormat

### JSON/Decode_Maps metrics

| Metric | p0 | p25 | p50 | p75 | p90 | p99 | p100 | Samples |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Instructions (K) * | 11 | 11 | 11.21 | 11.3 | 11.4 | 11.5 | 12 | 50 |
| Malloc (total) * | 12 | 12 | 12 | 12 | 12 | 12 | 12 | 50 |
| Retains * | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 50 |
| Releases * | 24 | 24 | 24 | 24 | 24 | 24 | 24 | 50 |
| Time (total CPU) (μs) * | 4 | 4 | 4.5 | 4.6 | 4.8 | 5.0 | 6.0 | 50 |
"""

SAMPLE_ZERO_PMU_MARKDOWN = """
## Accessors

### Init/Trivial metrics

| Metric | p0 | p25 | p50 | p75 | p90 | p99 | p100 | Samples |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Instructions | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 |
| Malloc (total) | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 100 |
| Time (total CPU) (ns) | 50 | 50 | 50 | 50 | 55 | 60 | 70 | 100 |
"""

SAMPLE_CALLGRIND_TSV = """# category\tbenchmark\ttotal_ir\titerations
Accessors\tInit/Trivial\t150000\t1000
JSONFormat\tJSON/Decode_Maps\t224200\t20
"""


class BenchmarkReportTest(unittest.TestCase):

  def test_parse_markdown_units_and_categories(self):
    parsed = br.parse_markdown_output(SAMPLE_MARKDOWN)
    self.assertIn("Init/Trivial", parsed)
    self.assertIn("JSON/Decode_Maps", parsed)

    trivial = parsed["Init/Trivial"]
    self.assertEqual(trivial["category"], "Accessors")
    self.assertEqual(trivial["metrics"]["instructions"]["p50"], 120)
    self.assertEqual(trivial["metrics"]["malloc_count_total"]["p50"], 0)
    self.assertEqual(trivial["metrics"]["cpu_total"]["p50"], 43)

    maps = parsed["JSON/Decode_Maps"]
    self.assertEqual(maps["category"], "JSONFormat")
    self.assertEqual(maps["metrics"]["instructions"]["p50"], 11210)
    self.assertEqual(maps["metrics"]["malloc_count_total"]["p50"], 12)
    self.assertEqual(maps["metrics"]["cpu_total"]["p50"], 4500)

  def test_merge_prefers_pmu_when_nonzero_and_falls_back_to_callgrind(self):
    bench = br.parse_markdown_output(SAMPLE_MARKDOWN)
    cg = br.parse_callgrind_tsv(SAMPLE_CALLGRIND_TSV)

    merged_pmu, source_pmu = br.merge_sources(bench, cg, prefer_callgrind=False)
    self.assertEqual(source_pmu, "pmu")
    self.assertEqual(merged_pmu["Init/Trivial"]["primary_instructions"], 120)
    self.assertEqual(merged_pmu["Init/Trivial"]["callgrind"]["ir_per_op"], 150)

    merged_cg_forced, source_forced = br.merge_sources(bench, cg, prefer_callgrind=True)
    self.assertEqual(source_forced, "callgrind")
    self.assertEqual(merged_cg_forced["Init/Trivial"]["primary_instructions"], 150)

    zero_bench = br.parse_markdown_output(SAMPLE_ZERO_PMU_MARKDOWN)
    merged_fallback, source_fallback = br.merge_sources(zero_bench, cg, prefer_callgrind=False)
    self.assertEqual(source_fallback, "callgrind")
    self.assertEqual(merged_fallback["Init/Trivial"]["primary_instructions"], 150)
    self.assertEqual(merged_fallback["Init/Trivial"]["metrics"]["malloc_count_total"]["p50"], 1)

  def test_parse_jmh_output(self):
    jmh = json.dumps([
        {
            "benchmark": "BinaryFormat.Binary/Encode_Small",
            "metric": "instructions",
            "primaryMetric": {
                "score": 4200,
                "scoreUnit": "instructions",
                "scorePercentiles": {"50.0": 4100, "90.0": 4150, "99.0": 4200},
            },
            "secondaryMetrics": {
                "Malloc (total)": {
                    "score": 3,
                    "scorePercentiles": {"50.0": 3},
                }
            },
        }
    ])
    parsed = br.parse_jmh_output(jmh)
    self.assertIn("Binary/Encode_Small", parsed)
    entry = parsed["Binary/Encode_Small"]
    self.assertEqual(entry["category"], "BinaryFormat")
    self.assertEqual(entry["metrics"]["instructions"]["p50"], 4100)
    self.assertEqual(entry["metrics"]["malloc_count_total"]["p50"], 3)

  def _make_report(self, revision, values, source="pmu"):
    benches = {}
    for name, (cat, inst, allocs) in values.items():
      benches[name] = {
          "category": cat,
          "primary_instructions": inst,
          "metrics": {
              "instructions": {"p50": inst, "p90": inst + 10, "p99": inst + 20},
              "malloc_count_total": {"p50": allocs},
              "retain_count": {"p50": allocs * 2},
              "release_count": {"p50": allocs * 2},
              "cpu_total": {"p50": inst // 2},
          },
      }
    return {
        "schema_version": br.SCHEMA_VERSION,
        "platform": "darwin-arm64",
        "toolchain": "Swift 6.3",
        "revision": revision,
        "instruction_source": source,
        "benchmarks": benches,
    }

  def test_dual_baseline_comparison_notable_and_geomean(self):
    main_rep = self._make_report("07e0891", {
        "Init/Trivial": ("Accessors", 100, 0),
        "JSON/Decode_Maps": ("JSONFormat", 10360, 14),
        "Ext/Copy_COW_WithExt": ("Extensions", 1730, 5),
    })
    tdb_rep = self._make_report("def5678", {
        "Init/Trivial": ("Accessors", 120, 1),
        "JSON/Decode_Maps": ("JSONFormat", 14820, 14),
        "Ext/Copy_COW_WithExt": ("Extensions", 1450, 3),
    })
    pr_rep = self._make_report("abc1234", {
        "Init/Trivial": ("Accessors", 120, 1),
        "JSON/Decode_Maps": ("JSONFormat", 11210, 12),
        "Ext/Copy_COW_WithExt": ("Extensions", 1520, 3),
    })

    compact, details = br.render_comparison(
        [("main", main_rep), ("tdb base", tdb_rep)], pr_rep, threshold_pct=1.0
    )

    self.assertIn("## Runtime benchmarks (darwin-arm64)", compact)
    self.assertIn("PR: `abc1234` | tdb base: `def5678` | main: `07e0891`", compact)
    self.assertIn("| Benchmark | tdb base | PR | vs. tdb base | vs. main | Allocs (PR / main) |", compact)
    self.assertIn("`JSON/Decode_Maps` | 14,820 | 11,210 | **-24.4%** | +8.2% | 14 → 12 / 14", compact)
    self.assertIn("`Ext/Copy_COW_WithExt` | 1,450 | 1,520 | **+4.8%** | -12.1% | 3 / 5", compact)
    self.assertIn("2 of 3 benchmarks changed by ≥ 1% or allocations vs. `tdb base`.", compact)
    self.assertIn("### Summary by category (geometric mean)", compact)
    self.assertIn("<details><summary>All 3 benchmarks</summary>", compact)
    self.assertIn("## Runtime benchmarks in detail (darwin-arm64)", details)

  def test_single_baseline_no_notable_changes_collapses(self):
    base_rep = self._make_report("1111111", {
        "Init/Trivial": ("Accessors", 1000, 1),
        "Binary/Encode_Small": ("BinaryFormat", 5000, 2),
    })
    pr_rep = self._make_report("2222222", {
        "Init/Trivial": ("Accessors", 1005, 1),
        "Binary/Encode_Small": ("BinaryFormat", 4990, 2),
    })

    compact, _ = br.render_comparison([("base", base_rep)], pr_rep, threshold_pct=1.0)
    self.assertIn("No benchmark changed by ≥ 1% (or changed allocations) vs. `base`.", compact)
    self.assertNotIn("vs. main", compact)
    self.assertIn("<details><summary>All 2 benchmarks</summary>", compact)

  def test_alloc_change_triggers_notable_even_when_instructions_unchanged(self):
    base_rep = self._make_report("1111111", {
        "Copy/COW_Small": ("CopyAndIdentity", 1000, 1),
    })
    pr_rep = self._make_report("2222222", {
        "Copy/COW_Small": ("CopyAndIdentity", 1002, 2),
    })

    compact, _ = br.render_comparison([("base", base_rep)], pr_rep, threshold_pct=1.0)
    self.assertIn("### Notable changes vs. `base`", compact)
    self.assertIn("`Copy/COW_Small` | 1,000 | 1,002 | **+0.2%** | 2 / 1", compact)

  def test_cli_parse_and_compare_end_to_end(self):
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "benchmark_report.py")
    with tempfile.TemporaryDirectory() as tmp:
      md_path = os.path.join(tmp, "raw.md")
      cg_path = os.path.join(tmp, "cg.tsv")
      rep1 = os.path.join(tmp, "base.json")
      rep2 = os.path.join(tmp, "head.json")
      comp_md = os.path.join(tmp, "comparison.md")
      details_md = os.path.join(tmp, "comparison-details.md")

      with open(md_path, "w", encoding="utf-8") as f:
        f.write(SAMPLE_ZERO_PMU_MARKDOWN)
      with open(cg_path, "w", encoding="utf-8") as f:
        f.write(SAMPLE_CALLGRIND_TSV)

      subprocess.run(
          [
              sys.executable, script, "parse",
              "--output", rep1,
              "--platform", "linux-x86_64",
              "--toolchain", "Swift 6.3",
              "--revision", "base123",
              "--benchmark-markdown", md_path,
              "--callgrind", cg_path,
          ],
          check=True,
          capture_output=True,
          text=True,
      )
      subprocess.run(
          [
              sys.executable, script, "parse",
              "--output", rep2,
              "--platform", "linux-x86_64",
              "--toolchain", "Swift 6.3",
              "--revision", "head456",
              "--benchmark-markdown", md_path,
              "--callgrind", cg_path,
          ],
          check=True,
          capture_output=True,
          text=True,
      )
      subprocess.run(
          [
              sys.executable, script, "compare",
              "--markdown", comp_md,
              "--details-markdown", details_md,
              "--baseline", f"base:{rep1}",
              rep2,
          ],
          check=True,
          capture_output=True,
          text=True,
      )
      with open(comp_md, "r", encoding="utf-8") as f:
        content = f.read()
      self.assertIn("Valgrind Callgrind `Ir`", content)
      self.assertIn("No benchmark changed by ≥ 1%", content)


  def test_mixed_instruction_source_uses_cpu_time_for_both_sides(self):
    pmu_base = self._make_report("1111111", {
        "Init/Trivial": ("Accessors", 1000, 1),
    }, source="pmu")
    # CPU p50 for pmu_base is 500 ns (1000 // 2).
    unavail_head = self._make_report("2222222", {
        "Init/Trivial": ("Accessors", 1000, 1),
    }, source="unavailable")
    unavail_head["benchmarks"]["Init/Trivial"]["primary_instructions"] = None
    unavail_head["benchmarks"]["Init/Trivial"]["metrics"]["cpu_total"]["p50"] = 500

    compact, details = br.render_comparison([("base", pmu_base)], unavail_head, threshold_pct=1.0)
    self.assertIn("p50 CPU time (ns / op)", compact)
    # Both sides must be compared in ns (500 vs 500 -> 0.0%), not 1000 instructions vs 500 ns.
    self.assertIn("No allocation changes (or added/removed benchmarks) vs. `base`", compact)
    self.assertIn("| Accessors | `Init/Trivial` | 500 | 500 | 0.0% |", details)

    # Also verify a Callgrind head vs. unavailable baseline keeps CPU-time p90/p99
    # in details instead of overwriting them with Callgrind Ir counts.
    cg_head = self._make_report("3333333", {
        "Init/Trivial": ("Accessors", 9999, 1),
    }, source="callgrind")
    cg_head["benchmarks"]["Init/Trivial"]["callgrind"] = {"ir_per_op": 9999, "total_ir": 9999, "iterations": 1}
    cg_head["benchmarks"]["Init/Trivial"]["metrics"]["cpu_total"] = {"p50": 500, "p90": 510, "p99": 520}
    compact_cg, details_cg = br.render_comparison([("base", unavail_head)], cg_head, threshold_pct=1.0)
    self.assertIn("instructions unavailable; showing CPU time (ns)", compact_cg)
    self.assertIn("instructions unavailable; showing CPU time (ns)", details_cg)
    self.assertIn("| Accessors | `Init/Trivial` | 500 | 500 | 0.0% | 510 | 520 |", details_cg)

  def test_parse_baseline_spec_handles_colon_in_existing_path(self):
    with tempfile.TemporaryDirectory() as tmp:
      ts_dir = os.path.join(tmp, "2026-12-16T01:00:00Z")
      os.makedirs(ts_dir)
      report_path = os.path.join(ts_dir, "report.json")
      with open(report_path, "w", encoding="utf-8") as f:
        f.write("{}")
      label, resolved = br.parse_baseline_spec(report_path)
      self.assertEqual(label, "2026-12-16T01:00:00Z")
      self.assertEqual(resolved, report_path)
      labeled, resolved_labeled = br.parse_baseline_spec(f"main:{report_path}")
      self.assertEqual(labeled, "main")
      self.assertEqual(resolved_labeled, report_path)

  def _make_cpu_only_report(self, revision, values):
    benches = {}
    for name, (cat, cpu_ns, allocs) in values.items():
      benches[name] = {
          "category": cat,
          "primary_instructions": None,
          "metrics": {
              "instructions": {"p50": 0, "p90": 0, "p99": 0},
              "malloc_count_total": {"p50": allocs},
              "retain_count": {"p50": allocs * 2},
              "release_count": {"p50": allocs * 2},
              "cpu_total": {"p50": cpu_ns, "p90": cpu_ns + 50, "p99": cpu_ns + 100},
          },
      }
    return {
        "schema_version": br.SCHEMA_VERSION,
        "platform": "darwin-arm64",
        "toolchain": "Swift 6.3",
        "revision": revision,
        "instruction_source": "unavailable",
        "benchmarks": benches,
    }

  def test_cpu_fallback_excludes_cpu_time_deltas_from_notable(self):
    main_rep = self._make_cpu_only_report("0000001", {
        "Init/Trivial": ("Accessors", 100, 0),
        "JSON/Encode_Maps": ("JSONFormat", 5000, 24),
    })
    base_rep = self._make_cpu_only_report("1111111", {
        "Init/Trivial": ("Accessors", 120, 1),
        "JSON/Encode_Maps": ("JSONFormat", 4000, 17),
    })
    # Large CPU-time jitter (+25% and -15%), but identical allocations.
    pr_rep = self._make_cpu_only_report("2222222", {
        "Init/Trivial": ("Accessors", 150, 1),
        "JSON/Encode_Maps": ("JSONFormat", 3400, 17),
    })

    compact, details = br.render_comparison(
        [("main", main_rep), ("base", base_rep)], pr_rep, threshold_pct=1.0
    )
    self.assertIn("Hardware instruction counters are unavailable on this runner", compact)
    self.assertIn("No allocation changes (or added/removed benchmarks) vs. `base`", compact)
    self.assertNotIn("### Notable changes", compact)
    # Full CPU timings remain available in the collapsible table and details report.
    self.assertIn("`Init/Trivial` | 120 | 150 | +25.0% | +50.0% | 1 / 0", compact)
    self.assertIn("`JSON/Encode_Maps` | 4,000 | 3,400 | -15.0% | -32.0% | 17 / 24", compact)
    self.assertIn("| Accessors | `Init/Trivial` | 120 | 150 | +25.0% |", details)

  def test_cpu_fallback_still_flags_alloc_changes_and_membership(self):
    main_rep = self._make_cpu_only_report("0000001", {
        "Init/Trivial": ("Accessors", 100, 0),
        "JSON/Encode_Maps": ("JSONFormat", 5000, 24),
    })
    base_rep = self._make_cpu_only_report("1111111", {
        "Init/Trivial": ("Accessors", 120, 1),
        "JSON/Encode_Maps": ("JSONFormat", 4000, 17),
    })
    pr_rep = self._make_cpu_only_report("2222222", {
        # Noisy CPU delta (+20%), unchanged allocs -> NOT notable.
        "Init/Trivial": ("Accessors", 144, 1),
        # Unchanged CPU delta (0.0%), changed allocs (17 -> 18) -> notable!
        "JSON/Encode_Maps": ("JSONFormat", 4000, 18),
        # Added benchmark -> notable!
        "Text/Encode_Small": ("TextFormat", 900, 4),
    })

    compact, _ = br.render_comparison(
        [("main", main_rep), ("base", base_rep)], pr_rep, threshold_pct=1.0
    )
    self.assertIn("### Notable changes vs. `base` (allocation changes or added/removed benchmarks)", compact)
    self.assertIn("`JSON/Encode_Maps` | 4,000 | 4,000 | 0.0% | -20.0% | 17 → 18 / 24", compact)
    self.assertIn("`Text/Encode_Small` | (new) | 900 | n/a | n/a | 4 / n/a", compact)
    self.assertIn("2 of 3 benchmarks changed allocations or membership vs. `base`", compact)
    # Init/Trivial should only appear in the collapsible table, not in Notable changes.
    notable_section = compact.split("<details>")[0]
    self.assertNotIn("`Init/Trivial`", notable_section)

  def test_dual_baseline_alloc_display_shows_transition_only_when_changed(self):
    main_rep = self._make_report("0000001", {
        "JSON/Encode_Maps": ("JSONFormat", 10000, 24),
        "Binary/Encode_Small": ("BinaryFormat", 5000, 4),
    })
    base_rep = self._make_report("1111111", {
        "JSON/Encode_Maps": ("JSONFormat", 8000, 17),
        "Binary/Encode_Small": ("BinaryFormat", 4000, 2),
    })
    pr_rep = self._make_report("2222222", {
        # Same instructions (0.0%), allocs changed 17 -> 18 vs base (main is 24).
        "JSON/Encode_Maps": ("JSONFormat", 8000, 18),
        # Instructions changed (+5.0%), allocs unchanged (2 == 2 vs base, main is 4).
        "Binary/Encode_Small": ("BinaryFormat", 4200, 2),
    })

    compact, _ = br.render_comparison(
        [("main", main_rep), ("base", base_rep)], pr_rep, threshold_pct=1.0
    )
    self.assertIn("`JSON/Encode_Maps` | 8,000 | 8,000 | **0.0%** | -20.0% | 17 → 18 / 24", compact)
    self.assertIn("`Binary/Encode_Small` | 4,000 | 4,200 | **+5.0%** | -16.0% | 2 / 4", compact)


if __name__ == "__main__":
  unittest.main()
