# AFM 續寫語言判定：NLLanguageRecognizer POC 評估（issue #56）

日期：2026-12-29

## 範圍與現況

- 現行 heuristic：`AFMLanguage.targetEnglish(inputModeEnglish:context:)`（`YabomishIM/Sources/Shared/AFMLanguage.swift`）——英文模式一律英文；中文模式只看語境「最後一個 `isLetter` 是否 ASCII」。
- 呼叫點：`YabomishInputController+AFM.swift:92-93`，傳入 `String(context.suffix(64))`。
- 本次只新增評估用 POC 純函式 `AFMLanguage.targetEnglishPOC(inputModeEnglish:context:dominantLanguage:confidence:secondLanguage:secondConfidence:)`，**未接入 controller**，`targetEnglish` 行為與現有 runtime 完全不變。
- 依賴：僅 Foundation（POC 純函式吃主語言與信心值）；probe 端使用系統 NaturalLanguage `NLLanguageRecognizer`，無第三方套件、不連網。

## POC 規則

`AFMLanguage.targetEnglishPOC(inputModeEnglish:context:dominantLanguage:confidence:secondLanguage:secondConfidence:)`，門檻 `nlConfidenceThreshold = 0.8`：

1. 英文模式 → 英文（與現行一致）。
2. 中英混排（`containsCJK(context)` 且含 ASCII 字母）→ fallback 現行 heuristic。
3. dominant 為 `zh-Hant`／`zh-Hans`：若第二順位為另一中文變體，合併兩者信心（上限 1.0）；語境含 CJK 且合併信心 ≥ 0.8 → 中文，否則 fallback。
4. dominant 為 `en`：信心 ≥ 0.8、語境無 CJK 且至少含一個 ASCII 字母 → 英文，否則 fallback。
5. 無 dominant／信心非有限值／未知語言／其他情況 → fallback 現行 heuristic。

## Probe 方法

- 環境：Apple Swift 6.4.4，arm64-apple-macosx27.3.0（macOS 27 SDK）。
- 每個語境取 `suffix(64)`（與呼叫點一致）後餵入 `NLLanguageRecognizer`，記錄 `dominantLanguage`、top-3 hypotheses 及信心；再比較 heuristic 與 POC 結果。
- 下表 36 筆皆為實測值（非合成）；英文模式與合成分支另有單元測試覆蓋。

## 評測表

| 語境（≤64 字） | Heuristic | NL dominant／信心（top-3） | POC | 判定路徑／verdict |
|---|---|---|---|---|
| `你好 hello` | 英文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 英文 | 混排 fallback；一致 |
| `hello 你好` | 中文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 中文 | 混排 fallback；一致 |
| `你好` | 中文 | zh-Hant 0.804（zh-Hant 0.804, zh-Hans 0.196, ja 0.000） | 中文 | zh 合併信心 1.000；一致 |
| `你好嗎` | 中文 | zh-Hant 1.000（zh-Hant 1.000, ja 0.000, zh-Hans 0.000） | 中文 | zh 高信心；一致 |
| `你` | 中文 | zh-Hant 0.924（zh-Hant 0.924, zh-Hans 0.076, ja 0.000） | 中文 | zh 合併信心 1.000；一致 |
| `hello` | 英文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 英文 | 低信心 fallback；一致 |
| `Hello world` | 英文 | en 0.308（en 0.308, id 0.105, hu 0.079） | 英文 | 低信心 fallback；一致 |
| `NaturalLanguage may add latency and subtle language drift.` | 英文 | en 0.990（en 0.990, nl 0.006, id 0.002） | 英文 | en 高信心；一致 |
| `我們今天要討論的主題是如何在保持效能的同時，改善輸入法的語言判斷邏輯，並且確保不確定時退回原本的行為。` | 中文 | zh-Hant 0.997（zh-Hant 0.997, ja 0.003, zh-Hans 0.000） | 中文 | zh 高信心；一致 |
| `這個 API response 很慢` | 中文 | id 0.394（id 0.394, en 0.357, it 0.065） | 中文 | 混排 fallback（NL 無 zh）；一致 |
| `請幫我 review 這個 PR，重點看 API response 的處理邏輯是否正確。` | 中文 | id 0.506（id 0.506, en 0.400, nb 0.022） | 中文 | 混排 fallback（NL 誤判 id）；一致 |
| `我們今天用 Swift 寫了一個 NaturalLanguage 的評估腳本，結果還算穩定。` | 中文 | zh-Hant 1.000（zh-Hant 1.000, ja 0.000, zh-Hans 0.000） | 中文 | 混排 fallback；一致 |
| `這是一個測試，包含 English words 和中文 mixed 在一起，最後以英文 ending.` | 英文 | en 0.949（en 0.949, nb 0.015, da 0.005） | 英文 | 混排 fallback；一致 |
| `hello 123` | 英文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 英文 | 低信心 fallback；一致 |
| `hello 😀` | 英文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 英文 | 低信心 fallback；一致 |
| `hello？！` | 英文 | en 0.133（en 0.133, nl 0.107, id 0.101） | 英文 | 低信心 fallback；一致 |
| `你好 123` | 中文 | zh-Hant 0.804（zh-Hant 0.804, zh-Hans 0.196, ja 0.000） | 中文 | zh 合併信心 1.000；一致 |
| `123。` | 中文 | ja 0.735（ja 0.735, zh-Hans 0.140, zh-Hant 0.124） | 中文 | 非中英主語言 fallback；一致 |
| `😀🎉` | 中文 | nil 0.000（無 hypotheses） | 中文 | 無 dominant fallback；一致 |
| `（API）` | 英文 | id 0.267（id 0.267, en 0.164, tr 0.163） | 英文 | 未知主語言 fallback；一致 |
| `請參考（API）` | 英文 | zh-Hant 1.000（zh-Hant 1.000, ja 0.000, zh-Hans 0.000） | 英文 | 混排 fallback（NL 會翻成中文，已擋）；一致 |
| `請參考 API（e.g.）` | 英文 | en 0.611（en 0.611, it 0.140, pl 0.041） | 英文 | 混排＋低信心 fallback；一致 |
| `call the function (e.g.)` | 英文 | en 0.934（en 0.934, pt 0.016, it 0.014） | 英文 | en 高信心；一致 |
| `https://example.com/api/v1/users?id=42` | 英文 | en 0.671（en 0.671, pt 0.077, pl 0.059） | 英文 | 低信心 fallback；一致 |
| `打開 https://example.com/foo` | 英文 | en 0.744（en 0.744, nl 0.076, pt 0.039） | 英文 | 混排 fallback；一致 |
| `func fetchUser(id: Int) -> User` | 英文 | es 0.496（es 0.496, pt 0.149, pl 0.127） | 英文 | 非 en 主語言 fallback；一致 |
| `let x = 123` | 英文 | cs 0.210（cs 0.210, tr 0.163, en 0.140） | 英文 | 未知主語言 fallback；一致 |
| `user_id=123` | 英文 | id 0.721（id 0.721, pl 0.069, pt 0.048） | 英文 | 未知主語言 fallback；一致 |
| `404 找不到` | 中文 | zh-Hant 0.639（zh-Hant 0.639, zh-Hans 0.361, ja 0.000） | 中文 | zh 合併信心 1.000；一致 |
| `hello résumé` | 中文 | fr 0.853（fr 0.853, hu 0.037, es 0.033） | 中文 | 非 en 主語言 fallback；一致 |
| `The café is open` | 英文 | en 0.805（en 0.805, nl 0.132, hu 0.013） | 英文 | en 高信心；一致 |
| `使用 SwiftUI 開發` | 中文 | id 0.291（id 0.291, ro 0.095, en 0.088） | 中文 | 混排 fallback；一致 |
| `中文混 English` | 英文 | en 0.196（en 0.196, fi 0.113, sv 0.088） | 英文 | 混排 fallback；一致 |
| `English 混 中文` | 中文 | en 0.196（en 0.196, fi 0.113, sv 0.088） | 中文 | 混排 fallback；一致 |
| `response 很慢` | 中文 | en 0.457（en 0.457, id 0.128, nb 0.106） | 中文 | 混排 fallback；一致 |
| `很慢 response` | 英文 | en 0.457（en 0.457, id 0.128, nb 0.106） | 英文 | 混排 fallback；一致 |

## 改善／惡化

- **改善：0／36。** 保守 fallback 下 POC 與 heuristic 在全部實測語境結果相同；純中文與高信心純英文本已由「最後一個字母」判對，NL 沒有帶來可觀察的改善。
- **惡化：0／36。** 混排優先 fallback，擋住兩個高風險誤判：
  - `請參考（API）`：NL dominant `zh-Hant 1.000`，若直接採用會把 heuristic 的英文改成中文；POC 因混排 fallback 維持英文。
  - `這個 API response 很慢`／`請幫我 review 這個 PR…`：NL 判成 `id 0.394／0.506`（en 第二），完全沒有 zh；POC 因混排 fallback 維持 heuristic 的中文。
- **NL 本身觀察：**
  - 中文辨識很穩：`你` 單字 0.924、`你好` 0.804（簡繁合併 1.000）、長句 0.997–1.000。
  - 英文只在長句可靠：`Hello world` 0.308、`hello` 0.133、URL 0.671、identifier 被誤判 `id`／`cs`／`es`／`fr`；短英文普遍低信心。
  - 晶晶體與短語境是 NL 的弱點：`因為「主語言＋信心門檻」很容易被錯的 dominant 帶走，所以混排 fallback 是必要條件，但也因此讓 NL 幾乎沒有決策空間。
- **唯一可觀察的決策差異在合成訊號**：非 CJK 語境、有 ASCII 字母、NL `en` ≥ 0.8、但最後字母是非 ASCII 拉丁字母（如 `hello café` 餵入合成 `en 0.900`）會由 heuristic 中文轉英文；實測 `hello résumé` dominant `fr 0.853`，POC 走 fallback，未出現差異。

## 測試結果

`bash YabomishIM/Tests/run_tests.sh`：

- Swift 測試 harness：**713 passed, 0 failed**（其中 POC 相關 105 assertions：33 筆 table-driven 決策、12 語境 × 5 種低信心／混排／未知訊號 fallback 等價 60 筆、12 筆英文模式一律英文）。
- 設定 CLI 測試（`tools/test_yabomishctl.py`）：**19 tests, OK**。
- 腳本 exit code：0。

## 建議

**Wontfix（關閉 issue，保留現行 heuristic）。**

理由：

1. 在「不確定就 fallback、混排就 fallback」的安全前提下，36 筆實測語境 POC 與現行 heuristic **完全一致**（0 改善、0 惡化），NL 對判定結果沒有貢獻。
2. 只要移除混排 fallback 或放寬信心門檻，就會立刻引入已知回歸：`請參考（API）`（NL 高信心判 zh，heuristic 英文）以及 `這個 API response 很慢`／晶晶體長句（NL 判 id／en、沒有 zh）。
3. 引入 NaturalLanguage 會增加每次 AFM 語境評估的框架依賴與延遲，且結果隨 OS 語言模型版本變動，對「寧可不顯示，也不顯示錯語言」的護欄沒有淨好處；AFM 目前也預設關閉。
4. POC 純函式與 table-driven 測試保留作為未來評估基準（尚可作為 synthetic 分支參考）；**不接入 controller、不加 runtime NL 呼叫**。若未來真有人想蒐集現場資料，最多只能以 debug log 記錄 POC 決策（不影響 `english`），不建議以 NL 作為唯一判定來源。
