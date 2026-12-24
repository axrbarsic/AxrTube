#!/bin/zsh
# Забирает журнал приложения с iPhone (кабель или общий Wi-Fi) и показывает сводку.
# Только читает: на iPhone ничего не меняется. Приложение не запускается.
#   Tools/pull_journal.sh [дней]        AXR_DEVICE=<id из devicectl> — если телефонов несколько
set -e
cd ${0:a:h}/..
app=$(sed -n 's/^APP_ID *= *//p' AxrTubeApp/Config/Secrets.xcconfig)
[ -n "$app" ] || { echo "Нет APP_ID в Secrets.xcconfig"; exit 2; }
to=Tools/.phone/journal; mkdir -p $to
list=$(mktemp); trap 'rm -f $list' EXIT
if [ -z "$AXR_DEVICE" ]; then
  xcrun devicectl list devices --timeout 15 --json-output $list >/dev/null 2>&1 || true
  AXR_DEVICE=$(python3 -c '
import json, sys
found = json.load(open(sys.argv[1]))["result"]["devices"]
print(next((d["identifier"] for d in found if d["hardwareProperties"].get("deviceType") == "iPhone"
            and d["connectionProperties"].get("pairingState") == "paired"), ""))' $list 2>/dev/null || true)
fi
[ -n "$AXR_DEVICE" ] || { echo "iPhone не найден: нужен кабель или общий Wi-Fi"; exit 3; }
xcrun devicectl device copy from --device "$AXR_DEVICE" --timeout 60 --domain-type appDataContainer --domain-identifier "$app" \
  --source "Library/Application Support/AxrTube/Journal" --destination $to >/dev/null 2>&1 \
  || { echo "Журнал не скопировался: телефон недоступен или журнала ещё нет"; exit 4; }
python3 Tools/journal_report.py $to ${1:-1}
