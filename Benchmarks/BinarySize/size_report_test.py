#!/usr/bin/env python3
"""Tests for size_report.py, using small synthetic linker maps and reports."""

import os
import sys
import tempfile
import textwrap
import unittest
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import size_report  # pylint: disable=wrong-import-position

LLD_MAP = textwrap.dedent("""\
             VMA              LMA     Size Align Out     In      Symbol
             2a8              2a8       1c     1 .interp
             2a8              2a8       1c     1         <internal>:(.interp)
            1000             1000      100    16 .text
            1000             1000       40    16         /out/scenarios/Accessors.o:(.text.main)
            1000             1000       40     1                 main
            1040             1040       80    16         /out/runtime/libSwiftProtobuf.a(MessageStorage.o):(.text.copy)
            1040             1040       80     1                 $s13SwiftProtobuf14MessageStorageC4copyACyF
            10c0             10c0       30    16         /out/runtime/libSwiftProtobuf.a(any.pb.o):(.text.any)
            10c0             10c0       30     1                 $s13SwiftProtobuf19Google_Protobuf_AnyVMn
            10f0             10f0       10    16         /out/generated/libSizeBenchmarkProtos.a(size_benchmark.pb.o):(.text.x)
            10f0             10f0       10     1                 $s19SizeBenchmarkProtos0aB13_SmallMessageVMn
               0                0       20     1 .comment
               0                0       20     1         <internal>:(.comment)
    """)

LD64_MAP = textwrap.dedent("""\
    # Path: /out/scenarios/Accessors
    # Arch: arm64
    # Object files:
    [  0] linker synthesized
    [  1] /out/scenarios/Accessors.o
    [  2] /out/runtime/libSwiftProtobuf.a[3](MessageStorage.o)
    [  3] /out/generated/libSizeBenchmarkProtos.a[1](size_benchmark.pb.o)
    # Sections:
    # Address\tSize    \tSegment\tSection
    0x100000460\t0x00000100\t__TEXT\t__text
    0x100000560\t0x00000020\t__TEXT\t__cstring
    0x100000580\t0x00000000\t__TEXT\t__empty
    # Symbols:
    # Address\tSize    \tFile  Name
    0x100000460\t0x00000040\t[  1] _main
    0x1000004A0\t0x00000080\t[  2] _$s13SwiftProtobuf14MessageStorageC4copyACyF
    0x100000520\t0x00000010\t[  3] _$s19SizeBenchmarkProtos0aB13_SmallMessageVMn
    0x100000560\t0x00000008\t[  2] literal string: hello
    0x100000568\t0x00000008\t[  2] l_.str.12
    # Dead Stripped Symbols:
    #        \tSize    \tFile  Name
    <<dead>> \t0x00000018\t[  2] _$s13SwiftProtobuf11JSONEncoderV
    """)


def write_temp(contents):
  f = tempfile.NamedTemporaryFile("w", suffix=".map", delete=False)
  f.write(contents)
  f.close()
  return f.name


def report(symbols, total=None, buckets=None):
  """Builds a minimal report with one scenario using the given symbols."""
  size = sum(s[2] for s in symbols)
  return {
      "schema_version": size_report.SCHEMA_VERSION,
      "platform": "test",
      "toolchain": "test toolchain",
      "revision": "rev",
      "scenarios": {
          "Accessors": {
              "total": size if total is None else total,
              "file_size": size,
              "buckets": buckets or {"runtime": size},
              "sections": {},
              "top_symbols": [],
              "symbols": symbols,
          }
      },
  }


class ParseTest(unittest.TestCase):

  def test_lld_map_attributes_allocated_sections(self):
    path = write_temp(LLD_MAP)
    self.addCleanup(os.remove, path)
    attribution = size_report.parse_map(path, "Accessors")
    self.assertEqual(attribution.sections, {".interp": 0x1c, ".text": 0x100})
    self.assertEqual(
        dict(attribution.totals()), {
            size_report.BUCKET_LINKER: 0x1c,
            size_report.BUCKET_SCENARIO: 0x40,
            size_report.BUCKET_RUNTIME: 0x80,
            size_report.BUCKET_RUNTIME_WKT: 0x30,
            size_report.BUCKET_GENERATED: 0x10,
        })
    self.assertEqual(attribution.symbols[("main", size_report.BUCKET_SCENARIO)], 0x40)

  def test_ld64_map_attributes_symbols_by_address(self):
    path = write_temp(LD64_MAP)
    self.addCleanup(os.remove, path)
    attribution = size_report.parse_map(path, "Accessors")
    self.assertEqual(attribution.sections["__TEXT,__text"], 0x100)
    totals = attribution.totals()
    self.assertEqual(totals[size_report.BUCKET_SCENARIO], 0x40)
    self.assertEqual(totals[size_report.BUCKET_RUNTIME], 0x80 + 0x10)
    self.assertEqual(totals[size_report.BUCKET_GENERATED], 0x10)
    # The rest of __text and __cstring isn't claimed by any symbol.
    self.assertEqual(totals[size_report.BUCKET_LINKER], 0x100 - 0xd0 + 0x20 - 0x10)
    # Dead-stripped symbols are ignored.
    names = [name for name, _ in attribution.symbols]
    self.assertNotIn("_$s13SwiftProtobuf11JSONEncoderV", names)

  def test_symbol_table_groups_anonymous_symbols(self):
    path = write_temp(LD64_MAP)
    self.addCleanup(os.remove, path)
    table = size_report.symbol_table(size_report.parse_map(path, "Accessors"))
    self.assertEqual(table, [
        ["_$s13SwiftProtobuf14MessageStorageC4copyACyF", size_report.BUCKET_RUNTIME, 0x80],
        ["_main", size_report.BUCKET_SCENARIO, 0x40],
        ["<anonymous constants in runtime>", size_report.BUCKET_RUNTIME, 0x10],
        ["_$s19SizeBenchmarkProtos0aB13_SmallMessageVMn", size_report.BUCKET_GENERATED, 0x10],
    ])

  def test_normalize_symbol_strips_uniquing_suffixes(self):
    self.assertEqual(size_report.normalize_symbol("$s4main3fooyyF.123", "runtime"), "$s4main3fooyyF")
    self.assertEqual(size_report.normalize_symbol(".str.4", "runtime"), "<anonymous constants in runtime>")
    self.assertEqual(size_report.normalize_symbol("ltmp3", "generated"), "<anonymous constants in generated>")
    self.assertEqual(size_report.normalize_symbol("_lazy", "runtime"), "_lazy")


@mock.patch.object(size_report, "demangle", side_effect=lambda names: [f"demangled({n})" for n in names])
class CompareTest(unittest.TestCase):

  def test_diff_symbols(self, _):
    base = [
        ["kept", "runtime", 10],
        ["grew", "runtime", 10],
        ["moved", "runtime", 5],
        ["moved-same-size", "runtime", 4],
        ["gone", "generated", 7],
    ]
    head = [
        ["kept", "runtime", 10],
        ["grew", "runtime", 25],
        ["moved", "runtime (WKTs)", 6],
        ["moved-same-size", "generated", 4],
        ["new", "runtime", 3],
    ]
    changes = size_report.diff_symbols(base, head)
    self.assertEqual(changes["added"], [("new", "runtime", 0, 3)])
    self.assertEqual(changes["removed"], [("gone", "generated", 7, 0)])
    self.assertEqual(changes["changed"], [
        ("grew", "runtime", 10, 25),
        ("moved", "runtime -> runtime (WKTs)", 5, 6),
        ("moved-same-size", "runtime -> generated", 4, 4),
    ])

  def test_render_comparison_lists_symbol_changes(self, _):
    base = report([["a", "runtime", 100], ["b", "runtime", 50], ["c|d", "generated", 20]])
    head = report([["a", "runtime", 120], ["c|d", "generated", 20], ["e<T>", "runtime", 64]])
    markdown = size_report.render_comparison(base, head)
    self.assertIn("### Symbol changes", markdown)
    self.assertIn(
        "<details><summary>Accessors: 1 added (+64 bytes), 1 removed (-50 bytes), "
        "1 changed (+20 bytes)</summary>", markdown)
    self.assertIn("| +64 |  | 64 | runtime | demangled(e&lt;T&gt;) |", markdown)
    self.assertIn("| -50 | 50 |  | runtime | demangled(b) |", markdown)
    self.assertIn("| +20 | 100 | 120 | runtime | demangled(a) |", markdown)
    self.assertNotIn("c\\|d", markdown)

  def test_render_comparison_limits_and_sorts_symbols(self, _):
    base = report([])
    head = report([[f"s{i}", "runtime", i] for i in range(1, 6)])
    markdown = size_report.render_comparison(base, head, symbol_limit=2)
    rows = [line for line in markdown.splitlines() if "demangled(" in line]
    self.assertEqual(rows, [
        "| +5 |  | 5 | runtime | demangled(s5) |",
        "| +4 |  | 4 | runtime | demangled(s4) |",
    ])
    self.assertIn("| +6 | | | | ...and 3 more |", markdown)

  def test_render_comparison_without_symbol_changes(self, _):
    symbols = [["a", "runtime", 100]]
    markdown = size_report.render_comparison(report(symbols), report(symbols))
    self.assertIn("Accessors: no symbol changes.", markdown)
    self.assertNotIn("<details>", markdown)


class ArgumentsTest(unittest.TestCase):

  def test_symbol_limit_must_not_be_negative(self):
    self.assertEqual(size_report.non_negative_int("0"), 0)
    with self.assertRaises(size_report.argparse.ArgumentTypeError):
      size_report.non_negative_int("-1")


if __name__ == "__main__":
  unittest.main()
