#!/bin/bash
# NanoE2E 無人值守 live 矩陣。安全閘:每批注鍵前驗 frontmost==NanoE2E。
PK=/Users/fl/Python/yabomish/tools/postkeys
SEL=/Users/fl/Python/yabomish/tools/select_im
FRONT=/tmp/nano-e2e/front
LOG=/tmp/nano-e2e-events.log
HARN=/Users/fl/Python/yabomish/.nano-e2e/NanoE2E.app/Contents/MacOS/NanoE2E

echo "T0|setup"
pkill -f NanoE2E 2>/dev/null; sleep 0.4; rm -f "$LOG"
"$HARN" & HPID=$!
ACT=0
for i in $(seq 1 10); do
  sleep 0.7
  grep -q "ACTIVE" "$LOG" 2>/dev/null && { ACT=1; break; }
done
[ "$ACT" = 1 ] || { echo "FATAL|no-active"; kill $HPID 2>/dev/null; exit 1; }
echo "T0|active-ok"

# nano 選取 + IM 啟動 + 字表載入
"$SEL" com.yabomishim.inputmethod.YabomishIMNano >/dev/null 2>&1
sleep 2.5
ps aux | grep -q "[Y]abomishNano" && echo "T0|nano-process-alive" || echo "T0|nano-process-MISSING"

gate() {
  /Users/fl/Python/yabomish/.nano-e2e/acquire.sh || { echo "ABORT|focus-unrecoverable"; exit 2; }
}

mark() { echo "TEST|$1"; sleep 0.4; }

# T1: a+space -> 對(issue #28 核心:候選存在時 space 上中文)
gate; mark T1; $PK k0 --sleep 0.35 k49 --sleep 0.4
# T2: aa+space -> 寸
gate; mark T2; $PK k0 --sleep 0.3 k0 --sleep 0.35 k49 --sleep 0.4
# T3: aa+digit1(k18) -> 丶 (selkey 0123456789, '1'=index1)
gate; mark T3; $PK k0 --sleep 0.3 k0 --sleep 0.35 k18 --sleep 0.4
# T4: aaa+space -> 鑫
gate; mark T4; $PK k0 --sleep 0.3 k0 --sleep 0.3 k0 --sleep 0.35 k49 --sleep 0.4
# T5: aa+esc -> 無輸出;然後 a+space 驗證狀態乾淨 -> 對
gate; mark T5; $PK k0 --sleep 0.3 k0 --sleep 0.35 k53 --sleep 0.4
# T6: aaa+backspace+space -> aa 候選 -> 寸
gate; mark T6; $PK k0 --sleep 0.3 k0 --sleep 0.3 k0 --sleep 0.35 k51 --sleep 0.35 k49 --sleep 0.4
# T7: qqqq+space -> 無候選嗶聲,無輸出;esc 清
gate; mark T7; $PK k12 --sleep 0.3 k12 --sleep 0.3 k12 --sleep 0.3 k12 --sleep 0.35 k49 --sleep 0.4
gate; $PK k53 --sleep 0.3
# T8: 溢出 qqqqq -> 第5鍵嗶聲重起組字 q;space -> 高
gate; mark T8; $PK k12 --sleep 0.3 k12 --sleep 0.3 k12 --sleep 0.3 k12 --sleep 0.3 k12 --sleep 0.35 k49 --sleep 0.4
# T9: shift 暫時英文 -> INSERT "A" 無組字
gate; mark T9; $PK d56 --sleep 0.15 k0:shift --sleep 0.2 u56 --sleep 0.4
# T10: aa+enter -> 寸
gate; mark T10; $PK k0 --sleep 0.3 k0 --sleep 0.35 k36 --sleep 0.4

# 收尾:還原 stable,殺 harness
"$SEL" com.yabomishim.inputmethod.YabomishIM >/dev/null 2>&1
kill $HPID 2>/dev/null
echo "T0|restored-done"
