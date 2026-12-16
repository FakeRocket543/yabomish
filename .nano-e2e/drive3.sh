#!/bin/bash
# v3: 先 focus 後選取,探鍵驗證 IM 附著才跑矩陣
PK=/Users/fl/Python/yabomish/tools/postkeys
SEL=/Users/fl/Python/yabomish/tools/select_im
FRONT=/tmp/nano-e2e/front
LOG=/tmp/nano-e2e-events.log
HARN=/Users/fl/Python/yabomish/.nano-e2e/NanoE2E.app/Contents/MacOS/NanoE2E
ACQ=/Users/fl/Python/yabomish/.nano-e2e/acquire.sh

pkill -f NanoE2E 2>/dev/null; sleep 0.4; rm -f "$LOG"
"$HARN" & HPID=$!
ACT=0
for i in $(seq 1 10); do sleep 0.7; grep -q "ACTIVE" "$LOG" 2>/dev/null && { ACT=1; break; }; done
[ "$ACT" = 1 ] || { echo "FATAL|no-active"; kill $HPID 2>/dev/null; exit 1; }
echo "T0|active-ok countdown-8s"; sleep 8

# 關鍵時序:focus 在位時選取 nano -> 套用進 NanoE2E 的上下文
"$SEL" com.yabomishim.inputmethod.YabomishIMNano >/dev/null 2>&1
sleep 2.2

gate() { "$ACQ" || { echo "ABORT|focus-unrecoverable"; kill $HPID 2>/dev/null; "$SEL" com.yabomishim.inputmethod.YabomishIM >/dev/null 2>&1; exit 2; }; }

# 探鍵:打 a,0.6s 內要有 MARKED = IM 附著;否則重選再試一次
probe_attach() {
  local before=$(grep -c "MARKED" "$LOG" 2>/dev/null)
  $PK k0 "--sleep 0.6"
  local after=$(grep -c "MARKED" "$LOG" 2>/dev/null)
  [ "$after" -gt "$before" ]
}
gate
if ! probe_attach; then
  echo "T0|probe1-no-im, reselecting"
  "$SEL" com.yabomishim.inputmethod.YabomishIMNano >/dev/null 2>&1; sleep 2
  gate
  probe_attach || { echo "FATAL|im-never-attached"; kill $HPID 2>/dev/null; "$SEL" com.yabomishim.inputmethod.YabomishIM >/dev/null 2>&1; exit 3; }
fi
# 清掉探鍵的組字
$PK k53 "--sleep 0.3"
echo "T0|im-attached"

mark() { echo "TEST|$1"; }
# T1: a+space -> 對
gate; mark T1; $PK k0 "--sleep 0.3" k49 "--sleep 0.4"
# T2: aa+space -> 寸
gate; mark T2; $PK k0 "--sleep 0.25" k0 "--sleep 0.3" k49 "--sleep 0.4"
# T3: aa+digit1 -> 丶
gate; mark T3; $PK k0 "--sleep 0.25" k0 "--sleep 0.3" k18 "--sleep 0.4"
# T4: aaa+space -> 鑫
gate; mark T4; $PK k0 "--sleep 0.25" k0 "--sleep 0.25" k0 "--sleep 0.3" k49 "--sleep 0.4"
# T5: aa+esc -> 無輸出
gate; mark T5; $PK k0 "--sleep 0.25" k0 "--sleep 0.3" k53 "--sleep 0.4"
# T6: aaa+backspace+space -> 寸
gate; mark T6; $PK k0 "--sleep 0.25" k0 "--sleep 0.25" k0 "--sleep 0.3" k51 "--sleep 0.3" k49 "--sleep 0.4"
# T7: qqqq+space -> 嗶聲無輸出;esc 清
gate; mark T7; $PK k12 "--sleep 0.25" k12 "--sleep 0.25" k12 "--sleep 0.25" k12 "--sleep 0.3" k49 "--sleep 0.35" k53 "--sleep 0.3"
# T8: qqqqq 溢出重起 + space -> 高
gate; mark T8; $PK k12 "--sleep 0.25" k12 "--sleep 0.25" k12 "--sleep 0.25" k12 "--sleep 0.25" k12 "--sleep 0.3" k49 "--sleep 0.4"
# T9: shift 暫時英文 -> "A"
gate; mark T9; $PK d56 "--sleep 0.15" k0:shift "--sleep 0.2" u56 "--sleep 0.35"
# T10: aa+enter -> 寸
gate; mark T10; $PK k0 "--sleep 0.25" k0 "--sleep 0.3" k36 "--sleep 0.4"

"$SEL" com.yabomishim.inputmethod.YabomishIM >/dev/null 2>&1
kill $HPID 2>/dev/null
echo "T0|restored-done"
echo "---cin-load-proof:"
log show --last 4m --predicate 'process == "YabomishNano"' 2>/dev/null | grep -i "loaded" | tail -2
