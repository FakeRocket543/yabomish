# 2027-01-02 報告：英文 embedding 相似詞／抽換詞面 POC（#94）

## 目的
以 macOS NaturalLanguage framework 做英文 POC，評估能否在 Yabomish 提供「相似詞／抽換詞面」建議。本次只做離線量測與報告，不改輸入流程、不自動改字。

## 重現方式
```bash
xcrun swift tools/en_embedding_poc.swift
```
本機環境：macOS 27.3.1 (26C91)，Swift 編譯目標 macOS 14.0；NaturalLanguage 全程本機，不需要網路。

## 模型可用性
| API | 狀態 | 參數 |
|---|---|---|
| `NLEmbedding.wordEmbedding(for: .english)` | available | vocab **57,171**、dim **300**、revision 1 |
| `NLEmbedding.sentenceEmbedding(for: .english)` | available | dim **512**、revision 1 |
| `NLContextualEmbedding(language: .english)` | available | dim **512**、max tokens **256**、assets=true、20 語言共享模型 |
| `NLTokenizer` / `NLTagger` | available | 英文分詞／詞性標記 |

## 實測結果

### 1. 詞級 neighbors（top 5，原始順序）
| 查詢詞 | top-5 neighbors（POS 以孤立詞 NLTagger 標記；分數越低越近） |
|---|---|
| happy | nice[OtherWord] 0.81、glad[OtherWord] 0.82、wonderful[Interjection] 0.82、thing[Noun] 0.86、miserable[Adjective] 0.87 |
| quick | easy[Adjective] 0.91、quicker[Adverb] 0.92、effortless[Adjective] 0.99、handy[OtherWord] 1.01、glance[Noun] 1.03 |
| big | heck[Interjection] 0.92、happy[Adjective] 0.92、bigger[Adverb] 0.93、buck[Noun] 0.93、ahead[Adverb] 0.95 |
| buy | sell[OtherWord] 0.76、buying[Verb] 0.84、sells[Adverb] 0.84、selling[Verb] 0.86、resell[Noun] 0.88 |
| computer | workstation[Noun] 0.84、mainframe[OtherWord] 0.88、laptop[OtherWord] 0.89、software[Noun] 0.90、computing[Verb] 0.90 |
| house | building[Verb] 0.88、mansion[Adverb] 0.96、senate[Verb] 0.96、brownstone[Noun] 0.98、bungalow[OtherWord] 0.99 |
| car | vehicle[Noun] 0.80、motorcycle[Noun] 0.80、motorbike[OtherWord] 0.85、truck[Noun] 0.86、hummer[OtherWord] 0.87 |
| beautiful | gorgeous[Adjective] 0.71、lovely[Interjection] 0.82、fabulous[Adjective] 0.83、wonderful[Interjection] 0.83、amazing[Verb] 0.84 |
| angry | indignant[Verb] 0.85、anger[OtherWord] 0.87、livid[OtherWord] 0.88、irate[OtherWord] 0.89、angrier[OtherWord] 0.89 |
| food | healthful[Adjective] 0.80、nutritious[Adjective] 0.82、snack[Noun] 0.84、cereal[OtherWord] 0.86、meat[Noun] 0.86 |

- 人工 curated 標記：50 個 top-5 結果中，good synonym **11（22%）**、bad（反義／相關但不可替換／詞形）**13（26%）**、未分類 **26（52%）**。
- 詞對 distance 平均：GOOD **0.963**、BAD **1.016**，區隔很差；例：`buy~purchase 0.891` vs `buy~sell 0.759`（反義更近）、`happy~glad 0.819` vs `happy~miserable 0.869`。
- 結論：word neighbors **只適合當候選池**，不可直接當同義詞或自動替換；反義、相關詞、詞形變化（quicker/buying/sells）很多。
- NLTagger 對孤立詞的 POS 判斷不穩（`big`→Interjection、`sell`→OtherWord、`building`→Verb、`happy`→Adjective 但 `glad`→OtherWord），用孤立詞 POS 過濾會把有效同義詞濾掉（happy→只剩 miserable）；需在句子上標記或依賴其他詞庫。

### 2. 句子層相似度（sentenceEmbedding，距離 0..2，越低越近）
- GOOD 替代：`I love apples`~`I like apples` **0.664**；`The computer is fast`~`The laptop is fast` **0.411**、~`workstation` **0.438**；`He is happy`~`He is glad` **0.774**；`send me the file`~`document` **0.353**；`big house`~`large house` **0.353**；`car is quick`~`fast` **0.554**。
- BAD 替代：`I love apples`~`I hate bananas` **0.997**；`computer is fast`~`The food is fast` **0.697**；`He is happy`~`He is miserable` **0.879**；`send me the file`~`delete the file` **0.651**；`big house`~`sold a small house` **0.787**；`This car is quick`~`This car is slow` **0.554**。
- GOOD 平均 **0.507**（0.353–0.774）；BAD 平均 **0.761**（0.554–0.997），但**重疊**：GOOD `happy~glad 0.774` 比 BAD `file~delete 0.651` 還遠；BAD `car quick~slow 0.554` 與 GOOD `car quick~fast 0.554` 相同。
- Threshold sweep：門檻 0.45–0.55 時 GOOD 接受 4/7、BAD 0/6；0.60–0.65 時 GOOD 5/7、BAD 1/6；0.70 時 BAD 3/6。**沒有單一門檻可同時保住召回與安全。**

### 3. Contextual embedding（.english，mean-pooled 句向量 cosine，越高越近）
- GOOD：`computer~laptop` 0.968、`I love~like apples` 0.983、`file~document` 0.984。
- BAD：`computer~food` 0.947、`I love~hate` 0.884、`file~delete` 0.892、`happy~miserable` 0.958。
- 這 7 組樣本分離較好（GOOD ≥0.968 vs BAD ≤0.958，但差距窄，亦可能受句子結構影響）；需更大資料集驗證。
- 成本：7 句對（14 次 embedding）約 **0.594s**（約 42ms/embedding）；不適合逐鍵即時，只能背景／快取；且需要 `hasAvailableAssets` 檢查與 fallback。

### 4. 效能
- word neighbors：10 個查詢詞、50 個結果 **4.98 ms**（很快，可即時背景查詢）。
- sentence distance：3 對 **11.81 ms**（~4ms/對，可做少量候選驗證）。
- contextual：較重（見上），只能有限候選或快取。

## 可行性判斷
**概念可行，但只能做成「抽換建議」而非自動改寫，且不能只靠單一 embedding 分數決定。**

建議未來若做 UI，採以下護欄：
1. 使用者主動觸發（選取文字／右鍵／建議卡），不在每次按鍵呼叫。
2. Word embedding top-K 僅當候選池（快），先過濾：本機詞庫／字典（避免 OOV）、詞形／詞幹（避免 buying/sells/比較級）、反義與不可替換清單；POS 需在完整句子上下文標記，不可只在孤立詞上判斷。
3. Sentence embedding 當排序／軟性門檻（非硬性 accept/reject）：已知 `car is quick~slow 0.554` 與 `~fast 0.554` 無法區分反義。
4. 可選用 contextual embedding 做 sentence-level 重排（較準但昂貴，需 assets/fallback、背景快取）；或接 AFM 校訂（#90）做第二意見。
5. 永遠由使用者明確選取才替換；保留原文、顯示信心／來源；快取、背景佇列、不阻塞輸入、不上傳。
6. 若要進 UI，先擴大 benchmark（至少 100+ 英文句對、涵蓋反義／詞形／搭配／專有名詞），再開實作 issue。

## 產出
- POC 腳本：`tools/en_embedding_poc.swift`（可重跑，輸出本報告數據）
- 本報告：`docs/audits/20270102-english-embedding-substitution-poc.md`
- 相關：#93（抽換詞面一般研究）、#94（本 POC）、#90（AFM 校訂）、#84（候選排序）
