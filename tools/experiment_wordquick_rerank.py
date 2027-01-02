#!/usr/bin/env python3
"""Offline PoC for issue #128: rerank generic unseen word-quick candidates.

Not a product path. Reads a user-provided `word_quick.tsv` (never bundled),
local prose corpus files, and a BopoMola-compatible SJTL0007 char LM file
(model weights fetched separately, not bundled here; see docs/audits/
20270102-bopomola-wordquick-poc.md). Runs a frozen hold-out split, compares
deterministic table order vs context char-LM scoring, and reports gate sweeps
(rescued/harmed/override) + latency.

Only generic word-quick examples with >=2 candidates and gold in the top-k
pool are evaluated; personal tables / exact CIN / shortcuts / pins are out of
scope by design. The char-LM implementation follows the public BopoMola
tinylm/SJTL format descriptions; no BopoMola weights or corpus are included.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import pathlib
import random
import re
import struct
import sys
import time
from dataclasses import dataclass

import numpy as np

MAX_TABLE_BYTES = 64_000_000
MAX_TABLE_LINES = 1_000_000
MAX_DOC_BYTES = 8_000_000
MAX_TOTAL_CHARS = 5_000_000
MAX_CANDIDATES = 8
MAX_WORD_LEN = 12
MAX_MODEL_BYTES = 300_000_000
PAD, UNK, BOS = 0, 1, 2
SEP_CHAR = "\0"
LN10 = math.log(10.0)

_HAN_RANGES = (
    (0x3400, 0x4DBF), (0x4E00, 0x9FFF), (0xF900, 0xFAFF),
    (0x20000, 0x2A6DF), (0x2A700, 0x2EBEF), (0x30000, 0x3134F),
    (0x2F800, 0x2FA1F), (0x3007, 0x3007),
)
_HEADER = struct.Struct("<8s7I4d32s")
_DELTAS = struct.Struct("<2d")
_LEVELS = struct.Struct("<12d")
_MAGIC_V7 = b"SJTL0007"


class POCError(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


# --------------------------------------------------------------------------- word quick + corpus
def load_wordquick(path: pathlib.Path):
    try:
        size = path.stat().st_size
    except OSError as exc:
        raise POCError("table_unreadable", "cannot read word_quick table") from exc
    if size > MAX_TABLE_BYTES:
        raise POCError("table_too_large", "word_quick table exceeds size limit")
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        raise POCError("table_unreadable", "word_quick table must be UTF-8") from exc
    codes: dict[str, list[str]] = {}
    scores: dict[tuple[str, str], float] = {}
    word_codes: dict[str, list[str]] = {}
    for lineno, line in enumerate(text.splitlines(), 1):
        if lineno > MAX_TABLE_LINES:
            raise POCError("table_too_large", "word_quick table has too many lines")
        t = line.strip()
        if not t or t.startswith("#"):
            continue
        parts = t.split("\t")
        if len(parts) < 2:
            continue
        code = parts[0].strip().lower()
        word = parts[1].strip()
        if not (2 <= len(code) <= 8 and code.isascii() and code.isalpha()):
            continue
        if not word or len(word) > MAX_WORD_LEN:
            continue
        if word in codes.get(code, []):
            continue
        codes.setdefault(code, []).append(word)
        if len(parts) >= 3:
            try:
                score = float(parts[2])
                scores[(code, word)] = score if math.isfinite(score) else 0.0
            except ValueError:
                pass
        if code not in word_codes.setdefault(word, []):
            word_codes[word].append(code)
    if not codes:
        raise POCError("table_empty", "word_quick table has no usable entries")
    return codes, scores, word_codes


def collect_corpus(inputs: list[str]) -> list[tuple[pathlib.Path, str]]:
    files: list[pathlib.Path] = []
    for raw in inputs:
        p = pathlib.Path(raw).expanduser()
        if p.is_dir():
            files.extend(sorted(x for x in p.iterdir() if x.is_file() and not x.is_symlink()))
        elif p.is_file() and not p.is_symlink():
            files.append(p)
    out: list[tuple[pathlib.Path, str]] = []
    total_chars = 0
    for p in files:
        if p.suffix.lower() not in (".md", ".txt"):
            continue
        try:
            if p.stat().st_size > MAX_DOC_BYTES:
                continue
            raw = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        text = clean_markdown(raw)
        total_chars += len(text)
        if total_chars > MAX_TOTAL_CHARS:
            raise POCError("corpus_too_large", "corpus exceeds extracted text budget")
        out.append((p, text))
    if not out:
        raise POCError("corpus_empty", "no readable .md/.txt corpus files")
    return out


def clean_markdown(text: str) -> str:
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"https?://\S+", " ", text)
    return text.replace("`", " ")


def is_holdout_file(path: pathlib.Path, mod: int, rem: int) -> bool:
    if mod <= 0:
        return True
    h = int(hashlib.sha256(path.name.encode("utf-8")).hexdigest(), 16)
    return h % mod == rem


@dataclass
class Example:
    code: str
    gold: str
    candidates: list[str]
    context: str


def extract_examples(texts: list[str], codes: dict[str, list[str]],
                     word_codes: dict[str, list[str]],
                     top_k: int = MAX_CANDIDATES):
    """Greedy longest-match word quick examples with preceding prose context."""
    lens = sorted({len(w) for w in word_codes if 2 <= len(w) <= MAX_WORD_LEN}, reverse=True)
    if not lens:
        return [], {"matches": 0, "pooled_matches": 0, "gold_in_topk": 0}
    examples: list[Example] = []
    stats = {"matches": 0, "pooled_matches": 0, "gold_in_topk": 0}
    max_len = lens[0]
    for text in texts:
        ctxbuf = ""
        for line in text.splitlines():
            s = line.strip()
            if not s:
                continue
            n = len(s)
            i = 0
            while i < n:
                hit = None
                for length in lens:
                    if i + length <= n and s[i:i + length] in word_codes:
                        hit = s[i:i + length]
                        break
                if hit is not None:
                    stats["matches"] += 1
                    codes_for = word_codes[hit]
                    for code in codes_for:
                        pool = codes.get(code, [])
                        if len(pool) < 2:
                            continue
                        stats["pooled_matches"] += 1
                        top = pool[:top_k]
                        if len(set(top)) != len(top):
                            top = list(dict.fromkeys(top))
                        if hit not in top:
                            continue
                        stats["gold_in_topk"] += 1
                        before = (ctxbuf + " " + s[max(0, i - max_len - 2):i])[-100:]
                        examples.append(Example(code=code, gold=hit, candidates=top, context=before))
                    i += len(hit)
                else:
                    i += 1
            ctxbuf = (ctxbuf + " " + s)[-200:]
    return examples, stats


# --------------------------------------------------------------------------- BopoMola SJTL0007 char LM
def _is_han(c: str) -> bool:
    o = ord(c)
    return any(a <= o <= b for a, b in _HAN_RANGES)


def key_b(before: str, max_candidate_len: int, left_len: int, boundary_k: int, ctx: int = 64) -> str:
    """Boundary-format key: last left_len chars, non-Han runs collapsed to [SEP],
    cut to fit ctx-1(BOS)-1(EOS)-max_candidate_len; fallback to last 2 Han chars
    when fewer than boundary_k Han chars remain. Mirrors public format spec."""
    raw = before[-left_len:] if left_len else ""
    keep = ctx - 1 - 1 - max_candidate_len

    def fit(t: str) -> str:
        return t[-keep:].lstrip(SEP_CHAR) if keep > 0 else ""

    long_parts: list[str] = []
    in_run = False
    for c in raw:
        if _is_han(c):
            long_parts.append(c)
            in_run = False
        elif long_parts and not in_run:
            long_parts.append(SEP_CHAR)
            in_run = True
    long_key = "".join(long_parts)
    if (len(long_key) - long_key.count(SEP_CHAR)) >= boundary_k:
        return fit(long_key)
    tail: list[str] = []
    for c in reversed(raw):
        if not _is_han(c) or len(tail) == 2:
            break
        tail.append(c)
    return fit("".join(reversed(tail)))


def _ln(x: np.ndarray, w: np.ndarray, b: np.ndarray) -> np.ndarray:
    mu = x.mean(-1, keepdims=True)
    var = ((x - mu) ** 2).mean(-1, keepdims=True)
    return (x - mu) / np.sqrt(var + 1e-5) * w + b


def _gelu_tanh(x: np.ndarray) -> np.ndarray:
    return 0.5 * x * (1.0 + np.tanh(0.7978845608028654 * (x + 0.044715 * x ** 3)))


class SJTLModel:
    def __init__(self, path: pathlib.Path, dtype=np.float32):
        try:
            size = path.stat().st_size
            if size > MAX_MODEL_BYTES:
                raise POCError("model_too_large", "model exceeds size cap")
            b = path.read_bytes()
        except OSError as exc:
            raise POCError("model_unreadable", "cannot read model file") from exc
        if len(b) < _HEADER.size:
            raise POCError("model_format", "truncated SJTL header")
        (magic, version, wt, n_layer, n_head, d, ctx, V,
         ca, ct, fa, ft, ngram_sha) = _HEADER.unpack_from(b, 0)
        if magic != _MAGIC_V7 or version != 7 or wt not in (0, 1):
            raise POCError("model_format", "only SJTL0007 v7/int8-or-f32 is supported")
        at = _HEADER.size
        if len(b) < at + _DELTAS.size + _LEVELS.size + 32 + 4 + 8:
            raise POCError("model_format", "truncated SJTL0007 header")
        _ = _DELTAS.unpack_from(b, at); at += _DELTAS.size
        levels = _LEVELS.unpack_from(b, at); at += _LEVELS.size
        kn_sha = b[at:at + 32]; at += 32
        (left_len,) = struct.unpack_from("<I", b, at); at += 4
        flags, boundary_k = struct.unpack_from("<2I", b, at); at += 8
        if not (1 <= n_layer <= 64 and 1 <= n_head <= d <= 2048 and d % n_head == 0
                and 2 <= ctx <= 1024 and V <= 65536 and 1 <= left_len <= ctx - 2
                and flags == 3 and 1 <= boundary_k <= ctx - 2):
            raise POCError("model_format", "SJTL header values outside bounds")
        for value in (ca, ct, fa, ft, *levels):
            if not math.isfinite(value):
                raise POCError("model_format", "non-finite fusion parameter")
        n_chars = V - 5
        shapes = [("emb", (V, d)), ("pos", (ctx, d)), ("lnf_w", (d,)), ("lnf_b", (d,))]
        layer_shapes = {
            "ln1_w": (d,), "ln1_b": (d,), "qkv_w": (d, 3 * d), "qkv_b": (3 * d,),
            "proj_w": (d, d), "proj_b": (d,), "ln2_w": (d,), "ln2_b": (d,),
            "fc1_w": (d, 4 * d), "fc1_b": (4 * d,), "fc2_w": (4 * d, d), "fc2_b": (d,),
        }
        for i in range(n_layer):
            shapes.extend((f"l{i}.{k}", v) for k, v in layer_shapes.items())
        expected = at + 4 * n_chars
        for _, shape in shapes:
            n = math.prod(shape)
            expected += (n + 4 * shape[0]) if (len(shape) == 2 and wt == 1) else 4 * n
        if len(b) != expected:
            raise POCError("model_format", "SJTL file length mismatch")
        cps = struct.unpack_from(f"<{n_chars}I", b, at)
        at += 4 * n_chars
        chars = [chr(cp) for cp in cps]
        if len(set(chars)) != len(chars):
            raise POCError("model_format", "duplicate vocabulary code point")
        params: dict[str, np.ndarray] = {}
        for name, shape in shapes:
            n = math.prod(shape)
            if len(shape) == 2 and wt == 1:
                q = np.frombuffer(b, np.int8, n, at).reshape(shape)
                at += n
                scale = np.frombuffer(b, "<f4", shape[0], at).reshape(shape[0], 1)
                at += 4 * shape[0]
                params[name] = q.astype(np.float32) * scale
            else:
                params[name] = np.frombuffer(b, "<f4", n, at).reshape(shape).astype(np.float32)
                at += 4 * n
        self.head = {
            "n_layer": n_layer, "n_head": n_head, "d": d, "ctx": ctx, "V": V,
            "left_len": left_len, "boundary_k": boundary_k, "eos": True,
        }
        self.chars = chars
        self.ids = {c: i + 3 for i, c in enumerate(chars)}
        self.sep_id = V - 2
        self.eos_id = V - 1
        self.dtype = dtype
        self.p = {k: v.astype(dtype) for k, v in params.items()}
        self.n_layer = n_layer
        self.n_head = n_head
        self.d = d
        self.ctx = ctx

    def enc(self, s: str) -> list[int]:
        return [self.ids.get(c, UNK) for c in s]

    def logits(self, ids):
        ids = np.asarray(ids)
        B, T = ids.shape
        p, H, dh = self.p, self.n_head, self.d // self.n_head
        x = p["emb"][ids] + p["pos"][:T]
        mask = np.triu(np.ones((T, T), dtype=bool), 1)
        for i in range(self.n_layer):
            g = lambda k: p[f"l{i}.{k}"]  # noqa: E731
            q, k_, v = np.split(_ln(x, g("ln1_w"), g("ln1_b")) @ g("qkv_w") + g("qkv_b"), 3, axis=-1)
            q, k_, v = (t.reshape(B, T, H, dh).transpose(0, 2, 1, 3) for t in (q, k_, v))
            s = (q @ k_.transpose(0, 1, 3, 2)) / np.sqrt(dh).astype(self.dtype)
            s = np.where(mask, -np.inf, s)
            s = np.exp(s - s.max(-1, keepdims=True))
            a = (s / s.sum(-1, keepdims=True)) @ v
            x = x + a.transpose(0, 2, 1, 3).reshape(B, T, self.d) @ g("proj_w") + g("proj_b")
            x = x + _gelu_tanh(_ln(x, g("ln2_w"), g("ln2_b")) @ g("fc1_w") + g("fc1_b")) @ g("fc2_w") + g("fc2_b")
        return _ln(x, p["lnf_w"], p["lnf_b"]) @ p["emb"].T

    def logp10(self, ids):
        z = self.logits(ids).astype(np.float64)
        z -= z.max(-1, keepdims=True)
        return (z - np.log(np.exp(z).sum(-1, keepdims=True))) / LN10


def score_examples(model: SJTLModel, examples: list[Example], *, use_context: bool,
                   batch_size: int = 32) -> list[list[float]]:
    """Return per-example LL scores for each candidate (sum log10 P including EOS)."""
    out: list[list[float]] = []
    for start in range(0, len(examples), batch_size):
        chunk = examples[start:start + batch_size]
        seqs: list[tuple[list[int], int, int]] = []
        sizes: list[int] = []
        for ex in chunk:
            n = max(len(c) for c in ex.candidates)
            key = key_b(ex.context if use_context else "", n,
                        model.head["left_len"], model.head["boundary_k"], model.ctx)
            kid = [model.sep_id if ch == SEP_CHAR else model.ids.get(ch, UNK) for ch in key]
            sizes.append(len(ex.candidates))
            for cand in ex.candidates:
                cid = model.enc(cand)
                if not cid:
                    seqs.append(([BOS] + kid, 1 + len(kid), 0))
                    continue
                cid.append(model.eos_id)
                if len(cid) > model.ctx - 1:
                    raise POCError("candidate_too_long", "candidate exceeds model context")
                kid_fit = kid[max(0, len(kid) - (model.ctx - 1 - len(cid))):]
                seqs.append(([BOS] + kid_fit + cid, 1 + len(kid_fit), len(cid)))
        max_t = max(len(q) for q, _, _ in seqs)
        ids = np.full((len(seqs), max_t), PAD, dtype=np.int64)
        for b, (q, _, _) in enumerate(seqs):
            ids[b, :len(q)] = q
        lp = model.logp10(ids)
        vals = []
        for b, (q, st, _) in enumerate(seqs):
            if len(q) > st:
                vals.append(float(lp[b, np.arange(st - 1, len(q) - 1), q[st:]].sum()))
            else:
                vals.append(0.0)
        idx = 0
        for size in sizes:
            out.append(vals[idx:idx + size])
            idx += size
    return out


# --------------------------------------------------------------------------- evaluation
THRESHOLDS = (0.0, 0.1, 0.2, 0.3, 0.5, 0.8, 1.0, 1.5, 2.0)


def evaluate(sample: list[Example], model_scores: list[list[float]],
             thresholds=THRESHOLDS, vocab: set[str] | None = None) -> dict:
    n = len(sample)
    if n == 0:
        raise POCError("no_examples", "no evaluation examples found")
    base_hit = model_hit = top4_cover = 0
    oov = total_letters = 0
    examples_changed = []
    gates = {th: {"override": 0, "rescued": 0, "harmed": 0, "same": 0} for th in thresholds}
    for ex, sc in zip(sample, model_scores):
        if len(sc) != len(ex.candidates):
            raise POCError("score_shape", "score count does not match candidates")
        gold = ex.gold
        base = ex.candidates[0]
        b_ok = (base == gold)
        m_idx = max(range(len(sc)), key=lambda i: (sc[i], -i))
        m_top = ex.candidates[m_idx]
        m_ok = (m_top == gold)
        base_hit += int(b_ok)
        model_hit += int(m_ok)
        top4_cover += int(gold in ex.candidates[:4])
        vocab_set = vocab or set()
        for c in ex.candidates:
            total_letters += len(c)
            if vocab_set:
                oov += sum(1 for ch in c if ch not in vocab_set)
        margin = (sc[m_idx] - sorted(sc)[-2]) if len(sc) > 1 else 99.0
        if m_top != base and len(examples_changed) < 12:
            examples_changed.append({
                "code": ex.code, "gold": gold, "base": base, "model": m_top,
                "base_ok": b_ok, "model_ok": m_ok,
                "score_delta": round(float(sc[m_idx] - sc[0]), 3),
                "margin": round(float(margin), 3),
                "context_tail": ex.context[-20:],
            })
        for th in thresholds:
            if m_top != base and margin >= th:
                gates[th]["override"] += 1
                if b_ok and not m_ok:
                    gates[th]["harmed"] += 1
                elif (not b_ok) and m_ok:
                    gates[th]["rescued"] += 1
    gates_out = {}
    for th in thresholds:
        g = gates[th]
        gates_out[str(th)] = {**g, "net": g["rescued"] - g["harmed"]}
    return {
        "N": n,
        "base_top1": round(base_hit / n, 4),
        "model_top1": round(model_hit / n, 4),
        "delta_top1_pp": round((model_hit - base_hit) * 100.0 / n, 2),
        "gold_in_first4_table_candidates": round(top4_cover / n, 4),
        "base_correct": base_hit,
        "model_correct": model_hit,
        "thresholds": gates_out,
        "changed_examples": examples_changed,
        "_oov_letters": oov,
        "_total_letters": total_letters,
    }


def run_experiment(args) -> dict:
    table = pathlib.Path(args.table).expanduser()
    codes, _scores, word_codes = load_wordquick(table)
    corpus = collect_corpus(args.corpus)
    hold_files = [(p, t) for p, t in corpus if is_holdout_file(p, args.holdout_mod, args.holdout_rem)]
    if not hold_files:
        raise POCError("holdout_empty", "holdout split produced no corpus files")
    examples, stats = extract_examples([t for _, t in hold_files], codes, word_codes,
                                       top_k=args.top_k)
    if not examples:
        raise POCError("no_examples", "no generic word-quick examples found in holdout")
    random.Random(args.seed).shuffle(examples)
    sample = examples[:args.sample] if args.sample > 0 else examples
    model = SJTLModel(pathlib.Path(args.model).expanduser())
    t0 = time.perf_counter()
    model_scores = score_examples(model, sample, use_context=not args.no_context,
                                  batch_size=args.batch)
    elapsed = time.perf_counter() - t0
    report = evaluate(sample, model_scores, THRESHOLDS, vocab=set(model.chars))
    report.update({
        "mode": "no_context" if args.no_context else "context",
        "sample": len(sample),
        "holdout_files": len(hold_files),
        "corpus_files": len(corpus),
        "table_codes": len(codes),
        "table_words": len(word_codes),
        "extraction_stats": stats,
        "oov_char_fraction": round(report["_oov_letters"] / max(1, report["_total_letters"]), 5),
        "latency_seconds": round(elapsed, 3),
        "ms_per_example": round(elapsed * 1000.0 / len(sample), 2),
        "seed": args.seed,
        "top_k": args.top_k,
        "holdout_mod": args.holdout_mod,
        "holdout_rem": args.holdout_rem,
        "model": {
            "format": "SJTL0007",
            "layers": model.head["n_layer"],
            "heads": model.head["n_head"],
            "dim": model.head["d"],
            "ctx": model.head["ctx"],
            "vocab": model.head["V"],
            "left_len": model.head["left_len"],
            "boundary_k": model.head["boundary_k"],
        },
    })
    report.pop("_oov_letters", None)
    report.pop("_total_letters", None)
    return report


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Offline #128 generic word-quick rerank PoC (not product code)")
    p.add_argument("--table", required=True, help="local word_quick.tsv (never bundled)")
    p.add_argument("--corpus", nargs="+", required=True, help="local .md/.txt files or dirs")
    p.add_argument("--model", required=True, help="BopoMola SJTL0007 model path (fetch separately; not bundled)")
    p.add_argument("--sample", type=int, default=1000, help="0 = all examples (deterministic shuffle then take N)")
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--top-k", type=int, default=MAX_CANDIDATES)
    p.add_argument("--holdout-mod", type=int, default=5)
    p.add_argument("--holdout-rem", type=int, default=0)
    p.add_argument("--no-context", action="store_true")
    p.add_argument("--batch", type=int, default=32)
    p.add_argument("--out", default=None, help="optional JSON output path")
    return p


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    if args.sample < 0 or not (1 <= args.top_k <= MAX_CANDIDATES) or args.batch < 1:
        print(json.dumps({"ok": False, "error": {"code": "invalid_arguments",
                                                 "message": "invalid sample/top-k/batch"}}, ensure_ascii=False),
              file=sys.stderr)
        return 2
    try:
        report = run_experiment(args)
    except POCError as exc:
        print(json.dumps({"ok": False, "error": {"code": exc.code, "message": exc.message}},
                         ensure_ascii=False), file=sys.stderr)
        return 2
    text = json.dumps({"ok": True, **report}, ensure_ascii=False, indent=2) + "\n"
    if args.out:
        try:
            pathlib.Path(args.out).write_text(text, encoding="utf-8")
        except OSError:
            print(json.dumps({"ok": False, "error": {"code": "write_failed",
                                                     "message": "cannot write output"}}, ensure_ascii=False),
                  file=sys.stderr)
            return 2
    else:
        print(text, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
