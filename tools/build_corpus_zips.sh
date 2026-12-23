#!/bin/bash
# build_corpus_zips.sh — 語料 zip 建置(取代 RELEASE-SOP 手工 zip 步)
# 成因教訓:word_ngram.bin 列在 SOP 清單卻不存在於 Resources 多年,
# 手工 zip 的 "name not matched" 警告沒人看,缺件靜默流入 release。
# 此腳本對缺檔 fail-fast,缺一檔就不出包。
set -euo pipefail

V="${1:?用法: build_corpus_zips.sh <版號,如 0.5.5>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RES="$ROOT/YabomishIM/Resources"
OUT="$ROOT/build"
mkdir -p "$OUT"

LITE_FILES="bigram.bin trigram.bin word_ngram.bin word_news.bin chengyu.bin phrases.bin ner_phrases.bin yoji.bin emoji_char_map.json region_tw.txt region_cn.txt"

missing=0
for f in $LITE_FILES; do
  [ -f "$RES/$f" ] || { echo "✗ 缺檔: Resources/$f" >&2; missing=1; }
done
# full = lite + terms_*.bin;terms 至少要有幾個才算完整
nterms=$(ls "$RES"/terms_*.bin 2>/dev/null | wc -l | tr -d ' ')
[ "$nterms" -ge 30 ] || { echo "✗ terms_*.bin 只有 $nterms 個(預期 ≥30)" >&2; missing=1; }
[ "$missing" = 0 ] || { echo "語料不全,中止——補齊再跑" >&2; exit 1; }

cd "$RES"
rm -f "$OUT/yabomish-corpus-lite-$V.zip" "$OUT/yabomish-corpus-full-$V.zip"
zip -q "$OUT/yabomish-corpus-lite-$V.zip" $LITE_FILES
zip -q "$OUT/yabomish-corpus-full-$V.zip" $LITE_FILES terms_*.bin
cd "$ROOT"

shasum -a 256 "$OUT/yabomish-corpus-lite-$V.zip" "$OUT/yabomish-corpus-full-$V.zip" | tee "$OUT/corpus-hashes.txt"
echo "✓ lite/full zip 於 build/;hash 已寫 corpus-hashes.txt"
echo "下一步: python3 tools/make_corpus_manifest.py --tag v$V --sha256 <lite雜湊> --full-sha256 <full雜湊>"
