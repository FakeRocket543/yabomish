# Typing hot-path benchmark：sound on/off

日期：2026-12-31  
分支：`chore/bench-typing`

## 目的

提供可重複執行的內建 benchmark，量測 `SoundEffectPlayer.playTypewriter` 在按鍵熱路徑上的同步成本，以及預載 `AVAudioEngine` 啟用後的整程序 CPU：

- `tools/bench-typing.swift`：benchmark 本體
- `tools/bench-typing.sh`：編譯 production `SoundEffectPlayer`／`SoundEffectPolicy`／`Prefs` 後執行（不修改真實偏好）

為避免 benchmark 改動 stable 偏好，`SoundEffectPlayer.init` 新增可注入的 enabled／volume provider，預設值仍直接讀 `YabomishPrefs`；正式輸入法行為不變。

## 測試方法

```bash
bash tools/bench-typing.sh
```

- 5000 次 `playTypewriter(keyCode:)` 呼叫，包含字母、標點、空白、退格與換行鍵
- warm up 200 次；計算 mean / p50 / p95 / p99 / max（單位 ms）
- CPU 觀察窗 2 秒：
  - idle：預載完成後不按鍵
  - typing：每 10 ms 呼叫一次（100 keys/s 壓力測試，較一般高速打字更密集）
- sound OFF 使用同一個 player API，但 provider 回傳 disabled，對應正式設定關閉時走到的早期 guard
- 量測範圍是 `handleWithNewEngine` 返回後呼叫 `playTypewriter` 的同步成本與音訊引擎執行緒 CPU；**不含 IMK/XPC/window-server/藍牙輸出延遲**

## 實測結果（本機 2026-12-31）

```text
preload once: 130.7 ms
sound OFF
  playTypewriter latency: mean=0.00002 ms  p50=0.00000  p95=0.00004  p99=0.00004  max=0.00004  (n=5000)
  idle engine CPU: 0.027% of one core
  simulated typing CPU: 0.101% of one core (200 keys / 2.00s)

sound ON
  playTypewriter latency: mean=0.00302 ms  p50=0.00213  p95=0.00613  p99=0.01583  max=0.02679  (n=5000)
  idle engine CPU: 2.390% of one core
  simulated typing CPU: 3.737% of one core (200 keys / 2.00s)

delta ON-OFF: mean=+0.00300 ms  p99=+0.01579 ms
CPU delta ON-OFF: idle=+2.363%  typing=+3.636% of one core
```

## 解讀

- 按鍵同步成本增加平均約 **0.003 ms**、p99 約 **0.016 ms**，遠低於 16 ms frame 預算與一般 100–125 ms 按鍵間隔；不會造成文字輸出明顯變慢。
- `preload` 130.7 ms 只在啟用後首次於背景執行，不在 keyDown 路徑。
- 真正成本是音效引擎常駐：idle 約 **2.39% 單核**；100 keys/s 壓力下約 **3.74%**。這是耗電／熱度成本，不是按鍵延遲；一般打字（約 8–10 keys/s）會接近 idle 值。
- 藍牙音訊輸出延遲會影響「聽到聲音」的同步感，但不會拖慢文字輸出；有線輸出通常數十毫秒內。

## 已知限制

- 此 harness 只量音效熱路徑；完整 IMK `handle`／候選窗 layout 仍需另外用 signpost/Instruments 或 controller harness 量測。
- 尚未加入 CI 效能門檻；數值會隨機器、電源模式、音訊裝置與背景負載變動。
