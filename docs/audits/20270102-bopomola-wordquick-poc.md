# 2027-01-02 #128 PoC：用善解（BopoMola）字級模型重排 Yabomish 通用未見快拼

> 本輪「試試看」：不改產品程式碼、不 bundle 模型／字表；用公開 BopoMola `SJ-RS` 系列的 `會意 SJ-SR-11-31M`（SJTL0007）在 Yabomish **通用 word quick** 候選上做 offline 實測，全部資料與模型只放 `/tmp` 與 dev 資料目錄，不進 repo。PoC harness：`tools/experiment_wordquick_rerank.py`（測試：`tools/test_experiment_wordquick_rerank.py`）。

## 1. 方法
- **資料／字表**：
  - 字表：dev 實際 `word_quick.tsv`（15 MB，289,231 codes／559,152 words；local only；SHA-256 `5853d8e7…`）。
  - 語料：repo 公開文件 `README.md`、`docs/*.md`、`docs/audits/*.md`（79 檔、393,860 chars；排除 code fence、URL、反引號）。
  - hold-out：以 `<filename>` SHA-256 `% 5 == 0` 切出 20 檔；在這些文件上用 greedy longest-match 找既有 word quick 詞，對同碼 ≥2 候選者取表順序前 8 名（top-k=8）；只保留 gold 在 top-8 的 generic 例（personal 表、CIN 完整碼、快捷碼／snippet／pin 全程不參與）。
  - 抽取：10,118 個詞命中 → 7,659 個 generic 多候選 occurrences → 7,612 個 gold 在 top-8（99.4%）；以 `seed=42` 決定性洗牌取 **N=2,000**。
- **模型**：BopoMola `tinylm.sjtl`，`會意 SJ-SR-11-31M`（SJTL0007、8L/8H/d=512/ctx=64、62 字跨標點前文、K=4、`[BOS]+key+candidate+[EOS]`、int8 per-row；30,927,940 bytes；SHA-256 `b871e095…`）。檔案由官方 release 下載至 `/tmp/yq_models/`，未進 repo；模型授權 CC BY-SA 4.0（程式碼 Apache-2.0）。
- **實作**：PoC harness 以 Python 3.15 + NumPy 實作 SJTL0007 載入／前向（依公開格式與 BopoMola NumPy 參考對照），`key_b` 邊界／62 字前文、候選含 EOS 的 log10 P 總和；**只做模型重排**（未接 Bopo 自己的 n-gram 分數與 tau/delta 完整融合，僅掃模型 top1-vs-top2 margin 作為 gate 近似）。
- **Baseline**：Yabomish word quick 表現有表順序第一名（corpus score 排序）。

## 2. 實測結果（N=2,000，frozen hold-out）
| 指標 | Base（表順序） | 模型（無前文） | 模型（62 字前文） |
|---|---:|---:|---:|
| Top-1 | **80.75%** | 83.50%（+2.75pp） | **91.70%（+10.95pp）** |
| Top-1 相對 base 淨增 | — | +55/2000 | **+191/2000**（gate 0.3） |
| gold 在表前 4 候選 | 96.85% | 96.85% | 96.85% |
| OOV 字比例 | — | 0.214% | 0.214% |
| Python NumPy 每例耗時 | — | 7.81 ms | 50.26 ms |

- **前文 ablation**：有前文 91.70% vs 無前文 83.50%（+8.2pp）；只看前文貢獻是 base 之上 +7.5pp（無前文僅 +2.75pp）。符合「通用快拼需要上下文」假設。
- **Gate（模型 top1-top2 log10 margin 門檻；override 只在模型 top≠base top 且 margin ≥ τ）**：

| τ | override | rescued | harmed | net |
|---:|---:|---:|---:|---:|
| 0.0 | 353 | 271 | 52 | +219 |
| 0.3 | 274 | 225 | 34 | **+191** |
| 0.5 | 247 | 210 | 26 | +184 |
| 1.0 | 175 | 159 | 10 | +149 |
| 1.5 | 142 | 132 | 6 | +126 |
| 2.0 | 99 | 95 | 2 | +93 |

- 無前文 gate τ=0.5：override 135／rescued 84／harmed 33／net +51；有前文在相同 τ 明顯較好（override 247／rescued 210／harmed 26）。
- 例子（實際被模型救回；context_tail 為模型看到的前文）：
  - `njrl`：gold「字元」，base「宋哲元」→ model「字元」（margin 4.221）
  - `dupe`：gold「最低」，base「暴露值」→ model「最低」（margin 3.735）
  - `iubf`：gold「設為」，base「誤以為」→ model「設為」（margin 0.764）
  - `jejq`：gold「掃描」，base「直播」→ model「掃描」（margin 1.969）
  - 反面例：`mitf` gold「門檻」base 正確，model 以 margin 0.273 改成「驗證碼」（gate τ=1.0 可擋掉多數這類 harm）。
- **判讀**：在 Yabomish 自己的 generic word-quick 候選池上，善解公開的 30.56M 字級模型（不吃碼、只看候選字串＋前文）能帶來顯著 Top-1 增益，且前文是主要來源；這是「能做，而且訊號很強」的初步證據。

## 3. 限制與不要過度解讀
- **語料不是獨立真實使用者分佈**：只用 Yabomish repo 文件；同一作者文件風格、markdown 表格/公告文；不是真實初次使用者的通用快拼資料；樣本 2,000 取自 7,612 個抽取例，未重複跨檔切句；需要独立、公開、凍結的 1,500+ 真實／模擬使用案例再確認。
- **只測一個模型、一個領域、一種候選池**：BopoMola 模型在台灣繁體 public 語料訓練（Apache/CC BY-SA），與 Yabomish 的開發文件可能有風格重疊；未測其他模型（水杉/0c/Jueju/Qwen）；未測長詞 4/5 碼（本表實際只有 2–4 字詞；`word_quick.tsv` header lengths=2,3,4；5 碼詞表仍待資料）。
- **Gate 非完整融合**：Bopo 實務用 n-gram 分數 `f=ng+α·ll+learn` 與 τ/δ；本 PoC 只有模型 margin，沒有 base 表分數校準；不同 τ 的 net 仍在 +93 以上，但 harm 需產品級 gate／保護規則。
- **延遲／體積**：NumPy 參考 50ms/例（含 8 候選批次一次前向；無前文 7.8ms），不代表 Swift/C 實作；模型 30.9 MB（未計詞表／快取）；若要 ship 需 Swift/CoreML/C 小推論器、量化與實測 p95；BopoMola 官方原生 Linux 會意重排 p50 約 15ms（見研究報告），但 Yabomish 需要自己的量測。
- **授權**：BopoMola 模型 CC BY-SA 4.0（需署名、ShareAlike），code Apache-2.0；不可直接未經評估就放入 MIT repo 或預設 bundle。也可能改採自行蒸餾/自訓小模型或 metasequoia（Apache-2.0）重評。
- **混合結構／provenance**：本 PoC 只取 generic word quick；尚未把個人表、完整 CIN、快捷碼、snippet、pin 一起進 pipeline，也未實作 #84 `CandidateItem` 內的 `source/answersWholeKey/trustedDictionaryHit` gate。

## 4. 這對 #128 的下一步
- **結論**：不是紙上談兵——**通用未見快拼（generic word quick）用字級 char LM＋前文重排，在這份 PoC 顯示 +10.95pp Top-1 的可行性**；但還不能直接進產品。
- 建議下一階段（依 #128 決策門檻修訂）：
  1. 建立**獨立 frozen 評測集**（至少 1,500–2,000 例，不由同一批 repo 文件抽樣；含真實/模擬 2–5 字通用快拼、不同領域、不同前文長度）；先鎖規格再評一次。
  2. 以 Swift／C（或 CoreML）實作同一 char LM 推論，量 p50/p95/p99、RSS、模型大小；目標 p95 ≤16ms/≤30MB 或依使用者另定。
  3. 加上 #84 provenance gate：只在 Tier 5 generic word quick 且 top-k≥2、非個人表／完整 CIN／快捷碼／snippet／pin 時呼叫；失敗／逾時／OOV／安全輸入退回原表順序。
  4. 評估模型來源與授權：BopoMola CC BY-SA vs metasequoia Apache-2.0（4.25M/24.9M，需自建 Traditional 覆蓋與評測）或自訓蒸餾；不要在預設 bundle 未經決定帶 30MB 模型。
  5. 若以上達標才開產品實作 issue；否則先保留 deterministic baseline（n-gram/cache）並記錄 no-go。

## 5. 重現方式（本機，不進 repo 的資料）
```bash
# 模型：官方 release 下載到 /tmp（CC BY-SA 4.0）
curl -L -o /tmp/yq_models/tinylm.sjtl \
  https://github.com/Nanako0129/BopoMola/releases/download/sj-sr-11-31m/tinylm.sjtl

python3 tools/experiment_wordquick_rerank.py \
  --table "$HOME/Library/Application Support/YabomishDev/word_quick.tsv" \
  --corpus README.md docs docs/audits \
  --model /tmp/yq_models/tinylm.sjtl \
  --sample 2000 --seed 42 --holdout-mod 5 --holdout-rem 0 \
  --out /tmp/poc2000_context.json

# 無前文 ablation：加 --no-context
python3 tools/test_experiment_wordquick_rerank.py -q   # 7 tests
```
- 已加入 `YabomishIM/Tests/run_tests.sh`（預設 `./yabomish.sh test` 會跑 7 個 PoC 測試）。
- 來源／方法學：見 `docs/audits/20270102-wordquick-transformer-research.md`、`docs/audits/20270102-mixed-structure-and-bopomola.md`、BopoMola `/how`、`/paper/zh`、`sj-sr-11-31m` release、`/project-key`。
