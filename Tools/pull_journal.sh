#!/bin/zsh
# Забирает журнал приложения из iCloud, а если его там нет, с iPhone (кабель или общий Wi-Fi),
# и показывает сводку.
# Только читает: на iPhone ничего не меняется. Приложение не запускается.
#   Tools/pull_journal.sh [дней]        AXR_DEVICE=<id из devicectl> — если телефонов несколько
set -e
cd ${0:a:h}/..
app=$(sed -n 's/^APP_ID *= *//p' AxrTubeApp/Config/Secrets.xcconfig)
[ -n "$app" ] || { echo "Нет APP_ID в Secrets.xcconfig"; exit 2; }
drive=~/Library/Mobile\ Documents/com~apple~CloudDocs
# Папку для копии выбирают на iPhone. Берём ту, где журнал свежее.
copies=($drive/{AxrTube\ Journal,Downloads}/{iPhone,iPad}/*.jsonl.z(Nom))
if (( $#copies )); then
  last=$(stat -f %m $copies[1])
  echo "Журнал из iCloud Drive, последняя запись: $(date -r $last '+%d.%m %H:%M')"
  # Если копия устарела на день, пробуем ещё и сам iPhone.
  if (( $(date +%s) - last < 86400 )); then exec python3 Tools/journal_report.py $copies[1]:h ${1:-1}; fi
fi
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
echo "Журнал взят прямо с iPhone"
python3 Tools/journal_report.py $to ${1:-1}
