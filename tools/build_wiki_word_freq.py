#!/usr/bin/env python3
"""Count Han word frequencies from a whitespace-segmented text corpus.

Examples:
  python3 tools/build_wiki_word_freq.py data/wiki_work/wiki_segmented.txt \
      --length 4 --output /tmp/wiki_4char_freq.tsv
  python3 tools/build_wiki_word_freq.py data/wiki_work/wiki_segmented.txt \
      --lengths 2,3,4 --output /tmp/wiki_2_3_4_freq.tsv
"""
import argparse, collections, sys


def is_han(ch: str) -> bool:
    cp = ord(ch)
    return (0x3400 <= cp <= 0x4DBF or 0x4E00 <= cp <= 0x9FFF or
            0xF900 <= cp <= 0xFAFF or 0x20000 <= cp <= 0x2FA1F or
            0x30000 <= cp <= 0x323AF)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", help="space/tab-separated segmented text")
    ap.add_argument("--length", type=int, help="single word length (legacy; overrides --lengths)")
    ap.add_argument("--lengths", default="4", help="comma-separated lengths (default 4; e.g. 2,3,4)")
    ap.add_argument("--output", required=True)
    args = ap.parse_args()
    if args.length is not None:
        lengths = {args.length}
    else:
        try:
            lengths = {int(x) for x in args.lengths.split(",") if x.strip()}
        except ValueError:
            ap.error("--lengths must be comma-separated integers")
    if not lengths or any(n < 1 for n in lengths):
        ap.error("lengths must be positive integers")
    counts: dict[int, collections.Counter[str]] = {n: collections.Counter() for n in sorted(lengths)}
    totals: dict[int, int] = {n: 0 for n in sorted(lengths)}
    with open(args.input, encoding="utf-8", errors="replace") as f:
        for line in f:
            for tok in line.split():
                n = len(tok)
                if n in counts and all(is_han(c) for c in tok):
                    counts[n][tok] += 1
                    totals[n] += 1
    with open(args.output, "w", encoding="utf-8") as out:
        for n in sorted(lengths):
            for word, fq in counts[n].most_common():
                out.write(f"{word}\t{fq}\n")
    summary = ", ".join(f"{n}:unique={len(counts[n])}/tokens={totals[n]}" for n in sorted(lengths))
    print(f"wiki-word-freq lengths={sorted(lengths)}: {summary} -> {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
