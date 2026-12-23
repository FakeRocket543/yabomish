#!/usr/bin/env python3
"""Build merged English next-word bigram TSV from license-clean sources.

Sources (both CC BY — see yabomish_data/english_bigram/SOURCE.md):
1. Leipzig Corpora Collection derivative (predictive-bigrams en_bigrams_50k.txt,
   eng_web_2014_1M immediate right-neighbour co-occurrence) — web register.
   Their build lowercases WITHOUT merging case variants (thank→you appears
   3x) and drops single-letter tokens entirely ('i'/'a' have no data);
   the merge here fixes both defects at consumption time as far as the file allows.
2. Tatoeba eng_sentences.tsv (CC BY 2.0) — conversational/spoken register,
   tokenized in-house so 'i'/'a' and contractions survive.

Both corpora derive from ~1M-sentence scale, so raw counts are summed
without rescaling (evidence fusion on overlapping pairs).

Output: `prev next<TAB>count` TSV consumable by:
    python3 tools/build_wbmm.py english_2w <merged.tsv> <out.bin>

Usage:
    python3 tools/build_english_bigram.py <leipzig_tsv> <tatoeba_tsv> <out.tsv>
"""

import re
import sys
from collections import defaultdict

# lowercase ascii word, optional trailing contraction chunk (don't/it's/ain't)
# 邊界防護:\w 前後不許黏連——18th 的 th、café 的 caf 這類膠合碎片不入料
# (python re 的 \w 預設 unicode 感知,é 也算字元故 café 整詞被擋,正確)
TOKEN_RE = re.compile(r"(?<!\w)[a-z]+(?:'[a-z]+)?(?!\w)")
MIN_LEN1_OK = {"i", "a"}  # 單字母只留這兩個——其餘孤字母多為縮寫殘渣

# Tatoeba 例句癖:tom/mary 是語料庫吉祥物名,總量與 you 同數量級,
# 屬資料集人造偏差非真實英語分布——鍵值雙向剔除(john 以下量級太小不影響)
DENYLIST = {"tom", "mary"}


def norm(word: str) -> str:
    # 曲撇號/修飾撇號統一成直撇號,建構式下鍵才聚得起來
    return word.replace("’", "'").replace("‘", "'").replace("`", "'")


def word_ok(w: str) -> bool:
    # tom's/mary's 是 denylist 詞的屈折,按詞基剔除
    if w.split("'")[0] in DENYLIST:
        return False
    if len(w) >= 2:
        return True
    return w in MIN_LEN1_OK


def load_leipzig(path: str, counts: dict) -> dict:
    """prev\\tnext\\tfreq,case-fold 合併重複列(上游未併的直接修)。"""
    n_raw = 0
    for line in open(path, encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) != 3:
            continue
        prev, nxt = norm(p[0].lower()), norm(p[1].lower())  # 上游已小寫,lower 是防禦性保險
        try:
            freq = int(p[2])
        except ValueError:
            continue
        if not (word_ok(prev) and word_ok(nxt)):
            continue
        counts[(prev, nxt)] += freq
        n_raw += 1
    print(f"Leipzig: {n_raw} raw rows 讀入", file=sys.stderr)
    return counts


def add_tatoeba(path: str, counts: dict) -> dict:
    """Tatoeba per-language TSV: id<tab>text(無 lang 欄)或 id<tab>lang<tab>text。
    句內相鄰詞對計 bigram;跨句不切。"""
    n_sent = 0
    n_pair = 0
    for line in open(path, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        text = parts[-1]  # 兩種版型文字都在最末欄
        tokens = [m.group(0) for m in TOKEN_RE.finditer(norm(text.lower()))]
        tokens = [t for t in tokens if word_ok(t)]
        if len(tokens) >= 2:
            n_sent += 1
        for a, b in zip(tokens, tokens[1:]):
            counts[(a, b)] += 1
            n_pair += 1
    print(f"Tatoeba: {n_sent} 句 -> {n_pair} 詞對", file=sys.stderr)
    return counts


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 1
    leipzig_path, tatoeba_path, out_path = sys.argv[1:4]
    # count<N 噪尾截除(預設 2;1=全留)。實測 count<2 佔 75% 對,
    # 截除後 bin 3.1MB→1.3MB、20 詞探針品質無損
    min_count = int(__import__("os").environ.get("MIN_COUNT", "2"))

    counts: dict = defaultdict(int)
    load_leipzig(leipzig_path, counts)
    add_tatoeba(tatoeba_path, counts)

    # 每 key 按 count 排序寫出(top-K 截斷交給下游 WBMM builder,這裡全量保留)
    by_key: dict = defaultdict(list)
    for (prev, nxt), c in counts.items():
        by_key[prev].append((nxt, c))

    n_out = 0
    n_drop = 0
    with open(out_path, "w", encoding="utf-8") as f:
        for prev in sorted(by_key):
            for nxt, c in sorted(by_key[prev], key=lambda x: -x[1]):
                if c < min_count:
                    n_drop += 1
                    continue
                f.write(f"{prev} {nxt}\t{c}\n")
                n_out += 1

    print(f"合併: {len(by_key)} keys, {n_out} bigrams(截 {n_drop} 條 count<{min_count})-> {out_path}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
