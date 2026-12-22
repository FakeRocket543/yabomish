# AFM ghost 生命週期改造 + CI 遷 Forgejo(0.5.3)

日期:2026-12-23 ・ 分支:main ・ commit:55f0a0d

## 需求與決策

使用者回報兩個 AFM 設計缺陷:

1. **ghost 停留過久**:AFM 送出的句子人不去按就一直在那裡——應設 3-10 秒或不清除
2. **輸入活動應跳掉**:觸發 shift 或「已經開始使用了 345 之類的鍵」時需自行跳掉

關鍵調查發現:Enter/Space 在空組字時**本來就不接受** AFM ghost,數字鍵是唯一鍵盤接受路徑。
經使用者決策(問卷):**數字鍵=內容**,ghost 顯示中按數字跳掉並插入數字本身——
接受路徑僅餘滑鼠點。

## 實作

| 層 | 變更 |
|---|---|
| `Prefs.swift` | `afmDisplayTimeout`(預設 6.0;0=不清除;載入/寫入皆夾限 0-30)三層齊備 |
| `PrefsStore.swift` / `SuggestionTab.swift` | SegmentedRow:不清除/3/6/10 秒,與既有 AFM 控制同型 |
| `+AFM.swift` | `dismissAFMGhost()`(視覺清除,不動快取)+`scheduleAFMGhostDismiss()`(timeout 到點連 re-arm 快取一併殺);顯示點(afmComplete26/afmRearmIfNeeded)設旗標+排程;invalidate 全清 |
| 主檔 `handleWithNewEngine` | 入口 blanket 跳掉:`afmGhostVisible` 時任何按鍵先消 ghost 再走正常流程——數字鍵因此回歸內容本義,不需專屬分支 |
| `engineDidCommit` | commit 時清旗標(滑鼠點接受後不殘留) |

語義一致性:re-arm(退格回空重顯)設計保留——消 ghost 只消視覺,快取保留 30 秒自然生命;
但 timeout 到點視為生命週期結束,連快取一併殺,退格無法復活過期 ghost。

## 驗證

- 三閘全綠:full build ✓ / min build ✓ / **401 passed, 0 failed** ✓
- 雙模組 typecheck 零 error(IM + prefs)
- dev 已裝(0.5.4-dev,binary 02:54),待使用者手測 AFM 實機行為
- 視覺驗證限制:prefs 窗截圖未成功(窗未現於擷取層),UI 為既有 SegmentedRow 同型複用,typecheck 擔保編譯期正確性

## CI 遷移 git.lcn.tw

- m4max 安裝 forgejo-runner v13.3.0(brew),repo-scope 註冊,標籤 `macos`/`macos-arm64`,LaunchAgent 常駐(`tw.lcn.git.forgejo-runner`)
- `.github/workflows/test.yml` → `.forgejo/workflows/test.yml`(runs-on: macos)——全用自家,不再等 gh 排隊
- `run_tests.sh` 改 mktemp,防同 runner 併發撞檔
- **首跑實證:run 25 / job 146180 / 30 秒 / 401 passed, 0 failed**(job log 摘錄)

## 遺留與發現(未處理,按輕重)

1. **git.lcn.tw LFS 物件缺損,且修復被代理擋(HTTP 413)**:hakka ODS 等 387 個 LFS 物件伺服器端缺失——根因已查明:前置反向代理 body 上限約 1MB,`git lfs push --all` 上傳全部 ≥1MB 物件皆 413(Request Entity Too Large)。**這正是物件從未上得了伺服器的原因**——fresh clone 永遠無法還原完整 repo。修法:git.lcn.tw 主機的 nginx/代理 `client_max_body_size` 調大(建議 512m)後再跑 `git lfs push --all origin main`(本機 cache 完整,隨時可補)。
2. **HTTPS clone 慢/卡**:HTTPS 大 pack 傳輸近乎停滯,SSH 同內容 30 秒 8MB/s——runner 的 checkout 首次任務曾受此影響(後續 run 成功)。未改任何網路設定;若再現可考慮 insteadOf SSH rewrite,但會牽動 LFS endpoint 解析,需先驗 LFS 通路(443/33333 皆 403 待查)。
3. ~~deploy-docs.yml Forgejo 噪音~~ **已處理(0cef8e2)**:build/deploy 兩 job 加 `if: github.server_url == 'https://github.com'`——Forgejo 上條件為假整個 skip 不再 failure,GitHub Pages 部署照常。
4. macOS 通知「forgejo-runner 可在背景執行」:系統對 LaunchAgent 的常態提示,無害。
