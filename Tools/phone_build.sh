#!/bin/bash
# Build AxrTube for iPhone from the command line (no Xcode window), install it
# over the existing app on a paired iPhone (USB or Wi-Fi) and launch it.
# Usage: Tools/phone_build.sh            (Debug)
#        AXR_CONFIG=Release Tools/phone_build.sh
#        AXR_DEVICE=<devicectl id> Tools/phone_build.sh
set -euo pipefail
cd "$(dirname "$0")/.."
config=${AXR_CONFIG:-Debug}
step() { printf '\n== %s  %s\n' "$(date '+%H:%M:%S')" "$*"; }

[ -f AxrTubeApp/Config/Secrets.xcconfig ] || { echo "СТОП: нет AxrTubeApp/Config/Secrets.xcconfig, поставилось бы другое приложение с пустыми данными."; exit 2; }

step "Диск"
free_gb=$(df -g / | awk 'NR==2{print $4}')
echo "Свободно: ${free_gb} ГБ"
if [ "${free_gb}" -lt "${AXR_MIN_FREE_GB:-4}" ]; then
  echo "СТОП: меньше ${AXR_MIN_FREE_GB:-4} ГБ свободно, сборку не запускаю."; exit 3
fi

step "Сборка ${config} (без окна Xcode, с пониженным приоритетом)"
jobs=$(( $(sysctl -n hw.ncpu) / 2 )); [ "$jobs" -lt 2 ] && jobs=2
mkdir -p Tools/.phone; buildlog=Tools/.phone/xcodebuild.log
if ! nice -n 15 xcodebuild \
  -workspace AxrTube.xcworkspace -scheme AxrTube -configuration "$config" \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates -jobs "$jobs" \
  build > "$buildlog" 2>&1; then
  grep -E 'error:|BUILD FAILED' "$buildlog" | head -40
  echo "СТОП: сборка не удалась. Полный журнал: $buildlog"; exit 4
fi
grep -E 'BUILD SUCCEEDED' "$buildlog" | tail -1
# Xcode's normal DerivedData is reused: no second copy on a nearly full disk.
exe=$(ls -t "$HOME"/Library/Developer/Xcode/DerivedData/*/Build/Products/"${config}"-iphoneos/AxrTube.app/AxrTube 2>/dev/null | head -1)
app=${exe%/AxrTube}
[ -n "$exe" ] || { echo "СТОП: собранное приложение не найдено."; exit 4; }
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
echo "Готово: $bundle"

step "Поиск iPhone"
json=$(mktemp)
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true
device=${AXR_DEVICE:-}
if [ -z "$device" ]; then
  device=$(/usr/bin/python3 -c '
import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
for x in d.get("result",{}).get("devices",[]):
    hw=x.get("hardwareProperties",{}); cp=x.get("connectionProperties",{})
    if hw.get("platform")=="iOS" and hw.get("deviceType")=="iPhone" and cp.get("pairingState")=="paired" and cp.get("tunnelState")!="unavailable":
        print(x["identifier"]); break
' "$json")
fi
rm -f "$json"
[ -n "$device" ] || { echo "СТОП: iPhone не найден. Разблокируйте его, он должен быть в той же сети Wi-Fi."; exit 5; }
echo "iPhone найден"

step "Установка поверх приложения"
xcrun devicectl device install app --device "$device" "$app" 2>&1 | grep -viE '^\s*$' | tail -3

step "Запуск"
xcrun devicectl device process launch --terminate-existing --device "$device" "$bundle" 2>&1 | tail -2
step "ГОТОВО"
