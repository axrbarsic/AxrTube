#!/bin/sh
# Системные функции приложение берёт только у системы. MobileVLCKit несёт их старые копии под теми же именами, и если
# компоновщик выберет копию, сломается всё, что ею пользуется. Из плеера годятся только его собственные классы.
app=$1
[ -f "$app" ] || { echo "error: нет файла $app"; exit 1; }
# Отладочная сборка держит код в отдельной библиотеке рядом.
for file in "$app" "$app.debug.dylib"; do
  [ -f "$file" ] || continue
  alien=$(xcrun nm -m "$file" | grep 'from MobileVLCKit' | grep -vE '_OBJC_[A-Z_]+\$_VLC|external _VLC' || true)
  [ -z "$alien" ] || { echo "error: чужие системные функции из MobileVLCKit: $alien"; exit 1; }
done
