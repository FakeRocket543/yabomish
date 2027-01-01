# 2027-01-02 報告：AFM 工具呼叫／macOS 本體能力 POC（#102）

## 目的
驗證 FoundationModels（AFM）能否在 Yabomish 中驅動 macOS 能力：計算、行事曆、通知鬧鐘、天氣。POC 腳本：`tools/afm_system_tools_poc.swift`。

## 重現方式
```bash
xcrun swiftc -parse-as-library -target arm64-apple-macos26.0 \
  tools/afm_system_tools_poc.swift -o /tmp/afm_poc
/tmp/afm_poc
```

## 本機實測（macOS 27.3.1，2027-01-02）
實測輸出：
```
EventKit event auth status: 0
EventKit reminder auth status: 0
CoreLocation services enabled: true
UserNotifications: requires app bundle (UNUserNotificationCenter unavailable in bare CLI)
AFM availability: available
TOOL_CALLED calculate 2+2*3
AFM response: The result is 8.
WeatherKit framework imported
```

- **FoundationModels `Tool` 呼叫成功**：`SystemLanguageModel.default.availability = available`；宣告 `@Generable CalcArgs`＋`CalculatorTool: Tool`，以 `LanguageModelSession(tools:)` 問「Compute 2+2*3 using calculate tool」；模型確實呼叫本地 `calculate("2+2*3")`（`TOOL_CALLED`）並回覆答案 8。
- **EventKit**：`EKEventStore.authorizationStatus` 事件／提醒皆 `.notDetermined`（0，尚未要求權限；不會在 POC 觸發 TCC prompt）。
- **CoreLocation**：本機定位服務已啟用（true）；實際要求位置需 App bundle＋TCC。
- **UserNotifications**：bare CLI 無 main bundle，`UNUserNotificationCenter.current()` 會拋 `bundleProxyForCurrentProcess is nil`；正式 Yabomish app bundle 可及，需通知權限。
- **WeatherKit**：framework 可 import；正式查詢需 WeatherKit entitlement＋網路／開發者憑證；或改走自訂天氣 API。
- **Clock alarm**：macOS 有 Clock.app 但無公開 alarm API；EventKit `EKAlarm` 僅行事曆事件提醒。

## 可行性矩陣
| 能力 | AFM 可驅動？ | 實作方式與限制 |
|---|---|---|
| 計算 | ✅ 可（已驗證 tool call） | AFM 解析參數，實際運算由本機 deterministic evaluator（POC 用 NSExpression；正式版應改 safe parser，避免格式字串注入） |
| 行事曆 | ✅ 可（API 存在，需權限） | EventKit `requestFullAccessToEvents`／寫入事件＋`EKAlarm`；Info.plist usage description、TCC、草稿確認；非 Clock alarm |
| 提醒事項 | ✅ 可 | EventKit reminders（TCC） |
| 鬧鐘 | ⚠️ 非系統 Clock | 用 `UserNotifications` 排程本地通知／提示音（需 app bundle＋通知權限）；或使用者預先建立的 Shortcuts（`/usr/bin/shortcuts` 存在）；不建議 UI 自動化 Clock |
| 天氣 | ⚠️ 需網路／權限 | WeatherKit（entitlement）或自訂 API；CoreLocation 權限；AFM 只轉 `get_weather(location)` 參數，實際查詢由宿主 |
| Siri／系統 App | ❌ 不可直接 | AFM 非 OS 級代理；只能呼叫宿主提供的 tools；App Intents／Shortcuts 為系統編排層 |

## 正式整合建議
1. 獨立 opt-in `AFMSystemToolsCoordinator`（macOS 26+，`availability` 不可用 fallback；與現有 AFM 停頓補全分離、預設關）。
2. Tool 白名單：`calculate`、`create_calendar_event`（含 alarmMinutesBefore）、`schedule_local_notification`、`get_weather`、可選 `run_shortcut(name)`（僅使用者白名單）。
3. 所有副作用 tool：顯示解析參數＋草稿 → 使用者確認（可選指紋／密碼授權）→ 執行；TCC just-in-time；deny 預設；不提供任意 shell／AppleScript／檔寫入。
4. 工具失敗／無權限／無網路時回傳結構化錯誤給模型修正，禁止模型虛構天氣／行程已建立；本機 audit log；成本／時間限制。
5. 通知需要正式 app bundle；CLI POC 的 UN 限制不代表 app 內不可用。

## 結論
- **AFM 能驅動 macOS 能力，但透過「宿主提供的 Tool」，不是直接控制系統 App**。計算已在本機驗證 tool call 成功；行事曆／提醒／通知／天氣需 TCC／bundle／entitlement／網路，正式整合仍需 App 內 e2e 與安全審查。
- 相關 issue：#102（本 POC）、#90（AFM 校訂）、#84（候選排序）。
