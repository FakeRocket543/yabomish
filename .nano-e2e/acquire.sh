#!/bin/bash
# 強力重奪:反覆 open -a 最多 12 秒
FRONT=/tmp/nano-e2e/front
for try in 1 2 3 4 5 6; do
  open -a /Users/fl/Python/yabomish/.nano-e2e/NanoE2E.app 2>/dev/null
  for i in 1 2 3 4; do
    sleep 0.5
    [ "$("$FRONT" 2>/dev/null)" = "NanoE2E" ] && exit 0
  done
done
exit 1
