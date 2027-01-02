#!/usr/bin/env python3
"""Unit tests for the offline #128 generic word-quick rerank PoC."""

from __future__ import annotations

import json
import math
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import experiment_wordquick_rerank as poc  # noqa: E402

SCRIPT = ROOT / "tools/experiment_wordquick_rerank.py"


def write_sjtl(path: Path, chars: str, *, wt: int = 1, n_layer=1, n_head=1, d=4,
               ctx=8, left_len=4, boundary_k=2, seed=0):
    rng = np.random.default_rng(seed)
    V = len(chars) + 5
    n_chars = len(chars)
    layer_shapes = {
        "ln1_w": (d,), "ln1_b": (d,), "qkv_w": (d, 3 * d), "qkv_b": (3 * d,),
        "proj_w": (d, d), "proj_b": (d,), "ln2_w": (d,), "ln2_b": (d,),
        "fc1_w": (d, 4 * d), "fc1_b": (4 * d,), "fc2_w": (4 * d, d), "fc2_b": (d,),
    }
    shapes = [("emb", (V, d)), ("pos", (ctx, d)), ("lnf_w", (d,)), ("lnf_b", (d,))]
    for i in range(n_layer):
        shapes.extend((f"l{i}.{k}", v) for k, v in layer_shapes.items())
    parts = []
    parts.append(poc._HEADER.pack(
        b"SJTL0007", 7, wt, n_layer, n_head, d, ctx, V,
        1.4, 3.0, 1.4, 3.0, bytes(32),
    ))
    parts.append(poc._DELTAS.pack(0.0, 0.0))
    parts.append(poc._LEVELS.pack(1.2, 2.0, 0.5, 1.6, 3.5, 0.0,
                                  1.2, 2.0, 0.5, 1.6, 3.5, 0.0))
    parts.append(bytes(32))
    parts.append(struct.pack("<I", left_len))
    parts.append(struct.pack("<2I", 3, boundary_k))
    parts.append(struct.pack(f"<{n_chars}I", *[ord(c) for c in chars]))
    for name, shape in shapes:
        n = math.prod(shape)
        arr = rng.normal(0, 0.05, n).astype(np.float32).reshape(shape)
        if len(shape) == 1 and ("ln" in name):
            arr = (1.0 + arr).astype(np.float32)
        if len(shape) == 2 and wt == 1:
            scale = np.maximum(np.max(np.abs(arr), axis=1, keepdims=True) / 127.0, 1e-12).astype(np.float32)
            q = np.clip(np.round(arr / scale), -127, 127).astype(np.int8)
            parts.append(q.tobytes())
            parts.append(scale.astype("<f4").tobytes())
        else:
            parts.append(arr.astype("<f4").tobytes())
    path.write_bytes(b"".join(parts))


class WordQuickPoCTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.table = self.dir / "word_quick.tsv"
        self.table.write_text(
            "# header\n"
            "aaaa\t甲乙\t0.9\n"
            "aaaa\t丙丁\t0.8\n"
            "aaaa\t戊己\t0.7\n"
            "bbbb\t子丑\t0.5\n"
            "cccc\t庚辛\t0.4\n"
            "cccc\t壬癸\t0.3\n",
            encoding="utf-8",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def test_load_and_extract_examples(self):
        codes, scores, word_codes = poc.load_wordquick(self.table)
        self.assertEqual(codes["aaaa"], ["甲乙", "丙丁", "戊己"])
        self.assertAlmostEqual(scores[("aaaa", "甲乙")], 0.9)
        self.assertEqual(sorted(word_codes["丙丁"]), ["aaaa"])
        examples, stats = poc.extract_examples(
            ["今天用甲乙做事，然後說丙丁。\n下一行壬癸。"],
            codes, word_codes,
        )
        golds = [e.gold for e in examples]
        self.assertEqual(golds, ["甲乙", "丙丁", "壬癸"])
        # bbbb has only one candidate -> skipped by the >=2 gate.
        self.assertTrue(all(e.code in {"aaaa", "cccc"} for e in examples))
        self.assertIn("今天用", examples[0].context)
        self.assertEqual(stats["gold_in_topk"], 3)
        self.assertGreaterEqual(stats["pooled_matches"], 3)

    def test_top_k_and_gold_outside_pool_excluded(self):
        codes, _, word_codes = poc.load_wordquick(self.table)
        examples, stats = poc.extract_examples(["今天用甲乙"], codes, word_codes, top_k=1)
        # 甲乙 is table rank 1/top1 so included; other words at rank >1 excluded.
        self.assertTrue(all(e.gold == e.candidates[0] for e in examples))
        and_stats = stats
        self.assertGreaterEqual(and_stats["matches"], 1)

    def test_key_b_boundary_and_short_fallback(self):
        # Long context with punctuation collapses non-Han run into NUL (SEP).
        key = poc.key_b("前文測試，甲乙", max_candidate_len=2, left_len=4, boundary_k=2, ctx=64)
        self.assertIn(poc.SEP_CHAR, key)
        self.assertTrue(key.endswith("甲乙"))
        # Fewer than boundary_k Han chars -> fallback to last 2 Han chars only.
        short = poc.key_b("abc甲", max_candidate_len=2, left_len=4, boundary_k=2, ctx=64)
        self.assertEqual(short, "甲")
        # Empty context stays empty; candidate length shrinks available prefix.
        self.assertEqual(poc.key_b("", 2, 4, 2), "")
        long_keep = poc.key_b("甲乙丙丁戊", max_candidate_len=2, left_len=5, boundary_k=2, ctx=8)
        self.assertLessEqual(len(long_keep), 5)

    def test_holdout_split_is_deterministic(self):
        a = Path("README.md")
        self.assertEqual(poc.is_holdout_file(a, 5, 0), poc.is_holdout_file(a, 5, 0))
        self.assertTrue(poc.is_holdout_file(Path("x.md"), 0, 0))

    def test_sjtl_load_forward_and_score(self):
        model_path = self.dir / "tiny.sjtl"
        write_sjtl(model_path, "甲乙丙丁", wt=1)
        model = poc.SJTLModel(model_path)
        self.assertEqual(model.head["n_layer"], 1)
        self.assertEqual(model.head["d"], 4)
        self.assertTrue(model.head["eos"])
        ids = np.array([[2, 3, 4, 5, 4, 1]], dtype=np.int64)
        lp = model.logp10(ids)
        self.assertEqual(lp.shape, (1, 6, 9))
        self.assertTrue(np.all(np.isfinite(lp)))
        # Probabilities per position sum to 1.
        total = np.power(10.0, lp[0, 0])
        self.assertAlmostEqual(float(total.sum()), 1.0, places=5)
        exs = [poc.Example("c", "甲乙", ["甲乙", "丙丁"], "前文 甲乙"),
               poc.Example("c2", "甲乙", ["甲乙", "丙丁"], "")]
        scores = poc.score_examples(model, exs, use_context=True, batch_size=1)
        self.assertEqual([len(s) for s in scores], [2, 2])
        self.assertTrue(all(math.isfinite(v) for s in scores for v in s))
        # Context changes the score; identical candidates are deterministic.
        scores_ctx = poc.score_examples(model, [exs[0]], use_context=True, batch_size=1)
        scores_nc = poc.score_examples(model, [exs[0]], use_context=False, batch_size=1)
        self.assertNotEqual(scores_ctx, scores_nc)

    def test_evaluate_metrics_gates_and_oov(self):
        exs = [
            poc.Example("c1", "甲乙", ["丙丁", "甲乙"], "ctx"),   # base wrong, model right
            poc.Example("c2", "甲乙", ["甲乙", "丙丁"], "ctx"),   # base right, model right
            poc.Example("c3", "甲乙", ["甲乙", "丙丁"], "ctx"),   # base right, model wrong
            poc.Example("c4", "甲乙", ["甲乙", "丙丁"], "ctx"),   # base right, model right no override
        ]
        scores = [
            [-2.0, -1.0],  # model picks 甲乙 margin 1.0
            [-1.0, -2.0],
            [-2.5, -1.0],  # base right, model picks 丙丁 margin 1.5 (harm)
            [-1.0, -1.0],  # tie -> stable first 甲乙
        ]
        report = poc.evaluate(exs, scores, thresholds=(0.0, 1.2, 2.0), vocab={"甲", "乙"})
        self.assertEqual(report["N"], 4)
        self.assertEqual(report["base_top1"], 0.75)
        self.assertEqual(report["model_top1"], 0.75)
        self.assertEqual(report["gold_in_first4_table_candidates"], 1.0)
        self.assertEqual(report["thresholds"]["0.0"]["override"], 2)
        self.assertEqual(report["thresholds"]["0.0"]["rescued"], 1)
        self.assertEqual(report["thresholds"]["0.0"]["harmed"], 1)
        self.assertEqual(report["thresholds"]["0.0"]["net"], 0)
        # At threshold 1.2: rescue margin 1.0 skipped, harm margin 1.5 still applies.
        self.assertEqual(report["thresholds"]["1.2"]["rescued"], 0)
        self.assertEqual(report["thresholds"]["1.2"]["harmed"], 1)
        self.assertEqual(report["thresholds"]["2.0"]["override"], 0)
        self.assertEqual(report["_oov_letters"], 8)  # 丙丁 x 4 examples are OOV
        self.assertEqual(report["_total_letters"], 16)
        self.assertEqual(len(report["changed_examples"]), 2)

    def test_cli_end_to_end_tiny(self):
        corpus = self.dir / "corpus.md"
        corpus.write_text("今天用甲乙做事，然後說丙丁。\n下一行壬癸。\n", encoding="utf-8")
        model_path = self.dir / "tiny.sjtl"
        write_sjtl(model_path, "今天用甲乙做事然後說丙丁下一行壬癸", wt=0, d=4, ctx=8, left_len=4)
        out = self.dir / "out.json"
        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "--table", str(self.table),
             "--corpus", str(corpus), "--model", str(model_path),
             "--holdout-mod", "0", "--sample", "0", "--batch", "2", "--out", str(out)],
            capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        data = json.loads(out.read_text(encoding="utf-8"))
        self.assertTrue(data["ok"])
        self.assertEqual(data["N"], 3)
        self.assertIn("context", data["mode"])
        self.assertIn("thresholds", data)
        self.assertEqual(data["model"]["format"], "SJTL0007")
        self.assertEqual(data["extraction_stats"]["gold_in_topk"], 3)
        # Bad args fail with structured error.
        bad = subprocess.run([sys.executable, str(SCRIPT), "--table", str(self.table),
                              "--corpus", str(corpus), "--model", str(model_path),
                              "--top-k", "99"], capture_output=True, text=True, timeout=30)
        self.assertEqual(bad.returncode, 2)
        self.assertEqual(json.loads(bad.stderr)["error"]["code"], "invalid_arguments")


if __name__ == "__main__":
    unittest.main()
