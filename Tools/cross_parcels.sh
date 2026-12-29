#!/bin/zsh
# Передача файлов между движком Apple и движком Android на этом компьютере: в обе стороны, с обрывом посередине.
# Нужна после любой правки разговора в apple/Courier или android/…/parcel.
set -e
cd "${0:A:h}/../AxrTubeFlutter"
export PARCEL_DESK=$(mktemp -d)
trap 'rm -r "$PARCEL_DESK"' EXIT
mkdir -p "$PARCEL_DESK/Дом/день 1/пусто"
for n in 1 2 3; do head -c 15000000 /dev/urandom > "$PARCEL_DESK/Дом/день 1/$n.bin"; done
for n in {1..400}; do print "файл $n строка текста строка текста" > "$PARCEL_DESK/Дом/$n.txt"; done
head -c 3000000 /dev/zero > "$PARCEL_DESK/Дом/нули.dat"
: > "$PARCEL_DESK/Дом/ничего"
# Сначала собираем обе стороны, иначе одна устанет ждать другую.
(cd apple/Courier && swift build --build-tests >/dev/null)
(cd android && ./gradlew -q :app:compileDebugUnitTestKotlin)
(cd apple/Courier && swift test --skip-build --filter 'CrossTests' > "$PARCEL_DESK/apple.log" 2>&1) & apple=$!
code=0
(cd android && ./gradlew -q :app:testDebugUnitTest --rerun --tests '*CrossTest*') || code=1
wait $apple || { cat "$PARCEL_DESK/apple.log"; code=1; }
[[ $code == 0 ]] || exit 1
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/apple-got/Дом"
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/android-got/Дом"
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/air-apple/Дом"
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/air-android/Дом"
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/short-apple/Дом"
diff -r "$PARCEL_DESK/Дом" "$PARCEL_DESK/short-android/Дом"
echo "Android и Apple понимают друг друга: $(find "$PARCEL_DESK/Дом" -type f | wc -l | tr -d ' ') файлов в обе стороны, после обрыва докачано, по Bluetooth и по прямому Wi-Fi тоже"
