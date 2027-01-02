#!/usr/bin/env python3
"""Build a local-only personal word-quick rerank table from user documents (#83 MVP).

Reads an existing generated `word_quick.tsv` (code<TAB>word[<TAB>score]) and
counts occurrences of those ALREADY-KNOWN words in local .md/.txt/.html/.docx
documents. It never generates new codes/words, never touches the base table,
never uploads anything, and writes `word_quick_personal.tsv` atomically with
mode 0600.

Personal table format: `<code>\\t<word>\\t<personalScore>` (raw non-negative
counts; the Swift loader normalizes per code, lambda is fixed at 1.0 to match
runtime reranking).

Hold-out evaluation (--holdout-fraction > 0): splits each document's non-empty
lines deterministically into train (earlier lines) and holdout (last lines) with
the SAME split helper used for generation; learns weights from train only and
reports top-1 / top-5 hit rates before vs after reranking on holdout matches.
No F1.
"""

from __future__ import annotations

import argparse
import html
import json
import os
import re
import sys
import tempfile
import zipfile
from html.parser import HTMLParser
from pathlib import Path
from xml.etree import ElementTree as ET

MAX_TABLE_BYTES = 64_000_000
MAX_TABLE_LINES = 1_000_000
MAX_DOC_BYTES = 8_000_000
MAX_TOTAL_DOC_BYTES = 64_000_000
MAX_TOTAL_TEXT_CHARS = 10_000_000
MAX_DOCS = 500
MAX_WORD_LENGTH = 64
MAX_ENTRIES = 50_000
MAX_LINES_OUT = 100_000
MAX_BYTES_OUT = 8_000_000
MAX_PER_CODE = 256
CODE_MIN, CODE_MAX = 3, 5
LAMBDA = 1.0
DOC_SUFFIXES = {".md", ".markdown", ".txt", ".html", ".htm", ".docx"}
URL_RE = re.compile(r"https?://\S+|www\.\S+", re.IGNORECASE)
MARKUP_RE = re.compile(r"[#>*_`~\[\](){}|\\-]+")


class PersonalError(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


class _HTMLText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self._skip = 0

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style", "noscript", "template"):
            self._skip += 1
        elif tag in ("p", "br", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6"):
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in ("script", "style", "noscript", "template") and self._skip:
            self._skip -= 1
        elif tag in ("p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6"):
            self.parts.append("\n")

    def handle_data(self, data):
        if not self._skip:
            self.parts.append(data)


def _is_ascii_code(code: str) -> bool:
    return CODE_MIN <= len(code) <= CODE_MAX and code.isascii() and code.isalpha() and code.islower()


def _word_key(word: str) -> str:
    return word.casefold()


def load_base_table(path: Path) -> tuple[dict[str, list[str]], dict[str, list[str]], tuple[int, ...]]:
    try:
        size = path.stat().st_size
    except OSError as exc:
        raise PersonalError("base_table_unreadable", "cannot read base word_quick table") from exc
    if size > MAX_TABLE_BYTES:
        raise PersonalError("base_table_too_large", "base word_quick table exceeds size limit")
    try:
        content = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        raise PersonalError("base_table_unreadable", "base word_quick table must be UTF-8") from exc

    code_words: dict[str, list[str]] = {}
    word_codes: dict[str, list[str]] = {}
    seen_pairs: set[tuple[str, str]] = set()
    for lineno, line in enumerate(content.splitlines(), 1):
        if lineno > MAX_TABLE_LINES:
            raise PersonalError("base_table_too_many_lines", "base word_quick table has too many lines")
        text = line.strip()
        if not text or text.startswith("#"):
            continue
        parts = text.split("\t", 2)
        if len(parts) < 2:
            continue
        code = parts[0].strip().lower()
        word = parts[1].strip()
        if not _is_ascii_code(code) or not word or len(word) > MAX_WORD_LENGTH:
            continue
        key = (code, word)
        if key in seen_pairs:
            continue
        seen_pairs.add(key)
        code_words.setdefault(code, []).append(word)
        wk = _word_key(word)
        if code not in word_codes.setdefault(wk, []):
            word_codes[wk].append(code)
    if not word_codes:
        raise PersonalError("base_table_empty", "base word_quick table has no usable entries")
    lengths = tuple(sorted({len(k) for k in word_codes if len(k) >= 2}))
    return code_words, word_codes, lengths


def _decode_text(data: bytes) -> str:
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("utf-8", errors="ignore")


def _extract_html(text: str) -> str:
    parser = _HTMLText()
    try:
        parser.feed(text)
        parser.close()
    except Exception:
        pass
    return "".join(parser.parts)


def _extract_docx(path: Path) -> str:
    try:
        with zipfile.ZipFile(path) as zf:
            info = zf.getinfo("word/document.xml")
            if info.file_size > MAX_DOC_BYTES * 2:
                return ""
            raw = zf.read(info)
    except (OSError, KeyError, zipfile.BadZipFile, RuntimeError):
        return ""
    try:
        root = ET.fromstring(raw)
    except ET.ParseError:
        return ""
    parts = []
    for elem in root.iter():
        tag = elem.tag.rsplit("}", 1)[-1]
        if tag == "t" and elem.text:
            parts.append(elem.text)
        elif tag in ("p", "br", "tab"):
            parts.append("\n")
    return "".join(parts)


def _clean_text(text: str) -> str:
    text = html.unescape(text)
    text = URL_RE.sub(" ", text)
    return text.replace("\r\n", "\n").replace("\r", "\n")


def extract_document(path: Path) -> str:
    suffix = path.suffix.lower()
    if suffix not in DOC_SUFFIXES:
        return ""
    try:
        if path.is_symlink():
            return ""
        size = path.stat().st_size
    except OSError:
        return ""
    if size > MAX_DOC_BYTES:
        return ""
    if suffix == ".docx":
        return _clean_text(_extract_docx(path))
    try:
        raw = path.read_bytes()
    except OSError:
        return ""
    text = _decode_text(raw)
    if suffix in (".html", ".htm"):
        text = _extract_html(text)
    elif suffix in (".md", ".markdown"):
        text = MARKUP_RE.sub(" ", text)
    return _clean_text(text)


def collect_documents(inputs: list[str]) -> list[Path]:
    docs: list[Path] = []
    seen: set[str] = set()

    def add(path: Path):
        try:
            real = str(path.resolve())
        except OSError:
            return
        if real in seen or path.is_symlink() or path.suffix.lower() not in DOC_SUFFIXES:
            return
        if len(docs) >= MAX_DOCS:
            return
        seen.add(real)
        docs.append(path)

    for raw in inputs:
        path = Path(raw).expanduser()
        try:
            if path.is_dir():
                for child in sorted(path.iterdir(), key=lambda p: p.name):
                    if child.name.startswith(".") or child.is_dir() or child.is_symlink():
                        continue
                    add(child)
            elif path.is_file():
                add(path)
        except OSError as exc:
            raise PersonalError("docs_unreadable", "cannot scan input document path") from exc
    return docs


def _split_lines(lines: list[str], holdout_fraction: float) -> tuple[list[str], list[str]]:
    if holdout_fraction <= 0:
        return lines, []
    if len(lines) <= 1:
        return lines, []
    cut = int(len(lines) * (1.0 - holdout_fraction))
    cut = max(1, min(cut, len(lines) - 1))
    return lines[:cut], lines[cut:]


def count_matches(text: str, word_codes: dict[str, list[str]],
                  lengths: tuple[int, ...]) -> dict[str, int]:
    """Count occurrences of known base words using only existing word lengths."""
    folded = text.casefold()
    counts: dict[str, int] = {}
    n = len(folded)
    for i in range(n):
        for length in lengths:
            if i + length > n:
                break
            chunk = folded[i : i + length]
            if chunk in word_codes:
                counts[chunk] = counts.get(chunk, 0) + 1
    return counts


def _boosts_from_counts(counts: dict[str, int], word_codes: dict[str, list[str]]) -> dict[str, dict[str, float]]:
    raw: dict[str, dict[str, float]] = {}
    for wk, count in counts.items():
        if count <= 0:
            continue
        for code in word_codes.get(wk, []):
            raw.setdefault(code, {})[wk] = float(count)
    boosts: dict[str, dict[str, float]] = {}
    for code, scores in raw.items():
        top = max(scores.values(), default=0.0)
        if top > 0:
            boosts[code] = {w: s / top for w, s in scores.items() if s > 0}
    return boosts


def rerank_candidates(candidates: list[str], boosts: dict[str, float], lam: float = LAMBDA) -> list[str]:
    if len(candidates) <= 1 or lam <= 0 or not boosts:
        return list(candidates)
    n = len(candidates)
    ranked = [(word, (n - idx) / n + lam * boosts.get(_word_key(word), 0.0), idx)
              for idx, word in enumerate(candidates)]
    ranked.sort(key=lambda item: (-item[1], item[2]))
    return [item[0] for item in ranked]


def evaluate_holdout(
    holdout_counts: dict[str, int],
    train_boosts: dict[str, dict[str, float]],
    code_words: dict[str, list[str]],
    word_codes: dict[str, list[str]],
) -> dict:
    total = 0
    top1_before = top5_before = top1_after = top5_after = 0
    for wk, weight in holdout_counts.items():
        if weight <= 0:
            continue
        for code in word_codes.get(wk, []):
            base = code_words.get(code, [])
            target = next((w for w in base if _word_key(w) == wk), None)
            if target is None:
                continue
            total += weight
            before = base
            after = rerank_candidates(base, train_boosts.get(code, {}))
            if target in before[:1]:
                top1_before += weight
            if target in before[:5]:
                top5_before += weight
            if target in after[:1]:
                top1_after += weight
            if target in after[:5]:
                top5_after += weight

    def rate(hit: int) -> float:
        return round(hit / total, 6) if total else 0.0

    return {
        "holdout_occurrences": total,
        "top1_before": top1_before, "top1_before_rate": rate(top1_before),
        "top5_before": top5_before, "top5_before_rate": rate(top5_before),
        "top1_after": top1_after, "top1_after_rate": rate(top1_after),
        "top5_after": top5_after, "top5_after_rate": rate(top5_after),
        "selection_rate_before": rate(top1_before),
        "selection_rate_after": rate(top1_after),
    }


def _atomic_write_0600(path: Path, payload: bytes) -> None:
    if path.exists() and path.is_dir():
        raise PersonalError("invalid_output", "output path is a directory")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp_name = tempfile.mkstemp(prefix=".yabomish-personal-", suffix=".tmp",
                                        dir=str(path.parent))
    except OSError as exc:
        raise PersonalError("write_failed", "cannot prepare output path") from exc
    try:
        os.fchmod(fd, 0o600)
        view = memoryview(payload)
        while view:
            n = os.write(fd, view)
            if n <= 0:
                raise OSError("short write")
            view = view[n:]
        os.fsync(fd)
        os.close(fd)
        fd = -1
        if path.is_symlink():
            raise OSError("output path is a symlink")
        os.replace(tmp_name, path)
        os.chmod(path, 0o600)
    except OSError as exc:
        raise PersonalError("write_failed", "cannot write output file") from exc
    finally:
        if fd >= 0:
            try:
                os.close(fd)
            except OSError:
                pass
        try:
            os.unlink(tmp_name)
        except OSError:
            pass


def _same_path(a: Path, b: Path) -> bool:
    try:
        return a.resolve() == b.resolve()
    except OSError:
        return False


def build_personal(inputs: list[str], table_path: Path, out_path: Path,
                   *, holdout_fraction: float = 0.0,
                   report_path: Path | None = None) -> dict:
    if not (0.0 <= holdout_fraction < 1.0):
        raise PersonalError("invalid_arguments", "holdout-fraction must be in [0, 1)")
    if _same_path(out_path, table_path):
        raise PersonalError("invalid_output", "output must not overwrite the base table")
    if report_path is not None:
        if _same_path(report_path, table_path) or _same_path(report_path, out_path):
            raise PersonalError("invalid_output", "report must not overwrite input/output tables")
    code_words, word_codes, lengths = load_base_table(table_path)
    docs = collect_documents(inputs)
    if not docs:
        raise PersonalError("no_documents", "no supported local documents found")

    train_counts: dict[str, int] = {}
    holdout_counts: dict[str, int] = {}
    total_raw = 0
    total_text_chars = 0
    for path in docs:
        try:
            size = path.stat().st_size
        except OSError:
            continue
        total_raw += size
        if total_raw > MAX_TOTAL_DOC_BYTES:
            raise PersonalError("documents_too_large", "total input documents exceed size budget")
        text = extract_document(path)
        total_text_chars += len(text)
        if total_text_chars > MAX_TOTAL_TEXT_CHARS:
            raise PersonalError("documents_too_large", "extracted text exceeds budget")
        lines = [line.strip() for line in text.splitlines() if line.strip()]
        train_lines, hold_lines = _split_lines(lines, holdout_fraction)
        for wk, count in count_matches("\n".join(train_lines), word_codes, lengths).items():
            train_counts[wk] = train_counts.get(wk, 0) + count
        if hold_lines:
            for wk, count in count_matches("\n".join(hold_lines), word_codes, lengths).items():
                holdout_counts[wk] = holdout_counts.get(wk, 0) + count

    rows: dict[tuple[str, str], float] = {}
    for wk, count in train_counts.items():
        for code in word_codes.get(wk, []):
            display = next((w for w in code_words.get(code, []) if _word_key(w) == wk), wk)
            rows[(code, display)] = max(rows.get((code, display), 0.0), float(count))
    if len(rows) > MAX_ENTRIES:
        raise PersonalError("table_too_large", "personal table exceeds entry cap")
    by_code: dict[str, int] = {}
    for code, _ in rows:
        by_code[code] = by_code.get(code, 0) + 1
        if by_code[code] > MAX_PER_CODE:
            raise PersonalError("table_too_large", "personal table exceeds per-code cap")

    lines_out = ["# yabomish personal word-quick rerank table (local-only; issue #83)\n"]
    for (code, word), score in sorted(rows.items(), key=lambda kv: (kv[0][0], -kv[1], kv[0][1])):
        lines_out.append(f"{code}\t{word}\t{score:g}\n")
    if len(lines_out) > MAX_LINES_OUT:
        raise PersonalError("table_too_large", "personal table exceeds line cap")
    payload = "".join(lines_out).encode("utf-8")
    if len(payload) > MAX_BYTES_OUT:
        raise PersonalError("table_too_large", "personal table exceeds byte cap")
    _atomic_write_0600(out_path, payload)

    train_boosts = _boosts_from_counts(train_counts, word_codes)
    report = {
        "ok": True,
        "documents": len(docs),
        "entries": len(rows),
        "codes": len(by_code),
        "out": str(out_path),
        "lambda": LAMBDA,
    }
    if holdout_fraction > 0:
        report["holdout"] = evaluate_holdout(holdout_counts, train_boosts, code_words, word_codes)
        report["holdout"]["train_split_same_as_runtime_weight"] = True
    if report_path is not None:
        report_bytes = (json.dumps(report, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        _atomic_write_0600(report_path, report_bytes)
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Build local personal word-quick rerank table from local documents (#83 MVP)"
    )
    parser.add_argument("--table", required=True, help="existing word_quick.tsv")
    parser.add_argument("--docs", nargs="+", required=True, help="local .md/.txt/.html/.docx files or dirs")
    parser.add_argument("--out", required=True, help="output word_quick_personal.tsv (0600)")
    parser.add_argument("--holdout-fraction", type=float, default=0.0)
    parser.add_argument("--report-json", default=None, help="optional JSON report path (atomic 0600)")
    args = parser.parse_args(argv)
    try:
        report = build_personal(
            args.docs, Path(args.table).expanduser(), Path(args.out).expanduser(),
            holdout_fraction=args.holdout_fraction,
            report_path=Path(args.report_json).expanduser() if args.report_json else None,
        )
    except PersonalError as exc:
        print(json.dumps({"ok": False, "error": {"code": exc.code, "message": exc.message}},
                         ensure_ascii=False), file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
