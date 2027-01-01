#!/usr/bin/env python3
"""Build the experimental 4-code word-quick table on-device.

Inputs are the user's own Boshiamy `liu.cin` (never bundled) plus open word
lists/frequency corpora (Moedict / news / Wiki). Output is a TSV for
`WordQuickTable`: `<code>\\t<word>\\t<score>`, sorted by merged frequency.

Pattern: four H/T positions; H = first character of the character's shortest
letter-only Boshiamy code, T = last character. Default HHHH (each character's head).
Default vocabulary: Moedict + news words, plus Wiki words with freq >= 100.
"""
import argparse, collections, json, lzma, os, re, sys

DEFAULT_CIN = os.path.expanduser("~/Library/Application Support/Yabomish/liu.cin")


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


def load_moedict(path: str | None) -> set[str]:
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
        if len(w) == 4 and all(is_han(c) for c in w):
            out.add(w)
    return out


def load_news(path: str | None, canon: dict[str, str]) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path:
        return out
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) < 2 or len(p[0]) != 4 or not all(is_han(c) for c in p[0]):
                continue
            try:
                fq = int(p[1])
            except ValueError:
                continue
            if all(c in canon for c in p[0]):
                out[p[0]] = out.get(p[0], 0) + fq
    return out


def load_wiki(path: str | None, canon: dict[str, str]) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path:
        return out
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) != 2 or len(p[0]) != 4 or not all(is_han(c) for c in p[0]):
                continue
            try:
                fq = int(p[1])
            except ValueError:
                continue
            if all(c in canon for c in p[0]):
                out[p[0]] = out.get(p[0], 0) + fq
    return out


def build_code(codes: list[str], pattern: str) -> str:
    return "".join((codes[i][0] if pattern[i] == "H" else codes[i][-1]) for i in range(4))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--cin", default=DEFAULT_CIN, help="user-supplied liu.cin (not bundled)")
    ap.add_argument("--moedict", help="dict-revised.json or .json.xz")
    ap.add_argument("--news", help="news_word_freq.tsv")
    ap.add_argument("--wiki-freq", help="wiki 4-char frequency TSV (word<TAB>freq)")
    ap.add_argument("--threshold", type=int, default=100, help="Wiki frequency threshold (default 100)")
    ap.add_argument("--pattern", default="HHHH", help="4-letter H/T pattern (default HHHH)")
    ap.add_argument("--output", required=True, help="output TSV path")
    args = ap.parse_args()
    if len(args.pattern) != 4 or any(c not in "HT" for c in args.pattern):
        ap.error("--pattern must be exactly four H/T characters")
    global canon
    canon = load_boshiamy(args.cin)
    if not canon:
        print("No letter-only character codes found in the supplied CIN table", file=sys.stderr)
        return 1
    the_moe = load_moedict(args.moedict)
    moe = {w for w in the_moe if all(c in canon for c in w)}
    news = load_news(args.news, canon)
    wiki = load_wiki(args.wiki_freq, canon)
    n_total = sum(news.values()) or 1
    w_total = sum(wiki.values()) or 1
    words = set(moe) | set(news) | {w for w, fq in wiki.items() if fq >= args.threshold}
    # Keep words from Moedict/news even if wiki_freq is below threshold.
    entries: dict[str, list[tuple[str, float]]] = collections.defaultdict(list)
    missing = 0
    for w in sorted(words):
        cc = [canon.get(c) for c in w]
        if any(x is None for x in cc):
            missing += 1
            continue
        code = build_code(cc, args.pattern)
        score = news.get(w, 0) / n_total + wiki.get(w, 0) / w_total
        entries[code].append((w, score))
    sorted_codes = sorted(entries)
    out_rows = sum(len(entries[code]) for code in sorted_codes)
    max_per = max((len(entries[code]) for code in sorted_codes), default=0)
    with open(args.output, "w", encoding="utf-8") as f:
        f.write(f"# word-quick pattern={args.pattern} wiki_threshold={args.threshold} "
                f"source_words={len(words)} words={out_rows} codes={len(entries)} "
                f"max_per_code={max_per} missing={missing}\n")
        f.write("# code\tword\tscore\n")
        for code in sorted_codes:
            vals = sorted(entries[code], key=lambda x: (-x[1], -news.get(x[0], 0), -wiki.get(x[0], 0), x[0]))
            for w, score in vals:
                f.write(f"{code}\t{w}\t{score:.9f}\n")
    print(f"word-quick: pattern={args.pattern} threshold={args.threshold} "
          f"words={out_rows} codes={len(entries)} max_per_code={max_per} missing={missing} -> {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
