#!/bin/zsh
# Сверяет Flutter с образцом на Swift по экранам: одни шаги, одни ответы YouTube, один размер экрана. iPhone не нужен.
#   Tools/twin/compare.sh [папка]      отчёт с картинками: <папка>/report.html
# На полминуты на Mac появляется окно образца; звука в нём нет.
set -e
cd ${0:a:h}; root=${PWD:h:h}; shots=${${1:-$root/Tools/twin/donor/.work/shots}:a}
export PATH="$HOME/development/flutter/bin:$PATH"
# Прошлые снимки не должны сойти за новые. Пустой путь остановит скрипт.
for system in swift ios android; do mkdir -p "${shots:?}/$system"; rm -f "${shots:?}/$system/"*.(png|jpg|json)(N); done
zsh donor/shoot.sh $shots/swift 2>&1 | grep -E '^\[|error:|стенд' || true
(cd $root/AxrTubeFlutter && TWIN_SHOTS=$shots flutter test --no-pub test/twin_screens_test.dart 2>&1 \
  | grep -E '^\[(ios|android)/|\[E\]|Some tests') || true
python3 texts.py $shots/swift
reader=donor/.work/read_shots
[ $reader -nt read_shots.swift ] || swiftc -O -swift-version 5 -o $reader read_shots.swift
$reader $shots/{swift,ios,android}
python3 report.py --test $shots | tail -1
python3 report.py $shots $shots/report.html
