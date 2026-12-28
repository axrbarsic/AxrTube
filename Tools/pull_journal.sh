#!/bin/zsh
# Забирает журнал приложения из iCloud, а если его там нет, с iPhone (кабель или общий Wi-Fi),
# и показывает сводку. Если рядом стоит версия на Flutter, берёт и её журнал и сравнивает их.
# Только читает: на iPhone ничего не меняется. Приложение не запускается.
#   Tools/pull_journal.sh [дней]        AXR_DEVICE=<id из devicectl> — если телефонов несколько
set -e
cd ${0:a:h}/..
app=$(sed -n 's/^APP_ID *= *//p' AxrTubeApp/Config/Secrets.xcconfig)
[ -n "$app" ] || { echo "Нет APP_ID в Secrets.xcconfig"; exit 2; }
drive=~/Library/Mobile\ Documents/com~apple~CloudDocs
from=
# Папку для копии выбирают на iPhone. Берём ту, где журнал свежее.
copies=($drive/{AxrTube\ Journal,Downloads}/{iPhone,iPad}/*.jsonl.z(Nom))
if (( $#copies )); then
  last=$(stat -f %m $copies[1])
  echo "Журнал из iCloud Drive, последняя запись: $(date -r $last '+%d.%m %H:%M')"
  # Если копия устарела на день, пробуем ещё и сам iPhone.
  (( $(date +%s) - last < 86400 )) && from=$copies[1]:h
fi
to=Tools/.phone/journal
# Версия на Flutter стоит рядом под своим именем: личное, если задано, иначе обычное.
flutter=$(sed -n 's/^FLUTTER_APP_ID *= *//p' AxrTubeFlutter/ios/Flutter/{Signing,Local}.xcconfig 2>/dev/null | tail -1)
flutter=${flutter/'$(APP_ID)'/$app}
list=$(mktemp); trap 'rm -f $list' EXIT
if [ -z "$AXR_DEVICE" ]; then
  xcrun devicectl list devices --timeout 15 --json-output $list >/dev/null 2>&1 || true
  AXR_DEVICE=$(python3 -c '
import json, sys
found = json.load(open(sys.argv[1]))["result"]["devices"]
print(next((d["identifier"] for d in found if d["hardwareProperties"].get("deviceType") == "iPhone"
            and d["connectionProperties"].get("pairingState") == "paired"), ""))' $list 2>/dev/null || true)
fi
fetch() {  # имя приложения, папка внутри него, куда
  mkdir -p $3
  [ -n "$AXR_DEVICE" ] && xcrun devicectl device copy from --device "$AXR_DEVICE" --timeout 60 --domain-type appDataContainer \
    --domain-identifier "$1" --source "Library/Application Support/$2" --destination $3 >/dev/null 2>&1
}
if [ -z "$from" ]; then
  [ -n "$AXR_DEVICE" ] || { echo "iPhone не найден: нужен кабель или общий Wi-Fi"; exit 3; }
  fetch "$app" AxrTube/Journal $to || { echo "Журнал не скопировался: телефон недоступен или журнала ещё нет"; exit 4; }
  echo "Журнал взят прямо с iPhone"
  from=$to
fi
python3 Tools/journal_report.py $from ${1:-1}
if fetch "$flutter" flutter/journal $to-flutter; then
  echo "\n######## Версия на Flutter"
  python3 Tools/journal_report.py $to-flutter ${1:-1}
  # Звуковая часть Flutter-версии ведёт на iPhone свой журнал: прерывания, маршрут звука, кэш.
  if fetch "$flutter" AxrTube/Journal $to-sound; then
    echo "\n######## Звук версии на Flutter"
    python3 Tools/journal_report.py $to-sound ${1:-1}
  fi
  fetch "$flutter" AxrTube/Diagnostics $to-diagnostics || true
  echo "\n######## Flutter против Swift"
  python3 Tools/compare_apps.py $from $to-flutter ${1:-1}
fi
