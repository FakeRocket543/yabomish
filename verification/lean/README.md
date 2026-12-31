# Lean 4 pure-core specification

這不是整支 macOS 輸入法的形式驗證。Lean 這裡只驗證三個無 I/O 的規則模型：

1. `FullWidthInput`：全型數字／字母映射的範圍與非目標字元不變
2. `ClipboardDeliveryPolicy`：自動貼上的完整條件與剪貼簿變更優先序
3. `CommaCommandRunner.authorizedKeyAccount`：`default`／`endpoint/<name>` 授權只會回傳相符 URL 的帳號，任意帳號永不通過

## 邊界

- 模型假設 URL 已經過 `normalizedBaseURL` 正規化，Keychain 讀寫、`ai-endpoints.json` 解析與實際網路請求不在證明範圍。
- 模型假設 `ClipboardDeliveryPolicy` 的秒數以整數秒模型表示（實際是 `TimeInterval`；200 字上限與 1.0 秒門檻的決策規則已涵蓋）。
- 這些證明**不能**證明 Swift binary、InputMethodKit、AppKit、SQLite、Keychain、Translation／Vision 或 OS 行為。
- Swift 端有 `YabomishIM/Tests/test_properties.swift` 做 deterministic property / fuzz 測試，並用差分測試維持與 Lean 模型的一致方向。

## 執行

```shell
./tools/verify-lean.sh
```

或：

```shell
cd verification/lean
lake build
```

toolchain：`leanprover/lean4:v4.37.1`（以 `lean-toolchain` 固定；第一次需要 elan 下載 toolchain）。
