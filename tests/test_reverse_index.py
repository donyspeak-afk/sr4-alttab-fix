#!/usr/bin/env python3
"""Fixture tests for the reverse-index importer and query CLI."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BUILDER = ROOT / "tools" / "build_reverse_index.py"
QUERY = ROOT / "reverse" / "query.py"


class ReverseIndexTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.input_dir = self.root / "input"
        self.input_dir.mkdir()
        (self.input_dir / "functions.tsv").write_text(
            "begin_rva\tend_rva\tsize\tchunk\tn_insns\tn_callers\n"
            "0x1000\t0x1010\t16\tchunk_a.txt\t4\t1\n"
            "0x2000\t0x2020\t32\tchunk_b.txt\t8\t0\n",
            encoding="utf-8",
        )
        (self.input_dir / "calls.tsv").write_text(
            "caller_rva\tcallee_rva\n0x1000\t0x2000\n", encoding="utf-8"
        )
        (self.input_dir / "refs.tsv").write_text(
            "func_rva\tins_rva\ttarget_rva\tkind\tpreview\n"
            "0x1000\t0x1004\t0x3000\tstring\tA:\"Focus Lost\"\n"
            "0x2000\t0x2004\t0x4000\tiat\tDXGI.dll!SetFullscreenState\n",
            encoding="utf-8",
        )
        (self.input_dir / "imports.tsv").write_text(
            "iat_rva\tname\n0x4000\tDXGI.dll!SetFullscreenState\n", encoding="utf-8"
        )
        (self.input_dir / "strings.tsv").write_text(
            "rva\tkind\ttext\n0x3000\tascii\tFocus Lost\n", encoding="utf-8"
        )
        self.index = self.root / "index.sqlite"
        self.manifest = self.root / "manifest.json"
        build = subprocess.run(
            [sys.executable, str(BUILDER), "--input-dir", str(self.input_dir), "--output", str(self.index),
             "--manifest", str(self.manifest), "--source-commit", "fixture"],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(build.returncode, 0, build.stderr)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def query(self, *args: str):
        run = subprocess.run(
            [sys.executable, str(QUERY), "--index", str(self.index), *args, "--json"],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        return json.loads(run.stdout)

    def test_manifest_has_input_hashes_and_counts(self) -> None:
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["status"], "ready")
        self.assertEqual(manifest["canonical_source_commit"], "fixture")
        self.assertEqual(manifest["counts"], {"calls": 1, "functions": 2, "imports": 1, "strings": 1, "xrefs": 2})
        self.assertEqual(len(manifest["source_hashes"]), 5)

    def test_text_query_ranks_string_xref_function(self) -> None:
        results = self.query("--text", "focus")
        self.assertEqual(results[0]["rva"], "0x00001000")
        self.assertTrue(any(reason.startswith("string:") for reason in results[0]["reasons"]))

    def test_import_query_ranks_iat_xref_function(self) -> None:
        results = self.query("--import", "SetFullscreenState")
        self.assertEqual(results[0]["rva"], "0x00002000")
        self.assertIn("import:DXGI.dll!SetFullscreenState", results[0]["reasons"])

    def test_xref_and_callee_queries(self) -> None:
        self.assertEqual(self.query("--xref", "0x3000")[0]["rva"], "0x00001000")
        self.assertEqual(self.query("--callee", "0x2000")[0]["rva"], "0x00001000")

    def test_default_limit_is_twenty(self) -> None:
        results = self.query("--query", "focus")
        self.assertLessEqual(len(results), 20)

    def test_default_limit_caps_more_than_twenty_and_ties_are_stable(self) -> None:
        many_dir = self.root / "many"
        many_dir.mkdir()
        fn_lines = ["begin_rva\tend_rva\tsize\tchunk\tn_insns\tn_callers"]
        ref_lines = ["func_rva\tins_rva\ttarget_rva\tkind\tpreview"]
        for i in range(25, 0, -1):
            rva = 0x1000 * i
            fn_lines.append(f"0x{rva:x}\t0x{rva + 16:x}\t16\tchunk_m.txt\t4\t0")
            ref_lines.append(f"0x{rva:x}\t0x{rva + 4:x}\t0x90000\tstring\tA:\"Focus\"")
        (many_dir / "functions.tsv").write_text("\n".join(fn_lines) + "\n", encoding="utf-8")
        (many_dir / "calls.tsv").write_text("caller_rva\tcallee_rva\n", encoding="utf-8")
        (many_dir / "refs.tsv").write_text("\n".join(ref_lines) + "\n", encoding="utf-8")
        (many_dir / "imports.tsv").write_text("iat_rva\tname\n", encoding="utf-8")
        (many_dir / "strings.tsv").write_text("rva\tkind\ttext\n0x90000\tascii\tFocus\n", encoding="utf-8")
        many_index = self.root / "many.sqlite"
        many_manifest = self.root / "many.manifest.json"
        build = subprocess.run(
            [sys.executable, str(BUILDER), "--input-dir", str(many_dir), "--output", str(many_index),
             "--manifest", str(many_manifest), "--source-commit", "fixture"],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(build.returncode, 0, build.stderr)
        run = subprocess.run(
            [sys.executable, str(QUERY), "--index", str(many_index), "--text", "focus", "--json"],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        results = json.loads(run.stdout)
        self.assertEqual(len(results), 20)
        self.assertEqual([r["rva"] for r in results[:3]], ["0x00001000", "0x00002000", "0x00003000"])

    def test_mixed_build_ids_require_explicit_flag(self) -> None:
        import sqlite3
        conn = sqlite3.connect(str(self.index))
        conn.execute(
            "INSERT INTO builds(build_id, exe_name, sha256, image_base, created_utc) "
            "VALUES ('other-build', 'sr_hv.exe', 'deadbeef', '0x140000000', '2026-01-01T00:00:00Z')"
        )
        conn.commit()
        conn.close()
        fail = subprocess.run(
            [sys.executable, str(QUERY), "--index", str(self.index), "--text", "focus"],
            capture_output=True, text=True, check=False,
        )
        self.assertNotEqual(fail.returncode, 0)
        self.assertIn("multiple build IDs", fail.stderr)
        ok = self.query("--build-id", "steam-10919019", "--text", "focus")
        self.assertEqual(ok[0]["rva"], "0x00001000")

    def test_markdown_and_output_header(self) -> None:
        out_path = self.root / "report.md"
        run = subprocess.run(
            [sys.executable, str(QUERY), "--index", str(self.index), "--text", "focus",
             "--markdown", "--output", str(out_path)],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        text = out_path.read_text(encoding="utf-8")
        self.assertIn("build_id: steam-10919019", text)
        self.assertIn("index_sha256:", text)
        self.assertIn("| `0x00001000` |", text)


if __name__ == "__main__":
    unittest.main()

