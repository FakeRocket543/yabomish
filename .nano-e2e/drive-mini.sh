#!/bin/bash
PK=/Users/fl/Python/yabomish/tools/postkeys
SEL=/Users/fl/Python/yabomish/tools/select_im
LOG=/tmp/nano-e2e-events.log
HARN=/Users/fl/Python/yabomish/.nano-e2e/NanoE2E.app/Contents/MacOS/NanoE2E
ACQ=/Users/fl/Python/yabomish/.nano-e2e/acquire.sh
pkill -f NanoE2E 2>/dev/null; sleep 0.4; rm -f "$LOG"
"$HARN" & HPID=$!
for i in $(seq 1 10); do sleep 0.7; grep -q "ACTIVE" "$LOG" 2>/dev/null && break; done
"$SEL" com.yabomishim.inputmethod.YabomishIMNano >/dev/null 2>&1
sleep 2.5
"$ACQ" || { echo ABORT; exit 2; }
$PK k0 "--sleep 0.6"   # 探鍵
$PK k53 "--sleep 0.4"  # esc 清
echo "T7"; $PK k12 "--sleep 0.3" k12 "--sleep 0.3" k12 "--sleep 0.3" k12 "--sleep 0.35" k49 "--sleep 0.4" k53 "--sleep 0.3"
echo "T8"; $PK k12 "--sleep 0.3" k12 "--sleep 0.3" k12 "--sleep 0.3" k12 "--sleep 0.3" k12 "--sleep 0.35" k49 "--sleep 0.5"
"$SEL" com.yabomishim.inputmethod.YabomishIM >/dev/null 2>&1
kill $HPID 2>/dev/null
echo done
