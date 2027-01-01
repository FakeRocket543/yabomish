#!/usr/bin/env python3
"""Build the experimental word-quick table on-device.

Inputs are the user's own Boshiamy `liu.cin` (never bundled) plus open word
lists/frequency corpora (Moedict / news / Wiki). Output is a TSV for
`WordQuickTable`: `<code>\\t<word>\\t<score>`, sorted by merged frequency.

Word lengths are merged into one table (default 2,3,4):
- 4-char words: 4 codes, pattern `--pattern` (default HHHH, each char's head)
- 3-char words: 3 codes, pattern `--pattern3` (default HHH, each char's head)
- 2-char words: 4 codes, pattern `--pattern2` (default HTHT = char1 head+tail,
  char2 head+tail). Each character's head/tail comes from its shortest
  letter-only Boshiamy code.
H = first letter, T = last letter.

Default vocabulary: Moedict + news words, plus Wiki words with freq >= 100.
"""
import argparse, collections, json, lzma, os, sys

DEFAULT_CIN = os.path.expanduser("~/Library/Application Support/Yabomish/liu.cin")
VALID_LENGTHS = (2, 3, 4)


def is_han(ch: str) -> bool:
    cp = ord(ch)
    return (0x3400 <= cp <= 0x4DBF or 0x4E00 <= cp <= 0x9FFF or
            0xF900 <= cp <= 0xFAFF or 0x20000 <= cp <= 0x2FA1F or
            0x30000 <= cp <= 0x323AF)


def letters(code: str) -> bool:
    return bool(code) and all('a' <= c <= 'z' for c in code)


def load_boshiamy(path: str) -> dict[str, str]:
    text = open(path, encoding='utf-8', errors='replace').read()
    in_cd = False
    by_char: dict[str, set[str]] = collections.defaultdict(set)
    for line in text.splitlines():
        t = line.strip()
        if t.startswith("%chardef begin"):
            in_cd = True
            continue
        if t.startswith("%chardef end"):
            in_cd = False
            continue
        if not in_cd or not t or t.startswith("#"):
            continue
        p = t.split()
        if len(p) >= 2 and len(p[1]) == 1:
            c = p[0].lower()
            if letters(c):
                by_char[p[1]].add(c)
    return {ch: min(cs, key=lambda x: (len(x), x)) for ch, cs in by_char.items() if cs}


def load_moedict(path: str | None, lengths: set[int]) -> set[str]:
    if not path:
        return set()
    if path.endswith(".xz"):
        with lzma.open(path, "rt", encoding="utf-8") as f:
            data = json.load(f)
    else:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    out = set()
    for e in data:
        w = e.get("title", "")
        if len(w) in lengths and all(is_han(c) for c in w):
            out.add(w)
    return out


def load_news(path: str | None, canon: dict[str, str], lengths: set[int]) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path:
        return out
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) < 2 or len(p[0]) not in lengths or not all(is_han(c) for c in p[0]):
                continue
            try:
                fq = int(p[1])
            except ValueError:
                continue
            if all(c in canon for c in p[0]):
                out[p[0]] = out.get(p[0], 0) + fq
    return out


def load_wiki(path: str | None, canon: dict[str, str], lengths: set[int]) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path:
        return out
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) != 2 or len(p[0]) not in lengths or not all(is_han(c) for c in p[0]):
                continue
            try:
                fq = int(p[1])
            except ValueError:
                continue
            if all(c in canon for c in p[0]):
                out[p[0]] = out.get(p[0], 0) + fq
    return out


def build_code(codes: list[str], pattern: str) -> str:
    """Per-char H/T mapping; optional extra 補碼 position applies to last char."""
    base = "".join((codes[i][0] if pattern[i] == "H" else codes[i][-1]) for i in range(len(codes)))
    if len(pattern) == len(codes) + 1:
        extra = codes[-1][0] if pattern[-1] == "H" else codes[-1][-1]
        return base + extra
    return base


def build_code2(codes: list[str], pattern2: str) -> str:
    """2-char word: each char contributes 2 letters (pattern2[0:2], [2:4])."""
    out = []
    for i, code in enumerate(codes):
        pair = pattern2[i * 2:i * 2 + 2]
        out.append(code[0] if pair[0] == "H" else code[-1])
        out.append(code[0] if pair[1] == "H" else code[-1])
    return "".join(out)


def parse_pattern(raw: str, length: int, name: str, allow_extra: bool = False) -> str:
    p = raw.upper()
    valid_len = len(p) == length or (allow_extra and len(p) == length + 1)
    if not valid_len or any(c not in "HT" for c in p):
        allowed = f"{length} or {length + 1}" if allow_extra else f"{length}"
        raise SystemExit(f"{name} must be exactly {allowed} H/T characters")
    return p


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--cin", default=DEFAULT_CIN, help="user-supplied liu.cin (not bundled)")
    ap.add_argument("--moedict", help="dict-revised.json or .json.xz")
    ap.add_argument("--news", help="news_word_freq.tsv")
    ap.add_argument("--wiki-freq", help="wiki frequency TSV (word<TAB>freq; 2/3/4-char)")
    ap.add_argument("--threshold", type=int, default=100, help="Wiki frequency threshold (default 100)")
    ap.add_argument("--lengths", default="2,3,4", help="word lengths to include (default 2,3,4)")
    ap.add_argument("--pattern", default="HHHH", help="4-char word H/T pattern (4 or 5 codes; e.g. HHHH or HHHHT)")
    ap.add_argument("--pattern3", default="HHH", help="3-char word H/T pattern (3 or 4 codes; e.g. HHH or HHHT)")
    ap.add_argument("--pattern2", default="HTHT", help="2-char word 4-letter H/T pattern: char1 head/tail + char2 head/tail (default HTHT)")
    ap.add_argument("--output", required=True, help="output TSV path")
    args = ap.parse_args()
    try:
        lengths = sorted({int(x) for x in args.lengths.split(",") if x.strip()})
    except ValueError:
        raise SystemExit("--lengths must be comma-separated 2,3,4")
    if not lengths or any(x not in VALID_LENGTHS for x in lengths):
        raise SystemExit("--lengths must be a subset of 2,3,4")
    pat4 = parse_pattern(args.pattern, 4, "--pattern", allow_extra=True)
    pat3 = parse_pattern(args.pattern3, 3, "--pattern3", allow_extra=True)
    pat2 = parse_pattern(args.pattern2, 4, "--pattern2")
    global canon
    canon = load_boshiamy(args.cin)
    if not canon:
        print("No letter-only character codes found in the supplied CIN table", file=sys.stderr)
        return 1
    moe = {w for w in load_moedict(args.moedict, set(lengths)) if all(c in canon for c in w)}
    news = load_news(args.news, canon, set(lengths))
    wiki = load_wiki(args.wiki_freq, canon, set(lengths))
    # Normalize news and Wiki equally within each word length, so adding 2/3-char
    # words does not shift the relative 4-char ranking (each length keeps news/wiki 50:50).
    n_totals = {n: sum(fq for w, fq in news.items() if len(w) == n) or 1 for n in lengths}
    w_totals = {n: sum(fq for w, fq in wiki.items() if len(w) == n) or 1 for n in lengths}
    words = set(moe) | set(news) | {w for w, fq in wiki.items() if fq >= args.threshold}
    if not words:
        print("No words matched the requested lengths/corpora/CIN table", file=sys.stderr)
        return 1
    entries: dict[str, list[tuple[str, float]]] = collections.defaultdict(list)
    missing = 0
    for w in sorted(words):
        cc = [canon.get(c) for c in w]
        if any(x is None for x in cc):
            missing += 1
            continue
        n = len(w)
        if n == 2:
            code = build_code2(cc, pat2)
        elif n == 3:
            code = build_code(cc, pat3)
        elif n == 4:
            code = build_code(cc, pat4)
        else:
            continue
        score = news.get(w, 0) / n_totals.get(n, 1) + wiki.get(w, 0) / w_totals.get(n, 1)
        entries[code].append((w, score))
    sorted_codes = sorted(entries)
    out_rows = sum(len(entries[code]) for code in sorted_codes)
    max_per = max((len(entries[code]) for code in sorted_codes), default=0)
    words_by_len = {2: 0, 3: 0, 4: 0}
    for code in sorted_codes:
        for w, _ in entries[code]:
            if len(w) in words_by_len:
                words_by_len[len(w)] += 1
    codes_with_3 = [c for c in sorted_codes if any(len(w) == 3 for w, _ in entries[c])]
    codes_with_4 = [c for c in sorted_codes if any(len(w) == 4 for w, _ in entries[c])]
    codes3 = len(codes_with_3)
    codes4 = len(codes_with_4)
    max3 = max((len(entries[c]) for c in codes_with_3), default=0)
    max4 = max((len(entries[c]) for c in codes_with_4), default=0)
    sources = ",".join(name for name, path in
                       [("moedict", args.moedict), ("news", args.news), ("wiki", args.wiki_freq)] if path)
    header = (f"# word-quick pattern={pat4} pattern3={pat3} pattern2={pat2} "
              f"lengths={','.join(str(x) for x in lengths)} wiki_threshold={args.threshold} "
              f"sources={sources} source_words={len(words)} words={out_rows} codes={len(entries)} "
              f"max_per_code={max_per} missing={missing} words2={words_by_len[2]} "
              f"words3={words_by_len[3]} words4={words_by_len[4]} codes3={codes3} "
              f"codes4={codes4} max3={max3} max4={max4}\n")
    with open(args.output, "w", encoding="utf-8") as f:
        f.write(header)
        f.write("# code\tword\tscore\n")
        for code in sorted_codes:
            vals = sorted(entries[code], key=lambda x: (-x[1], -news.get(x[0], 0), -wiki.get(x[0], 0), x[0]))
            for w, score in vals:
                f.write(f"{code}\t{w}\t{score:.9f}\n")
    print(f"word-quick: lengths={lengths} pattern4={pat4} pattern3={pat3} pattern2={pat2} "
          f"threshold={args.threshold} words={out_rows} (2={words_by_len[2]},3={words_by_len[3]},4={words_by_len[4]}) "
          f"codes={len(entries)} (3={codes3},4={codes4}) max_per_code={max_per} (3={max3},4={max4}) "
          f"missing={missing} -> {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
