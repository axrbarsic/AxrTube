#!/bin/zsh
# Собирает AxrTube для Mac вместе с движком торрентов rqbit (Apache-2.0) и ставит в «Программы» по ключу install.
set -e
cd "${0:A:h}/../AxrTubeFlutter"
version=9.1.0 sum=de978a3ddd9732181745a76d054faccd4df3e3caaae98e487292fea6637f1f73
tool=build/tools/rqbit-$version
if [[ ! -f $tool ]]; then
  mkdir -p build/tools
  curl -fL --silent --show-error -o $tool.part "https://github.com/ikatson/rqbit/releases/download/v$version/rqbit-osx-universal"
  mv $tool.part $tool
fi
[[ $(shasum -a 256 $tool | cut -d' ' -f1) == $sum ]] || { echo "rqbit повреждён: удалите $tool"; exit 1; }
# Папку сборки задаёт общая настройка Flutter, поэтому путь берём из его ответа.
log=$(flutter build macos --release -t lib/main_mac.dart </dev/null 2>&1) || { echo "$log"; exit 1; }
app=$(echo "$log" | sed -nE 's/.*Built (.*\.app).*/\1/p' | tail -1)
[[ -d $app ]] || { echo "$log"; exit 1; }
cp $tool $app/Contents/Resources/rqbit
chmod 755 $app/Contents/Resources/rqbit
# С постоянной подписью связка ключей не переспрашивает после каждой сборки.
who=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${who:--}" $app/Contents/Resources/rqbit
codesign --force --deep --sign "${who:--}" $app
codesign --verify --deep $app
echo "Готово: $app"
if [[ $1 == install ]]; then
  ditto $app /Applications/AxrTube.app
  echo "Стоит в «Программах»"
fi
