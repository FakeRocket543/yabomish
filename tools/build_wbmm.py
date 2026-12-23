#!/usr/bin/env python3
"""Build WBMM binary from TSV (word\tfreq) or prefix-expansion dict.

Usage:
  # News word freq → bigram-style WBMM (key=word, values=top next words by freq)
  python3 build_wbmm.py news /path/to/news_word_freq.tsv /path/to/word_news.bin
  
  # Yoji / chengyu → prefix WBMM (key=prefix, values=full terms)
  python3 build_wbmm.py prefix /path/to/terms.txt /path/to/output.bin [--min-len 4]
"""
import struct, sys, os, re

def _atomic_write(path, data):
    """寫到 .tmp 再原子置換，避免中斷留下半個出貨檔。"""
    tmp = str(path) + '.tmp'
    with open(tmp, 'wb') as f:
        f.write(data)
    os.replace(tmp, path)

def _is_clean_key(s: str) -> bool:
    if len(s) < 2: return False
    if '\t' in s: return False
    if re.search(r'[a-zA-Z]', s): return False
    if re.search(r'^[\d.]', s): return False
    if '--' in s or "'''" in s: return False
    return True

def build_wbmm(entries: dict[str, list[str]], out_path: str):
    """entries: {key_str: [val_str, ...]} sorted by key."""
    # Collect all unique strings
    strings = {}  # str -> (offset, length)
    blob = bytearray()
    def intern(s: str) -> tuple[int, int]:
        if s in strings: return strings[s]
        b = s.encode('utf-8')
        off = len(blob)
        blob.extend(b)
        strings[s] = (off, len(b))
        return (off, len(b))
    
    # Intern all strings
    sorted_keys = sorted(entries.keys(), key=lambda s: s.encode('utf-8'))
    key_entries = []  # [(str_off, str_len, val_start, val_count)]
    val_entries = []  # [(str_off, str_len)]
    
    for k in sorted_keys:
        ko, kl = intern(k)
        vs = entries[k]
        val_start = len(val_entries)
        for v in vs[:65535]:
            vo, vl = intern(v)
            val_entries.append((vo, vl))
        key_entries.append((ko, kl, val_start, len(vs[:65535])))
    
    # Layout: header(16) + blob + key_index + val_index
    header_size = 16
    blob_off = header_size  # strings start right after header
    key_index_off = blob_off + len(blob)
    val_index_off = key_index_off + len(key_entries) * 12
    
    # Adjust string offsets (add blob_off)
    out = bytearray()
    # Header
    out.extend(b'WBMM')
    out.extend(struct.pack('<I', len(key_entries)))
    out.extend(struct.pack('<I', key_index_off))
    out.extend(struct.pack('<I', val_index_off))
    # Blob
    out.extend(blob)
    # Key index
    for so, sl, vs, vc in key_entries:
        out.extend(struct.pack('<I', blob_off + so))
        out.extend(struct.pack('<H', sl))
        out.extend(struct.pack('<I', vs))
        out.extend(struct.pack('<H', vc))
    # Val index
    for vo, vl in val_entries:
        out.extend(struct.pack('<I', blob_off + vo))
        out.extend(struct.pack('<H', vl))
    
    _atomic_write(out_path, out)
    print(f"WBMM: {len(key_entries)} keys, {len(val_entries)} vals, {len(out)} bytes → {out_path}")

def build_news(tsv_path: str, out_path: str):
    """Build prefix-expansion WBMM from news word freq TSV (word\\tfreq).
    Key = each prefix (2~N-1 chars), Value = suffix (remainder after prefix), sorted by freq."""
    from collections import defaultdict
    words = []
    with open(tsv_path, encoding='utf-8') as f:
        for line in f:
            parts = line.strip().split('\t')
            if len(parts) >= 2 and len(parts[0]) >= 2:
                try:
                    words.append((parts[0], int(parts[1])))
                except ValueError:
                    continue
    words.sort(key=lambda x: -x[1])
    words = [(w, f) for w, f in words if _is_clean_key(w)]
    entries = defaultdict(list)
    MAX_PER_KEY = 5
    for word, freq in words:
        for plen in range(2, len(word)):
            prefix = word[:plen]
            suffix = word[plen:]
            if suffix and len(entries[prefix]) < MAX_PER_KEY:
                entries[prefix].append(suffix)
    print(f"News: {len(words)} words → {len(entries)} prefix keys")
    build_wbmm(dict(entries), out_path)

def build_prefix(txt_path: str, out_path: str, min_len: int = 2):
    """Build prefix-expansion WBMM from a text file (one term per line).
    Key = prefix, Value = suffix (remainder after prefix)."""
    from collections import defaultdict
    terms = []
    with open(txt_path, encoding='utf-8') as f:
        for line in f:
            t = line.strip()
            if len(t) >= min_len:
                terms.append(t)
    terms = sorted(set(terms))
    entries = defaultdict(list)
    MAX_PER_KEY = 8
    for term in sorted(terms, key=lambda t: (len(t), t)):
        if len(term) >= 4:
            min_prefix = 3
        elif len(term) >= 3:
            min_prefix = 2
        else:
            min_prefix = 1
        for plen in range(min_prefix, len(term)):
            prefix = term[:plen]
            suffix = term[plen:]
            if suffix and len(entries[prefix]) < MAX_PER_KEY:
                entries[prefix].append(suffix)
    print(f"Prefix: {len(terms)} terms → {len(entries)} prefix keys")
    build_wbmm(dict(entries), out_path)

# 值清洗:起頭須為字母/數字/CJK,全體僅 字母/數字/CJK/+_.-——
# wiki markup 殘渣(&nbsp;、“Location、User:Shizhao、-- by)會原樣變候選,
# 合法接續(10月、1日、iPhone、UTC)不受影响。
_CLEAN_VAL = re.compile(
    r'^[A-Za-z0-9\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]'
    r'[A-Za-z0-9\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u00b7\u3007\u3040-\u30ff+_.\-]*$')
# 接續類(第二字起)比首字寬:·中點譯名(本·拉登)、〇(林〇翰)、
# 假名(日本詞殘留)皆非 markup;首字規則不變,·開頭的殘段仍丟。

def _is_clean_val(s: str) -> bool:
    return bool(_CLEAN_VAL.match(s))

# 異體別名:語料標準形→台灣慣用形,單向(台灣/電台/平台/宣布/無線)。
# 只加不逆向——「台州」之類的台是正字非異體,逆向會生出不存在詞。
# key 層級別名:使用者的已送字 context 常含慣用字形,精確二分查不到就整條死。
_VARIANT_SUBST = [('臺', '台'), ('佈', '布'), ('綫', '線')]

def apply_variant_aliases(entries: dict[str, list[str]]) -> int:
    """對含語料標準形的 key 生出慣用形別名;撞 key 時既有值優先、補不重複項。"""
    added = 0
    for canon, vals in list(entries.items()):
        for a, b in _VARIANT_SUBST:
            if a not in canon:
                continue
            alias = canon.replace(a, b)
            if alias == canon:
                continue
            if alias in entries:
                have = entries[alias]
                have.extend(v for v in vals if v not in have)
            else:
                entries[alias] = list(vals)
                added += 1
    return added

def build_english_2w(tsv_path: str, out_path: str, top_k: int = 8):
    """Norvig count_2w.txt (word1 word2\\tcount) → WBMM。
    只留雙方皆純小寫字母的 bigram(濾掉數字/大寫起頭/專名碎片),
    每 key 取 count 前 top_k——next-word 候選只需頭部幾個。"""
    import re
    alpha = re.compile(r"^[a-z]+(?:'[a-z]+)?$")  # 縮寫式(don't/it's)是口語寄存器主體,連撇號收
    per_key = {}
    with open(tsv_path, encoding='utf8', errors='replace') as f:
        for line in f:
            parts = line.rstrip('\n').split('\t')
            if len(parts) != 2:
                continue
            words = parts[0].split(' ')
            if len(words) != 2:
                continue
            w1, w2 = words
            if not (alpha.match(w1) and alpha.match(w2)):
                continue
            try:
                cnt = int(parts[1])
            except ValueError:
                continue
            per_key.setdefault(w1, []).append((w2, cnt))
    entries = {}
    for w1, pairs in per_key.items():
        pairs.sort(key=lambda x: -x[1])
        entries[w1] = [w for w, _ in pairs[:top_k]]
    print(f"English 2w: {len(per_key)} keys → WBMM (top{top_k}/key)")
    build_wbmm(entries, out_path)

def build_bigram_json(json_path: str, out_path: str):
    """Build WBMM from word_bigram.json {key: [val1, val2, ...]}.

    兩道瘦身,皆由查詢端語義推出:
    - key>4 字永不命中:查詢 prefix 上限 4 字(SuggestionEngine stride 4...2,
      精确二分),長 key 是死重(約15%)。
    - 值未洗即污染:wiki markup 殘渣會原樣插入候選。
    """
    import json
    with open(json_path) as f:
        data = json.load(f)
    entries = {}
    dropped_keys = dropped_vals = 0
    for k, vals in data.items():
        if not _is_clean_key(k) or len(k) > 4:
            dropped_keys += 1
            continue
        clean = [v for v in vals if _is_clean_val(v)]
        dropped_vals += len(vals) - len(clean)
        if clean:
            entries[k] = clean
    aliased = apply_variant_aliases(entries)
    print(f"Bigram JSON: {len(data)} keys → {len(entries)} "
          f"(剪長key {dropped_keys}, 洗值丟 {dropped_vals}, 異體別名 +{aliased})")
    build_wbmm(entries, out_path)

if __name__ == '__main__':
    mode = sys.argv[1]
    if mode == 'news':
        build_news(sys.argv[2], sys.argv[3])
    elif mode == 'prefix':
        min_len = 4
        if '--min-len' in sys.argv:
            min_len = int(sys.argv[sys.argv.index('--min-len') + 1])
        build_prefix(sys.argv[2], sys.argv[3], min_len)
    elif mode == 'bigram_json':
        build_bigram_json(sys.argv[2], sys.argv[3])
    elif mode == 'english_2w':
        build_english_2w(sys.argv[2], sys.argv[3])
    else:
        print(f"Unknown mode: {mode}")
        sys.exit(1)
        sys.exit(1)
