#!/usr/bin/env python3
"""Tests for #83 MVP local personal word-quick generator."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "tools/build_word_quick_personal.py"
sys.path.insert(0, str(ROOT / "tools"))
import build_word_quick_personal as g  # noqa: E402


class PersonalGeneratorTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.table = self.dir / "word_quick.tsv"
        self.table.write_text(
            "# base\nthht\t甲詞\t0.9\nthht\t乙詞\t0.8\nthht\t丙詞\t0.7\n"
            "hhh\t三字詞\t0.6\n",
            encoding="utf-8",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, *args):
        return subprocess.run([sys.executable, str(SCRIPT), *args],
                              capture_output=True, text=True, timeout=20)

    def test_build_counts_and_0600(self):
        doc = self.dir / "a.md"
        doc.write_text("**乙詞** 和 [連結](https://example.com) 乙詞 不在表詞\n", encoding="utf-8")
        out = self.dir / "personal.tsv"
        proc = self.run_script("--table", str(self.table), "--docs", str(doc), "--out", str(out))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        report = json.loads(proc.stdout)
        self.assertTrue(report["ok"])
        self.assertEqual(report["entries"], 1)
        self.assertEqual(stat.S_IMODE(out.stat().st_mode), 0o600)
        rows = [l.split("\t") for l in out.read_text(encoding="utf-8").splitlines() if not l.startswith("#")]
        self.assertEqual(rows, [["thht", "乙詞", "2"]])

    def test_extract_formats_html_ignores_script_and_docx(self):
        html_path = self.dir / "a.html"
        html_path.write_text(
            "<html><script>甲詞甲詞</script><style>甲詞</style><body><p>乙詞 甲詞</p></body></html>",
            encoding="utf-8",
        )
        docx_path = self.dir / "b.docx"
        with zipfile.ZipFile(docx_path, "w") as zf:
            zf.writestr("word/document.xml",
                        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                        '<w:body><w:p><w:r><w:t>丙詞</w:t></w:r></w:p></w:body></w:document>')
        txt = self.dir / "c.txt"
        txt.write_text("三字詞", encoding="utf-8")
        out = self.dir / "p.tsv"
        proc = self.run_script("--table", str(self.table), "--docs", str(self.dir), "--out", str(out))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        text = out.read_text(encoding="utf-8")
        self.assertIn("thht\t甲詞\t1", text)
        self.assertIn("thht\t乙詞\t1", text)
        self.assertIn("thht\t丙詞\t1", text)
        self.assertIn("hhh\t三字詞\t1", text)
        self.assertNotIn("甲詞\t2", text)  # script/style ignored

    def test_holdout_evaluation_improves_top1(self):
        doc = self.dir / "doc.txt"
        # earlier lines train 乙詞 (base #2 -> boosted), final line holdout 乙詞
        doc.write_text("乙詞\n乙詞\n乙詞\n乙詞\n乙詞\n", encoding="utf-8")
        out = self.dir / "p.tsv"
        proc = self.run_script("--table", str(self.table), "--docs", str(doc), "--out", str(out),
                               "--holdout-fraction", "0.2")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        hold = json.loads(proc.stdout)["holdout"]
        self.assertGreaterEqual(hold["holdout_occurrences"], 1)
        self.assertEqual(hold["top1_before"], 0)
        self.assertGreater(hold["top1_after"], 0)
        self.assertGreaterEqual(hold["top5_after"], hold["top5_before"])

    def test_two_line_holdout_split_has_no_train_leak(self):
        doc = self.dir / "two.txt"
        doc.write_text("乙詞\n甲詞\n", encoding="utf-8")
        out = self.dir / "p.tsv"
        proc = self.run_script("--table", str(self.table), "--docs", str(doc), "--out", str(out),
                               "--holdout-fraction", "0.6")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        hold = json.loads(proc.stdout)["holdout"]
        # cut = int(2 * 0.4) == 0 -> clamped to 1 in BOTH train and holdout:
        # line 1 (乙詞) is train, line 2 (甲詞) is the only holdout match.
        self.assertEqual(hold["holdout_occurrences"], 1)
        self.assertEqual(hold["top1_before"], 1)
        self.assertEqual(hold["top1_after"], 0)

    def test_report_json_is_atomic_0600_and_collision_safe(self):
        doc = self.dir / "a.txt"
        doc.write_text("乙詞", encoding="utf-8")
        out = self.dir / "p.tsv"
        report_path = self.dir / "report.json"
        proc = self.run_script("--table", str(self.table), "--docs", str(doc), "--out", str(out),
                               "--report-json", str(report_path))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(stat.S_IMODE(report_path.stat().st_mode), 0o600)
        self.assertTrue(json.loads(report_path.read_text(encoding="utf-8"))["ok"])
        # report path colliding with out or table must be rejected before writes.
        for bad in (out, self.table):
            proc2 = self.run_script("--table", str(self.table), "--docs", str(doc), "--out", str(out),
                                    "--report-json", str(bad))
            self.assertEqual(proc2.returncode, 2)
            self.assertEqual(json.loads(proc2.stderr)["error"]["code"], "invalid_output")
        self.assertTrue(out.read_text(encoding="utf-8").startswith("# yabomish personal"))
        self.assertIn("thht\t乙詞\t0.8", self.table.read_text(encoding="utf-8"))

    def test_rejects_output_equal_base_and_missing_docs(self):
        out = self.table
        proc = self.run_script("--table", str(self.table), "--docs", str(self.dir / "none.txt"), "--out", str(out))
        self.assertEqual(proc.returncode, 2)
        self.assertTrue(json.loads(proc.stderr)["error"]["code"] in {"no_documents", "invalid_output"})
        proc2 = self.run_script("--table", str(self.table), "--docs", str(self.dir), "--out", str(self.table))
        self.assertEqual(proc2.returncode, 2)
        self.assertEqual(json.loads(proc2.stderr)["error"]["code"], "invalid_output")

    def test_symlink_docs_skipped(self):
        real = self.dir / "real.txt"
        real.write_text("乙詞", encoding="utf-8")
        link = self.dir / "link.txt"
        os.symlink(real, link)
        with tempfile.TemporaryDirectory() as other:
            out = Path(other) / "p.tsv"
            proc = self.run_script("--table", str(self.table), "--docs", str(link), "--out", str(out))
            self.assertEqual(proc.returncode, 2)
            self.assertEqual(json.loads(proc.stderr)["error"]["code"], "no_documents")


if __name__ == "__main__":
    unittest.main()
