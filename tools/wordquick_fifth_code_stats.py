#!/usr/bin/env python3
"""Measure 4-char word-quick HHHH vs HHHHT (5th supplement tail code) collision rates.

Reads a supplementary word-quick TSV generated with --pattern HHHHT --pattern3 HHHT
(or any table containing 4-char words) plus user's liu.cin shortest codes.
"""
import argparse
import collections
import sys


def load_canon(path):
    raw = open(path, "rb").read()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        text = raw.decode("big5")
    codes = collections.defaultdict(set)
    in_chardef = False
    for rawline in text.splitlines():
        line = rawline.strip()
        if line.startswith("%chardef begin"):
            in_chardef = True
            continue
        if line.startswith("%chardef end"):
            in_chardef = False
            continue
        if not in_chardef or not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) >= 2 and len(parts[1]) == 1 and all("a" <= c <= "z" for c in parts[0].lower()):
            codes[parts[1]].add(parts[0].lower())
    return {ch: min(cs, key=lambda c: (len(c), c)) for ch, cs in codes.items()}


def load_scores(path):
    scores = {}
    for line in open(path, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 3 and len(parts[1]) == 4:
            try:
                score = float(parts[2])
            except ValueError:
                continue
            scores[parts[1]] = max(scores.get(parts[1], 0.0), score)
    return scores


def code4(word, canon):
    return "".join(canon[c][0] for c in word)


def code5(word, canon):
    cs = [canon[c] for c in word]
    return "".join(c[0] for c in cs) + cs[-1][-1]


def group(words, fn, canon):
    out = collections.defaultdict(list)
    for w in words:
        out[fn(w, canon)].append(w)
    return out


def stats(g):
    total = sum(len(v) for v in g.values())
    pairs = sum(len(v) * (len(v) - 1) // 2 for v in g.values())
    all_pairs = total * (total - 1) // 2
    return {
        "codes": len(g),
        "total": total,
        "max": max((len(v) for v in g.values()), default=0),
        "avg": total / len(g) if g else 0.0,
        "coll_codes": sum(1 for v in g.values() if len(v) > 1),
        "coll_words": sum(len(v) for v in g.values() if len(v) > 1),
        "coll_pairs": pairs,
        "pair_rate": pairs / all_pairs if all_pairs else 0.0,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cin", required=True)
    ap.add_argument("--tsv", required=True)
    args = ap.parse_args()
    canon = load_canon(args.cin)
    scores = load_scores(args.tsv)
    words = sorted(scores)
    if len(words) < 2:
        sys.exit("need at least two 4-char words in TSV")
    g4 = group(words, code4, canon)
    g5 = group(words, code5, canon)
    s4, s5 = stats(g4), stats(g5)
    print(f"4字詞數: {len(words)}")
    for label, s in (("HHHH", s4), ("HHHHT", s5)):
        print(f"{label}: codes={s['codes']} max={s['max']} avg={s['avg']:.4f} "
              f"coll_codes={s['coll_codes']} coll_words={s['coll_words']} "
              f"({s['coll_words'] / s['total'] * 100:.2f}%) coll_pairs={s['coll_pairs']} "
              f"pair_rate={s['pair_rate'] * 100:.6f}%")
    prev_coll_words = [w for w in words if len(g4[code4(w, canon)]) > 1]
    resolved = [w for w in prev_coll_words if len(g5[code5(w, canon)]) == 1]
    still = [w for w in prev_coll_words if len(g5[code5(w, canon)]) > 1]
    print(f"原本撞碼詞 {len(prev_coll_words)}: 補碼後唯一 {len(resolved)} "
          f"({len(resolved)/len(prev_coll_words)*100:.2f}%)，仍撞碼 {len(still)} "
          f"({len(still)/len(prev_coll_words)*100:.2f}%)")
    print(f"原本撞碼詞對 {s4['coll_pairs']}: 補碼後仍同碼 {s5['coll_pairs']} "
          f"(第五碼重複率 {s5['coll_pairs']/s4['coll_pairs']*100:.2f}%；"
          f"拆分率 {(1 - s5['coll_pairs']/s4['coll_pairs'])*100:.2f}%)")
    cls = collections.Counter()
    tails_dist = collections.Counter()
    same_tail_pairs = 0
    for ws in g4.values():
        if len(ws) <= 1:
            continue
        tails = collections.Counter(canon[w[-1]][-1] for w in ws)
        tails_dist[len(tails)] += 1
        if len(tails) == 1:
            cls["all_same_tail"] += 1
            cls["all_same_tail_words"] += len(ws)
        elif max(tails.values()) == 1:
            cls["fully_resolved"] += 1
            cls["fully_resolved_words"] += len(ws)
        else:
            cls["partially_resolved"] += 1
            cls["partially_resolved_words"] += len(ws)
        same_tail_pairs += sum(n * (n - 1) // 2 for n in tails.values())
    print("撞碼組分類:", dict(cls))
    print("每組不同第五碼數分布:", dict(sorted(tails_dist.items())))
    print(f"原本撞碼字詞對中第五碼相同: {same_tail_pairs}/{s4['coll_pairs']} = "
          f"{same_tail_pairs/s4['coll_pairs']*100:.2f}%")
    tail_freq = collections.Counter(canon[w[-1]][-1] for w in words)
    print("第五碼字尾字母分布 top10:", tail_freq.most_common(10))
    print("殘餘最大同碼組 top10:")
    for code, ws in sorted(g5.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:10]:
        if len(ws) < 2:
            continue
        print(f"  {code} {len(ws)}: {'、'.join(ws[:6])}")
    total_score = sum(scores.values())
    if total_score > 0:
        top1 = sum(max(scores[w] for w in ws) for ws in g5.values())
        top5 = sum(sum(sorted((scores[w] for w in ws), reverse=True)[:5]) for ws in g5.values())
        print(f"HHHHT score top-1={top1/total_score*100:.2f}% top-5={top5/total_score*100:.2f}%")


if __name__ == "__main__":
    main()
