#!/bin/bash
# Waits for build requests from Claude: whenever Tools/.phone/request appears,
# runs Tools/phone_build.sh and writes the log to Tools/.phone/last.log.
# It only reacts to that one file and only runs phone_build.sh. Stop with Ctrl+C.
cd "$(dirname "$0")/.."
dir=Tools/.phone; mkdir -p "$dir"
echo "AxrTube: жду запросы на сборку. Окно можно свернуть, остановить Ctrl+C."
while true; do
  if [ -f "$dir/request" ]; then
    rm -f "$dir/request"
    echo "running $(date '+%H:%M:%S')" > "$dir/status"
    echo "$(date '+%H:%M:%S') сборка..."
    if bash Tools/phone_build.sh > "$dir/last.log" 2>&1; then r=ok; else r="fail $?"; fi
    echo "$r $(date '+%H:%M:%S')" > "$dir/status"
    echo "$(date '+%H:%M:%S') итог: $r"
  fi
  sleep 3
done
