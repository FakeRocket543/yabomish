#!/usr/bin/env python3
"""Build the bundled English prefix-completion word list from Tatoeba sentences.

Replaces the previous google-10000-english list (no LICENSE file upstream;
derived from Norvig count_1w -> Google Web Trillion Word Corpus, license
unstated — same posture as the retired count_2w bigram source).

Source: Tatoeba eng_sentences.tsv (CC BY 2.0) — same corpus already used for
the conversational half of english_bigram.bin. Filtering matches
build_english_bigram.py so both English assets share one license chain.

Output: one lowercase word per line, frequency-ranked (most frequent first).
Consumed by YabomishIM/Sources/Shared/EnglishTrie.swift as
Resources/english_10k.txt.

Usage:
    python3 tools/build_english_10k.py <tatoeba_tsv> <out.txt> [--limit 10000]
"""

import re
import sys
from collections import Counter

# Same tokenizer/filters as build_english_bigram.py.
TOKEN_RE = re.compile(r"(?<!\w)[a-z]+(?:'[a-z]+)?(?!\w)")
MIN_LEN1_OK = {"i", "a"}
DENYLIST = {"tom", "mary"}

# 詞表用純 [a-z] 詞:縮寫式(撇號)不進前綴補全——英文聯想的候選若含
# "don't" 這類,使用者打 don 會先看到 don't 而非 don(打 don't 得先打撇號,
# 補全反而干擾)。bigram 保留縮寫,詞表不收。
PURE_ALPHA = re.compile(r"^[a-z]+$")


def norm(word: str) -> str:
    return word.replace("’", "'").replace("‘", "'").replace("`", "'")


def word_ok(w: str) -> bool:
    if w.split("'")[0] in DENYLIST:
        return False
    if len(w) >= 2:
        return True
    return w in MIN_LEN1_OK


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__, file=sys.stderr)
        return 1
    tsv_path, out_path = sys.argv[1], sys.argv[2]
    limit = 10000
    if "--limit" in sys.argv:
        limit = int(sys.argv[sys.argv.index("--limit") + 1])

    counts: Counter = Counter()
    n_sent = 0
    for line in open(tsv_path, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        text = parts[-1]  # id<tab>lang<tab>text
        tokens = [m.group(0) for m in TOKEN_RE.finditer(norm(text.lower()))]
        tokens = [t for t in tokens if word_ok(t) and PURE_ALPHA.match(t)]
        if len(tokens) >= 2:
            n_sent += 1
        counts.update(tokens)

    ranked = [w for w, _ in counts.most_common()][:limit]
    with open(out_path, "w", encoding="utf-8") as f:
        for w in ranked:
            f.write(w + "\n")

    print(f"Tatoeba: {n_sent} 句 -> {len(counts)} 詞 -> 取前 {len(ranked)} 寫入 {out_path}",
          file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
