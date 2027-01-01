#!/usr/bin/env python3
"""Count Han word frequencies from a whitespace-segmented text corpus.

Example:
  python3 tools/build_wiki_word_freq.py data/wiki_work/wiki_segmented.txt \
      --length 4 --output /tmp/wiki_4char_freq.tsv
"""
import argparse, collections, sys


def is_han(ch: str) -> bool:
    cp = ord(ch)
    return (0x3400 <= cp <= 0x4DBF or 0x4E00 <= cp <= 0x9FFF or
            0xF900 <= cp <= 0xFAFF or 0x20000 <= cp <= 0x2FA1F or
            0x30000 <= cp <= 0x323AF)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("input", help="space/tab-separated segmented text")
    ap.add_argument("--length", type=int, default=4)
    ap.add_argument("--output", required=True)
    args = ap.parse_args()
    counts: collections.Counter[str] = collections.Counter()
    total = 0
    with open(args.input, encoding="utf-8", errors="replace") as f:
        for line in f:
            for tok in line.split():
                if len(tok) == args.length and all(is_han(c) for c in tok):
                    counts[tok] += 1
                    total += 1
    with open(args.output, "w", encoding="utf-8") as out:
        for word, fq in counts.most_common():
            out.write(f"{word}\t{fq}\n")
    print(f"wiki-word-freq length={args.length}: unique={len(counts)} tokens={total} -> {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
